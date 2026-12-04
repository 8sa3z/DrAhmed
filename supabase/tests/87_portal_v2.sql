-- صفحة المريض: خطة العلاج والدفعات وصور قبل وبعد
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

create temp table t_pp as select id from patients where full_name = 'مريض أسنان عام';
grant select on t_pp to authenticated, anon;

-- صورة للمريض (مباشرة بدون رفع)
insert into patient_media (patient_id, kind, stage, taken_on, storage_path, thumb_path)
values ((select id from t_pp), 'face_smile', 1, current_date, (select id::text from t_pp) || '/portal-before.jpg', (select id::text from t_pp) || '/thumbs/portal-before.jpg');

select pg_temp.as_user('asst@test');
select pg_temp.expect_error($$select set_media_portal_role((select id from patient_media where storage_path like '%/portal-before.jpg'), 'before')$$, 'assistant cannot pick portal photos');
reset role;
select pg_temp.as_user('doctor@test');
select set_media_portal_role((select id from patient_media where storage_path like '%/portal-before.jpg'), 'before');
select pg_temp.expect_error($$select set_media_portal_role((select id from patient_media where storage_path like '%/portal-before.jpg'), 'middle')$$, 'invalid portal role rejected');
create temp table t_tk as select portal_link_token((select id from t_pp)) as t;
reset role;
grant select on t_tk to anon;

set role anon;
create temp table t_pi as select portal_info((select t from t_tk)) as d;
select pg_temp.expect(jsonb_array_length((select d->'items' from t_pi)) >= 1, 'portal shows treatment items');
select pg_temp.expect(not exists (select 1 from jsonb_array_elements((select d->'items' from t_pi)) e where e->>'status' = 'cancelled'), 'cancelled items hidden from patient');
select pg_temp.expect(jsonb_array_length((select d->'payments' from t_pi)) >= 1, 'portal shows payments');
select pg_temp.expect((select (d->>'photos_count')::int from t_pi) = 1, 'only picked photos are counted');
select pg_temp.expect((select d->>'remaining' from t_pi) is not null, 'portal shows remaining');
select pg_temp.expect_error($$select set_media_portal_role((select id from patient_media limit 1), null)$$, 'anon cannot pick portal photos');
reset role;
select pg_temp.as_user('doctor@test');
select set_media_portal_role((select id from patient_media where storage_path like '%/portal-before.jpg'), null);
reset role;
select pg_temp.expect((select (portal_info((select t from t_tk))->>'photos_count')::int) = 0, 'unpicked photo leaves the portal');
