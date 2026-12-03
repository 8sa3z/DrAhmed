-- Supabase يفعّل pg-safeupdate: أي DELETE بدون WHERE ينرفض. نضيف where true للاسترجاع والتصفير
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
    execute format('delete from public.%I where true', v_tables[i]);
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
  delete from public.notifications where true;
  perform public.write_audit('reset', 'clinic', null, 'تصفير بيانات العيادة (بقي الموظفون والإعدادات)', null, null);
  return v_res;
end $$;
