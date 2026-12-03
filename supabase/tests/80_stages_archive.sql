-- اختبارات المراحل والأرشفة (بعد 10-70)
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

select pg_temp.as_user('sec@test');
select pg_temp.expect((select count(*) from treatment_stages) = 8, 'staff can read stages');
select pg_temp.expect_error($$select add_stage('مرحلة جديدة')$$, 'secretary cannot add stage');
reset role;

select pg_temp.as_user('doctor@test');
select add_stage('تنظيف وتلميع', 3);
select pg_temp.expect((select sort_order from treatment_stages where name = 'تنظيف وتلميع') = 3, 'new stage inserted at position 3');
select pg_temp.expect((select sort_order from treatment_stages where name = 'خطة العلاج والموافقة') = 4, 'following stages shifted');
select add_stage('مراجعة سنوية');
select pg_temp.expect((select sort_order from treatment_stages where name = 'مراجعة سنوية') < (select sort_order from treatment_stages where kind = 'final'), 'default position is before the final stage');
select pg_temp.expect_error($$select add_stage('استشارة وفحص')$$, 'duplicate name rejected');
select reorder_stages((select array_agg(id order by case when name = 'تنظيف وتلميع' then 0 else sort_order end) from treatment_stages));
select pg_temp.expect((select name from treatment_stages order by sort_order limit 1) = 'تنظيف وتلميع', 'reorder moves stage to first');
select pg_temp.expect_error($$select reorder_stages(array[1,2]::smallint[])$$, 'incomplete reorder rejected');
select rename_stage((select id from treatment_stages where name = 'مراجعة سنوية'), 'مراجعة بعد سنة');
select pg_temp.expect((select delete_stage(id) from treatment_stages where name = 'مراجعة بعد سنة') = 'deleted', 'unused stage deleted');
update patients set stage = (select id from treatment_stages where name = 'تنظيف وتلميع') where id = (select id from patients order by created_at limit 1);
select pg_temp.expect_error($$select delete_stage((select id from treatment_stages where name = 'تنظيف وتلميع'))$$, 'stage with current patients cannot be removed');
select pg_temp.expect_error($$update patients set stage = 999 where id = (select id from patients limit 1)$$, 'unknown stage rejected');
update patients set stage = 1 where stage = (select id from treatment_stages where name = 'تنظيف وتلميع');

-- الأرشفة
select archive_patient((select id from patients order by created_at limit 1), 'انتهى العلاج');
select pg_temp.expect((select archived_at is not null and archive_reason = 'انتهى العلاج' from patient_overview order by created_at limit 1), 'patient archived with reason');
select pg_temp.expect((select count(*) from appointments a join patients p on p.id = a.patient_id
  where p.is_archived and a.starts_at > now() and a.status in ('booked','confirmed')) = 0, 'future appointments cancelled on archive');
select unarchive_patient((select id from patients order by created_at limit 1));
select pg_temp.expect((select not is_archived and archived_at is null from patients order by created_at limit 1), 'patient restored from archive');

-- الحذف النهائي
select pg_temp.expect_error($$select delete_patient((select patient_id from payments limit 1))$$, 'patient with payments cannot be deleted');
insert into patients (full_name, birth_year, gender, phone) values ('مريض للحذف تجربة', 1995, 'male', '07701112223');
insert into appointments (patient_id, starts_at, ends_at) select id, now() + interval '5 days', now() + interval '5 days 15 min' from patients where full_name = 'مريض للحذف تجربة';
select delete_patient((select id from patients where full_name = 'مريض للحذف تجربة'));
select pg_temp.expect(not exists (select 1 from patients where full_name = 'مريض للحذف تجربة'), 'patient without payments deleted');
reset role;
select pg_temp.as_user('sec@test');
select pg_temp.expect_error($$select delete_patient((select id from patients limit 1))$$, 'secretary cannot hard-delete');
reset role;
\echo STAGES_ARCHIVE_TESTS_DONE

-- حذف الموعد
select pg_temp.as_user('sec@test');
insert into appointments (patient_id, starts_at, ends_at) select id, now() + interval '9 days', now() + interval '9 days 15 min' from patients where not is_archived limit 1;
delete from appointments where starts_at > now() + interval '8 days' and starts_at < now() + interval '10 days';
select pg_temp.expect(not exists (select 1 from appointments where starts_at > now() + interval '8 days' and starts_at < now() + interval '10 days'), 'secretary can delete an appointment');
reset role;
select pg_temp.expect(exists (select 1 from audit_log where table_name = 'appointments' and action = 'delete'), 'appointment deletion is audited');
create temp table t_appt_count as select count(*) as n from appointments;
grant select on t_appt_count to authenticated;
select pg_temp.as_user('asst@test');
delete from appointments;
reset role;
select pg_temp.expect((select count(*) from appointments) = (select n from t_appt_count), 'assistant cannot delete appointments');
