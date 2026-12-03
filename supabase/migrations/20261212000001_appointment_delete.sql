-- حذف الموعد: للطبيب والسكرتارية (حجز غلط أو مكرر). المساعد لا.
-- الجلسات المرتبطة تبقى (appointment_id يصير فارغ)، والحذف ينسجل بسجل النشاط.
drop policy if exists appointments_delete on public.appointments;
create policy appointments_delete on public.appointments for delete to authenticated
  using ((select public.has_role(array['doctor', 'secretary']::public.staff_role[])));
