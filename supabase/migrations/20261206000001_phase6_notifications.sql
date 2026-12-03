-- =====================================================================
-- المرحلة 6: الإشعارات للكادر + أجهزة الإشعارات (FCM) + سجل رسائل الواتساب
-- =====================================================================

create type public.notification_kind as enum (
  'appointment_new', 'appointment_cancelled', 'payment', 'low_stock', 'out_of_stock', 'daily_summary', 'system');

-- ---------------------------------------------------------------------
-- الإشعارات: لكل موظف نسخته. لا كتابة مباشرة؛ تُنشأ من المشغلات فقط
-- ---------------------------------------------------------------------
create table public.notifications (
  id            uuid primary key default gen_random_uuid(),
  recipient_id  uuid not null references public.profiles(id) on delete cascade,
  kind          public.notification_kind not null,
  title         text not null,
  body          text,
  link          text,
  actor_id      uuid references public.profiles(id),
  created_at    timestamptz not null default now(),
  read_at       timestamptz
);
create index notifications_recipient_idx on public.notifications (recipient_id, created_at desc);
create index notifications_unread_idx on public.notifications (recipient_id) where read_at is null;

alter table public.notifications enable row level security;
create policy notifications_own on public.notifications for select to authenticated
  using (recipient_id = (select auth.uid()) and (select public.is_staff()));
revoke insert, update, delete, truncate on public.notifications from authenticated, anon;

-- إرسال إشعار لأدوار محددة (عدا من قام بالعملية)
create or replace function public.notify_roles(
  p_roles public.staff_role[], p_kind public.notification_kind, p_title text, p_body text, p_link text)
returns void language sql security definer set search_path = public
as $$
  insert into public.notifications (recipient_id, kind, title, body, link, actor_id)
  select p.id, p_kind, p_title, p_body, p_link, auth.uid()
    from public.profiles p
   where p.is_active and p.role = any(p_roles) and p.id is distinct from auth.uid();
$$;
revoke execute on function public.notify_roles(public.staff_role[], public.notification_kind, text, text, text) from public, anon, authenticated;

create or replace function public.mark_notifications_read(p_ids uuid[] default null)
returns integer language plpgsql security definer set search_path = public
as $$
declare n integer;
begin
  if not public.is_staff() then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.notifications set read_at = now()
   where recipient_id = auth.uid() and read_at is null and (p_ids is null or id = any(p_ids));
  get diagnostics n = row_count;
  return n;
end $$;

-- تنسيق الوقت بتوقيت بغداد: 03/12 الساعة 4:30 م
create or replace function public.fmt_baghdad(p_ts timestamptz)
returns text language sql immutable set search_path = public
as $$
  select to_char(p_ts at time zone 'Asia/Baghdad', 'DD/MM') || ' الساعة ' ||
         ltrim(to_char(p_ts at time zone 'Asia/Baghdad', 'HH12:MI'), '0') ||
         case when extract(hour from p_ts at time zone 'Asia/Baghdad') < 12 then ' ص' else ' م' end
$$;

create or replace function public.fmt_iqd(p_amount numeric)
returns text language sql immutable
as $$ select to_char(p_amount, 'FM999,999,999,990') || ' د.ع' $$;

-- ---------------------------------------------------------------------
-- مشغلات الإشعارات
-- ---------------------------------------------------------------------
create or replace function public.notify_appointment()
returns trigger language plpgsql security definer set search_path = public
as $$
declare v_name text := (select full_name from public.patients where id = new.patient_id);
begin
  if tg_op = 'INSERT' then
    perform public.notify_roles(array['doctor', 'secretary']::public.staff_role[], 'appointment_new',
      'موعد جديد', v_name || ' — ' || public.fmt_baghdad(new.starts_at), '/patients/' || new.patient_id || '?tab=3');
  elsif new.status = 'cancelled' and old.status <> 'cancelled' then
    perform public.notify_roles(array['doctor', 'secretary']::public.staff_role[], 'appointment_cancelled',
      'إلغاء موعد', v_name || ' — ' || public.fmt_baghdad(new.starts_at) || coalesce(' · ' || new.cancel_reason, ''),
      '/patients/' || new.patient_id || '?tab=3');
  end if;
  return new;
end $$;
create trigger appointments_notify after insert or update of status on public.appointments
  for each row execute function public.notify_appointment();

create or replace function public.notify_payment()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  perform public.notify_roles(array['doctor']::public.staff_role[], 'payment',
    'دفعة جديدة · وصل ' || new.receipt_no,
    (select full_name from public.patients where id = new.patient_id) || ' — ' || public.fmt_iqd(new.amount),
    '/patients/' || new.patient_id || '?tab=4');
  return new;
end $$;
create trigger payments_notify after insert on public.payments
  for each row execute function public.notify_payment();

create or replace function public.notify_stock()
returns trigger language plpgsql security definer set search_path = public
as $$
declare v_name text := new.name || coalesce(' — ' || new.variant, '');
begin
  if new.quantity <= 0 and old.quantity > 0 then
    perform public.notify_roles(array['doctor', 'assistant']::public.staff_role[], 'out_of_stock',
      'نفدت مادة', v_name, '/inventory/items/' || new.id);
  elsif new.quantity <= new.min_quantity and old.quantity > old.min_quantity then
    perform public.notify_roles(array['doctor', 'assistant']::public.staff_role[], 'low_stock',
      'مادة وصلت للحد الأدنى', v_name || ' — المتبقي ' || trim(to_char(new.quantity, 'FM999990.##')) || ' ' || new.unit,
      '/inventory/items/' || new.id);
  end if;
  return new;
end $$;
create trigger inventory_items_notify after update of quantity on public.inventory_items
  for each row execute function public.notify_stock();

-- ملخص الصباح (يُجدول بـ pg_cron إن توفر)
create or replace function public.send_daily_summary()
returns void language plpgsql security definer set search_path = public
as $$
declare
  v_today date := public.baghdad_today();
  v_appts int; v_first timestamptz; v_overdue int; v_low int;
begin
  select count(*), min(starts_at) into v_appts, v_first from public.appointments
   where (starts_at at time zone 'Asia/Baghdad')::date = v_today and status in ('booked', 'confirmed');
  select count(*) into v_overdue from public.patient_financials where payment_state = 'overdue';
  select count(*) into v_low from public.inventory_items where is_active and quantity <= min_quantity;
  perform public.notify_roles(array['doctor', 'secretary']::public.staff_role[], 'daily_summary',
    'مواعيد اليوم: ' || v_appts,
    case when v_appts = 0 then 'لا توجد مواعيد اليوم'
         else 'أول موعد ' || public.fmt_baghdad(v_first) end ||
    case when v_overdue > 0 then ' · ' || v_overdue || ' مريض عليه أقساط متأخرة' else '' end,
    '/appointments');
  if v_low > 0 then
    perform public.notify_roles(array['doctor', 'assistant']::public.staff_role[], 'daily_summary',
      'المخزن: ' || v_low || ' مادة تحتاج طلب', null, '/inventory?tab=1');
  end if;
end $$;
revoke execute on function public.send_daily_summary() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    -- 8:00 صباحاً بتوقيت بغداد = 05:00 UTC
    perform cron.schedule('daily-summary', '0 5 * * *', 'select public.send_daily_summary()');
  end if;
exception when others then
  raise notice 'تعذر جدولة ملخص الصباح: %', sqlerrm;
end $$;

-- ---------------------------------------------------------------------
-- أجهزة الإشعارات (رموز FCM)
-- ---------------------------------------------------------------------
create table public.device_tokens (
  token       text primary key,
  user_id     uuid not null references public.profiles(id) on delete cascade,
  platform    text not null check (platform in ('android', 'ios', 'web')),
  updated_at  timestamptz not null default now()
);
create index device_tokens_user_idx on public.device_tokens (user_id);
alter table public.device_tokens enable row level security;
create policy device_tokens_own on public.device_tokens for select to authenticated
  using (user_id = (select auth.uid()));
revoke insert, update, delete, truncate on public.device_tokens from authenticated, anon;

create or replace function public.register_device_token(p_token text, p_platform text)
returns void language plpgsql security definer set search_path = public
as $$
begin
  if not public.is_staff() then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(length(p_token), 0) < 20 then raise exception 'رمز جهاز غير صالح'; end if;
  insert into public.device_tokens (token, user_id, platform) values (p_token, auth.uid(), p_platform)
  on conflict (token) do update set user_id = excluded.user_id, platform = excluded.platform, updated_at = now();
end $$;

create or replace function public.unregister_device_token(p_token text)
returns void language sql security definer set search_path = public
as $$ delete from public.device_tokens where token = p_token and user_id = auth.uid() $$;

-- الموظف الموقوف لا تصله إشعارات على أجهزته
create or replace function public.profile_drop_tokens()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  if not new.is_active then delete from public.device_tokens where user_id = new.id; end if;
  return new;
end $$;
create trigger profiles_drop_tokens after update of is_active on public.profiles
  for each row execute function public.profile_drop_tokens();

-- ---------------------------------------------------------------------
-- سجل رسائل الواتساب (من أرسل ماذا ولمن) — للمتابعة وعدم التكرار
-- ---------------------------------------------------------------------
create type public.message_kind as enum ('appointment_reminder', 'missed_appointment', 'overdue_payment', 'custom');

create table public.message_log (
  id              uuid primary key default gen_random_uuid(),
  patient_id      uuid not null references public.patients(id) on delete cascade,
  kind            public.message_kind not null,
  appointment_id  uuid references public.appointments(id) on delete set null,
  channel         text not null default 'whatsapp',
  sent_by         uuid not null references public.profiles(id) default auth.uid(),
  sent_at         timestamptz not null default now()
);
create index message_log_patient_idx on public.message_log (patient_id, sent_at desc);
create index message_log_sent_idx on public.message_log (sent_at desc);
alter table public.message_log enable row level security;
create policy message_log_select on public.message_log for select to authenticated
  using ((select public.has_role(array['doctor', 'secretary']::public.staff_role[])));
revoke insert, update, delete, truncate on public.message_log from authenticated, anon;

create or replace function public.log_message(p_patient_id uuid, p_kind public.message_kind, p_appointment_id uuid default null)
returns uuid language plpgsql security definer set search_path = public
as $$
declare v_id uuid;
begin
  if not public.has_role(array['doctor', 'secretary']::public.staff_role[]) then
    raise exception 'إرسال الرسائل للطبيب والسكرتارية فقط' using errcode = '42501';
  end if;
  insert into public.message_log (patient_id, kind, appointment_id, sent_by)
  values (p_patient_id, p_kind, p_appointment_id, auth.uid()) returning id into v_id;
  return v_id;
end $$;

create or replace view public.message_log_details with (security_invoker = true) as
select m.*, p.full_name as patient_name, s.full_name as sent_by_name
  from public.message_log m
  join public.patients p on p.id = m.patient_id
  left join public.profiles s on s.id = m.sent_by;

-- قوالب الرسائل ({name} {date} {time} {amount} {clinic})
update public.app_settings set value = jsonb_build_object(
  'reminder_template', coalesce(value ->> 'reminder_template',
    'مرحباً {name}، نذكّركم بموعدكم في عيادة الدكتور أحمد شيخو لطب الأسنان يوم {date} الساعة {time}. للتأجيل يرجى التواصل معنا.'),
  'missed_template',
    'مرحباً {name}، لاحظنا أنكم لم تحضروا موعدكم الأخير في عيادة الدكتور أحمد شيخو لطب الأسنان. انتظام المراجعات مهم لنجاح العلاج، يرجى التواصل معنا لحجز موعد جديد.',
  'overdue_template',
    'مرحباً {name}، نود تذكيركم بوجود قسط مستحق بمبلغ {amount} لعيادة الدكتور أحمد شيخو لطب الأسنان. شكراً لتعاونكم.')
 where key = 'whatsapp';

create trigger audit_message_log after insert on public.message_log for each row execute function public.audit_trigger();

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.notifications, public.message_log;
  end if;
end $$;
