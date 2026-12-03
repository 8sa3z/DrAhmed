-- اختبارات المرحلة 4 (بعد 10-30 على نفس القاعدة)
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

-- تجهيز: رصيد افتتاحي قبل يومين
update accounts set opening_date = baghdad_today() - 2, opening_balance = case kind when 'cash_iqd' then 1000000 when 'cash_usd' then 500 else 0 end;
-- صندوق الدولار موقوف افتراضياً؛ نفعّله هنا حتى نختبر منطق الدولار (يبقى مدعوم إذا رجّعه الطبيب)
update accounts set is_active = true where kind = 'cash_usd';

-- السكرتارية تسجل مصروفاً وترى مصروفاتها فقط
select pg_temp.as_user('sec@test');
select pg_temp.expect((select count(*) from list_accounts_basic()) = 5, 'secretary lists accounts without balances');
select record_expense(150000, (select id from list_accounts_basic() where kind = 'cash_iqd'),
                      (select id from expense_categories where name = 'كهرباء ومولدة'), 'اشتراك المولدة', baghdad_today());
select pg_temp.expect_error($$select * from account_balances()$$, 'secretary cannot see balances');
select pg_temp.expect_error($$select * from day_summary(baghdad_today())$$, 'secretary cannot see cash box');
select pg_temp.expect_error($$select finance_report(baghdad_today() - 30, baghdad_today())$$, 'secretary cannot see reports');
select pg_temp.expect_error($$select cancel_expense((select id from expenses limit 1), 'خطأ')$$, 'secretary cannot cancel expense');
select pg_temp.expect_error($$select record_expense(10, (select id from list_accounts_basic() where kind = 'cash_usd'), (select id from expense_categories limit 1), 'مواد', baghdad_today())$$, 'USD expense needs exchange rate');
select pg_temp.expect((select count(*) from accounts) = 0, 'secretary cannot read accounts table');
reset role;
select pg_temp.as_user('doctor@test');
select record_expense(40, (select id from accounts where kind = 'cash_usd'), (select id from expense_categories where name = 'مواد طبية'), 'براكتات', baghdad_today(), 1310);
reset role;
select pg_temp.as_user('sec@test');
select pg_temp.expect((select count(*) from expense_details) = 1, 'secretary sees only her own expenses');
reset role;
select pg_temp.as_user('asst@test');
select pg_temp.expect_error($$select record_expense(1000, (select id from accounts limit 1), (select id from expense_categories limit 1), 'تجربة')$$, 'assistant cannot record expenses');
reset role;

-- الطبيب: الأرصدة والتحويلات والإغلاق
select pg_temp.as_user('doctor@test');
select pg_temp.expect((select amount_iqd from expenses where currency = 'USD') = 52400, 'USD expense converted to IQD at operation rate');
select pg_temp.expect((select balance from account_balances() where kind = 'cash_iqd') = 1000000 + 300000 - 150000, 'cash IQD balance = opening + receipts - expenses');
select pg_temp.expect((select balance from account_balances() where kind = 'cash_usd') = 460, 'cash USD balance');
-- تصريف 100 دولار إلى الصندوق الدينار
select create_transfer((select id from accounts where kind = 'cash_usd'), (select id from accounts where kind = 'cash_iqd'), 100, baghdad_today(), 1305, 'تصريف');
select pg_temp.expect((select amount_to from account_transfers limit 1) = 130500, 'currency exchange transfer');
select pg_temp.expect_error($$select create_transfer((select id from accounts where kind = 'cash_usd'), (select id from accounts where kind = 'bank'), 10)$$, 'cross-currency transfer needs rate');

select pg_temp.expect((select expected from day_summary(baghdad_today()) where kind = 'cash_iqd') = 1000000 + 300000 - 150000 + 130500, 'expected cash = opening + receipts - expenses + transfers');
select pg_temp.expect((select opening from day_summary(baghdad_today()) where kind = 'cash_iqd') = 1000000, 'opening = previous day closing');

-- فرق بدون سبب مرفوض
select pg_temp.expect_error($$select close_day(baghdad_today(), jsonb_build_array(jsonb_build_object('account_id', (select id from accounts where kind = 'cash_iqd'), 'actual', 1270000)))$$, 'difference requires a reason');
select close_day(baghdad_today(), jsonb_build_array(jsonb_build_object('account_id', (select id from accounts where kind = 'cash_iqd'), 'actual', 1270000, 'reason', 'عجز 10,500 غير معروف السبب')));
select pg_temp.expect((select difference from day_closing_lines l join accounts a on a.id = l.account_id where a.kind = 'cash_iqd') = -10500, 'shortage recorded');
select pg_temp.expect((select balance from account_balances() where kind = 'cash_iqd') = 1270000, 'balance follows counted cash after closing');

-- اليوم المغلق مقفل
select pg_temp.expect_error($$select record_expense(5000, (select id from accounts where kind = 'cash_iqd'), (select id from expense_categories limit 1), 'شاي', baghdad_today())$$, 'closed day rejects new expense');
select pg_temp.expect_error($$select cancel_expense((select id from expenses where currency = 'IQD' limit 1), 'تجربة')$$, 'closed day rejects cancel');
select pg_temp.expect_error($$select record_payment((select patient_id from payment_plans limit 1), 1000, 'cash')$$, 'closed day rejects payment');
select pg_temp.expect_error($$select close_day(baghdad_today() - 1)$$, 'closing must be chronological');

-- فتح اليوم مع سبب ثم التعديل
select pg_temp.expect_error($$select reopen_day(baghdad_today(), '')$$, 'reopen requires reason');
select reopen_day(baghdad_today(), 'تصحيح مصروف مسجل بالخطأ');
select cancel_expense((select id from expenses where currency = 'IQD' limit 1), 'مسجل بالخطأ');
select pg_temp.expect((select balance from account_balances() where kind = 'cash_iqd') = 1000000 + 300000 + 130500, 'reopened day: closing diff removed and cancelled expense excluded');
select pg_temp.expect((select count(*) from audit_log where table_name = 'day_closings') >= 2, 'closing/reopen audited');

-- التقرير
select pg_temp.expect((select (finance_report(baghdad_today() - 30, baghdad_today()) ->> 'expenses')::bigint) = 52400, 'report expenses in IQD (cancelled excluded)');
select pg_temp.expect((select (finance_report(baghdad_today() - 30, baghdad_today()) ->> 'receipts')::bigint) = 300000, 'report receipts');
select pg_temp.expect((select jsonb_array_length(finance_report(baghdad_today() - 30, baghdad_today()) -> 'monthly')) = 12, 'report has 12 months series');
select pg_temp.expect_error($$delete from expenses$$, 'expenses cannot be deleted');
reset role;
\echo PHASE4_TESTS_DONE
