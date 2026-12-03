-- =====================================================================
-- مصدر المريض + لوحة أرقام الطبيب + عروض السعر بالتوقيع + رابط المريض
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) من وين سمع المريض بالعيادة
-- ---------------------------------------------------------------------
alter table public.patients add column if not exists referral_source text
  check (referral_source is null or length(trim(referral_source)) between 2 and 40);

-- ---------------------------------------------------------------------
-- 2) لوحة الأرقام (الطبيب فقط)
-- ---------------------------------------------------------------------
create or replace function public.clinic_stats(p_months integer default 6)
returns jsonb language plpgsql stable security definer set search_path = public
as $$
declare
  v_this date := date_trunc('month', public.baghdad_today())::date;
  v_from date := (date_trunc('month', public.baghdad_today()) - make_interval(months => greatest(p_months, 1) - 1))::date;
  v_months jsonb; v_expected jsonb; v_sources jsonb; v_overdue bigint;
begin
  if not public.is_doctor() then raise exception 'لوحة الأرقام للطبيب فقط' using errcode = '42501'; end if;

  select jsonb_agg(jsonb_build_object(
           'month', to_char(m, 'YYYY-MM'),
           'new_patients', (select count(*) from public.patients p
                             where date_trunc('month', p.created_at at time zone 'Asia/Baghdad')::date = m),
           'started', (select count(*) from public.payment_plans pl
                        where date_trunc('month', pl.created_at at time zone 'Asia/Baghdad')::date = m),
           'consultations', (select count(*) from public.appointments a
                              where a.type = 'consultation' and a.status = 'attended'
                                and date_trunc('month', a.starts_at at time zone 'Asia/Baghdad')::date = m),
           'attended', (select count(*) from public.appointments a where a.status = 'attended'
                         and date_trunc('month', a.starts_at at time zone 'Asia/Baghdad')::date = m),
           'no_show', (select count(*) from public.appointments a where a.status = 'no_show'
                        and date_trunc('month', a.starts_at at time zone 'Asia/Baghdad')::date = m),
           'income', (select coalesce(sum(pa.amount), 0) from public.payments pa
                       where pa.status = 'active' and date_trunc('month', pa.paid_on)::date = m)
         ) order by m)
    into v_months
    from generate_series(v_from, v_this, interval '1 month') g(m0), lateral (select g.m0::date as m) x;

  -- الأقساط غير المدفوعة حسب شهر استحقاقها (المتوقع دخوله)
  with paid as (
    select patient_id, sum(amount) as v from public.payments where status = 'active' group by patient_id
  ), inst as (
    select i.patient_id, i.due_date, i.amount,
           sum(i.amount) over (partition by i.patient_id order by i.seq) as cum
      from public.installments i
      join public.patients p on p.id = i.patient_id and not p.is_archived
  ), unpaid as (
    select inst.due_date,
           inst.amount - greatest(0, least(inst.amount, coalesce(pd.v, 0) - (inst.cum - inst.amount))) as left_amount
      from inst left join paid pd on pd.patient_id = inst.patient_id
  )
  select
    coalesce((select sum(left_amount) from unpaid where due_date < public.baghdad_today()), 0),
    (select jsonb_agg(jsonb_build_object('month', to_char(m, 'YYYY-MM'),
              'amount', coalesce((select sum(u.left_amount) from unpaid u
                                   where u.due_date >= greatest(m, public.baghdad_today())
                                     and u.due_date < (m + interval '1 month')::date), 0)) order by m)
       from generate_series(v_this, (v_this + interval '5 months')::date, interval '1 month') g(m0),
            lateral (select g.m0::date as m) x)
    into v_overdue, v_expected;

  select coalesce(jsonb_agg(jsonb_build_object('source', s, 'count', n) order by n desc), '[]')
    into v_sources
    from (select coalesce(nullif(trim(referral_source), ''), 'غير محدد') as s, count(*) as n
            from public.patients where created_at >= v_from group by 1) t;

  return jsonb_build_object(
    'months', v_months,
    'expected', v_expected,
    'overdue_total', v_overdue,
    'sources', v_sources,
    'active_patients', (select count(*) from public.patients where not is_archived),
    'in_treatment', (select count(*) from public.patients p join public.payment_plans pl on pl.patient_id = p.id where not p.is_archived),
    'finished', (select count(*) from public.patients where is_archived));
end $$;

-- ---------------------------------------------------------------------
-- 3) عرض السعر وخطة العلاج + موافقة المريض بالتوقيع (الطبيب فقط — فيه الكلفة)
-- ---------------------------------------------------------------------
create table public.treatment_quotes (
  id                  uuid primary key default gen_random_uuid(),
  patient_id          uuid not null references public.patients(id) on delete cascade,
  appliance           text,
  jaw                 text,
  duration_months     smallint check (duration_months is null or duration_months between 1 and 120),
  total_cost          bigint not null check (total_cost > 0),
  down_payment        bigint not null default 0 check (down_payment >= 0),
  installments_count  smallint not null default 0 check (installments_count between 0 and 120),
  notes               text,
  signer_name         text,
  signature_png       text,       -- صورة التوقيع (base64 PNG)
  signed_at           timestamptz,
  created_by          uuid references public.profiles(id) default auth.uid(),
  created_at          timestamptz not null default now(),
  constraint quotes_down_le_total check (down_payment <= total_cost),
  constraint quotes_signature_complete check ((signature_png is null) = (signed_at is null))
);
create index treatment_quotes_patient_idx on public.treatment_quotes (patient_id, created_at desc);
alter table public.treatment_quotes enable row level security;
create policy quotes_doctor_select on public.treatment_quotes for select to authenticated using ((select public.is_doctor()));
create policy quotes_doctor_insert on public.treatment_quotes for insert to authenticated with check ((select public.is_doctor()));
create policy quotes_doctor_update on public.treatment_quotes for update to authenticated
  using ((select public.is_doctor())) with check ((select public.is_doctor()));
create policy quotes_doctor_delete on public.treatment_quotes for delete to authenticated using ((select public.is_doctor()));
-- العرض الموقّع ما يتغير بعد التوقيع
create or replace function public.quotes_lock_signed()
returns trigger language plpgsql as $$
begin
  if tg_op = 'UPDATE' and old.signed_at is not null then
    raise exception 'العرض موقّع، ما يتعدل. سوّي عرض جديد';
  end if;
  if tg_op = 'DELETE' and old.signed_at is not null then
    raise exception 'العرض موقّع، ما ينحذف';
  end if;
  return coalesce(new, old);
end $$;
create trigger treatment_quotes_lock before update or delete on public.treatment_quotes
  for each row execute function public.quotes_lock_signed();
create trigger audit_treatment_quotes after insert or update or delete on public.treatment_quotes
  for each row execute function public.audit_trigger();

-- ---------------------------------------------------------------------
-- 4) رابط المريض (بدون حساب): الموعد القادم، المرحلة والتقدم، المتبقي والقسط القادم
-- ---------------------------------------------------------------------
alter table public.patients add column if not exists portal_token text unique;

create or replace function public.portal_link_token(p_patient_id uuid, p_renew boolean default false)
returns text language plpgsql security definer set search_path = public
as $$
declare v_token text;
begin
  if not public.has_role(array['doctor', 'secretary']::public.staff_role[]) then
    raise exception 'ليس لديك صلاحية' using errcode = '42501';
  end if;
  select portal_token into v_token from public.patients where id = p_patient_id;
  if v_token is null or p_renew then
    v_token := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
    update public.patients set portal_token = v_token where id = p_patient_id;
  end if;
  return v_token;
end $$;

create or replace function public.revoke_portal_token(p_patient_id uuid)
returns void language plpgsql security definer set search_path = public
as $$
begin
  if not public.has_role(array['doctor', 'secretary']::public.staff_role[]) then
    raise exception 'ليس لديك صلاحية' using errcode = '42501';
  end if;
  update public.patients set portal_token = null where id = p_patient_id;
end $$;

create or replace function public.portal_info(p_token text)
returns jsonb language plpgsql stable security definer set search_path = public
as $$
declare p public.patients; v_total bigint; v_paid bigint; v_pos int; v_count int; v_next jsonb;
begin
  if coalesce(length(p_token), 0) < 32 then return null; end if;
  select * into p from public.patients where portal_token = p_token and not is_archived;
  if p.id is null then return null; end if;
  select total_cost into v_total from public.payment_plans where patient_id = p.id;
  select coalesce(sum(amount), 0) into v_paid from public.payments where patient_id = p.id and status = 'active';
  select count(*) filter (where is_active), count(*) filter (where is_active and sort_order <= (select sort_order from public.treatment_stages where id = p.stage))
    into v_count, v_pos from public.treatment_stages;
  with inst as (
    select i.due_date, i.amount, sum(i.amount) over (order by i.seq) as cum from public.installments i where i.patient_id = p.id
  )
  select jsonb_build_object('due_date', due_date, 'amount', least(amount, cum - v_paid)) into v_next
    from inst where cum > v_paid order by due_date limit 1;
  return jsonb_build_object(
    'first_name', split_part(p.full_name, ' ', 1),
    'clinic', (select value from public.app_settings where key = 'clinic'),
    'next_appointment', (select min(a.starts_at) from public.appointments a
                          where a.patient_id = p.id and a.starts_at >= now() and a.status in ('booked', 'confirmed')),
    'stage', (select name from public.treatment_stages where id = p.stage),
    'stage_position', v_pos,
    'stage_count', v_count,
    'is_final', (select kind = 'final' from public.treatment_stages where id = p.stage),
    'total_cost', v_total,
    'paid', case when v_total is null then null else v_paid end,
    'remaining', case when v_total is null then null else greatest(v_total - v_paid, 0) end,
    'next_installment', v_next);
end $$;
grant execute on function public.portal_info(text) to anon;

-- العرض يحتاج إعادة إنشاء حتى يشمل الأعمدة الجديدة (المصدر ورمز الرابط)
drop view public.patient_overview;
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
grant select on public.patient_overview to authenticated;

-- عروض السعر تدخل بالنسخ الاحتياطي
create or replace function public.backup_tables()
returns text[] language sql immutable
as $$ select array[
  'treatment_stages', 'app_settings', 'patients', 'treatment_quotes', 'appointments', 'accounts', 'payment_plans', 'installments', 'payments',
  'procedure_types', 'clinical_sessions', 'session_private_notes', 'session_wires', 'session_elastics',
  'session_procedures', 'tooth_events', 'patient_media',
  'expense_categories', 'expenses', 'account_transfers', 'day_closings', 'day_closing_lines',
  'inventory_categories', 'suppliers', 'inventory_items', 'stock_movements', 'message_log'] $$;

-- التصفير يمسح عروض السعر هم
create or replace function public.reset_clinic_data(p_confirm text)
returns jsonb language plpgsql security definer set search_path = public
as $$
declare d jsonb; v_res jsonb;
begin
  if not public.is_doctor() then raise exception 'تصفير البيانات للطبيب فقط' using errcode = '42501'; end if;
  if p_confirm is distinct from 'تصفير' then raise exception 'اكتب كلمة «تصفير» للتأكيد'; end if;
  d := public.backup_snapshot();
  d := jsonb_set(d, '{tables}', (d -> 'tables') || jsonb_build_object(
    'patients', '[]'::jsonb, 'treatment_quotes', '[]'::jsonb, 'appointments', '[]'::jsonb, 'payment_plans', '[]'::jsonb, 'installments', '[]'::jsonb,
    'payments', '[]'::jsonb, 'clinical_sessions', '[]'::jsonb, 'session_private_notes', '[]'::jsonb,
    'session_wires', '[]'::jsonb, 'session_elastics', '[]'::jsonb, 'session_procedures', '[]'::jsonb,
    'tooth_events', '[]'::jsonb, 'patient_media', '[]'::jsonb, 'expenses', '[]'::jsonb,
    'account_transfers', '[]'::jsonb, 'day_closings', '[]'::jsonb, 'day_closing_lines', '[]'::jsonb,
    'suppliers', '[]'::jsonb, 'inventory_items', '[]'::jsonb, 'stock_movements', '[]'::jsonb, 'message_log', '[]'::jsonb));
  v_res := public.restore_backup(d, 'استرجاع');
  delete from public.notifications;
  perform public.write_audit('reset', 'clinic', null, 'تصفير بيانات العيادة (بقي الموظفون والإعدادات)', null, null);
  return v_res;
end $$;
