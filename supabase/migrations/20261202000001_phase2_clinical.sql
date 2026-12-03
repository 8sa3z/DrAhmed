-- =====================================================================
--  المرحلة 2: السجل السريري — الجلسات، الأسلاك، المطاطات، الإجراءات،
--  مخطط الأسنان (FDI) المرتبط بالجلسات، وملاحظات الطبيب الخاصة.
--  الصلاحيات: الطبيب والمساعد كامل، السكرتارية عرض فقط، الملاحظات الخاصة للطبيب فقط.
-- =====================================================================

create type public.tooth_status as enum (
  'bracket_bonded',    -- براكت مركب
  'bracket_debonded',  -- براكت طايح
  'bracket_replaced',  -- براكت مستبدل
  'bracket_added',     -- براكت مضاف
  'bracket_removed',   -- براكت مشال
  'band',              -- حلقة
  'tube',              -- أنبوب
  'extracted',         -- مقلوع
  'missing',           -- مفقود
  'unerupted',         -- غير بازغ
  'extracted_ortho',   -- مقلوع لغرض التقويم
  'note'               -- ملاحظة نصية فقط (لا تغير حالة السن)
);
create type public.arch_jaw as enum ('upper', 'lower');
create type public.wire_shape as enum ('round', 'rectangular');

-- أرقام FDI الصالحة: دائمة 11-48 ولبنية 51-85
create or replace function public.is_valid_fdi(t smallint)
returns boolean language sql immutable as $$
  select (t / 10 between 1 and 4 and t % 10 between 1 and 8)
      or (t / 10 between 5 and 8 and t % 10 between 1 and 5)
$$;

-- ---------------------------------------------------------------------
-- أنواع الإجراءات (قابلة للإضافة)
-- ---------------------------------------------------------------------
create table public.procedure_types (
  id          uuid primary key default gen_random_uuid(),
  name        text not null unique check (length(trim(name)) >= 2),
  is_active   boolean not null default true,
  sort_order  smallint not null default 100,
  created_by  uuid references public.profiles(id) default auth.uid(),
  created_at  timestamptz not null default now()
);
insert into public.procedure_types (name, sort_order) values
  ('شد', 1), ('تغيير سلك', 2), ('Power chain', 3), ('Coil spring', 4), ('IPR', 5),
  ('تعديل سلك', 6), ('ربط (Ligature)', 7), ('تركيب براكت', 8), ('إعادة لصق براكت', 9),
  ('تنظيف وتلميع', 10);

-- ---------------------------------------------------------------------
-- الجلسات
-- ---------------------------------------------------------------------
create table public.clinical_sessions (
  id                   uuid primary key default gen_random_uuid(),
  patient_id           uuid not null references public.patients(id) on delete cascade,
  session_date         date not null,
  stage                smallint not null check (stage between 1 and 8),
  doctor_id            uuid references public.profiles(id),
  assistant_id         uuid references public.profiles(id),
  appointment_id       uuid references public.appointments(id) on delete set null,
  next_appointment_id  uuid references public.appointments(id) on delete set null,
  assistant_notes      text,
  doctor_notes         text,  -- ملاحظات الطبيب العامة (يشوفها الكادر)
  created_by           uuid references public.profiles(id) default auth.uid(),
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now()
);
create index clinical_sessions_patient_idx on public.clinical_sessions (patient_id, session_date desc, created_at desc);
create trigger clinical_sessions_touch before update on public.clinical_sessions
  for each row execute function public.touch_updated_at();

-- ملاحظات الطبيب الخاصة بجدول مستقل حتى تُحجب بالكامل عن غير الطبيب
create table public.session_private_notes (
  session_id  uuid primary key references public.clinical_sessions(id) on delete cascade,
  note        text not null,
  updated_at  timestamptz not null default now(),
  updated_by  uuid references public.profiles(id) default auth.uid()
);

create table public.session_wires (
  id          uuid primary key default gen_random_uuid(),
  session_id  uuid not null references public.clinical_sessions(id) on delete cascade,
  jaw         public.arch_jaw not null,
  material    text not null,              -- NiTi, Stainless Steel, TMA ...
  shape       public.wire_shape not null,
  size        text not null,              -- 0.014 أو 0.019x0.025
  unique (session_id, jaw)
);

create table public.session_elastics (
  id            uuid primary key default gen_random_uuid(),
  session_id    uuid not null references public.clinical_sessions(id) on delete cascade,
  elastic_type  text not null,            -- Class II, Class III, Box, Cross ...
  size          text,                     -- 1/4"
  force         text,                     -- متوسط 3.5oz
  placement     text,                     -- من 13 إلى 46
  instructions  text                      -- تعليمات للمريض
);

create table public.session_procedures (
  session_id         uuid not null references public.clinical_sessions(id) on delete cascade,
  procedure_type_id  uuid not null references public.procedure_types(id),
  notes              text,
  primary key (session_id, procedure_type_id)
);

-- كل تغيير على سن مرتبط بجلسة؛ حالة المخطط بأي جلسة = آخر حدث لكل سن حتى تلك الجلسة
create table public.tooth_events (
  id          uuid primary key default gen_random_uuid(),
  patient_id  uuid not null references public.patients(id) on delete cascade,
  session_id  uuid not null references public.clinical_sessions(id) on delete cascade,
  tooth       smallint not null check (public.is_valid_fdi(tooth)),
  status      public.tooth_status not null,
  note        text,
  created_by  uuid references public.profiles(id) default auth.uid(),
  created_at  timestamptz not null default now(),
  constraint tooth_events_note_required check (status <> 'note' or coalesce(trim(note), '') <> ''),
  unique (session_id, tooth, status)
);
create index tooth_events_patient_idx on public.tooth_events (patient_id, tooth);

-- ---------------------------------------------------------------------
-- عرض الجلسات مع التاريخ لترتيب أحداث الأسنان زمنياً
-- ---------------------------------------------------------------------
create or replace view public.tooth_history
with (security_invoker = true) as
select e.*, s.session_date, s.stage,
       pr.full_name as created_by_name
  from public.tooth_events e
  join public.clinical_sessions s on s.id = e.session_id
  left join public.profiles pr on pr.id = e.created_by;

-- عدد الجلسات لكل مريض (لحساب نسبة التقدم)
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
    where a.patient_id = p.id and a.status = 'no_show') as last_no_show_at,
  (select count(*) from public.clinical_sessions s where s.patient_id = p.id)::int as sessions_count,
  (select count(*) from public.clinical_sessions s where s.patient_id = p.id and s.stage = 5)::int as adjustment_sessions_count
from public.patients p
left join public.patient_financials f on f.patient_id = p.id;

-- ---------------------------------------------------------------------
-- حفظ الجلسة كاملة في Transaction واحدة
-- p = {
--   id?, patient_id, session_date, stage, doctor_id?, assistant_id?, appointment_id?,
--   assistant_notes?, doctor_notes?, private_note?,
--   wires: [{jaw, material, shape, size}],
--   elastics: [{elastic_type, size, force, placement, instructions}],
--   procedures: [{procedure_type_id, notes}],
--   teeth: [{tooth, status, note}],
--   next_appointment?: {starts_at, minutes, type}
-- }
-- ---------------------------------------------------------------------
create or replace function public.save_session(p jsonb)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_id uuid := nullif(p ->> 'id', '')::uuid;
  v_patient uuid := (p ->> 'patient_id')::uuid;
  v_stage smallint := (p ->> 'stage')::smallint;
  v_date date := coalesce((p ->> 'session_date')::date, public.baghdad_today());
  v_is_doctor boolean := public.is_doctor();
  v_next uuid;
  v_latest date;
  r jsonb;
begin
  if not public.has_role(array['doctor', 'assistant']::public.staff_role[]) then
    raise exception 'تسجيل الجلسات للطبيب والمساعد فقط' using errcode = '42501';
  end if;
  if v_date > public.baghdad_today() then raise exception 'لا يمكن تسجيل جلسة بتاريخ مستقبلي'; end if;
  perform 1 from public.patients where id = v_patient for update;
  if not found then raise exception 'المريض غير موجود'; end if;

  if v_id is null then
    insert into public.clinical_sessions (patient_id, session_date, stage, doctor_id, assistant_id, appointment_id,
                                          assistant_notes, doctor_notes)
    values (v_patient, v_date, v_stage,
            nullif(p ->> 'doctor_id', '')::uuid, nullif(p ->> 'assistant_id', '')::uuid,
            nullif(p ->> 'appointment_id', '')::uuid,
            nullif(trim(p ->> 'assistant_notes'), ''),
            case when v_is_doctor then nullif(trim(p ->> 'doctor_notes'), '') end)
    returning id into v_id;
  else
    update public.clinical_sessions set
      session_date = v_date, stage = v_stage,
      doctor_id = nullif(p ->> 'doctor_id', '')::uuid,
      assistant_id = nullif(p ->> 'assistant_id', '')::uuid,
      assistant_notes = nullif(trim(p ->> 'assistant_notes'), ''),
      -- المساعد لا يعدل ملاحظات الطبيب
      doctor_notes = case when v_is_doctor then nullif(trim(p ->> 'doctor_notes'), '') else doctor_notes end
    where id = v_id and patient_id = v_patient;
    if not found then raise exception 'الجلسة غير موجودة'; end if;
  end if;

  -- الأسلاك والمطاطات والإجراءات وأحداث الأسنان تُستبدل بالكامل بما أُرسل
  delete from public.session_wires where session_id = v_id;
  for r in select * from jsonb_array_elements(coalesce(p -> 'wires', '[]'::jsonb)) loop
    insert into public.session_wires (session_id, jaw, material, shape, size)
    values (v_id, (r ->> 'jaw')::public.arch_jaw, trim(r ->> 'material'), (r ->> 'shape')::public.wire_shape, trim(r ->> 'size'));
  end loop;

  delete from public.session_elastics where session_id = v_id;
  for r in select * from jsonb_array_elements(coalesce(p -> 'elastics', '[]'::jsonb)) loop
    insert into public.session_elastics (session_id, elastic_type, size, force, placement, instructions)
    values (v_id, trim(r ->> 'elastic_type'), nullif(trim(r ->> 'size'), ''), nullif(trim(r ->> 'force'), ''),
            nullif(trim(r ->> 'placement'), ''), nullif(trim(r ->> 'instructions'), ''));
  end loop;

  delete from public.session_procedures where session_id = v_id;
  for r in select * from jsonb_array_elements(coalesce(p -> 'procedures', '[]'::jsonb)) loop
    insert into public.session_procedures (session_id, procedure_type_id, notes)
    values (v_id, (r ->> 'procedure_type_id')::uuid, nullif(trim(r ->> 'notes'), ''));
  end loop;

  delete from public.tooth_events where session_id = v_id;
  for r in select * from jsonb_array_elements(coalesce(p -> 'teeth', '[]'::jsonb)) loop
    insert into public.tooth_events (patient_id, session_id, tooth, status, note)
    values (v_patient, v_id, (r ->> 'tooth')::smallint, (r ->> 'status')::public.tooth_status, nullif(trim(r ->> 'note'), ''));
  end loop;

  if v_is_doctor and p ? 'private_note' then
    if coalesce(trim(p ->> 'private_note'), '') = '' then
      delete from public.session_private_notes where session_id = v_id;
    else
      insert into public.session_private_notes (session_id, note) values (v_id, trim(p ->> 'private_note'))
      on conflict (session_id) do update set note = excluded.note, updated_at = now(), updated_by = auth.uid();
    end if;
  end if;

  -- الموعد القادم مباشرة من شاشة الجلسة
  if jsonb_typeof(p -> 'next_appointment') = 'object' then
    insert into public.appointments (patient_id, starts_at, ends_at, type, status, created_by, notes)
    values (v_patient,
            (p -> 'next_appointment' ->> 'starts_at')::timestamptz,
            (p -> 'next_appointment' ->> 'starts_at')::timestamptz
              + make_interval(mins => coalesce((p -> 'next_appointment' ->> 'minutes')::int, 30)),
            coalesce(p -> 'next_appointment' ->> 'type', 'adjustment')::public.appointment_type,
            'booked', auth.uid(), 'حُجز من شاشة الجلسة')
    returning id into v_next;
    update public.clinical_sessions set next_appointment_id = v_next where id = v_id;
  end if;

  -- تحديث مرحلة المريض إذا كانت هذه أحدث جلسة
  select max(session_date) into v_latest from public.clinical_sessions where patient_id = v_patient;
  if v_date >= v_latest then
    update public.patients set stage = v_stage where id = v_patient and stage is distinct from v_stage;
  end if;

  return v_id;
end $$;

create or replace function public.delete_session(p_session_id uuid)
returns void language plpgsql security definer set search_path = public
as $$
begin
  if not public.is_doctor() then raise exception 'حذف الجلسات للطبيب فقط' using errcode = '42501'; end if;
  delete from public.clinical_sessions where id = p_session_id;
  if not found then raise exception 'الجلسة غير موجودة'; end if;
end $$;

-- ---------------------------------------------------------------------
-- قرار الصلاحية: السكرتارية تُنشئ خطة الدفع، لكن تعديلها بعد الإنشاء للطبيب فقط
-- ---------------------------------------------------------------------
create or replace function public.guard_payment_plan_edit()
returns trigger language plpgsql as $$
begin
  if auth.uid() is not null and not public.is_doctor() then
    raise exception 'تعديل خطة الدفع بعد إنشائها للطبيب فقط' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger payment_plans_guard_edit before update on public.payment_plans
  for each row execute function public.guard_payment_plan_edit();

-- ---------------------------------------------------------------------
-- سجل النشاط
-- ---------------------------------------------------------------------
create trigger audit_procedure_types after insert or update or delete on public.procedure_types
  for each row execute function public.audit_trigger();
create trigger audit_clinical_sessions after insert or update or delete on public.clinical_sessions
  for each row execute function public.audit_trigger();
create trigger audit_session_private_notes after insert or update or delete on public.session_private_notes
  for each row execute function public.audit_trigger();
create trigger audit_tooth_events after insert or delete on public.tooth_events
  for each row execute function public.audit_trigger();
create trigger audit_session_wires after insert or delete on public.session_wires
  for each row execute function public.audit_trigger();
create trigger audit_session_elastics after insert or delete on public.session_elastics
  for each row execute function public.audit_trigger();

-- ---------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------
alter table public.procedure_types        enable row level security;
alter table public.clinical_sessions      enable row level security;
alter table public.session_private_notes  enable row level security;
alter table public.session_wires          enable row level security;
alter table public.session_elastics       enable row level security;
alter table public.session_procedures     enable row level security;
alter table public.tooth_events           enable row level security;

create policy procedure_types_select on public.procedure_types for select to authenticated
  using ((select public.is_staff()));
create policy procedure_types_insert on public.procedure_types for insert to authenticated
  with check ((select public.has_role(array['doctor', 'assistant']::public.staff_role[])));
create policy procedure_types_update on public.procedure_types for update to authenticated
  using ((select public.is_doctor())) with check ((select public.is_doctor()));

-- قراءة السجل السريري لكل الكادر؛ الكتابة عبر save_session فقط
create policy sessions_select on public.clinical_sessions for select to authenticated using ((select public.is_staff()));
create policy wires_select on public.session_wires for select to authenticated using ((select public.is_staff()));
create policy elastics_select on public.session_elastics for select to authenticated using ((select public.is_staff()));
create policy procedures_select on public.session_procedures for select to authenticated using ((select public.is_staff()));
create policy teeth_select on public.tooth_events for select to authenticated using ((select public.is_staff()));

-- الملاحظات الخاصة: الطبيب فقط
create policy private_notes_doctor on public.session_private_notes for select to authenticated
  using ((select public.is_doctor()));

revoke insert, update, delete, truncate on public.clinical_sessions, public.session_wires, public.session_elastics,
  public.session_procedures, public.tooth_events, public.session_private_notes from authenticated;
revoke all on public.procedure_types, public.clinical_sessions, public.session_wires, public.session_elastics,
  public.session_procedures, public.tooth_events, public.session_private_notes from anon;
revoke execute on function public.save_session(jsonb), public.delete_session(uuid), public.is_valid_fdi(smallint) from public, anon;
grant select on public.tooth_history, public.patient_overview to authenticated;
grant execute on function public.save_session(jsonb), public.delete_session(uuid), public.is_valid_fdi(smallint) to authenticated;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.clinical_sessions;
  end if;
end $$;
