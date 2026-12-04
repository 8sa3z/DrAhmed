-- صفحة المريض (النموذج ب): خطة العلاج، الدفعات، وصور قبل وبعد يختارها الطبيب.

-- الطبيب يختار أي صورة تطلع للمريض: قبل / بعد. الباقي يبقى مخفي.
alter table public.patient_media add column if not exists portal_role text
  check (portal_role in ('before', 'after'));

create or replace function public.set_media_portal_role(p_media_id uuid, p_role text)
returns void language plpgsql security definer set search_path = public
as $$
begin
  if not public.is_doctor() then raise exception 'اختيار صور المريض للطبيب فقط' using errcode = '42501'; end if;
  if p_role is not null and p_role not in ('before', 'after') then raise exception 'قيمة غير صالحة'; end if;
  update public.patient_media set portal_role = p_role where id = p_media_id;
  if not found then raise exception 'الصورة غير موجودة'; end if;
end $$;
revoke execute on function public.set_media_portal_role(uuid, text) from public, anon;
grant execute on function public.set_media_portal_role(uuid, text) to authenticated;

create or replace function public.portal_info(p_token text)
returns jsonb language plpgsql stable security definer set search_path = public
as $$
declare p public.patients; v_total bigint; v_paid bigint; v_next jsonb;
begin
  if coalesce(length(p_token), 0) < 32 then return null; end if;
  select * into p from public.patients where portal_token = p_token and not is_archived;
  if p.id is null then return null; end if;
  select total_cost into v_total from public.payment_plans where patient_id = p.id;
  select coalesce(sum(amount), 0) into v_paid from public.payments where patient_id = p.id and status = 'active';
  with inst as (
    select i.due_date, i.amount, sum(i.amount) over (order by i.seq) as cum from public.installments i where i.patient_id = p.id
  )
  select jsonb_build_object('due_date', due_date, 'amount', least(amount, cum - v_paid)) into v_next
    from inst where cum > v_paid order by due_date limit 1;
  return jsonb_build_object(
    'first_name', split_part(p.full_name, ' ', 1),
    'clinic', (select value from public.app_settings where key = 'clinic'),
    'next_appointment', (select min(a.starts_at) from public.appointments a
                          where a.patient_id = p.id and a.starts_at >= now() and a.status in ('booked', 'confirmed')),
    'stage', (select name from public.treatment_stages where id = p.stage),
    'total_cost', v_total,
    'paid', case when v_total is null then null else v_paid end,
    'remaining', case when v_total is null then null else greatest(v_total - v_paid, 0) end,
    'next_installment', case when (select plan_type from public.payment_plans where patient_id = p.id) = 'installments'
                             then v_next end,
    -- خطة العلاج: المنجز أولاً بتاريخه، بعده المخطط
    'items', coalesce((
      select jsonb_agg(jsonb_build_object('name', t.name, 'tooth', t.tooth, 'price', t.price,
                                          'status', t.status, 'done_at', t.done_at)
                       order by (t.status = 'done') desc, t.done_at, t.created_at)
      from public.treatment_items t where t.patient_id = p.id and t.status <> 'cancelled'), '[]'::jsonb),
    'payments', coalesce((
      select jsonb_agg(jsonb_build_object('paid_on', x.paid_on, 'amount', x.amount) order by x.paid_on desc, x.receipt_no desc)
      from (select paid_on, amount, receipt_no from public.payments
             where patient_id = p.id and status = 'active' order by paid_on desc, receipt_no desc limit 20) x), '[]'::jsonb),
    'photos_count', (select count(*) from public.patient_media m where m.patient_id = p.id and m.portal_role is not null)
  );
end $$;
grant execute on function public.portal_info(text) to anon;

-- العرض يحتاج إعادة إنشاء حتى يشمل عمود portal_role
drop view if exists public.media_details;
create view public.media_details
with (security_invoker = true) as
select m.*, public.media_is_xray(m.kind) as is_xray,
       pr.full_name as created_by_name, s.session_date
  from public.patient_media m
  left join public.profiles pr on pr.id = m.created_by
  left join public.clinical_sessions s on s.id = m.session_id;
grant select on public.media_details to authenticated;
