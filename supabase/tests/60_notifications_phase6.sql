-- اختبارات المرحلة 6 (بعد 10-50)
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
delete from notifications;

-- السكرتارية تحجز موعداً → يصل الطبيب فقط (ليس من حجز)
select pg_temp.as_user('sec@test');
insert into appointments (patient_id, starts_at, ends_at)
values ((select id from patients order by created_at limit 1), now() + interval '3 days', now() + interval '3 days 30 minutes');
select pg_temp.expect((select count(*) from notifications) = 0, 'actor does not notify herself');
reset role;
select pg_temp.expect((select count(*) from notifications n join profiles p on p.id = n.recipient_id
  where n.kind = 'appointment_new' and p.role = 'doctor') = 1, 'doctor notified of new appointment');
select pg_temp.expect((select count(*) from notifications n join profiles p on p.id = n.recipient_id
  where p.role = 'assistant') = 0, 'assistant not notified of appointments');

-- الطبيب يرى إشعاره فقط ويعلّمه مقروءاً
select pg_temp.as_user('doctor@test');
select pg_temp.expect((select count(*) from notifications) = 1 and (select body from notifications) like '%الساعة%', 'doctor sees own notification with Baghdad time');
select pg_temp.expect_error($$insert into notifications (recipient_id, kind, title) values (auth.uid(), 'system', 'x')$$, 'no direct insert');
select pg_temp.expect_error($$select notify_roles(array['doctor']::staff_role[], 'system', 'x', null, null)$$, 'notify_roles is internal');
select pg_temp.expect(mark_notifications_read() = 1, 'mark all read');
select pg_temp.expect((select read_at is not null from notifications), 'read_at set');
-- الطبيب يلغي الموعد → السكرتارية تُبلّغ
update appointments set status = 'cancelled', cancel_reason = 'سفر' where starts_at > now() + interval '2 days';
reset role;
select pg_temp.as_user('sec@test');
select pg_temp.expect((select count(*) from notifications where kind = 'appointment_cancelled' and body like '%سفر%') >= 1, 'secretary notified of cancellation');
select pg_temp.expect((select count(*) from notifications where kind = 'appointment_new') = 0, 'secretary cannot see doctor notifications');

-- رسائل الواتساب
select log_message((select id from patients order by created_at limit 1), 'appointment_reminder');
select pg_temp.expect((select count(*) from message_log_details where sent_by_name is not null) = 1, 'message logged with sender');
select pg_temp.expect_error($$delete from message_log$$, 'message log is append-only');
reset role;
select pg_temp.as_user('asst@test');
select pg_temp.expect((select count(*) from message_log) = 0, 'assistant cannot see message log');
select pg_temp.expect_error($$select log_message((select id from patients limit 1), 'custom')$$, 'assistant cannot log messages');
-- المساعد يصرف مادة حتى تنفد → إشعار للطبيب
select stock_usage((select id from inventory_items limit 1), (select quantity from inventory_items limit 1), 'استهلاك');
reset role;
select pg_temp.expect((select count(*) from notifications n join profiles p on p.id = n.recipient_id
  where n.kind = 'out_of_stock' and p.role = 'doctor') = 1, 'doctor notified when item runs out');

-- رموز الأجهزة
select pg_temp.as_user('asst@test');
select register_device_token('fcm-token-assistant-0123456789', 'android');
select register_device_token('fcm-token-assistant-0123456789', 'android');
select pg_temp.expect((select count(*) from device_tokens) = 1, 'token upsert idempotent');
select pg_temp.expect_error($$select register_device_token('short', 'android')$$, 'invalid token rejected');
reset role;
select pg_temp.as_user('doctor@test');
select pg_temp.expect((select count(*) from device_tokens) = 0, 'tokens are private per user');
select admin_set_user_active((select id from profiles where role = 'assistant' limit 1), false);
reset role;
select pg_temp.expect((select count(*) from device_tokens) = 0, 'deactivated user loses device tokens');
update profiles set is_active = true where role = 'assistant';

-- ملخص الصباح
delete from notifications;
select set_config('request.jwt.claim.sub', '', false);
select send_daily_summary();
select pg_temp.expect((select count(*) from notifications n join profiles p on p.id = n.recipient_id
  where n.kind = 'daily_summary' and p.role in ('doctor', 'secretary')) >= 2, 'daily summary to doctor and secretary');
\echo PHASE6_TESTS_DONE
