-- =====================================================================
-- تقوية أمنية حسب فحص Supabase (Security Advisor)
--  1) الزائر بدون حساب (anon) ما يكدر يستدعي أي دالة غير رابط المريض
--  2) مسار بحث ثابت لكل الدوال (منع استبدال الدوال بمخطط آخر)
--  3) ملخص الدفعات بدون SECURITY DEFINER view: دالة محمية + view عادي
-- =====================================================================

-- 1) سحب صلاحية التنفيذ من الزائر ومن PUBLIC لكل دوال public، وإرجاعها للمستخدم المسجل
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as sig
      from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
       and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e') -- دوال الإضافات (btree_gist) ملك النظام
  loop
    execute format('revoke execute on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to authenticated, service_role', f.sig);
  end loop;
end $$;
-- الاستثناء الوحيد: رابط المريض
grant execute on function public.portal_info(text) to anon;
-- الدوال الداخلية ما تنطلب من التطبيق أبداً
revoke execute on function public.notify_roles(public.staff_role[], public.notification_kind, text, text, text) from authenticated;
revoke execute on function public.send_daily_summary() from authenticated;
revoke execute on function public.backup_snapshot() from authenticated;
-- أي دالة تنضاف مستقبلاً ما تكون متاحة للزائر تلقائياً
alter default privileges in schema public revoke execute on functions from public, anon;

-- 2) مسار بحث ثابت لكل دالة ما عندها مسار
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as sig
      from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
       and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e') -- دوال الإضافات (btree_gist) ملك النظام
       and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%')
  loop
    execute format('alter function %s set search_path = public, extensions', f.sig);
  end loop;
end $$;

-- 3) الملخص المالي عبر دالة محمية (تحسب على البيانات الكاملة وتخفي المجاميع عن غير الطبيب)
create or replace function public.patient_financials_rows()
returns table (patient_id uuid, plan_id uuid, plan_type public.payment_plan_type, total_cost bigint, paid bigint, remaining bigint,
               overdue_count int, overdue_amount bigint, next_due_date date, next_due_amount bigint, payment_state text)
language sql stable security definer set search_path = public
as $$
  with paid as (
    select patient_id, sum(amount) as paid from public.payments where status = 'active' group by patient_id
  ),
  inst as (
    select i.patient_id, i.seq, i.due_date, i.amount,
           sum(i.amount) over (partition by i.patient_id order by i.seq) as cumulative
      from public.installments i
  ),
  base as (
    select p.id as patient_id, pl.id as plan_id, pl.plan_type,
           coalesce(pl.total_cost, 0)::bigint as total_cost,
           coalesce(pd.paid, 0)::bigint as paid,
           greatest(coalesce(pl.total_cost, 0) - coalesce(pd.paid, 0), 0)::bigint as remaining,
           coalesce((select count(*) from inst where inst.patient_id = p.id and inst.due_date < public.baghdad_today()
                       and inst.cumulative > coalesce(pd.paid, 0)), 0)::int as overdue_count,
           greatest(coalesce((select max(inst.cumulative) from inst
                       where inst.patient_id = p.id and inst.due_date < public.baghdad_today()), 0) - coalesce(pd.paid, 0), 0)::bigint as overdue_amount,
           (select min(inst.due_date) from inst where inst.patient_id = p.id and inst.cumulative > coalesce(pd.paid, 0)) as next_due_date,
           (select least(inst.amount, inst.cumulative - coalesce(pd.paid, 0)) from inst
             where inst.patient_id = p.id and inst.cumulative > coalesce(pd.paid, 0) order by inst.seq limit 1)::bigint as next_due_amount,
           case
             when pl.id is null then 'no_plan'
             when coalesce(pd.paid, 0) >= pl.total_cost then 'paid'
             when exists (select 1 from inst where inst.patient_id = p.id and inst.due_date < public.baghdad_today()
                            and inst.cumulative > coalesce(pd.paid, 0)) then 'overdue'
             else 'on_track'
           end as payment_state
      from public.patients p
      left join public.payment_plans pl on pl.patient_id = p.id
      left join paid pd on pd.patient_id = p.id
  )
  select b.patient_id, b.plan_id, b.plan_type,
         case when public.is_doctor() then b.total_cost end,
         case when public.is_doctor() then b.paid end,
         case when public.is_doctor() then b.remaining end,
         b.overdue_count, b.overdue_amount, b.next_due_date, b.next_due_amount, b.payment_state
    from base b
   where public.is_staff()
$$;
revoke execute on function public.patient_financials_rows() from public, anon;
grant execute on function public.patient_financials_rows() to authenticated;

drop view public.patient_overview;
drop view public.patient_financials;
create view public.patient_financials with (security_invoker = true) as
  select * from public.patient_financials_rows();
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
