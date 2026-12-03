-- DR.AHMED: قائمة الأسعار، خطة العلاج، الحساب التلقائي، ومخطط الأسنان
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

-- مريض جديد بدون خطة دفع
select pg_temp.as_user('sec@test');
insert into patients (full_name, phone, gender) values ('مريض أسنان عام', '07700000999', 'male');
create temp table t_p as select id from patients where full_name = 'مريض أسنان عام';
reset role;
grant select on t_p to authenticated;

-- قائمة الأسعار
select pg_temp.as_user('asst@test');
select pg_temp.expect((select count(*) from price_list) >= 15, 'staff can read the price list');
update price_list set price = 1 where name = 'حشوة ضوئية';
select pg_temp.expect((select price from price_list where name = 'حشوة ضوئية') = 0, 'assistant cannot edit prices');
reset role;
select pg_temp.as_user('sec@test');
update price_list set price = 1 where name = 'حشوة ضوئية';
select pg_temp.expect((select price from price_list where name = 'حشوة ضوئية') = 0, 'secretary cannot edit prices');
reset role;
select pg_temp.as_user('doctor@test');
update price_list set price = 25000 where name = 'حشوة ضوئية';
update price_list set price = 30000 where name = 'تنظيف وتلميع';
update price_list set price = 150000 where name = 'علاج عصب (ضرس)';
select pg_temp.expect((select price from price_list where name = 'حشوة ضوئية') = 25000, 'doctor sets prices');
reset role;

-- خطة العلاج: المساعد يضيف بالسعر الافتراضي، وما يكدر يغيره
select pg_temp.as_user('asst@test');
select add_treatment_item((select id from t_p), (select id from price_list where name = 'حشوة ضوئية'), 16::smallint);
select add_treatment_item((select id from t_p), (select id from price_list where name = 'علاج عصب (ضرس)'), 36::smallint);
select pg_temp.expect((select count(*) from treatment_items where patient_id = (select id from t_p)) = 2, 'assistant adds treatment items');
select pg_temp.expect((select price from treatment_items where tooth = 16 and patient_id = (select id from t_p)) = 25000, 'default price from the price list');
select pg_temp.expect_error($$select add_treatment_item((select id from t_p), (select id from price_list where name = 'تنظيف وتلميع'), null, 1000::bigint)$$, 'assistant cannot set a custom price');
select pg_temp.expect_error($$select update_treatment_item((select id from treatment_items where tooth = 16 and patient_id = (select id from t_p)), 1::bigint)$$, 'assistant cannot change a price');
reset role;

-- الحساب يتحدث وحده
select pg_temp.as_user('sec@test');
select pg_temp.expect((select total_cost from patient_financials where patient_id = (select id from t_p)) = 175000, 'plan total follows the treatment plan');
select record_payment((select id from t_p), 50000, 'cash');
select pg_temp.expect((select remaining from patient_financials where patient_id = (select id from t_p)) = 125000, 'secretary sees remaining');
reset role;

-- الطبيب يعطي خصم، ويضيف إجراء بسعر خاص
select pg_temp.as_user('doctor@test');
select update_treatment_item((select id from treatment_items where tooth = 36 and patient_id = (select id from t_p)), 120000::bigint, 'خصم');
select add_treatment_item((select id from t_p), (select id from price_list where name = 'تنظيف وتلميع'), null, 20000::bigint);
select add_treatment_item((select id from t_p), null, 11::smallint, 0::bigint, null, 'ترميم كسر');
select pg_temp.expect((select total_cost from payment_plans where patient_id = (select id from t_p)) = 165000, 'discount and extra item update the total');
reset role;

-- إنجاز الإجراء يسجل حالة السن على المخطط
select pg_temp.as_user('asst@test');
select set_treatment_item_status((select id from treatment_items where tooth = 16 and patient_id = (select id from t_p)), 'done');
select pg_temp.expect((select status from tooth_events where patient_id = (select id from t_p) and tooth = 16) = 'filling', 'done filling marks tooth 16 on the chart');
select pg_temp.expect((select done_at from treatment_items where tooth = 16 and patient_id = (select id from t_p)) = baghdad_today(), 'done date recorded');
select pg_temp.expect_error($$select set_treatment_item_status((select id from treatment_items where tooth = 16 and patient_id = (select id from t_p)), 'planned')$$, 'assistant cannot undo a done item');
select set_treatment_item_status((select id from treatment_items where name = 'تنظيف وتلميع' and patient_id = (select id from t_p)), 'cancelled');
select pg_temp.expect_error($$select delete_treatment_item((select id from treatment_items where tooth = 36 and patient_id = (select id from t_p)))$$, 'assistant cannot delete items');
reset role;
select pg_temp.as_user('sec@test');
select pg_temp.expect((select total_cost from patient_financials where patient_id = (select id from t_p)) = 145000, 'cancelled item leaves the total');
reset role;

-- الحذف للطبيب، والمجموع ما ينزل تحت المدفوع
select pg_temp.as_user('doctor@test');
select delete_treatment_item((select id from treatment_items where tooth = 36 and patient_id = (select id from t_p)));
select delete_treatment_item((select id from treatment_items where tooth = 16 and patient_id = (select id from t_p)));
select delete_treatment_item((select id from treatment_items where tooth = 11 and patient_id = (select id from t_p)));
select pg_temp.expect((select total_cost from payment_plans where patient_id = (select id from t_p)) = 50000, 'total never drops below what was paid');
-- خطة أقساط يسويها الطبيب ما تنلمس
select set_payment_plan((select id from t_p), 'installments', 300000, baghdad_today(), 50000, 5, 1);
select add_treatment_item((select id from t_p), (select id from price_list where name = 'حشوة ضوئية'), 21::smallint);
select pg_temp.expect((select total_cost from payment_plans where patient_id = (select id from t_p)) = 300000, 'doctor installment plan is left as is');
select pg_temp.expect((select count(*) from unnest(backup_tables()) t where t in ('price_list', 'treatment_items')) = 2, 'backups include the new tables');
reset role;
