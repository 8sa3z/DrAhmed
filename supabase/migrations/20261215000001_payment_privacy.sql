-- =====================================================================
-- خصوصية مبالغ المرضى:
--   الطبيب: يشوف كل شي (الكلفة الكلية، المدفوع، المتبقي، كل الأقساط والدفعات)
--   السكرتارية والمساعد: القسط السابق والحالي والقادم فقط + آخر دفعة + دفعات اليوم
--   الوصل المطبوع يحمل المتبقي (يُحسب بالخادم وقت الطباعة)
--   خطة الدفع ينشئها ويعدلها الطبيب فقط
-- =====================================================================

-- آخر دفعة فعالة لكل مريض (بدون المرور على RLS حتى ما يصير دوران)
create or replace function public.last_payment_id(p_patient_id uuid)
returns uuid language sql stable security definer set search_path = public
as $$
  select id from public.payments
   where patient_id = p_patient_id and status = 'active'
   order by paid_on desc, receipt_no desc limit 1
$$;

drop policy if exists plans_select on public.payment_plans;
create policy plans_select on public.payment_plans for select to authenticated
  using ((select public.is_doctor()));

drop policy if exists installments_select on public.installments;
create policy installments_select on public.installments for select to authenticated
  using ((select public.is_doctor()));

drop policy if exists payments_select on public.payments;
create policy payments_select on public.payments for select to authenticated
  using (
    (select public.is_doctor())
    or ((select public.is_staff()) and (paid_on >= public.baghdad_today() or id = public.last_payment_id(patient_id)))
  );

-- ---------------------------------------------------------------------
-- الملخص المالي: يُحسب على البيانات الكاملة، والمجاميع تظهر للطبيب فقط
-- ---------------------------------------------------------------------
drop view if exists public.patient_overview;
drop view if exists public.patient_financials;

create view public.patient_financials as
with paid as (
  select patient_id, sum(amount) as paid
    from public.payments where status = 'active' group by patient_id
),
inst as (
  select i.patient_id, i.seq, i.due_date, i.amount,
         sum(i.amount) over (partition by i.patient_id order by i.seq) as cumulative
    from public.installments i
),
base as (
  select
    p.id as patient_id, pl.id as plan_id, pl.plan_type,
    coalesce(pl.total_cost, 0)::bigint as total_cost,
    coalesce(pd.paid, 0)::bigint as paid,
    greatest(coalesce(pl.total_cost, 0) - coalesce(pd.paid, 0), 0)::bigint as remaining,
    coalesce((select count(*) from inst
               where inst.patient_id = p.id and inst.due_date < public.baghdad_today()
                 and inst.cumulative > coalesce(pd.paid, 0)), 0)::int as overdue_count,
    greatest(coalesce((select max(inst.cumulative) from inst
               where inst.patient_id = p.id and inst.due_date < public.baghdad_today()), 0)
             - coalesce(pd.paid, 0), 0)::bigint as overdue_amount,
    (select min(inst.due_date) from inst
      where inst.patient_id = p.id and inst.cumulative > coalesce(pd.paid, 0)) as next_due_date,
    -- المطلوب لإكمال القسط الحالي (أول قسط غير مكتمل)
    (select least(inst.amount, inst.cumulative - coalesce(pd.paid, 0)) from inst
      where inst.patient_id = p.id and inst.cumulative > coalesce(pd.paid, 0)
      order by inst.seq limit 1)::bigint as next_due_amount,
    case
      when pl.id is null then 'no_plan'
      when coalesce(pd.paid, 0) >= pl.total_cost then 'paid'
      when exists (select 1 from inst where inst.patient_id = p.id
                     and inst.due_date < public.baghdad_today()
                     and inst.cumulative > coalesce(pd.paid, 0)) then 'overdue'
      else 'on_track'
    end as payment_state
  from public.patients p
  left join public.payment_plans pl on pl.patient_id = p.id
  left join paid pd on pd.patient_id = p.id
)
select
  b.patient_id, b.plan_id, b.plan_type,
  case when public.is_doctor() then b.total_cost end as total_cost,
  case when public.is_doctor() then b.paid end as paid,
  case when public.is_doctor() then b.remaining end as remaining,
  b.overdue_count, b.overdue_amount, b.next_due_date, b.next_due_amount, b.payment_state
from base b
where public.is_staff();

create view public.patient_overview
with (security_invoker = true) as
select
  p.*,
  public.patient_age(p) as age,
  f.total_cost, f.paid, f.remaining, f.overdue_count, f.overdue_amount, f.next_due_date, f.payment_state,
  (select min(a.starts_at) from public.appointments a
    where a.patient_id = p.id and a.starts_at >= now() and a.status in ('booked', 'confirmed')) as next_appointment_at,
  (select max(a.starts_at) from public.appointments a
    where a.patient_id = p.id and a.starts_at < now() and a.status = 'attended') as last_visit_at,
  (select max(a.starts_at) from public.appointments a
    where a.patient_id = p.id and a.status = 'no_show') as last_no_show_at,
  (select count(*) from public.clinical_sessions s where s.patient_id = p.id)::int as sessions_count,
  (select count(*) from public.clinical_sessions s join public.treatment_stages ts on ts.id = s.stage
    where s.patient_id = p.id and ts.kind = 'adjustment')::int as adjustment_sessions_count,
  f.next_due_amount
from public.patients p
left join public.patient_financials f on f.patient_id = p.id;

grant select on public.patient_financials, public.patient_overview to authenticated;

-- ---------------------------------------------------------------------
-- نافذة الأقساط للموظفين: السابق والحالي والقادم (والطبيب يشوف الكل)
-- ---------------------------------------------------------------------
create or replace function public.patient_installments_window(p_patient_id uuid)
returns table (seq smallint, due_date date, amount bigint, covered bigint, state text, is_current boolean)
language sql stable security definer set search_path = public
as $$
  with paid as (
    select coalesce(sum(p.amount), 0)::bigint as v from public.payments p
     where p.patient_id = p_patient_id and p.status = 'active'
  ),
  w as (
    select i.seq, i.due_date, i.amount::bigint as amount,
           greatest(0, least(i.amount, (select v from paid) - (sum(i.amount) over (order by i.seq) - i.amount)))::bigint as covered
      from public.installments i where i.patient_id = p_patient_id
  ),
  s as (
    select w.*, case when w.covered >= w.amount then 'paid'
                     when w.due_date < public.baghdad_today() then 'overdue'
                     when w.covered > 0 then 'partial' else 'upcoming' end as state
      from w
  ),
  cur as (select min(s.seq) as c from s where s.covered < s.amount)
  select s.seq, s.due_date, s.amount, s.covered, s.state, coalesce(s.seq = (select c from cur), false)
    from s
   where public.is_staff() and (
         public.is_doctor()
      or ((select c from cur) is not null and s.seq in (
            (select max(x.seq) from s x where x.seq < (select c from cur)),
            (select c from cur),
            (select min(x.seq) from s x where x.seq > (select c from cur))))
      or ((select c from cur) is null and s.seq = (select max(x.seq) from s x)))
   order by s.seq
$$;

-- المتبقي بعد وصل معين (يطبع على الوصل للمريض) — لكل الكادر
create or replace function public.receipt_remaining(p_payment_id uuid)
returns bigint language sql stable security definer set search_path = public
as $$
  select greatest(coalesce(pl.total_cost, 0) - coalesce((
           select sum(x.amount) from public.payments x
            where x.patient_id = p.patient_id and x.status = 'active' and x.receipt_no <= p.receipt_no), 0), 0)::bigint
    from public.payments p
    left join public.payment_plans pl on pl.patient_id = p.patient_id
   where p.id = p_payment_id and public.is_staff()
$$;

-- ---------------------------------------------------------------------
-- خطة الدفع للطبيب فقط، ورسالة تجاوز المبلغ بدون أرقام للموظفين
-- ---------------------------------------------------------------------
create or replace function public.plan_doctor_only()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is not null and not public.is_doctor() then
    raise exception 'خطة الدفع يحددها الطبيب فقط' using errcode = '42501';
  end if;
  return coalesce(new, old);
end $$;
drop trigger if exists payment_plans_doctor_only on public.payment_plans;
create trigger payment_plans_doctor_only before insert or update or delete on public.payment_plans
  for each row execute function public.plan_doctor_only();

do $$
declare v_def text;
begin
  -- record_payment: نخفي المتبقي من رسالة الخطأ لغير الطبيب
  select pg_get_functiondef('public.record_payment(uuid,bigint,public.payment_method,date,text,uuid,text)'::regprocedure) into v_def;
  v_def := replace(v_def,
    $q$raise exception 'المبلغ أكبر من المتبقي على المريض (%)', v_total - v_paid;$q$,
    $q$if public.is_doctor() then raise exception 'المبلغ أكبر من المتبقي على المريض (%)', v_total - v_paid; else raise exception 'المبلغ أكبر من المتبقي على المريض'; end if;$q$);
  if position('else raise exception' in v_def) = 0 then
    raise exception 'لم يتم تعديل رسالة record_payment';
  end if;
  execute v_def;
end $$;
