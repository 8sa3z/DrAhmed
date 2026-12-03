-- =====================================================================
-- بيانات تجريبية للمرحلة 6: إشعارات حديثة للكادر + سجل رسائل واتساب
-- =====================================================================
do $$
declare
  r record;
  v_sec uuid := (select id from public.profiles where role = 'secretary' order by created_at limit 1);
begin
  if exists (select 1 from public.notifications) then raise notice 'توجد إشعارات مسبقاً — تم التخطي'; return; end if;
  -- آخر الدفعات → إشعارات للطبيب
  for r in select p.*, pt.full_name from public.payments p join public.patients pt on pt.id = p.patient_id
           where p.status = 'active' order by p.created_at desc limit 4 loop
    insert into public.notifications (recipient_id, kind, title, body, link, actor_id, created_at, read_at)
    select d.id, 'payment', 'دفعة جديدة · وصل ' || r.receipt_no, r.full_name || ' — ' || public.fmt_iqd(r.amount),
           '/patients/' || r.patient_id || '?tab=4', r.received_by, r.created_at, case when r.paid_on < public.baghdad_today() - 1 then r.created_at end
      from public.profiles d where d.role = 'doctor';
  end loop;
  -- مواد تحتاج طلب → الطبيب والمساعد
  for r in select * from public.inventory_items where is_active and quantity <= min_quantity order by quantity limit 3 loop
    insert into public.notifications (recipient_id, kind, title, body, link, created_at)
    select p.id, case when r.quantity <= 0 then 'out_of_stock' else 'low_stock' end::public.notification_kind,
           case when r.quantity <= 0 then 'نفدت مادة' else 'مادة وصلت للحد الأدنى' end,
           r.name || coalesce(' — ' || r.variant, ''), '/inventory/items/' || r.id, now() - interval '5 hours'
      from public.profiles p where p.role in ('doctor', 'assistant');
  end loop;
  perform set_config('request.jwt.claim.sub', '', true);
  perform public.send_daily_summary();
  -- رسائل تذكير أرسلتها السكرتارية
  insert into public.message_log (patient_id, kind, appointment_id, sent_by, sent_at)
  select a.patient_id, 'appointment_reminder', a.id, v_sec, now() - interval '2 hours'
    from public.appointments a
   where (a.starts_at at time zone 'Asia/Baghdad')::date = public.baghdad_today() + 1 and a.status in ('booked', 'confirmed')
   order by a.starts_at limit 2;
  raise notice 'تم إدخال بيانات المرحلة 6';
end $$;
