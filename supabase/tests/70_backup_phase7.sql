-- اختبارات المرحلة 7 (بعد 10-60)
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

-- كل جداول النظام مغطاة (أي جدول جديد لازم يُضاف للنسخ أو يُستثنى صراحة)
select pg_temp.expect(not exists (
  select 1 from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
     and c.relname <> all (backup_tables() || backup_excluded_tables())), 'every table is covered by backup');

create temp table t_before as select (select count(*) from patients) p, (select count(*) from payments) pay,
  (select count(*) from stock_movements) sm, (select max(receipt_no) from payments) rno, (select count(*) from audit_log) audit;
grant select on t_before to authenticated;

select pg_temp.as_user('sec@test');
select pg_temp.expect_error($$select create_backup()$$, 'secretary cannot back up');
select pg_temp.expect((select count(*) from backups) = 0, 'secretary cannot see backups');
reset role;

select pg_temp.as_user('doctor@test');
select create_backup('manual');
select pg_temp.expect((select count(*) from backups where kind = 'manual') = 1, 'manual backup stored');
select pg_temp.expect((select (row_counts ->> 'patients')::int from backups) = (select p from t_before), 'row counts recorded');
select pg_temp.expect((select get_backup(id) -> 'tables' -> 'payments' from backups) is not null, 'doctor can download backup');

-- تغييرات بعد النسخة
insert into patients (full_name, birth_year, gender, phone) values ('مريض بعد النسخة', 1990, 'male', '07709998887');
select record_payment((select id from patients where full_name like 'زينب%' limit 1), 1000, 'cash');
select pg_temp.expect((select count(*) from patients) = (select p from t_before) + 1, 'change applied');

select pg_temp.expect_error($$select restore_backup((select data from backups where kind = 'manual'), 'نعم')$$, 'restore needs typed confirmation');
select pg_temp.expect_error($$select restore_backup('{"format":"other"}', 'استرجاع')$$, 'invalid backup file rejected');
select restore_backup((select data from backups where kind = 'manual'), 'استرجاع');
select pg_temp.expect((select count(*) from patients) = (select p from t_before), 'patients restored');
select pg_temp.expect((select count(*) from payments) = (select pay from t_before), 'payments restored');
select pg_temp.expect((select count(*) from stock_movements) = (select sm from t_before), 'stock movements restored');
select pg_temp.expect((select count(*) from backups where kind = 'pre_restore') = 1, 'safety backup taken before restore');
select pg_temp.expect((select count(*) from audit_log where action = 'restore') = 1, 'restore recorded in audit log');
reset role;
select pg_temp.expect((select count(*) from audit_log) > (select audit from t_before), 'audit log kept (not replaced)');
select pg_temp.expect_error($$delete from payments$$, 'protection triggers re-enabled after restore');
select pg_temp.as_user('doctor@test');
select record_payment((select id from patients where full_name like 'زينب%' limit 1), 1000, 'cash');
select pg_temp.expect((select max(receipt_no) from payments) = (select rno from t_before) + 1, 'receipt numbers continue after restore');
-- الاسترجاع من نسخة الأمان يرجع التغييرات
select restore_backup((select data from backups where kind = 'pre_restore'), 'استرجاع');
select pg_temp.expect((select count(*) from patients where full_name = 'مريض بعد النسخة') = 1, 'safety backup can undo a restore');
reset role;
\echo PHASE7_TESTS_DONE
