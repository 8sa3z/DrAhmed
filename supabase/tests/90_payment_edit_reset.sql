-- تصحيح مبلغ الدفعة وتصفير البيانات (آخر ملف لأنه يمسح البيانات)
\set ON_ERROR_STOP 1
reset role;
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

create temp table t_pay as select id, amount, patient_id from payments where status = 'active' order by created_at desc limit 1;
grant select on t_pay to authenticated;

select pg_temp.as_user('sec@test');
select pg_temp.expect_error($$select update_payment_amount((select id from t_pay), 1000, 'غلط')$$, 'secretary cannot edit payment amount');
reset role;

select pg_temp.as_user('doctor@test');
select pg_temp.expect_error($$select update_payment_amount((select id from t_pay), 1000, '')$$, 'reason required');
select pg_temp.expect_error($$select update_payment_amount((select id from t_pay), 0, 'غلط')$$, 'amount must be positive');
select pg_temp.expect_error($$select update_payment_amount((select id from t_pay), 999999999, 'غلط')$$, 'cannot exceed treatment cost');
select update_payment_amount((select id from t_pay), (select amount from t_pay) - 100, 'انكتب 600 والمدفوع 500');
select pg_temp.expect((select amount from payments where id = (select id from t_pay)) = (select amount from t_pay) - 100, 'doctor corrected the amount');
select pg_temp.expect((select notes from payments where id = (select id from t_pay)) like '%تصحيح المبلغ%', 'correction noted on the payment');
select pg_temp.expect(exists (select 1 from audit_log where action = 'payment_amount_corrected'), 'correction in audit log');

-- لوحة الأرقام
select pg_temp.expect((select jsonb_array_length(clinic_stats(6) -> 'months')) = 6, 'stats cover 6 months');
select pg_temp.expect((select jsonb_array_length(clinic_stats(6) -> 'expected')) = 6, 'expected income for next 6 months');
select pg_temp.expect((select (clinic_stats(6) ->> 'overdue_total')::bigint) >= 0, 'overdue total computed');
-- عرض السعر
insert into treatment_quotes (patient_id, appliance, duration_months, total_cost, down_payment, installments_count)
values ((select patient_id from t_pay), 'معدني', 18, 1500000, 300000, 12);
update treatment_quotes set signer_name = 'ولي الأمر', signature_png = 'iVBORw0KGgo=', signed_at = now();
select pg_temp.expect_error($$update treatment_quotes set total_cost = 1$$, 'signed quote is locked');
select pg_temp.expect_error($$delete from treatment_quotes$$, 'signed quote cannot be deleted');
-- رابط المريض
select pg_temp.expect(length(portal_link_token((select patient_id from t_pay))) = 64, 'portal token generated');
select pg_temp.expect(portal_link_token((select patient_id from t_pay)) = (select portal_token from patients where id = (select patient_id from t_pay)), 'same token returned');
reset role;
create temp table t_tok as select portal_token as t from patients where portal_token is not null limit 1;
grant select on t_tok to anon;
set role anon;
select pg_temp.expect((select portal_info((select t from t_tok)) ->> 'first_name') is not null, 'anon reads portal with token');
select pg_temp.expect(portal_info('wrong-token-wrong-token-wrong-token-xx') is null, 'wrong token returns nothing');
select pg_temp.expect_error($$select count(*) from patients$$, 'anon cannot read patients');
select pg_temp.expect_error($$select add_stage('مرحلة من زائر')$$, 'anon cannot call staff functions');
select pg_temp.expect_error($$select create_backup()$$, 'anon cannot call backup');
reset role;
select pg_temp.as_user('sec@test');
select pg_temp.expect_error($$select clinic_stats()$$, 'secretary cannot see stats');
select pg_temp.expect((select count(*) from treatment_quotes) = 0, 'secretary cannot see quotes');
select revoke_portal_token((select id from patients where portal_token is not null limit 1));
reset role;
select pg_temp.as_user('doctor@test');

-- التصفير
select pg_temp.expect_error($$select reset_clinic_data('نعم')$$, 'reset needs typed confirmation');
select reset_clinic_data('تصفير');
select pg_temp.expect((select count(*) from patients) = 0 and (select count(*) from payments) = 0 and (select count(*) from expenses) = 0, 'clinic data cleared');
select pg_temp.expect((select count(*) from profiles) >= 3 and (select count(*) from accounts) > 0 and (select count(*) from treatment_stages) > 0, 'staff, accounts and stages kept');
select pg_temp.expect((select count(*) from backups where kind = 'pre_restore') >= 1, 'safety backup before reset');
reset role;
select pg_temp.as_user('sec@test');
select pg_temp.expect_error($$select reset_clinic_data('تصفير')$$, 'secretary cannot reset');
reset role;
\echo PAYMENT_EDIT_RESET_DONE
