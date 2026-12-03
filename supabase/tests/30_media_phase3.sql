-- اختبارات المرحلة 3 (بعد 10 و 20 على نفس القاعدة)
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

select pg_temp.expect((select not public from storage.buckets where id = 'patient-media'), 'media bucket is private');

-- المساعد يرفع صورة
select pg_temp.as_user('asst@test');
insert into storage.objects (bucket_id, name)
select 'patient-media', id || '/m1.jpg' from patients where full_name like 'زينب%';
insert into patient_media (patient_id, kind, stage, taken_on, storage_path, thumb_path)
select id, 'intraoral_front', 5, baghdad_today(), id || '/m1.jpg', id || '/thumbs/m1.jpg' from patients where full_name like 'زينب%';
select pg_temp.expect((select count(*) from media_details) = 1, 'assistant uploads media');
select pg_temp.expect_error($$insert into storage.objects (bucket_id, name) values ('patient-media', 'not-a-patient/x.jpg')$$, 'upload outside a patient folder');
select pg_temp.expect_error($$insert into patient_media (patient_id, kind, stage, taken_on, storage_path, thumb_path) select id, 'face_front', 5, baghdad_today(), 'other/x.jpg', 'other/t.jpg' from patients limit 1$$, 'media path must match patient');
delete from patient_media;
select pg_temp.expect((select count(*) from patient_media) = 1, 'assistant cannot delete media (RLS)');
reset role;

-- السكرتارية عرض فقط
select pg_temp.as_user('sec@test');
select pg_temp.expect((select count(*) from patient_media) = 1, 'secretary can view media');
select pg_temp.expect((select count(*) from storage.objects) = 1, 'secretary can read storage objects (signed URLs)');
select pg_temp.expect_error($$insert into storage.objects (bucket_id, name) select 'patient-media', id || '/m2.jpg' from patients limit 1$$, 'secretary cannot upload');
reset role;

-- مستخدم بدون ملف لا يرى شيئاً
select pg_temp.as_user('hacker@test');
select pg_temp.expect((select count(*) from storage.objects) = 0, 'non-staff cannot read storage');
reset role;

-- الطبيب يحذف
select pg_temp.as_user('doctor@test');
delete from patient_media;
delete from storage.objects where bucket_id = 'patient-media';
select pg_temp.expect((select count(*) from patient_media) = 0, 'doctor deletes media');
select pg_temp.expect((select count(*) from audit_log where table_name = 'patient_media') >= 2, 'media audited');
reset role;
\echo PHASE3_TESTS_DONE
