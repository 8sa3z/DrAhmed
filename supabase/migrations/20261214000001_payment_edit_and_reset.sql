-- =====================================================================
-- 1) تصحيح مبلغ دفعة (الطبيب فقط) مع سبب — ينسجل بسجل النشاط
-- 2) تصفير بيانات العيادة (الطبيب فقط) لتسليم النظام نظيفاً، مع نسخة أمان قبلها
-- =====================================================================

create or replace function public.update_payment_amount(p_payment_id uuid, p_amount bigint, p_reason text)
returns public.payments language plpgsql security definer set search_path = public
as $$
declare v_pay public.payments; v_total bigint; v_paid bigint; v_row public.payments;
begin
  if not public.is_doctor() then raise exception 'تعديل مبلغ الدفعة للطبيب فقط' using errcode = '42501'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'اكتب سبب التعديل'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'المبلغ لازم يكون أكبر من صفر'; end if;
  select * into v_pay from public.payments where id = p_payment_id for update;
  if v_pay.id is null then raise exception 'الدفعة غير موجودة'; end if;
  if v_pay.status <> 'active' then raise exception 'الدفعة ملغاة، ما تتعدل'; end if;
  if v_pay.amount = p_amount then raise exception 'نفس المبلغ الحالي'; end if;
  select total_cost into v_total from public.payment_plans where patient_id = v_pay.patient_id for update;
  select coalesce(sum(amount), 0) into v_paid from public.payments where patient_id = v_pay.patient_id and status = 'active';
  if v_total is not null and v_paid - v_pay.amount + p_amount > v_total then
    raise exception 'المبلغ الجديد يخلي المدفوع أكثر من كلفة العلاج (المتبقي المسموح %)', v_total - (v_paid - v_pay.amount);
  end if;
  update public.payments
     set amount = p_amount,
         notes = concat_ws(' · ', nullif(notes, ''), 'تصحيح المبلغ من ' || public.fmt_iqd(v_pay.amount) || ' إلى ' || public.fmt_iqd(p_amount) || ': ' || trim(p_reason))
   where id = p_payment_id returning * into v_row;
  perform public.write_audit('payment_amount_corrected', 'payments', p_payment_id::text,
    'تصحيح مبلغ وصل ' || v_pay.receipt_no || ' من ' || public.fmt_iqd(v_pay.amount) || ' إلى ' || public.fmt_iqd(p_amount) || ' — ' || trim(p_reason),
    jsonb_build_object('amount', v_pay.amount), jsonb_build_object('amount', p_amount));
  return v_row;
end $$;

-- تصفير: يمسح المرضى وكل ما يتعلق بهم والمالية والمخزون، ويبقي الموظفين والإعدادات
-- والمراحل والحسابات والتصنيفات. يعتمد على restore_backup (ذري + نسخة أمان قبله).
create or replace function public.reset_clinic_data(p_confirm text)
returns jsonb language plpgsql security definer set search_path = public
as $$
declare d jsonb; v_res jsonb;
begin
  if not public.is_doctor() then raise exception 'تصفير البيانات للطبيب فقط' using errcode = '42501'; end if;
  if p_confirm is distinct from 'تصفير' then raise exception 'اكتب كلمة «تصفير» للتأكيد'; end if;
  d := public.backup_snapshot();
  d := jsonb_set(d, '{tables}', (d -> 'tables') || jsonb_build_object(
    'patients', '[]'::jsonb, 'appointments', '[]'::jsonb, 'payment_plans', '[]'::jsonb, 'installments', '[]'::jsonb,
    'payments', '[]'::jsonb, 'clinical_sessions', '[]'::jsonb, 'session_private_notes', '[]'::jsonb,
    'session_wires', '[]'::jsonb, 'session_elastics', '[]'::jsonb, 'session_procedures', '[]'::jsonb,
    'tooth_events', '[]'::jsonb, 'patient_media', '[]'::jsonb, 'expenses', '[]'::jsonb,
    'account_transfers', '[]'::jsonb, 'day_closings', '[]'::jsonb, 'day_closing_lines', '[]'::jsonb,
    'suppliers', '[]'::jsonb, 'inventory_items', '[]'::jsonb, 'stock_movements', '[]'::jsonb, 'message_log', '[]'::jsonb));
  v_res := public.restore_backup(d, 'استرجاع');
  delete from public.notifications;
  perform public.write_audit('reset', 'clinic', null, 'تصفير بيانات العيادة (بقي الموظفون والإعدادات)', null, null);
  return v_res;
end $$;
