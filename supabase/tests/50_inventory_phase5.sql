-- اختبارات المرحلة 5 (بعد 10-40)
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

-- المساعد: مورد ومادة وشراء
select pg_temp.as_user('asst@test');
insert into suppliers (name, phone) values ('شركة الابتسامة للمستلزمات', '07701239999');
insert into inventory_items (name, category_id, variant, unit, min_quantity, default_supplier_id)
values ('سلك NiTi', (select id from inventory_categories where name = 'أسلاك'), '0.016 علوي', 'باكيت', 5, (select id from suppliers limit 1));
select pg_temp.expect_error($$insert into inventory_items (name, category_id, quantity) values ('براكت', (select id from inventory_categories limit 1), 50)$$, 'new item cannot start with quantity');
select pg_temp.expect_error($$update inventory_items set quantity = 100$$, 'quantity cannot be edited directly');
select stock_purchase(jsonb_build_object(
  'supplier_id', (select id from suppliers limit 1), 'invoice_no', 'INV-77', 'currency', 'USD', 'exchange_rate', 1310,
  'lines', jsonb_build_array(jsonb_build_object('item_id', (select id from inventory_items limit 1), 'quantity', 10, 'unit_price', 4.5))));
select pg_temp.expect((select quantity from inventory_items limit 1) = 10, 'purchase increases quantity');
select pg_temp.expect((select last_unit_price from inventory_items limit 1) = 4.5, 'last purchase price updated');
select pg_temp.expect((select count(*) from expenses) = 0, 'assistant cannot see expenses (RLS)');
select stock_usage((select id from inventory_items limit 1), 6, 'جلسات اليوم', (select id from patients limit 1));
select pg_temp.expect((select is_low from inventory_overview limit 1), 'item reaches minimum → low stock');
select pg_temp.expect_error($$select stock_usage((select id from inventory_items limit 1), 50)$$, 'cannot use more than available');
select stock_adjust((select id from inventory_items limit 1), 3, 'جرد شهري: باكيت تالف');
select pg_temp.expect((select balance_after from stock_movement_details where kind = 'adjustment') = 3, 'adjustment balance');
select pg_temp.expect((select count(*) from stock_movements) = 3, 'movement history complete');
select pg_temp.expect_error($$select stock_adjust((select id from inventory_items limit 1), 1, '')$$, 'adjustment requires reason');
select pg_temp.expect((select total_purchases_iqd from supplier_summary limit 1) = 58950, 'supplier purchase total in IQD');
reset role;
select pg_temp.expect_error($$delete from stock_movements$$, 'movements immutable even for superuser');

-- الطبيب يرى المصروف التلقائي
select pg_temp.as_user('doctor@test');
select pg_temp.expect((select count(*) from expense_details where source = 'inventory' and amount = 45 and currency = 'USD' and amount_iqd = 58950) = 1, 'purchase recorded as expense automatically');
reset role;

-- السكرتارية لا ترى المخزون
select pg_temp.as_user('sec@test');
select pg_temp.expect((select count(*) from inventory_items) = 0, 'secretary cannot see inventory');
select pg_temp.expect_error($$select stock_usage((select id from inventory_items limit 1), 1)$$, 'secretary cannot move stock');
reset role;
\echo PHASE5_TESTS_DONE
