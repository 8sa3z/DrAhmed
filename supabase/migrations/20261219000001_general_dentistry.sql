-- =====================================================================
-- DR.AHMED: تحويل التطبيق من التقويم إلى طب الأسنان العام
--  1) حالات السن: تسوس، حشوة، عصب، تاج، جسر، زراعة، فينير، يحتاج قلع
--  2) قائمة الأسعار (الإجراءات وأسعارها) يحددها الطبيب
--  3) خطة علاج المريض: إجراءات على الأسنان بأسعار، مخطط ← منجز
--  4) حساب المريض يتحدث وحده من خطة العلاج (إلا إذا الطبيب سوى خطة أقساط)
--  5) مراحل المريض العامة بدل مراحل التقويم
--  6) السكرتير يشوف حساب المريض الكامل (يحتاجه للاستلام والديون)
-- =====================================================================

-- 1) حالات السن الجديدة
alter type public.tooth_status add value if not exists 'caries';
alter type public.tooth_status add value if not exists 'filling';
alter type public.tooth_status add value if not exists 'root_canal';
alter type public.tooth_status add value if not exists 'crown';
alter type public.tooth_status add value if not exists 'bridge';
alter type public.tooth_status add value if not exists 'implant';
alter type public.tooth_status add value if not exists 'veneer';
alter type public.tooth_status add value if not exists 'needs_extraction';
alter type public.tooth_status add value if not exists 'healthy';

-- نوع الموعد الافتراضي: جلسة علاج (القيمة الداخلية bonding تنعرض بالتطبيق «جلسة علاج»)
alter table public.appointments alter column type set default 'bonding';

-- 2) قائمة الأسعار
create type public.procedure_category as enum ('diagnosis', 'preventive', 'restorative', 'endo', 'surgery', 'prosthetic', 'cosmetic', 'other');

create table public.price_list (
  id             uuid primary key default gen_random_uuid(),
  name           text not null unique check (length(trim(name)) >= 2),
  category       public.procedure_category not null default 'other',
  price          bigint not null default 0 check (price >= 0),
  per_tooth      boolean not null default true,
  -- الحالة اللي تنسجل على السن من يخلص الإجراء (اختياري)
  result_status  public.tooth_status,
  is_active      boolean not null default true,
  sort_order     smallint not null default 100,
  created_by     uuid references public.profiles(id) default auth.uid(),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);
create trigger price_list_touch before update on public.price_list
  for each row execute function public.touch_updated_at();
create trigger audit_price_list after insert or update or delete on public.price_list
  for each row execute function public.audit_trigger();

alter table public.price_list enable row level security;
create policy price_list_select on public.price_list for select to authenticated using ((select public.is_staff()));
create policy price_list_write on public.price_list for all to authenticated
  using ((select public.is_doctor())) with check ((select public.is_doctor()));
grant select, insert, update, delete on public.price_list to authenticated;

insert into public.price_list (name, category, price, per_tooth, result_status, sort_order) values
  ('كشف واستشارة', 'diagnosis', 0, false, null, 1),
  ('أشعة', 'diagnosis', 0, true, null, 2),
  ('تنظيف وتلميع', 'preventive', 0, false, null, 3),
  ('حشوة ضوئية', 'restorative', 0, true, 'filling', 4),
  ('حشوة مؤقتة', 'restorative', 0, true, null, 5),
  ('علاج عصب (سن أمامي)', 'endo', 0, true, 'root_canal', 6),
  ('علاج عصب (ضرس)', 'endo', 0, true, 'root_canal', 7),
  ('قلع بسيط', 'surgery', 0, true, 'extracted', 8),
  ('قلع جراحي', 'surgery', 0, true, 'extracted', 9),
  ('تاج (تلبيس)', 'prosthetic', 0, true, 'crown', 10),
  ('جسر', 'prosthetic', 0, true, 'bridge', 11),
  ('زراعة', 'prosthetic', 0, true, 'implant', 12),
  ('طقم', 'prosthetic', 0, false, null, 13),
  ('تبييض', 'cosmetic', 0, false, null, 14),
  ('فينير', 'cosmetic', 0, true, 'veneer', 15);

-- 3) خطة علاج المريض
create type public.treatment_item_status as enum ('planned', 'done', 'cancelled');

create table public.treatment_items (
  id             uuid primary key default gen_random_uuid(),
  patient_id     uuid not null references public.patients(id) on delete cascade,
  price_list_id  uuid references public.price_list(id) on delete set null,
  name           text not null check (length(trim(name)) >= 2),
  tooth          smallint check (tooth is null or public.is_valid_fdi(tooth)),
  price          bigint not null default 0 check (price >= 0),
  status         public.treatment_item_status not null default 'planned',
  notes          text,
  done_at        date,
  done_by        uuid references public.profiles(id),
  created_by     uuid references public.profiles(id) default auth.uid(),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);
create index treatment_items_patient_idx on public.treatment_items (patient_id, status);
create trigger treatment_items_touch before update on public.treatment_items
  for each row execute function public.touch_updated_at();
create trigger audit_treatment_items after insert or update or delete on public.treatment_items
  for each row execute function public.audit_trigger();

alter table public.treatment_items enable row level security;
create policy treatment_items_select on public.treatment_items for select to authenticated using ((select public.is_staff()));
grant select on public.treatment_items to authenticated;

-- إضافة إجراء للخطة (الطبيب والمساعد والسكرتير). السعر الافتراضي من قائمة الأسعار؛ تغييره للطبيب فقط
create or replace function public.add_treatment_item(
  p_patient_id uuid, p_price_list_id uuid, p_tooth smallint default null,
  p_price bigint default null, p_notes text default null, p_name text default null)
returns public.treatment_items
language plpgsql security definer set search_path = public
as $$
declare v_pl public.price_list; v_row public.treatment_items; v_price bigint;
begin
  if not public.is_staff() then raise exception 'ليس لديك صلاحية' using errcode = '42501'; end if;
  if p_price_list_id is not null then
    select * into v_pl from public.price_list where id = p_price_list_id and is_active;
    if v_pl.id is null then raise exception 'الإجراء غير موجود بقائمة الأسعار'; end if;
  elsif coalesce(trim(p_name), '') = '' then
    raise exception 'اختار إجراء من القائمة أو اكتب اسمه';
  end if;
  v_price := coalesce(v_pl.price, 0);
  if p_price is not null and p_price <> v_price then
    if not public.is_doctor() then raise exception 'تغيير السعر للطبيب فقط' using errcode = '42501'; end if;
    v_price := p_price;
  end if;
  insert into public.treatment_items (patient_id, price_list_id, name, tooth, price, notes)
  values (p_patient_id, v_pl.id, coalesce(v_pl.name, trim(p_name)), p_tooth, v_price, nullif(trim(p_notes), ''))
  returning * into v_row;
  perform public.sync_plan_from_treatment(p_patient_id);
  return v_row;
end $$;

-- تغيير حالة الإجراء: منجز / ملغي / رجوع لمخطط. المنجز يسجل حالة السن على المخطط إذا الإجراء إله حالة
create or replace function public.set_treatment_item_status(p_item_id uuid, p_status public.treatment_item_status)
returns public.treatment_items
language plpgsql security definer set search_path = public
as $$
declare v_row public.treatment_items; v_res public.tooth_status; v_session uuid;
begin
  if not public.is_staff() then raise exception 'ليس لديك صلاحية' using errcode = '42501'; end if;
  select * into v_row from public.treatment_items where id = p_item_id for update;
  if v_row.id is null then raise exception 'الإجراء غير موجود'; end if;
  if v_row.status = 'done' and p_status <> 'done' and not public.is_doctor() then
    raise exception 'إرجاع إجراء منجز للطبيب فقط' using errcode = '42501';
  end if;
  update public.treatment_items
     set status = p_status,
         done_at = case when p_status = 'done' then coalesce(done_at, public.baghdad_today()) end,
         done_by = case when p_status = 'done' then coalesce(done_by, auth.uid()) end
   where id = p_item_id returning * into v_row;

  if p_status = 'done' and v_row.tooth is not null then
    select result_status into v_res from public.price_list where id = v_row.price_list_id;
    if v_res is not null then
      -- يرتبط بجلسة اليوم للمريض (أو تنفتح جلسة جديدة)
      select id into v_session from public.clinical_sessions
       where patient_id = v_row.patient_id and session_date = public.baghdad_today()
       order by created_at desc limit 1;
      if v_session is null then
        insert into public.clinical_sessions (patient_id, session_date, stage, doctor_id)
        select v_row.patient_id, public.baghdad_today(), p.stage,
               case when public.is_doctor() then auth.uid() end
          from public.patients p where p.id = v_row.patient_id
        returning id into v_session;
      end if;
      insert into public.tooth_events (patient_id, session_id, tooth, status)
      values (v_row.patient_id, v_session, v_row.tooth, v_res)
      on conflict (session_id, tooth, status) do nothing;
    end if;
  end if;
  perform public.sync_plan_from_treatment(v_row.patient_id);
  return v_row;
end $$;

-- تعديل سعر أو ملاحظة (السعر للطبيب فقط)، والحذف للطبيب فقط
create or replace function public.update_treatment_item(p_item_id uuid, p_price bigint, p_notes text default null)
returns public.treatment_items
language plpgsql security definer set search_path = public
as $$
declare v_row public.treatment_items;
begin
  select * into v_row from public.treatment_items where id = p_item_id for update;
  if v_row.id is null then raise exception 'الإجراء غير موجود'; end if;
  if p_price is distinct from v_row.price and not public.is_doctor() then
    raise exception 'تغيير السعر للطبيب فقط' using errcode = '42501';
  end if;
  if not public.is_staff() then raise exception 'ليس لديك صلاحية' using errcode = '42501'; end if;
  if p_price < 0 then raise exception 'السعر غير صالح'; end if;
  update public.treatment_items set price = p_price, notes = nullif(trim(p_notes), '')
   where id = p_item_id returning * into v_row;
  perform public.sync_plan_from_treatment(v_row.patient_id);
  return v_row;
end $$;

create or replace function public.delete_treatment_item(p_item_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare v_pid uuid;
begin
  if not public.is_doctor() then raise exception 'حذف الإجراء للطبيب فقط' using errcode = '42501'; end if;
  delete from public.treatment_items where id = p_item_id returning patient_id into v_pid;
  if v_pid is null then raise exception 'الإجراء غير موجود'; end if;
  perform public.sync_plan_from_treatment(v_pid);
end $$;

-- 4) حساب المريض من خطة العلاج: المجموع = كل الإجراءات غير الملغاة.
-- إذا الطبيب سوى خطة أقساط بنفسه ما نلمسها.
create or replace function public.sync_plan_from_treatment(p_patient_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare v_total bigint; v_paid bigint; v_plan public.payment_plans;
begin
  select coalesce(sum(price), 0) into v_total from public.treatment_items
   where patient_id = p_patient_id and status <> 'cancelled';
  select coalesce(sum(amount), 0) into v_paid from public.payments
   where patient_id = p_patient_id and status = 'active';
  select * into v_plan from public.payment_plans where patient_id = p_patient_id;
  if v_plan.id is not null and v_plan.plan_type = 'installments' then return; end if;

  perform set_config('app.plan_sync', '1', true);
  v_total := greatest(v_total, v_paid);
  if v_total = 0 then
    if v_plan.id is not null then delete from public.payment_plans where id = v_plan.id; end if;
    return;
  end if;
  if v_plan.id is null then
    insert into public.payment_plans (patient_id, plan_type, total_cost, start_date, notes)
    values (p_patient_id, 'full', v_total, public.baghdad_today(), 'تلقائي من خطة العلاج')
    returning * into v_plan;
  else
    update public.payment_plans set total_cost = v_total where id = v_plan.id returning * into v_plan;
  end if;
  delete from public.installments where plan_id = v_plan.id;
  insert into public.installments (plan_id, patient_id, seq, due_date, amount)
  values (v_plan.id, p_patient_id, 0, v_plan.start_date, v_total);
end $$;

create or replace function public.plan_doctor_only()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  if current_setting('app.plan_sync', true) = '1' then return coalesce(new, old); end if;
  if auth.uid() is not null and not public.is_doctor() then
    raise exception 'خطة الدفع يحددها الطبيب فقط' using errcode = '42501';
  end if;
  return coalesce(new, old);
end $$;

create or replace function public.guard_payment_plan_edit()
returns trigger language plpgsql set search_path = public as $$
begin
  if current_setting('app.plan_sync', true) = '1' then return new; end if;
  if auth.uid() is not null and not public.is_doctor() then
    raise exception 'تعديل خطة الدفع بعد إنشائها للطبيب فقط' using errcode = '42501';
  end if;
  return new;
end $$;

-- 5) مراحل المريض العامة
update public.treatment_stages set name = 'كشف واستشارة', kind = 'normal' where id = 1;
update public.treatment_stages set name = 'خطة العلاج', kind = 'normal' where id = 2;
update public.treatment_stages set name = 'قيد العلاج', kind = 'normal' where id = 3;
update public.treatment_stages set name = 'مراجعة', kind = 'normal' where id = 4;
update public.treatment_stages set name = 'مكتمل', kind = 'final' where id = 5;
update public.treatment_stages set is_active = false where id in (6, 7, 8);
update public.treatment_stages set kind = 'normal' where id in (6, 7, 8);
delete from public.treatment_stages ts where id in (6, 7, 8)
   and not exists (select 1 from public.patients where stage = ts.id)
   and not exists (select 1 from public.clinical_sessions where stage = ts.id)
   and not exists (select 1 from public.patient_media where stage = ts.id);

update public.procedure_types set is_active = false
 where name in ('شد', 'تغيير سلك', 'Power chain', 'Coil spring', 'IPR', 'تعديل سلك', 'ربط (Ligature)', 'تركيب براكت', 'إعادة لصق براكت');
insert into public.procedure_types (name, sort_order) values
  ('فحص', 1), ('أشعة', 2), ('تخدير', 3), ('حشوة', 4), ('علاج عصب', 5), ('قلع', 6), ('تحضير تاج', 7),
  ('أخذ طبعة', 8), ('تركيب', 9), ('خياطة', 10), ('وصفة علاج', 11)
on conflict (name) do nothing;

-- 6) السكرتير يشوف الحساب الكامل
create or replace function public.can_see_finance()
returns boolean language sql stable security definer set search_path = public
as $$ select public.has_role(array['doctor', 'secretary']::public.staff_role[]) $$;

drop policy if exists plans_select on public.payment_plans;
create policy plans_select on public.payment_plans for select to authenticated using ((select public.can_see_finance()));
drop policy if exists installments_select on public.installments;
create policy installments_select on public.installments for select to authenticated using ((select public.can_see_finance()));
drop policy if exists payments_select on public.payments;
create policy payments_select on public.payments for select to authenticated
  using (
    (select public.can_see_finance())
    or ((select public.is_staff()) and (paid_on >= public.baghdad_today() or id = public.last_payment_id(patient_id)))
  );

do $$
declare v_def text;
begin
  select pg_get_functiondef('public.patient_financials_rows()'::regprocedure) into v_def;
  v_def := replace(v_def, 'case when public.is_doctor() then b.', 'case when public.can_see_finance() then b.');
  execute v_def;
  select pg_get_functiondef('public.patient_installments_window(uuid)'::regprocedure) into v_def;
  v_def := replace(v_def, 'public.is_doctor()', 'public.can_see_finance()');
  execute v_def;
end $$;

-- النسخ الاحتياطي والتصفير يشملون الجداول الجديدة
do $$
declare v_def text;
begin
  select pg_get_functiondef('public.backup_tables()'::regprocedure) into v_def;
  if v_def not like '%price_list%' then
    v_def := regexp_replace(v_def, '''treatment_quotes''', '''treatment_quotes'', ''price_list'', ''treatment_items''');
    execute v_def;
  end if;
  select pg_get_functiondef('public.reset_clinic_data(text)'::regprocedure) into v_def;
  v_def := replace(v_def, '''treatment_quotes'', ''[]''::jsonb,', '''treatment_quotes'', ''[]''::jsonb, ''treatment_items'', ''[]''::jsonb,');
  execute v_def;
end $$;

revoke execute on all functions in schema public from anon;
grant execute on function public.portal_info(text) to anon;
