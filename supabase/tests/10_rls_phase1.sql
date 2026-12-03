-- اختبارات الصلاحيات والقواعد للمرحلة 1 (تشغيل: psql -f على قاعدة مهيأة)
\set ON_ERROR_STOP 1
create or replace function pg_temp.as_user(p_email text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', (select id::text from auth.users where email = p_email), false);
  perform set_config('request.headers', '{"x-device":"test-runner"}', false);
  execute 'set role authenticated';
end $$;
create or replace function pg_temp.expect_error(p_sql text, p_label text) returns void language plpgsql as $$
begin
  begin execute p_sql; exception when others then raise notice 'PASS (rejected): % -> %', p_label, sqlerrm; return; end;
  raise exception 'FAIL: % should have been rejected', p_label;
end $$;
create or replace function pg_temp.expect(p_cond boolean, p_label text) returns void language plpgsql as $$
begin if p_cond then raise notice 'PASS: %', p_label; else raise exception 'FAIL: %', p_label; end if; end $$;

insert into auth.users (email, raw_app_meta_data, raw_user_meta_data) values
 ('doctor@test', '{"role":"doctor"}', '{"full_name":"د. أحمد شيخو"}'),
 ('sec@test', '{"role":"secretary"}', '{"full_name":"سارة السكرتيرة"}'),
 ('asst@test', '{"role":"assistant"}', '{"full_name":"علي المساعد"}'),
 ('hacker@test', '{}', '{"full_name":"دخيل","role":"doctor"}');
insert into auth.sessions (user_id) select id from auth.users where email = 'sec@test';

select pg_temp.expect((select count(*) from profiles) = 3, 'profile created only for users with app_metadata role');

-- مستخدم بدون ملف لا يرى شيئاً
select pg_temp.as_user('hacker@test');
select pg_temp.expect((select count(*) from app_settings) = 0, 'user without profile sees nothing');
reset role;

-- السكرتارية
select pg_temp.as_user('sec@test');
insert into patients (full_name, birth_year, gender, phone) values ('زينب علي حسين', 1998, 'female', '07701234567');
select pg_temp.expect_error($$insert into patients (full_name, birth_year, gender, phone) values ('حسن كريم جاسم', 2014, 'male', '07701234500')$$, 'minor without guardian');
insert into patients (full_name, birth_year, gender, phone, guardian_phone) values ('حسن كريم جاسم', 2014, 'male', '07701234500', '07801234500');
select pg_temp.expect_error($$update profiles set role = 'doctor' where id = auth.uid()$$, 'secretary self-promote');
select pg_temp.expect((select count(*) from accounts) = 0, 'secretary cannot see accounts');
select pg_temp.expect_error($$insert into payments (patient_id, amount, paid_on, method, account_id, received_by) select id, 1, current_date, 'cash', gen_random_uuid(), auth.uid() from patients limit 1$$, 'direct insert into payments');
select pg_temp.expect_error($$select record_payment((select id from patients where full_name like 'زينب%'), 100000, 'cash')$$, 'payment before plan');
select pg_temp.expect_error($$select set_payment_plan((select id from patients where full_name like 'زينب%'), 'installments', 1500000, baghdad_today() - 70, 300000, 10, 1)$$, 'secretary cannot create payment plan');
reset role;
select pg_temp.as_user('doctor@test');
select set_payment_plan((select id from patients where full_name like 'زينب%'), 'installments', 1500000, baghdad_today() - 70, 300000, 10, 1);
select pg_temp.expect((select count(*) from installments) = 11, 'installments generated (down + 10)');
select pg_temp.expect((select sum(amount) from installments) = 1500000, 'installments sum equals total');
select pg_temp.expect((select overdue_count from patient_financials where payment_state='overdue') = 3, 'overdue count = down + 2 past installments');
reset role;
select pg_temp.as_user('sec@test');
select record_payment((select id from patients where full_name like 'زينب%'), 300000, 'cash');
select record_payment((select id from patients where full_name like 'زينب%'), 120000, 'zaincash', null, 'ZC-123');
select pg_temp.expect_error($$select record_payment((select id from patients where full_name like 'زينب%'), 100000, 'card')$$, 'electronic payment without reference');
select pg_temp.expect_error($$select record_payment((select id from patients where full_name like 'زينب%'), 5000000, 'cash')$$, 'payment exceeds remaining');
-- خصوصية المبالغ: السكرتارية ما تشوف الكلي
select pg_temp.expect((select total_cost is null and paid is null and remaining is null from patient_financials pf join patients p on p.id = pf.patient_id where p.full_name like 'زينب%'), 'secretary cannot see totals');
select pg_temp.expect((select payment_state from patient_financials pf join patients p on p.id = pf.patient_id where p.full_name like 'زينب%') = 'overdue', 'secretary still sees payment state');
select pg_temp.expect((select count(*) from payment_plans) = 0 and (select count(*) from installments) = 0, 'secretary cannot read plans or full schedule');
select pg_temp.expect((select count(*) from patient_installments_window((select id from patients where full_name like 'زينب%'))) = 3, 'secretary sees previous, current and next installment only');
select pg_temp.expect((select count(*) from patient_installments_window((select id from patients where full_name like 'زينب%')) where is_current) = 1, 'one current installment');
select pg_temp.expect((select receipt_remaining((select id from payments order by receipt_no limit 1))) = 1200000, 'receipt shows remaining after that payment');
reset role;
select pg_temp.as_user('doctor@test');
select pg_temp.expect((select remaining from patient_financials pf join patients p on p.id = pf.patient_id where p.full_name like 'زينب%') = 1080000, 'doctor sees remaining');
select pg_temp.expect((select count(*) from patient_installments_window((select id from patients where full_name like 'زينب%'))) = 11, 'doctor sees full schedule');
reset role;
select pg_temp.as_user('sec@test');
select pg_temp.expect((select receipt_no from payments order by receipt_no limit 1) = 1001, 'receipt numbering starts at 1001');
select pg_temp.expect_error($$select cancel_payment((select id from payments limit 1), 'خطأ')$$, 'secretary cannot cancel payment');
select pg_temp.expect_error($$delete from payments$$, 'secretary delete payment');
select pg_temp.expect((select count(*) from audit_log) = 0, 'secretary cannot read audit log');
select pg_temp.expect_error($$select update_setting('security', '{"inactivity_minutes": 99}')$$, 'secretary update settings');
-- أكثر من موعد بنفس الوقت مسموح (المواعيد بدون مدة)
insert into appointments (patient_id, starts_at, ends_at, type) select id, '2026-12-20 15:00+03', '2026-12-20 15:30+03', 'adjustment' from patients limit 1;
insert into appointments (patient_id, starts_at, ends_at) select id, '2026-12-20 15:00+03', '2026-12-20 15:30+03' from patients limit 1;
select pg_temp.expect((select count(*) from appointments where starts_at = '2026-12-20 15:00+03') = 2, 'two appointments at the same time allowed');
select pg_temp.expect((select bool_and(ends_at = starts_at + interval '15 min') from appointments), 'end time filled automatically');
insert into appointments (patient_id, starts_at, ends_at) select id, '2026-12-20 15:30+03', '2026-12-20 16:00+03' from patients limit 1;
reset role;

-- المساعد: عرض فقط
select pg_temp.as_user('asst@test');
select pg_temp.expect((select count(*) from patients) = 2, 'assistant can view patients');
select pg_temp.expect((select count(*) from payment_details) = 2, 'assistant can view payments');
update patients set full_name = 'تعديل غير مسموح' where true;
select pg_temp.expect((select count(*) from patients where full_name = 'تعديل غير مسموح') = 0, 'assistant update silently filtered by RLS');
select pg_temp.expect_error($$insert into appointments (patient_id, starts_at, ends_at) select id, now(), now() + interval '30 min' from patients limit 1$$, 'assistant create appointment');
select pg_temp.expect_error($$select record_payment((select id from patients limit 1), 1000, 'cash')$$, 'assistant record payment');
reset role;

-- الطبيب
select pg_temp.as_user('doctor@test');
select pg_temp.expect((select count(*) from accounts) = 5, 'doctor sees accounts');
select cancel_payment((select id from payments where method = 'zaincash'), 'رقم حوالة خاطئ');
select pg_temp.expect((select count(*) from payments where status = 'cancelled') = 1, 'cancelled payment kept');
select pg_temp.expect((select paid from patient_financials pf join patients p on p.id = pf.patient_id where p.full_name like 'زينب%') = 300000, 'cancelled payment excluded from paid');
select pg_temp.expect_error($$select set_payment_plan((select id from patients where full_name like 'زينب%'), 'full', 200000, baghdad_today())$$, 'plan total below paid');
select pg_temp.expect_error($$select admin_set_user_active(auth.uid(), false)$$, 'doctor cannot deactivate self');
select admin_set_user_active((select id from profiles where role = 'secretary'), false);
select pg_temp.expect((select count(*) from audit_log where table_name = 'payments') >= 3, 'payments audited');
select pg_temp.expect((select device from audit_log order by id desc limit 1) = 'test-runner', 'device captured');
select pg_temp.expect_error($$delete from audit_log$$, 'doctor cannot delete audit log');
select pg_temp.expect_error($$update audit_log set summary = 'x'$$, 'doctor cannot update audit log');
reset role;
select pg_temp.expect_error($$delete from audit_log$$, 'even superuser cannot delete audit log');
select pg_temp.expect((select count(*) from auth.sessions) = 0, 'sessions revoked on deactivate');
select pg_temp.expect((select banned_until from auth.users where email = 'sec@test') = 'infinity', 'user banned');

-- السكرتارية الموقوفة لا ترى شيئاً حتى لو توكنها ما زال صالحاً
select pg_temp.as_user('sec@test');
select pg_temp.expect((select count(*) from patients) = 0, 'deactivated user blocked by RLS immediately');
reset role;
\echo ALL_TESTS_DONE
