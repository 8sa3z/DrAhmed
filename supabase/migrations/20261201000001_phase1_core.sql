-- =====================================================================
--  عيادة الدكتور أحمد عبدالواحد شيخو لطب الأسنان
--  المرحلة 1: الحسابات والأدوار، سجل النشاط، المرضى، المواعيد، الدفعات والوصولات
--  كل الجداول محمية بـ RLS، والعمليات المالية عبر دوال داخل Transaction.
-- =====================================================================

create extension if not exists pgcrypto;
create extension if not exists btree_gist;

-- ---------------------------------------------------------------------
-- الأنواع (Enums)
-- ---------------------------------------------------------------------
create type public.staff_role       as enum ('doctor', 'secretary', 'assistant');
create type public.gender_type      as enum ('male', 'female');
create type public.appliance_type   as enum ('metal', 'ceramic', 'aligners', 'removable', 'retainer');
create type public.jaw_type         as enum ('upper', 'lower', 'both');
create type public.appointment_type as enum ('consultation', 'bonding', 'adjustment', 'emergency', 'debonding', 'follow_up');
create type public.appointment_status as enum ('booked', 'confirmed', 'attended', 'no_show', 'cancelled');
create type public.payment_method   as enum ('cash', 'zaincash', 'card', 'bank_transfer');
create type public.payment_plan_type as enum ('full', 'installments');
create type public.payment_status   as enum ('active', 'cancelled');
create type public.account_kind     as enum ('cash_iqd', 'cash_usd', 'zaincash', 'card', 'bank', 'other');
create type public.currency_code    as enum ('IQD', 'USD');

-- ---------------------------------------------------------------------
-- ملفات الموظفين
-- ---------------------------------------------------------------------
create table public.profiles (
  id          uuid primary key references auth.users(id) on delete restrict,
  full_name   text not null check (length(trim(full_name)) >= 3),
  email       text not null,
  phone       text,
  role        public.staff_role not null,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- دوال مساعدة للصلاحيات (security definer لتجنب الدوران في RLS)
-- ---------------------------------------------------------------------
create or replace function public.my_role()
returns public.staff_role
language sql stable security definer set search_path = public
as $$
  select role from public.profiles where id = auth.uid() and is_active
$$;

create or replace function public.is_staff()
returns boolean language sql stable security definer set search_path = public
as $$ select exists (select 1 from public.profiles where id = auth.uid() and is_active) $$;

create or replace function public.is_doctor()
returns boolean language sql stable security definer set search_path = public
as $$ select coalesce(public.my_role() = 'doctor', false) $$;

create or replace function public.has_role(roles public.staff_role[])
returns boolean language sql stable security definer set search_path = public
as $$ select coalesce(public.my_role() = any(roles), false) $$;

create or replace function public.baghdad_today()
returns date language sql stable
as $$ select (now() at time zone 'Asia/Baghdad')::date $$;

create or replace function public.request_device()
returns text language sql stable
as $$
  select left(coalesce(
    nullif(current_setting('request.headers', true), '')::json ->> 'x-device',
    nullif(current_setting('request.headers', true), '')::json ->> 'user-agent'
  ), 300)
$$;

create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin new.updated_at := now(); return new; end $$;

create trigger profiles_touch before update on public.profiles
  for each row execute function public.touch_updated_at();

-- منع تعديل الدور أو التفعيل إلا من الطبيب أو من دوال الإدارة
create or replace function public.guard_profile_update()
returns trigger language plpgsql as $$
begin
  if (new.role is distinct from old.role or new.is_active is distinct from old.is_active
      or new.email is distinct from old.email or new.id is distinct from old.id)
     and auth.uid() is not null and not public.is_doctor() then
    raise exception 'غير مسموح بتعديل الدور أو حالة الحساب' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger profiles_guard before update on public.profiles
  for each row execute function public.guard_profile_update();

-- إنشاء ملف الموظف تلقائياً عند إنشاء المستخدم من دالة الإدارة (مرة واحدة فقط؛ تعديل الدور لاحقاً عبر admin_update_user).
-- الدور يُقرأ من app_metadata (لا يستطيع المستخدم تعديله) وليس من user_metadata.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  if new.raw_app_meta_data ? 'role' then
    insert into public.profiles (id, full_name, email, role, phone)
    values (
      new.id,
      coalesce(nullif(new.raw_user_meta_data ->> 'full_name', ''), new.email),
      new.email,
      (new.raw_app_meta_data ->> 'role')::public.staff_role,
      new.raw_user_meta_data ->> 'phone'
    )
    on conflict (id) do nothing;
  end if;
  return new;
end $$;

-- ملاحظة: خدمة Auth تُنشئ المستخدم ثم تضيف app_metadata بتحديث لاحق، لذلك نراقب الإضافة والتحديث معاً
create trigger on_auth_user_created after insert or update of raw_app_meta_data, raw_user_meta_data on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------
-- سجل النشاط (غير قابل للتعديل أو الحذف)
-- ---------------------------------------------------------------------
create table public.audit_log (
  id          bigint generated always as identity primary key,
  at          timestamptz not null default now(),
  actor_id    uuid,
  actor_name  text,
  actor_role  public.staff_role,
  action      text not null,          -- insert / update / delete / login / custom
  table_name  text,
  record_id   text,
  summary     text,
  old_data    jsonb,
  new_data    jsonb,
  device      text
);
create index audit_log_at_idx on public.audit_log (at desc);
create index audit_log_table_record_idx on public.audit_log (table_name, record_id);
create index audit_log_actor_idx on public.audit_log (actor_id, at desc);

create or replace function public.audit_log_immutable()
returns trigger language plpgsql as $$
begin
  raise exception 'سجل النشاط لا يمكن تعديله أو حذفه' using errcode = '42501';
end $$;
create trigger audit_log_no_update before update or delete on public.audit_log
  for each row execute function public.audit_log_immutable();
create trigger audit_log_no_truncate before truncate on public.audit_log
  for each statement execute function public.audit_log_immutable();

create or replace function public.write_audit(
  p_action text, p_table text, p_record text, p_summary text,
  p_old jsonb default null, p_new jsonb default null)
returns void language plpgsql security definer set search_path = public
as $$
declare v_name text; v_role public.staff_role;
begin
  select full_name, role into v_name, v_role from public.profiles where id = auth.uid();
  insert into public.audit_log (actor_id, actor_name, actor_role, action, table_name, record_id, summary, old_data, new_data, device)
  values (auth.uid(), coalesce(v_name, case when auth.uid() is null then 'النظام' end), v_role,
          p_action, p_table, p_record, p_summary, p_old, p_new, public.request_device());
end $$;

-- مشغل عام يسجل كل إضافة/تعديل/حذف بقيمه قبل وبعد
create or replace function public.audit_trigger()
returns trigger language plpgsql security definer set search_path = public
as $$
declare v_old jsonb; v_new jsonb; v_id text;
begin
  if tg_op in ('UPDATE', 'DELETE') then v_old := to_jsonb(old); end if;
  if tg_op in ('INSERT', 'UPDATE') then v_new := to_jsonb(new); end if;
  if tg_op = 'UPDATE' then
    -- احتفظ فقط بالحقول المتغيرة لسهولة القراءة
    select jsonb_object_agg(k, v_old -> k), jsonb_object_agg(k, v_new -> k)
      into v_old, v_new
      from jsonb_object_keys(v_new) k
     where (v_old -> k) is distinct from (v_new -> k) and k <> 'updated_at';
    if v_new is null then return new; end if;
  end if;
  v_id := coalesce(v_new ->> 'id', v_old ->> 'id', to_jsonb(coalesce(new, old)) ->> 'id', to_jsonb(coalesce(new, old)) ->> 'key');
  perform public.write_audit(lower(tg_op), tg_table_name, v_id, null, v_old, v_new);
  return coalesce(new, old);
end $$;

-- ---------------------------------------------------------------------
-- الإعدادات العامة
-- ---------------------------------------------------------------------
create table public.app_settings (
  key         text primary key,
  value       jsonb not null,
  updated_at  timestamptz not null default now(),
  updated_by  uuid references public.profiles(id)
);
create trigger app_settings_touch before update on public.app_settings
  for each row execute function public.touch_updated_at();

insert into public.app_settings (key, value) values
  ('clinic', jsonb_build_object(
      'name', 'عيادة الدكتور أحمد عبدالواحد شيخو لطب الأسنان',
      'short_name', 'DR.AHMED',
      'phone', '', 'address', '',
      'receipt_footer', 'شكراً لثقتكم — نتمنى لكم ابتسامة جميلة')),
  ('security', jsonb_build_object('inactivity_minutes', 15)),
  ('appointments', jsonb_build_object('default_duration_minutes', 30, 'day_start', '14:00', 'day_end', '21:00')),
  ('whatsapp', jsonb_build_object('reminder_template',
      'مرحباً {name}، نذكّركم بموعدكم في عيادة الدكتور أحمد شيخو لطب الأسنان يوم {date} الساعة {time}. للتأجيل يرجى التواصل معنا.'));

-- ---------------------------------------------------------------------
-- المرضى
-- ---------------------------------------------------------------------
create table public.patients (
  id                        uuid primary key default gen_random_uuid(),
  file_no                   bigint generated always as identity unique,
  full_name                 text not null check (length(trim(full_name)) >= 5),
  birth_year                smallint check (birth_year between 1900 and 2100),
  gender                    public.gender_type not null,
  phone                     text not null check (phone ~ '^\+?[0-9]{8,15}$'),
  guardian_phone            text check (guardian_phone is null or guardian_phone ~ '^\+?[0-9]{8,15}$'),
  address                   text,
  medical_notes             text,
  appliance_type            public.appliance_type,
  jaw                       public.jaw_type,
  expected_duration_months  smallint check (expected_duration_months between 1 and 120),
  treatment_start_date      date,
  stage                     smallint not null default 1 check (stage between 1 and 8),
  is_archived               boolean not null default false,
  created_by                uuid references public.profiles(id) default auth.uid(),
  created_at                timestamptz not null default now(),
  updated_at                timestamptz not null default now()
);
create index patients_name_idx on public.patients using gin (to_tsvector('simple', full_name));
create index patients_name_trgm_like on public.patients (lower(full_name) text_pattern_ops);
create index patients_phone_idx on public.patients (phone);
create trigger patients_touch before update on public.patients
  for each row execute function public.touch_updated_at();

-- العمر الحالي محسوب من سنة الميلاد
create or replace function public.patient_age(p public.patients)
returns int language sql stable as $$
  select case when p.birth_year is null then null
              else extract(year from public.baghdad_today())::int - p.birth_year end
$$;

-- ولي الأمر إلزامي إذا المريض قاصر
create or replace function public.patients_validate()
returns trigger language plpgsql as $$
begin
  new.full_name := regexp_replace(trim(new.full_name), '\s+', ' ', 'g');
  if new.birth_year is not null
     and extract(year from public.baghdad_today())::int - new.birth_year < 18
     and coalesce(new.guardian_phone, '') = '' then
    raise exception 'رقم ولي الأمر مطلوب للمريض القاصر' using errcode = '23514';
  end if;
  return new;
end $$;
create trigger patients_validate before insert or update on public.patients
  for each row execute function public.patients_validate();

-- ---------------------------------------------------------------------
-- المواعيد (منع التضارب بقيد استبعاد)
-- ---------------------------------------------------------------------
create table public.appointments (
  id           uuid primary key default gen_random_uuid(),
  patient_id   uuid not null references public.patients(id) on delete cascade,
  starts_at    timestamptz not null,
  ends_at      timestamptz not null,
  type         public.appointment_type not null default 'adjustment',
  status       public.appointment_status not null default 'booked',
  notes        text,
  cancel_reason text,
  created_by   uuid references public.profiles(id) default auth.uid(),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  constraint appointments_time_order check (ends_at > starts_at and ends_at - starts_at <= interval '8 hours'),
  constraint appointments_no_overlap exclude using gist (
    tstzrange(starts_at, ends_at, '[)') with &&
  ) where (status in ('booked', 'confirmed', 'attended'))
);
create index appointments_starts_idx on public.appointments (starts_at);
create index appointments_patient_idx on public.appointments (patient_id, starts_at desc);
create trigger appointments_touch before update on public.appointments
  for each row execute function public.touch_updated_at();

-- ---------------------------------------------------------------------
-- الحسابات المالية (المحافظ) — الأساس للمرحلة 4، تُستخدم الآن لتوجيه الدفعات
-- ---------------------------------------------------------------------
create table public.accounts (
  id                  uuid primary key default gen_random_uuid(),
  name                text not null unique,
  kind                public.account_kind not null,
  currency            public.currency_code not null default 'IQD',
  default_for_method  public.payment_method unique,
  opening_balance     numeric(16,2) not null default 0,
  opening_date        date not null default public.baghdad_today(),
  is_active           boolean not null default true,
  sort_order          smallint not null default 0,
  created_at          timestamptz not null default now()
);

insert into public.accounts (name, kind, currency, default_for_method, sort_order) values
  ('الصندوق النقدي (دينار)', 'cash_iqd', 'IQD', 'cash', 1),
  ('الصندوق النقدي (دولار)', 'cash_usd', 'USD', null, 2),
  ('زين كاش', 'zaincash', 'IQD', 'zaincash', 3),
  ('كي كارد / ماستر', 'card', 'IQD', 'card', 4),
  ('الحساب البنكي', 'bank', 'IQD', 'bank_transfer', 5);

-- ---------------------------------------------------------------------
-- خطط الدفع والأقساط والدفعات
-- ---------------------------------------------------------------------
create table public.payment_plans (
  id                  uuid primary key default gen_random_uuid(),
  patient_id          uuid not null unique references public.patients(id) on delete restrict,
  plan_type           public.payment_plan_type not null,
  total_cost          bigint not null check (total_cost > 0),
  down_payment        bigint not null default 0 check (down_payment >= 0),
  installments_count  smallint not null default 0 check (installments_count between 0 and 60),
  installment_amount  bigint not null default 0 check (installment_amount >= 0),
  start_date          date not null,
  interval_months     smallint not null default 1 check (interval_months between 1 and 12),
  notes               text,
  created_by          uuid references public.profiles(id) default auth.uid(),
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now()
);
create trigger payment_plans_touch before update on public.payment_plans
  for each row execute function public.touch_updated_at();

-- القسط رقم 0 = الدفعة الأولى (أو المبلغ الكلي للدفعة الواحدة)
create table public.installments (
  id          uuid primary key default gen_random_uuid(),
  plan_id     uuid not null references public.payment_plans(id) on delete cascade,
  patient_id  uuid not null references public.patients(id) on delete restrict,
  seq         smallint not null check (seq >= 0),
  due_date    date not null,
  amount      bigint not null check (amount > 0),
  unique (plan_id, seq)
);
create index installments_patient_idx on public.installments (patient_id, due_date);

create sequence public.receipt_no_seq start 1001;

create table public.payments (
  id             uuid primary key default gen_random_uuid(),
  receipt_no     bigint not null unique default nextval('public.receipt_no_seq'),
  patient_id     uuid not null references public.patients(id) on delete restrict,
  amount         bigint not null check (amount > 0),
  paid_on        date not null,
  method         public.payment_method not null,
  reference_no   text,
  account_id     uuid not null references public.accounts(id),
  received_by    uuid not null references public.profiles(id),
  notes          text,
  status         public.payment_status not null default 'active',
  cancel_reason  text,
  cancelled_by   uuid references public.profiles(id),
  cancelled_at   timestamptz,
  created_by     uuid not null references public.profiles(id) default auth.uid(),
  created_at     timestamptz not null default now(),
  constraint payments_reference_required check (method = 'cash' or coalesce(trim(reference_no), '') <> ''),
  constraint payments_cancel_consistency check (
    (status = 'active' and cancelled_at is null) or
    (status = 'cancelled' and cancelled_at is not null and coalesce(trim(cancel_reason), '') <> ''))
);
create index payments_patient_idx on public.payments (patient_id, paid_on desc);
create index payments_paid_on_idx on public.payments (paid_on);

-- لا يُحذف أي دفعة نهائياً
create or replace function public.payments_no_delete()
returns trigger language plpgsql as $$
begin
  raise exception 'لا يمكن حذف الدفعات، استخدم الإلغاء مع ذكر السبب' using errcode = '42501';
end $$;
create trigger payments_no_delete before delete on public.payments
  for each row execute function public.payments_no_delete();

-- ---------------------------------------------------------------------
-- العروض (Views) — security_invoker حتى تُطبق RLS على المستخدم الحالي
-- ---------------------------------------------------------------------
create or replace view public.patient_financials
with (security_invoker = true) as
with paid as (
  select patient_id, sum(amount) as paid
    from public.payments where status = 'active' group by patient_id
),
inst as (
  select i.patient_id, i.due_date, i.amount,
         sum(i.amount) over (partition by i.patient_id order by i.seq) as cumulative
    from public.installments i
)
select
  p.id as patient_id,
  pl.id as plan_id,
  pl.plan_type,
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
left join paid pd on pd.patient_id = p.id;

create or replace view public.patient_overview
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
    where a.patient_id = p.id and a.status = 'no_show') as last_no_show_at
from public.patients p
left join public.patient_financials f on f.patient_id = p.id;

create or replace view public.payment_details
with (security_invoker = true) as
select pay.*,
       pt.full_name as patient_name, pt.file_no, pt.phone as patient_phone,
       r.full_name as received_by_name,
       c.full_name as cancelled_by_name,
       cr.full_name as created_by_name
  from public.payments pay
  join public.patients pt on pt.id = pay.patient_id
  left join public.profiles r on r.id = pay.received_by
  left join public.profiles c on c.id = pay.cancelled_by
  left join public.profiles cr on cr.id = pay.created_by;

-- ---------------------------------------------------------------------
-- دوال العمليات (RPC)
-- ---------------------------------------------------------------------

-- إنشاء أو تعديل خطة الدفع مع توليد جدول الأقساط
create or replace function public.set_payment_plan(
  p_patient_id uuid,
  p_plan_type public.payment_plan_type,
  p_total_cost bigint,
  p_start_date date,
  p_down_payment bigint default 0,
  p_installments_count int default 0,
  p_interval_months int default 1,
  p_notes text default null)
returns public.payment_plans
language plpgsql security definer set search_path = public
as $$
declare
  v_plan public.payment_plans;
  v_paid bigint;
  v_rest bigint;
  v_each bigint;
  i int;
begin
  if not public.has_role(array['doctor', 'secretary']::public.staff_role[]) then
    raise exception 'ليس لديك صلاحية تعديل خطة الدفع' using errcode = '42501';
  end if;
  if p_total_cost is null or p_total_cost <= 0 then
    raise exception 'الكلفة الكلية يجب أن تكون أكبر من صفر';
  end if;
  select coalesce(sum(amount), 0) into v_paid from public.payments
   where patient_id = p_patient_id and status = 'active';
  if p_total_cost < v_paid then
    raise exception 'الكلفة الكلية أقل من المبلغ المدفوع فعلاً (%)', v_paid;
  end if;

  if p_plan_type = 'full' then
    p_down_payment := p_total_cost; p_installments_count := 0;
  else
    if p_installments_count < 1 then raise exception 'عدد الأقساط يجب أن يكون 1 على الأقل'; end if;
    if p_down_payment < 0 or p_down_payment >= p_total_cost then
      raise exception 'الدفعة الأولى يجب أن تكون أقل من الكلفة الكلية';
    end if;
  end if;

  v_rest := p_total_cost - p_down_payment;
  v_each := case when p_installments_count > 0 then (v_rest / p_installments_count) else 0 end;
  -- تقريب القسط لأقرب 250 دينار (أصغر فئة متداولة) والفرق يضاف للقسط الأخير
  v_each := (v_each / 250) * 250;

  -- قفل صف المريض لمنع التعديل المتزامن
  perform 1 from public.patients where id = p_patient_id for update;
  if not found then raise exception 'المريض غير موجود'; end if;

  insert into public.payment_plans as pp (patient_id, plan_type, total_cost, down_payment,
      installments_count, installment_amount, start_date, interval_months, notes)
  values (p_patient_id, p_plan_type, p_total_cost, p_down_payment, p_installments_count,
          v_each, p_start_date, p_interval_months, p_notes)
  on conflict (patient_id) do update set
      plan_type = excluded.plan_type, total_cost = excluded.total_cost,
      down_payment = excluded.down_payment, installments_count = excluded.installments_count,
      installment_amount = excluded.installment_amount, start_date = excluded.start_date,
      interval_months = excluded.interval_months, notes = excluded.notes
  returning * into v_plan;

  delete from public.installments where plan_id = v_plan.id;
  if p_down_payment > 0 then
    insert into public.installments (plan_id, patient_id, seq, due_date, amount)
    values (v_plan.id, p_patient_id, 0, p_start_date, p_down_payment);
  end if;
  for i in 1 .. p_installments_count loop
    insert into public.installments (plan_id, patient_id, seq, due_date, amount)
    values (v_plan.id, p_patient_id, i,
            (p_start_date + make_interval(months => i * p_interval_months))::date,
            case when i = p_installments_count then v_rest - v_each * (p_installments_count - 1) else v_each end);
  end loop;

  return v_plan;
end $$;

-- تسجيل دفعة: يحدد الحساب تلقائياً حسب طريقة الدفع ويمنع تجاوز المتبقي
create or replace function public.record_payment(
  p_patient_id uuid,
  p_amount bigint,
  p_method public.payment_method,
  p_paid_on date default null,
  p_reference_no text default null,
  p_received_by uuid default null,
  p_notes text default null)
returns public.payments
language plpgsql security definer set search_path = public
as $$
declare
  v_total bigint; v_paid bigint; v_account uuid; v_row public.payments;
begin
  if not public.has_role(array['doctor', 'secretary']::public.staff_role[]) then
    raise exception 'ليس لديك صلاحية تسجيل الدفعات' using errcode = '42501';
  end if;
  if p_amount is null or p_amount <= 0 then raise exception 'المبلغ يجب أن يكون أكبر من صفر'; end if;
  if p_paid_on is not null and p_paid_on > public.baghdad_today() then
    raise exception 'لا يمكن تسجيل دفعة بتاريخ مستقبلي';
  end if;

  select total_cost into v_total from public.payment_plans where patient_id = p_patient_id for update;
  if v_total is null then raise exception 'يجب تحديد خطة الدفع للمريض أولاً'; end if;
  select coalesce(sum(amount), 0) into v_paid from public.payments
   where patient_id = p_patient_id and status = 'active';
  if v_paid + p_amount > v_total then
    raise exception 'المبلغ أكبر من المتبقي على المريض (%)', v_total - v_paid;
  end if;

  select id into v_account from public.accounts
   where default_for_method = p_method and is_active;
  if v_account is null then raise exception 'لا يوجد حساب فعال مرتبط بطريقة الدفع هذه'; end if;

  if p_received_by is not null and not exists
     (select 1 from public.profiles where id = p_received_by and is_active) then
    raise exception 'المستلم غير صالح';
  end if;

  insert into public.payments (patient_id, amount, paid_on, method, reference_no, account_id,
                               received_by, notes, created_by)
  values (p_patient_id, p_amount, coalesce(p_paid_on, public.baghdad_today()), p_method,
          nullif(trim(p_reference_no), ''), v_account,
          coalesce(p_received_by, auth.uid()), nullif(trim(p_notes), ''), auth.uid())
  returning * into v_row;
  return v_row;
end $$;

-- إلغاء دفعة (الطبيب فقط) مع سبب — تبقى بالسجل
create or replace function public.cancel_payment(p_payment_id uuid, p_reason text)
returns public.payments
language plpgsql security definer set search_path = public
as $$
declare v_row public.payments;
begin
  if not public.is_doctor() then
    raise exception 'إلغاء الدفعات للطبيب فقط' using errcode = '42501';
  end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'يجب ذكر سبب الإلغاء'; end if;
  update public.payments
     set status = 'cancelled', cancel_reason = trim(p_reason),
         cancelled_by = auth.uid(), cancelled_at = now()
   where id = p_payment_id and status = 'active'
  returning * into v_row;
  if v_row.id is null then raise exception 'الدفعة غير موجودة أو ملغاة مسبقاً'; end if;
  return v_row;
end $$;

-- إدارة الحسابات (الطبيب فقط)
create or replace function public.admin_update_user(
  p_user_id uuid, p_full_name text, p_role public.staff_role, p_phone text default null)
returns public.profiles
language plpgsql security definer set search_path = public
as $$
declare v_row public.profiles;
begin
  if not public.is_doctor() then raise exception 'للطبيب فقط' using errcode = '42501'; end if;
  if p_user_id = auth.uid() and p_role <> 'doctor' then
    raise exception 'لا يمكنك تغيير دورك بنفسك';
  end if;
  update public.profiles set full_name = trim(p_full_name), role = p_role, phone = nullif(trim(p_phone), '')
   where id = p_user_id returning * into v_row;
  if v_row.id is null then raise exception 'الحساب غير موجود'; end if;
  update auth.users
     set raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb) || jsonb_build_object('role', p_role)
   where id = p_user_id;
  return v_row;
end $$;

-- إيقاف/تفعيل حساب: الإيقاف يحظر المستخدم ويحذف كل جلساته فيخرج من كل الأجهزة فوراً
create or replace function public.admin_set_user_active(p_user_id uuid, p_active boolean)
returns public.profiles
language plpgsql security definer set search_path = public, auth
as $$
declare v_row public.profiles;
begin
  if not public.is_doctor() then raise exception 'للطبيب فقط' using errcode = '42501'; end if;
  if p_user_id = auth.uid() and not p_active then
    raise exception 'لا يمكنك إيقاف حسابك';
  end if;
  update public.profiles set is_active = p_active where id = p_user_id returning * into v_row;
  if v_row.id is null then raise exception 'الحساب غير موجود'; end if;
  if p_active then
    update auth.users set banned_until = null where id = p_user_id;
  else
    update auth.users set banned_until = 'infinity' where id = p_user_id;
    delete from auth.sessions where user_id = p_user_id;
    delete from auth.refresh_tokens where user_id = p_user_id::text;
  end if;
  return v_row;
end $$;

-- تحديث الإعدادات (الطبيب فقط)
create or replace function public.update_setting(p_key text, p_value jsonb)
returns public.app_settings
language plpgsql security definer set search_path = public
as $$
declare v_row public.app_settings;
begin
  if not public.is_doctor() then raise exception 'للطبيب فقط' using errcode = '42501'; end if;
  update public.app_settings set value = value || p_value, updated_by = auth.uid()
   where key = p_key returning * into v_row;
  if v_row.key is null then raise exception 'إعداد غير معروف'; end if;
  return v_row;
end $$;

-- تسجيل حدث الدخول/الخروج في السجل (يستدعيه التطبيق)
create or replace function public.log_event(p_action text, p_summary text default null)
returns void language plpgsql security definer set search_path = public
as $$
begin
  if not public.is_staff() then return; end if;
  if p_action not in ('login', 'logout', 'auto_logout', 'print_receipt', 'share_receipt') then
    raise exception 'نوع حدث غير مسموح';
  end if;
  perform public.write_audit(p_action, null, null, left(p_summary, 300));
end $$;

-- تسجيل عمليات الإدارة التي تتم عبر دالة الحافة (مثل إعادة تعيين كلمة السر)
create or replace function public.log_admin_action(p_action text, p_user_id uuid)
returns void language plpgsql security definer set search_path = public
as $$
begin
  if not public.is_doctor() then raise exception 'للطبيب فقط' using errcode = '42501'; end if;
  if p_action not in ('reset_password', 'create_user') then raise exception 'نوع حدث غير مسموح'; end if;
  perform public.write_audit(p_action, 'profiles', p_user_id::text,
    (select 'الحساب: ' || full_name from public.profiles where id = p_user_id));
end $$;

-- ---------------------------------------------------------------------
-- تفعيل سجل النشاط على كل الجداول
-- ---------------------------------------------------------------------
create trigger audit_profiles after insert or update or delete on public.profiles
  for each row execute function public.audit_trigger();
create trigger audit_app_settings after insert or update or delete on public.app_settings
  for each row execute function public.audit_trigger();
create trigger audit_patients after insert or update or delete on public.patients
  for each row execute function public.audit_trigger();
create trigger audit_appointments after insert or update or delete on public.appointments
  for each row execute function public.audit_trigger();
create trigger audit_accounts after insert or update or delete on public.accounts
  for each row execute function public.audit_trigger();
create trigger audit_payment_plans after insert or update or delete on public.payment_plans
  for each row execute function public.audit_trigger();
create trigger audit_payments after insert or update or delete on public.payments
  for each row execute function public.audit_trigger();
-- الأقساط تُولد من خطة الدفع وتُسجل ضمنها، فلا داعي لتسجيل كل صف

-- ---------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------
alter table public.profiles       enable row level security;
alter table public.audit_log      enable row level security;
alter table public.app_settings   enable row level security;
alter table public.patients       enable row level security;
alter table public.appointments   enable row level security;
alter table public.accounts       enable row level security;
alter table public.payment_plans  enable row level security;
alter table public.installments   enable row level security;
alter table public.payments       enable row level security;

-- الموظفون: كل موظف فعال يرى الأسماء (لعرض المستلم ومن سجل)، والتعديل عبر دوال الطبيب فقط
create policy profiles_select on public.profiles for select to authenticated
  using (id = auth.uid() or (select public.is_staff()));

-- سجل النشاط: قراءة للطبيب فقط، لا إضافة/تعديل/حذف من العميل
create policy audit_select on public.audit_log for select to authenticated
  using ((select public.is_doctor()));

-- الإعدادات: قراءة لكل الكادر، التعديل عبر update_setting
create policy settings_select on public.app_settings for select to authenticated
  using ((select public.is_staff()));

-- المرضى والمواعيد: الكل يقرأ، الطبيب والسكرتارية يضيفون ويعدلون، الحذف للطبيب
create policy patients_select on public.patients for select to authenticated
  using ((select public.is_staff()));
create policy patients_insert on public.patients for insert to authenticated
  with check ((select public.has_role(array['doctor', 'secretary']::public.staff_role[])));
create policy patients_update on public.patients for update to authenticated
  using ((select public.has_role(array['doctor', 'secretary']::public.staff_role[])))
  with check ((select public.has_role(array['doctor', 'secretary']::public.staff_role[])));
create policy patients_delete on public.patients for delete to authenticated
  using ((select public.is_doctor()));

create policy appointments_select on public.appointments for select to authenticated
  using ((select public.is_staff()));
create policy appointments_insert on public.appointments for insert to authenticated
  with check ((select public.has_role(array['doctor', 'secretary']::public.staff_role[])));
create policy appointments_update on public.appointments for update to authenticated
  using ((select public.has_role(array['doctor', 'secretary']::public.staff_role[])))
  with check ((select public.has_role(array['doctor', 'secretary']::public.staff_role[])));
create policy appointments_delete on public.appointments for delete to authenticated
  using ((select public.is_doctor()));

-- الحسابات المالية: الطبيب فقط
create policy accounts_doctor on public.accounts for all to authenticated
  using ((select public.is_doctor())) with check ((select public.is_doctor()));

-- خطط الدفع والأقساط والدفعات: قراءة لكل الكادر، والكتابة عبر الدوال فقط
create policy plans_select on public.payment_plans for select to authenticated
  using ((select public.is_staff()));
create policy installments_select on public.installments for select to authenticated
  using ((select public.is_staff()));
create policy payments_select on public.payments for select to authenticated
  using ((select public.is_staff()));

-- ---------------------------------------------------------------------
-- الصلاحيات على مستوى الكائنات
-- ---------------------------------------------------------------------
revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;
revoke execute on all functions in schema public from public, anon;

revoke insert, update, delete, truncate on public.audit_log from authenticated;
revoke insert, update, delete, truncate on public.payments, public.payment_plans, public.installments from authenticated;
revoke insert, update, delete, truncate on public.profiles, public.app_settings from authenticated;

grant select on public.patient_financials, public.patient_overview, public.payment_details to authenticated;
grant execute on function
  public.my_role(), public.is_staff(), public.is_doctor(), public.has_role(public.staff_role[]),
  public.baghdad_today(), public.patient_age(public.patients),
  public.set_payment_plan(uuid, public.payment_plan_type, bigint, date, bigint, int, int, text),
  public.record_payment(uuid, bigint, public.payment_method, date, text, uuid, text),
  public.cancel_payment(uuid, text),
  public.admin_update_user(uuid, text, public.staff_role, text),
  public.admin_set_user_active(uuid, boolean),
  public.update_setting(text, jsonb),
  public.log_event(text, text),
  public.log_admin_action(text, uuid)
to authenticated;

-- ---------------------------------------------------------------------
-- Realtime
-- ---------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table
      public.appointments, public.patients, public.payments, public.payment_plans, public.profiles;
  end if;
end $$;

alter table public.appointments replica identity full;
alter table public.profiles replica identity full;
