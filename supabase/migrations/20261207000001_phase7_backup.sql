-- =====================================================================
-- المرحلة 7: النسخ الاحتياطي والاسترجاع (الطبيب فقط)
--   * نسخة = كل بيانات العيادة بصيغة JSON (الجداول بترتيب الاعتماديات)
--   * نسخة تلقائية كل ليلة (pg_cron إن توفر) مع الاحتفاظ بآخر 30
--   * الاسترجاع ذري (كله أو لا شيء)، ويأخذ نسخة أمان تلقائية قبله
--   * الصور تبقى في التخزين ولا تُحذف عند الاسترجاع؛ النسخة تحمل مساراتها
-- =====================================================================

-- الجداول المشمولة بالترتيب (الأب قبل الابن). profiles تُعامل بشكل خاص لارتباطها بحسابات الدخول.
create or replace function public.backup_tables()
returns text[] language sql immutable
as $$ select array[
  'app_settings', 'patients', 'appointments', 'accounts', 'payment_plans', 'installments', 'payments',
  'procedure_types', 'clinical_sessions', 'session_private_notes', 'session_wires', 'session_elastics',
  'session_procedures', 'tooth_events', 'patient_media',
  'expense_categories', 'expenses', 'account_transfers', 'day_closings', 'day_closing_lines',
  'inventory_categories', 'suppliers', 'inventory_items', 'stock_movements', 'message_log'] $$;

-- لا تُنسخ: سجل النشاط (يُحفظ للقراءة فقط ولا يُستبدل)، الإشعارات، رموز الأجهزة، والنسخ نفسها
create or replace function public.backup_excluded_tables()
returns text[] language sql immutable
as $$ select array['profiles', 'audit_log', 'notifications', 'device_tokens', 'backups'] $$;

create type public.backup_kind as enum ('auto', 'manual', 'pre_restore');

create table public.backups (
  id           uuid primary key default gen_random_uuid(),
  kind         public.backup_kind not null,
  created_at   timestamptz not null default now(),
  created_by   uuid references public.profiles(id),
  size_bytes   bigint not null,
  row_counts   jsonb not null,
  data         jsonb not null
);
create index backups_created_idx on public.backups (created_at desc);
alter table public.backups enable row level security;
create policy backups_doctor on public.backups for select to authenticated using ((select public.is_doctor()));
revoke insert, update, delete, truncate on public.backups from authenticated, anon;

-- بيانات النسخة (بدون حفظ)
create or replace function public.backup_snapshot()
returns jsonb language plpgsql stable security definer set search_path = public
as $$
declare t text; v_rows jsonb; v_tables jsonb := '{}'; v_counts jsonb := '{}';
begin
  foreach t in array public.backup_tables() || array['profiles'] loop
    execute format('select coalesce(jsonb_agg(to_jsonb(x)), ''[]'') from public.%I x', t) into v_rows;
    v_tables := v_tables || jsonb_build_object(t, v_rows);
    v_counts := v_counts || jsonb_build_object(t, jsonb_array_length(v_rows));
  end loop;
  return jsonb_build_object(
    'format', 'saber-clinic-backup', 'version', 1,
    'created_at', now(), 'schema', '20261207000001',
    'row_counts', v_counts,
    'media_paths', coalesce((select jsonb_agg(storage_path) from public.patient_media), '[]'),
    'tables', v_tables);
end $$;
revoke execute on function public.backup_snapshot() from public, anon, authenticated;

create or replace function public.create_backup(p_kind public.backup_kind default 'manual')
returns uuid language plpgsql security definer set search_path = public
as $$
declare v_data jsonb; v_id uuid;
begin
  -- الطبيب من التطبيق، أو مهمة مجدولة (بدون مستخدم)
  if auth.uid() is not null and not public.is_doctor() then
    raise exception 'النسخ الاحتياطي للطبيب فقط' using errcode = '42501';
  end if;
  v_data := public.backup_snapshot();
  insert into public.backups (kind, created_by, size_bytes, row_counts, data)
  values (p_kind, auth.uid(), octet_length(v_data::text), v_data -> 'row_counts', v_data)
  returning id into v_id;
  -- الاحتفاظ بآخر 30 نسخة تلقائية و 20 يدوية/أمان
  delete from public.backups where kind = 'auto' and id not in
    (select id from public.backups where kind = 'auto' order by created_at desc limit 30);
  delete from public.backups where kind <> 'auto' and id not in
    (select id from public.backups where kind <> 'auto' order by created_at desc limit 20);
  if auth.uid() is not null then
    perform public.write_audit('backup', 'backups', v_id::text, 'نسخة احتياطية ' ||
      case p_kind when 'manual' then 'يدوية' when 'auto' then 'تلقائية' else 'قبل الاسترجاع' end, null, v_data -> 'row_counts');
  end if;
  return v_id;
end $$;

create or replace function public.get_backup(p_id uuid)
returns jsonb language plpgsql security definer set search_path = public
as $$
begin
  if not public.is_doctor() then raise exception 'للطبيب فقط' using errcode = '42501'; end if;
  perform public.write_audit('backup_download', 'backups', p_id::text, 'تنزيل نسخة احتياطية', null, null);
  return (select data from public.backups where id = p_id);
end $$;

-- الاسترجاع: يستبدل كل بيانات العيادة ببيانات النسخة في معاملة واحدة
create or replace function public.restore_backup(p_data jsonb, p_confirm text)
returns jsonb language plpgsql security definer set search_path = public
as $$
declare
  t text; v_rows jsonb; v_cols text; v_counts jsonb := '{}'; v_safety uuid; n int;
  v_tables text[] := public.backup_tables();
  v_missing int;
begin
  if not public.is_doctor() then raise exception 'الاسترجاع للطبيب فقط' using errcode = '42501'; end if;
  if p_confirm is distinct from 'استرجاع' then raise exception 'اكتب كلمة «استرجاع» للتأكيد'; end if;
  if p_data ->> 'format' is distinct from 'saber-clinic-backup' or jsonb_typeof(p_data -> 'tables') <> 'object' then
    raise exception 'الملف ليس نسخة احتياطية صالحة لهذا النظام';
  end if;
  -- كل الموظفين المذكورين بالنسخة يجب أن يكون لهم حساب دخول بهذا المشروع
  select count(*) into v_missing from jsonb_array_elements(coalesce(p_data -> 'tables' -> 'profiles', '[]')) p
   where not exists (select 1 from auth.users u where u.id = (p ->> 'id')::uuid);
  if v_missing > 0 then
    raise exception 'النسخة فيها % موظف بدون حساب دخول بهذا المشروع؛ أنشئ حساباتهم أولاً', v_missing;
  end if;

  -- نسخة أمان من الوضع الحالي قبل أي تغيير
  v_safety := public.create_backup('pre_restore');

  perform pg_advisory_xact_lock(hashtext('restore_backup'));
  -- إيقاف مشغلات المستخدم (التدقيق والحماية) مؤقتاً داخل المعاملة
  foreach t in array v_tables || array['profiles'] loop
    execute format('alter table public.%I disable trigger user', t);
  end loop;

  -- حذف من الأبناء إلى الآباء
  for i in reverse array_length(v_tables, 1) .. 1 loop
    execute format('delete from public.%I', v_tables[i]);
  end loop;

  -- الموظفون: تحديث/إضافة فقط (لا نحذف موظفاً له حساب دخول)
  insert into public.profiles select * from jsonb_populate_recordset(null::public.profiles, p_data -> 'tables' -> 'profiles')
  on conflict (id) do update set full_name = excluded.full_name, phone = excluded.phone, role = excluded.role,
    is_active = excluded.is_active, email = excluded.email;

  -- الإدخال من الآباء إلى الأبناء
  foreach t in array v_tables loop
    v_rows := coalesce(p_data -> 'tables' -> t, '[]');
    select string_agg(quote_ident(a.attname), ', ' order by a.attnum) into v_cols
      from pg_attribute a
     where a.attrelid = ('public.' || t)::regclass and a.attnum > 0 and not a.attisdropped and a.attgenerated = '';
    execute format('insert into public.%I (%s) overriding system value select %s from jsonb_populate_recordset(null::public.%I, $1)',
                   t, v_cols, v_cols, t) using v_rows;
    get diagnostics n = row_count;
    v_counts := v_counts || jsonb_build_object(t, n);
  end loop;

  foreach t in array v_tables || array['profiles'] loop
    execute format('alter table public.%I enable trigger user', t);
  end loop;

  -- مزامنة العدادات (رقم الوصل ورقم الملف)
  perform setval('public.receipt_no_seq', greatest(coalesce((select max(receipt_no) from public.payments), 1000), 1000));
  perform setval(pg_get_serial_sequence('public.patients', 'file_no'), greatest(coalesce((select max(file_no) from public.patients), 0), 1),
                 (select count(*) > 0 from public.patients));

  perform public.write_audit('restore', 'backups', v_safety::text,
    'استرجاع نسخة احتياطية بتاريخ ' || coalesce(p_data ->> 'created_at', '؟'), null, v_counts);
  return jsonb_build_object('restored', v_counts, 'safety_backup_id', v_safety);
end $$;

-- نسخة ليلية: 12:00 منتصف الليل بتوقيت بغداد = 21:00 UTC
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('nightly-backup', '0 21 * * *', 'select public.create_backup(''auto'')');
  end if;
exception when others then
  raise notice 'تعذر جدولة النسخة الليلية: %', sqlerrm;
end $$;
