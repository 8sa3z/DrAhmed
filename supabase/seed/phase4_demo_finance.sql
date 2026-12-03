-- =====================================================================
-- بيانات تجريبية للمرحلة 4: أرصدة افتتاحية، مصروفات شهر كامل، تحويلات،
-- وإغلاقات يومية سابقة (بعضها بفروقات). تُشغّل بعد phase1 و phase2.
-- =====================================================================
do $$
declare
  v_doc uuid := (select id from public.profiles where role = 'doctor' order by created_at limit 1);
  v_sec uuid := (select id from public.profiles where role = 'secretary' order by created_at limit 1);
  v_today date := public.baghdad_today();
  v_start date := public.baghdad_today() - 30;
  d date;
  cat record;
  a_cash uuid := (select id from public.accounts where kind = 'cash_iqd');
  a_usd uuid := (select id from public.accounts where kind = 'cash_usd');
  a_bank uuid := (select id from public.accounts where kind = 'bank');
  a_zain uuid := (select id from public.accounts where kind = 'zaincash');
  v_lines jsonb;
  r record;
  i int := 0;
begin
  if exists (select 1 from public.expenses) then raise notice 'توجد مصروفات مسبقاً — تم التخطي'; return; end if;
  -- الرصيد الافتتاحي قبل أول دفعة مسجلة
  update public.accounts set opening_date = least(v_start, coalesce((select min(paid_on) from public.payments), v_start)) - 1,
    opening_balance = case kind when 'cash_iqd' then 2500000 when 'cash_usd' then 5000 when 'bank' then 6000000 else 0 end;

  -- مصروفات الشهر
  insert into public.expenses (amount, currency, exchange_rate, amount_iqd, category_id, description, account_id, spent_on, created_by)
  values
    (1500000, 'IQD', null, 1500000, (select id from public.expense_categories where name = 'إيجار'), 'إيجار العيادة لشهر ' || to_char(v_start, 'MM'), a_bank, v_start + 1, v_doc),
    (175000, 'IQD', null, 175000, (select id from public.expense_categories where name = 'كهرباء ومولدة'), 'اشتراك المولدة', a_cash, v_start + 3, v_sec),
    (60000, 'IQD', null, 60000, (select id from public.expense_categories where name = 'كهرباء ومولدة'), 'فاتورة الكهرباء الوطنية', a_cash, v_start + 5, v_sec),
    (250, 'USD', 1312, 328000, (select id from public.expense_categories where name = 'مواد طبية'), 'براكتات معدنية MBT', a_usd, v_start + 6, v_doc),
    (85000, 'IQD', null, 85000, (select id from public.expense_categories where name = 'صيانة'), 'صيانة جهاز التعقيم', a_cash, v_start + 9, v_sec),
    (120, 'USD', 1310, 157200, (select id from public.expense_categories where name = 'مواد طبية'), 'أسلاك NiTi متنوعة', a_usd, v_start + 12, v_doc),
    (45000, 'IQD', null, 45000, (select id from public.expense_categories where name = 'أخرى'), 'مواد تنظيف وضيافة', a_cash, v_start + 14, v_sec),
    (900000, 'IQD', null, 900000, (select id from public.expense_categories where name = 'رواتب'), 'راتب السكرتارية', a_cash, v_start + 15, v_doc),
    (95000, 'IQD', null, 95000, (select id from public.expense_categories where name = 'مواد طبية'), 'مطاطات وأدوات استهلاكية', a_cash, v_start + 18, v_sec),
    (30000, 'IQD', null, 30000, (select id from public.expense_categories where name = 'أخرى'), 'قرطاسية وورق طابعة', a_cash, v_start + 21, v_sec),
    (180000, 'IQD', null, 180000, (select id from public.expense_categories where name = 'كهرباء ومولدة'), 'اشتراك المولدة', a_cash, v_today - 2, v_sec),
    (35000, 'IQD', null, 35000, (select id from public.expense_categories where name = 'صيانة'), 'تصليح مكيف الانتظار', a_cash, v_today - 1, v_sec);
  update public.expenses set status = 'cancelled', cancel_reason = 'مسجل مرتين', cancelled_by = v_doc, cancelled_at = now()
   where description = 'قرطاسية وورق طابعة';

  -- تحويلات: إيداع نقد بالبنك وتصريف دولار
  insert into public.account_transfers (from_account, to_account, amount_from, amount_to, exchange_rate, transfer_on, notes, created_by) values
    (a_cash, a_bank, 1000000, 1000000, null, v_start + 10, 'إيداع نقد بالبنك', v_doc),
    (a_usd, a_cash, 200, 262000, 1310, v_start + 16, 'تصريف دولار', v_doc),
    (a_zain, a_bank, 300000, 300000, null, v_start + 20, 'سحب رصيد زين كاش للبنك', v_doc);

  -- الإغلاقات تُنفذ باسم الطبيب (عبر الدوال الحقيقية نفسها)
  perform set_config('request.jwt.claim.sub', v_doc::text, true);
  -- إغلاقات يومية للأيام السابقة حتى قبل 3 أيام (فرقان كمثال)
  for d in select g::date from generate_series(v_start, v_today - 3, interval '1 day') g loop
    i := i + 1;
    v_lines := '[]'::jsonb;
    if i = 7 then
      select jsonb_build_array(jsonb_build_object('account_id', a_cash, 'actual', s.expected - 5000, 'reason', 'عجز بسيط — فكة')) into v_lines
        from public.day_summary(d) s where s.account_id = a_cash;
    elsif i = 19 then
      select jsonb_build_array(jsonb_build_object('account_id', a_cash, 'actual', s.expected + 25000, 'reason', 'دفعة مريض لم تُسجل — سُجلت لاحقاً')) into v_lines
        from public.day_summary(d) s where s.account_id = a_cash;
    end if;
    perform public.close_day(d, v_lines);
  end loop;
  raise notice 'تم إدخال بيانات المرحلة 4';
end $$;
