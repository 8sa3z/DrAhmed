-- اختبارات المرحلة 2 (تُشغّل بعد 10_rls_phase1.sql على نفس القاعدة)
\set ON_ERROR_STOP 1
reset role;
update public.profiles set is_active = true where role = 'secretary';
update auth.users set banned_until = null;
create or replace function pg_temp.as_user(p_email text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', (select id::text from auth.users where email = p_email), false);
  execute 'set role authenticated';
end $$;
create or replace function pg_temp.expect_error(p_sql text, p_label text) returns void language plpgsql as $$
begin
  begin execute p_sql; exception when others then raise notice 'PASS (rejected): % -> %', p_label, sqlerrm; return; end;
  raise exception 'FAIL: % should have been rejected', p_label;
end $$;
create or replace function pg_temp.expect(p_cond boolean, p_label text) returns void language plpgsql as $$
begin if p_cond then raise notice 'PASS: %', p_label; else raise exception 'FAIL: %', p_label; end if; end $$;

-- المساعد يسجل جلسة تركيب: براكتات + سلك + إجراء + موعد قادم
select pg_temp.as_user('asst@test');
select save_session(jsonb_build_object(
  'patient_id', (select id from patients where full_name like 'زينب%'),
  'session_date', baghdad_today() - 30, 'stage', 4,
  'assistant_notes', 'تم التركيب بدون مشاكل',
  'doctor_notes', 'محاولة كتابة ملاحظة طبيب من المساعد',
  'private_note', 'محاولة ملاحظة خاصة',
  'wires', jsonb_build_array(jsonb_build_object('jaw','upper','material','NiTi','shape','round','size','0.014')),
  'procedures', jsonb_build_array(jsonb_build_object('procedure_type_id', (select id from procedure_types where name = 'تركيب براكت'))),
  'teeth', (select jsonb_agg(jsonb_build_object('tooth', t, 'status', 'bracket_bonded')) from unnest(array[11,12,13,21,22,23]) t),
  'next_appointment', jsonb_build_object('starts_at', (now() + interval '28 days')::text, 'minutes', 30, 'type', 'adjustment')
));
select pg_temp.expect((select count(*) from tooth_events) = 6, 'tooth events saved with session');
select pg_temp.expect((select doctor_notes from clinical_sessions limit 1) is null, 'assistant cannot write doctor notes');
select pg_temp.expect((select next_appointment_id from clinical_sessions limit 1) is not null, 'next appointment booked from session screen');
select pg_temp.expect((select stage from patients where full_name like 'زينب%') = 4, 'patient stage follows latest session');
select pg_temp.expect((select count(*) from session_private_notes) = 0, 'assistant cannot see/create private notes');
select pg_temp.expect_error($$insert into tooth_events (patient_id, session_id, tooth, status) select patient_id, id, 11, 'band' from clinical_sessions limit 1$$, 'direct insert to tooth_events');
select pg_temp.expect_error($$select save_session(jsonb_build_object('patient_id', (select id from patients limit 1), 'stage', 5, 'teeth', jsonb_build_array(jsonb_build_object('tooth', 19, 'status', 'band'))))$$, 'invalid FDI tooth 19');
select pg_temp.expect_error($$select save_session(jsonb_build_object('patient_id', (select id from patients limit 1), 'stage', 5, 'session_date', (baghdad_today() + 3)::text))$$, 'future session date');
select pg_temp.expect_error($$select delete_session((select id from clinical_sessions limit 1))$$, 'assistant cannot delete session');
insert into procedure_types (name) values ('Bite turbo');
reset role;

-- الطبيب: جلسة شد لاحقة، براكت طايح، ملاحظة خاصة
select pg_temp.as_user('doctor@test');
select save_session(jsonb_build_object(
  'patient_id', (select id from patients where full_name like 'زينب%'),
  'session_date', baghdad_today(), 'stage', 5, 'doctor_notes', 'تقدم جيد', 'private_note', 'المريضة لا تلتزم بالمطاط',
  'elastics', jsonb_build_array(jsonb_build_object('elastic_type','Class II','size','1/4"','force','متوسط 3.5oz','placement','من 13 إلى 46','instructions','طول اليوم')),
  'teeth', jsonb_build_array(jsonb_build_object('tooth', 12, 'status', 'bracket_debonded'), jsonb_build_object('tooth', 36, 'status', 'note', 'note', 'تسوس بسيط'))
));
select pg_temp.expect((select count(*) from session_private_notes) = 1, 'doctor private note saved');
select pg_temp.expect((select status from tooth_history where tooth = 12 and status <> 'note' order by session_date desc, created_at desc limit 1) = 'bracket_debonded', 'latest tooth state as-of today');
select pg_temp.expect((select status from tooth_history where tooth = 12 and session_date <= baghdad_today() - 30 order by session_date desc limit 1) = 'bracket_bonded', 'historical tooth state as-of earlier session');
select pg_temp.expect((select sessions_count from patient_overview where full_name like 'زينب%') = 2, 'sessions counted in overview');
reset role;

-- السكرتارية: عرض فقط ولا ترى الملاحظات الخاصة، ولا تعدل خطة دفع موجودة
select pg_temp.as_user('sec@test');
select pg_temp.expect((select count(*) from clinical_sessions) = 2, 'secretary can view sessions');
select pg_temp.expect((select count(*) from session_private_notes) = 0, 'secretary cannot see private notes');
select pg_temp.expect_error($$select save_session(jsonb_build_object('patient_id', (select id from patients limit 1), 'stage', 5))$$, 'secretary cannot record sessions');
select pg_temp.expect_error($$select set_payment_plan((select id from patients where full_name like 'زينب%'), 'installments', 1600000, baghdad_today(), 300000, 10, 1)$$, 'secretary cannot edit existing payment plan');
select pg_temp.expect_error($$select set_payment_plan((select id from patients where full_name like 'حسن%'), 'full', 900000, baghdad_today())$$, 'secretary cannot create new payment plan');
reset role;
select pg_temp.as_user('doctor@test');
select set_payment_plan((select id from patients where full_name like 'حسن%'), 'full', 900000, baghdad_today());
select pg_temp.expect((select count(*) from payment_plans) = 2, 'doctor creates new payment plan');
reset role;
\echo PHASE2_TESTS_DONE
