-- =====================================================================
-- إرسال إشعارات الموبايل: كل إشعار جديد يستدعي دالة send-push (عبر pg_net)
-- يحتاج سرين في Vault: project_url و push_webhook_secret. بدونهما لا يحدث شيء.
-- =====================================================================
do $$ begin
  create extension if not exists pg_net with schema extensions;
exception when others then raise notice 'pg_net غير متاح: %', sqlerrm;
end $$;

create or replace function public.push_notification()
returns trigger language plpgsql security definer set search_path = public
as $$
declare v_url text; v_secret text;
begin
  begin
    select decrypted_secret into v_url from vault.decrypted_secrets where name = 'project_url';
    select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'push_webhook_secret';
  exception when others then return new; -- Vault غير متاح (بيئة الاختبار)
  end;
  if v_url is null or v_secret is null then return new; end if;
  perform net.http_post(
    url := v_url || '/functions/v1/send-push',
    body := jsonb_build_object('type', 'INSERT', 'table', 'notifications', 'record', to_jsonb(new)),
    headers := jsonb_build_object('content-type', 'application/json', 'x-webhook-secret', v_secret),
    timeout_milliseconds := 5000);
  return new;
exception when others then
  return new; -- فشل الإرسال لا يوقف العملية الأصلية
end $$;
revoke execute on function public.push_notification() from public, anon, authenticated;

create trigger notifications_push after insert on public.notifications
  for each row execute function public.push_notification();
