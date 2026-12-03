-- =====================================================================
--  المرحلة 5: المخزون الطبي والموردين والتنبيهات
--  الطبيب والمساعد فقط. الكميات تتغير عبر دوال فقط (شراء/استخدام/جرد)،
--  والشراء يُسجل كمصروف تلقائياً.
-- =====================================================================

create type public.stock_move_kind as enum ('purchase', 'usage', 'adjustment');

create table public.inventory_categories (
  id          uuid primary key default gen_random_uuid(),
  name        text not null unique check (length(trim(name)) >= 2),
  sort_order  smallint not null default 100,
  is_active   boolean not null default true
);
insert into public.inventory_categories (name, sort_order) values
  ('براكتات', 1), ('أسلاك', 2), ('مطاطات', 3), ('حلقات (Bands)', 4), ('مواد لصق', 5), ('أدوات استهلاكية', 6), ('أخرى', 99);

create table public.suppliers (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (length(trim(name)) >= 2),
  phone       text check (phone is null or phone ~ '^\+?[0-9]{8,15}$'),
  address     text,
  notes       text,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now()
);

create table public.inventory_items (
  id                   uuid primary key default gen_random_uuid(),
  name                 text not null check (length(trim(name)) >= 2),
  category_id          uuid not null references public.inventory_categories(id),
  variant              text,          -- النوع/المقاس: مثلاً NiTi 0.016 علوي
  brand                text,
  unit                 text not null default 'قطعة',
  quantity             numeric(12,2) not null default 0 check (quantity >= 0),
  min_quantity         numeric(12,2) not null default 0 check (min_quantity >= 0),
  default_supplier_id  uuid references public.suppliers(id),
  last_unit_price      numeric(14,2),
  last_price_currency  public.currency_code,
  image_path           text,
  notes                text,
  is_active            boolean not null default true,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now()
);
create index inventory_items_cat_idx on public.inventory_items (category_id);
create trigger inventory_items_touch before update on public.inventory_items
  for each row execute function public.touch_updated_at();

-- الكمية لا تُعدل مباشرة — فقط عبر دوال الحركة
create or replace function public.guard_item_quantity()
returns trigger language plpgsql as $$
begin
  if new.quantity is distinct from old.quantity and coalesce(current_setting('app.stock_move', true), '') <> 'on' then
    raise exception 'الكمية تتغير فقط عبر حركة مخزون (إدخال/إخراج/جرد)' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger inventory_items_guard_qty before update on public.inventory_items
  for each row execute function public.guard_item_quantity();

create or replace function public.guard_item_insert_qty()
returns trigger language plpgsql as $$
begin
  if new.quantity <> 0 and coalesce(current_setting('app.stock_move', true), '') <> 'on' and auth.uid() is not null then
    raise exception 'المادة الجديدة تبدأ بكمية صفر؛ أضف الكمية عبر إدخال (شراء) أو جرد' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger inventory_items_guard_insert before insert on public.inventory_items
  for each row execute function public.guard_item_insert_qty();

create table public.stock_movements (
  id             uuid primary key default gen_random_uuid(),
  item_id        uuid not null references public.inventory_items(id),
  kind           public.stock_move_kind not null,
  quantity       numeric(12,2) not null check (quantity <> 0),   -- موجب للإدخال، سالب للإخراج
  balance_after  numeric(12,2) not null check (balance_after >= 0),
  unit_price     numeric(14,2),
  currency       public.currency_code,
  exchange_rate  numeric(12,4),
  supplier_id    uuid references public.suppliers(id),
  invoice_no     text,
  invoice_path   text,
  patient_id     uuid references public.patients(id) on delete set null,
  reason         text,
  moved_on       date not null,
  expense_id     uuid references public.expenses(id),
  purchase_ref   uuid,        -- يجمع أسطر نفس فاتورة الشراء
  created_by     uuid not null references public.profiles(id) default auth.uid(),
  created_at     timestamptz not null default now(),
  constraint stock_purchase_fields check (kind <> 'purchase' or (quantity > 0 and unit_price is not null and currency is not null)),
  constraint stock_usage_negative check (kind <> 'usage' or quantity < 0),
  constraint stock_adjust_reason check (kind <> 'adjustment' or coalesce(trim(reason), '') <> '')
);
create index stock_movements_item_idx on public.stock_movements (item_id, created_at desc);
create index stock_movements_supplier_idx on public.stock_movements (supplier_id);

create or replace function public.stock_movements_immutable()
returns trigger language plpgsql as $$
begin raise exception 'حركات المخزون لا تُعدل ولا تُحذف؛ صحح بحركة جرد' using errcode = '42501'; end $$;
create trigger stock_movements_immutable before update or delete on public.stock_movements
  for each row execute function public.stock_movements_immutable();

-- ---------------------------------------------------------------------
-- العروض
-- ---------------------------------------------------------------------
create or replace view public.inventory_overview
with (security_invoker = true) as
select i.*, c.name as category_name, s.name as supplier_name, s.phone as supplier_phone,
       (i.quantity <= i.min_quantity and i.is_active) as is_low,
       (select max(m.created_at) from public.stock_movements m where m.item_id = i.id) as last_movement_at
  from public.inventory_items i
  join public.inventory_categories c on c.id = i.category_id
  left join public.suppliers s on s.id = i.default_supplier_id;

create or replace view public.stock_movement_details
with (security_invoker = true) as
select m.*, i.name as item_name, i.variant as item_variant, i.unit as item_unit,
       s.name as supplier_name, p.full_name as patient_name, pr.full_name as created_by_name
  from public.stock_movements m
  join public.inventory_items i on i.id = m.item_id
  left join public.suppliers s on s.id = m.supplier_id
  left join public.patients p on p.id = m.patient_id
  left join public.profiles pr on pr.id = m.created_by;

create or replace view public.supplier_summary
with (security_invoker = true) as
select s.*,
       coalesce((select sum(m.quantity * m.unit_price * case when m.currency = 'USD' then coalesce(m.exchange_rate, 1) else 1 end)
                   from public.stock_movements m where m.supplier_id = s.id and m.kind = 'purchase'), 0)::bigint as total_purchases_iqd,
       (select count(distinct coalesce(m.purchase_ref, m.id)) from public.stock_movements m where m.supplier_id = s.id and m.kind = 'purchase') as purchases_count,
       (select max(m.moved_on) from public.stock_movements m where m.supplier_id = s.id and m.kind = 'purchase') as last_purchase_on,
       (select count(*) from public.inventory_items i where i.default_supplier_id = s.id and i.is_active) as items_count
  from public.suppliers s;

-- ---------------------------------------------------------------------
-- الدوال
-- ---------------------------------------------------------------------
-- شراء (فاتورة بعدة أسطر) + تسجيل مصروف تلقائي
-- p = {supplier_id, account_id?, invoice_no?, invoice_path?, moved_on?, currency, exchange_rate?, notes?,
--      lines: [{item_id, quantity, unit_price}]}
create or replace function public.stock_purchase(p jsonb)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_ref uuid := gen_random_uuid();
  v_date date := coalesce((p ->> 'moved_on')::date, public.baghdad_today());
  v_currency public.currency_code := coalesce(p ->> 'currency', 'IQD')::public.currency_code;
  v_rate numeric := nullif(p ->> 'exchange_rate', '')::numeric;
  v_account uuid := nullif(p ->> 'account_id', '')::uuid;
  v_acc public.accounts;
  v_total numeric := 0;
  v_expense uuid;
  v_item public.inventory_items;
  v_supplier_name text;
  r jsonb;
  v_qty numeric; v_price numeric;
  v_names text[] := '{}';
begin
  if not public.has_role(array['doctor', 'assistant']::public.staff_role[]) then
    raise exception 'المخزون للطبيب والمساعد فقط' using errcode = '42501';
  end if;
  if v_date > public.baghdad_today() then raise exception 'لا يمكن تسجيل حركة بتاريخ مستقبلي'; end if;
  if v_currency = 'USD' and (v_rate is null or v_rate <= 0) then raise exception 'أدخل سعر صرف الدولار وقت الشراء'; end if;
  if jsonb_array_length(coalesce(p -> 'lines', '[]'::jsonb)) = 0 then raise exception 'أضف مادة واحدة على الأقل'; end if;
  select name into v_supplier_name from public.suppliers where id = (p ->> 'supplier_id')::uuid;
  if v_supplier_name is null then raise exception 'اختر المورد'; end if;

  -- الحساب: يختاره الطبيب، أو الصندوق النقدي حسب العملة افتراضياً
  if v_account is null or not public.is_doctor() then
    select id into v_account from public.accounts
     where kind = case when v_currency = 'USD' then 'cash_usd'::public.account_kind else 'cash_iqd'::public.account_kind end and is_active
     order by sort_order limit 1;
  end if;
  select * into v_acc from public.accounts where id = v_account and is_active;
  if v_acc.id is null then raise exception 'لا يوجد حساب فعال للدفع'; end if;
  if v_acc.currency <> v_currency then raise exception 'عملة الفاتورة لا تطابق عملة الحساب'; end if;

  perform set_config('app.stock_move', 'on', true);
  for r in select * from jsonb_array_elements(p -> 'lines') loop
    v_qty := (r ->> 'quantity')::numeric;
    v_price := (r ->> 'unit_price')::numeric;
    if v_qty is null or v_qty <= 0 or v_price is null or v_price < 0 then raise exception 'كمية أو سعر غير صالح'; end if;
    update public.inventory_items set quantity = quantity + v_qty, last_unit_price = v_price, last_price_currency = v_currency
     where id = (r ->> 'item_id')::uuid and is_active returning * into v_item;
    if v_item.id is null then raise exception 'مادة غير موجودة أو موقوفة'; end if;
    insert into public.stock_movements (item_id, kind, quantity, balance_after, unit_price, currency, exchange_rate, supplier_id,
                                        invoice_no, invoice_path, moved_on, purchase_ref, reason)
    values (v_item.id, 'purchase', v_qty, v_item.quantity, v_price, v_currency, case when v_currency = 'USD' then v_rate end,
            (p ->> 'supplier_id')::uuid, nullif(trim(p ->> 'invoice_no'), ''), nullif(p ->> 'invoice_path', ''), v_date, v_ref,
            nullif(trim(p ->> 'notes'), ''));
    v_total := v_total + v_qty * v_price;
    v_names := v_names || v_item.name;
  end loop;
  perform set_config('app.stock_move', 'off', true);

  -- مشتريات المخزون تُسجل كمصروف تلقائياً (تصنيف: مواد طبية)
  if v_total > 0 then
    insert into public.expenses (amount, currency, exchange_rate, amount_iqd, category_id, description, account_id, spent_on,
                                 source, source_id, receipt_path)
    values (v_total, v_currency, case when v_currency = 'USD' then v_rate end,
            round(v_total * case when v_currency = 'USD' then v_rate else 1 end)::bigint,
            coalesce((select id from public.expense_categories where name = 'مواد طبية'), (select id from public.expense_categories order by sort_order limit 1)),
            left('مشتريات مخزون من ' || v_supplier_name || ': ' || array_to_string(v_names, '، ')
                 || coalesce(' — فاتورة ' || nullif(trim(p ->> 'invoice_no'), ''), ''), 500),
            v_account, v_date, 'inventory', v_ref, null)
    returning id into v_expense;
    update public.stock_movements set expense_id = v_expense where purchase_ref = v_ref;
  end if;
  return v_ref;
exception when others then
  perform set_config('app.stock_move', 'off', true);
  raise;
end $$;

-- السماح بربط المصروف بالحركات رغم منع التعديل (تحديث داخلي فقط لعمود expense_id)
create or replace function public.stock_movements_immutable()
returns trigger language plpgsql as $$
begin
  if tg_op = 'UPDATE' and old.expense_id is null and new.expense_id is not null
     and (to_jsonb(new) - 'expense_id') = (to_jsonb(old) - 'expense_id') then
    return new;
  end if;
  raise exception 'حركات المخزون لا تُعدل ولا تُحذف؛ صحح بحركة جرد' using errcode = '42501';
end $$;

create or replace function public.stock_usage(p_item_id uuid, p_quantity numeric, p_reason text default null,
                                              p_patient_id uuid default null, p_moved_on date default null)
returns public.stock_movements
language plpgsql security definer set search_path = public
as $$
declare v_item public.inventory_items; v_row public.stock_movements;
begin
  if not public.has_role(array['doctor', 'assistant']::public.staff_role[]) then
    raise exception 'المخزون للطبيب والمساعد فقط' using errcode = '42501';
  end if;
  if p_quantity is null or p_quantity <= 0 then raise exception 'الكمية يجب أن تكون أكبر من صفر'; end if;
  if coalesce(p_moved_on, public.baghdad_today()) > public.baghdad_today() then raise exception 'لا يمكن تسجيل حركة بتاريخ مستقبلي'; end if;
  select * into v_item from public.inventory_items where id = p_item_id for update;
  if v_item.id is null then raise exception 'المادة غير موجودة'; end if;
  if v_item.quantity < p_quantity then
    raise exception 'الكمية المتوفرة (%) أقل من المطلوب', v_item.quantity;
  end if;
  perform set_config('app.stock_move', 'on', true);
  update public.inventory_items set quantity = quantity - p_quantity where id = p_item_id returning * into v_item;
  perform set_config('app.stock_move', 'off', true);
  insert into public.stock_movements (item_id, kind, quantity, balance_after, patient_id, reason, moved_on)
  values (p_item_id, 'usage', -p_quantity, v_item.quantity, p_patient_id, nullif(trim(p_reason), ''), coalesce(p_moved_on, public.baghdad_today()))
  returning * into v_row;
  return v_row;
end $$;

create or replace function public.stock_adjust(p_item_id uuid, p_new_quantity numeric, p_reason text)
returns public.stock_movements
language plpgsql security definer set search_path = public
as $$
declare v_item public.inventory_items; v_row public.stock_movements; v_delta numeric;
begin
  if not public.has_role(array['doctor', 'assistant']::public.staff_role[]) then
    raise exception 'المخزون للطبيب والمساعد فقط' using errcode = '42501';
  end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'اكتب سبب تسوية الجرد'; end if;
  if p_new_quantity is null or p_new_quantity < 0 then raise exception 'كمية غير صالحة'; end if;
  select * into v_item from public.inventory_items where id = p_item_id for update;
  if v_item.id is null then raise exception 'المادة غير موجودة'; end if;
  v_delta := p_new_quantity - v_item.quantity;
  if v_delta = 0 then raise exception 'الكمية المعدودة مطابقة للنظام، لا حاجة للتسوية'; end if;
  perform set_config('app.stock_move', 'on', true);
  update public.inventory_items set quantity = p_new_quantity where id = p_item_id returning * into v_item;
  perform set_config('app.stock_move', 'off', true);
  insert into public.stock_movements (item_id, kind, quantity, balance_after, reason, moved_on)
  values (p_item_id, 'adjustment', v_delta, v_item.quantity, trim(p_reason), public.baghdad_today())
  returning * into v_row;
  return v_row;
end $$;

-- ---------------------------------------------------------------------
-- سجل النشاط + RLS
-- ---------------------------------------------------------------------
create trigger audit_inventory_categories after insert or update or delete on public.inventory_categories for each row execute function public.audit_trigger();
create trigger audit_suppliers after insert or update or delete on public.suppliers for each row execute function public.audit_trigger();
create trigger audit_inventory_items after insert or update or delete on public.inventory_items for each row execute function public.audit_trigger();
create trigger audit_stock_movements after insert on public.stock_movements for each row execute function public.audit_trigger();

alter table public.inventory_categories enable row level security;
alter table public.suppliers enable row level security;
alter table public.inventory_items enable row level security;
alter table public.stock_movements enable row level security;

create policy inv_categories_all on public.inventory_categories for all to authenticated
  using ((select public.has_role(array['doctor', 'assistant']::public.staff_role[])))
  with check ((select public.has_role(array['doctor', 'assistant']::public.staff_role[])));
create policy suppliers_all on public.suppliers for all to authenticated
  using ((select public.has_role(array['doctor', 'assistant']::public.staff_role[])))
  with check ((select public.has_role(array['doctor', 'assistant']::public.staff_role[])));
create policy items_select on public.inventory_items for select to authenticated
  using ((select public.has_role(array['doctor', 'assistant']::public.staff_role[])));
create policy items_insert on public.inventory_items for insert to authenticated
  with check ((select public.has_role(array['doctor', 'assistant']::public.staff_role[])));
create policy items_update on public.inventory_items for update to authenticated
  using ((select public.has_role(array['doctor', 'assistant']::public.staff_role[])))
  with check ((select public.has_role(array['doctor', 'assistant']::public.staff_role[])));
create policy movements_select on public.stock_movements for select to authenticated
  using ((select public.has_role(array['doctor', 'assistant']::public.staff_role[])));

revoke delete, truncate on public.inventory_items, public.suppliers, public.inventory_categories from authenticated;
revoke insert, update, delete, truncate on public.stock_movements from authenticated;
revoke all on public.inventory_categories, public.suppliers, public.inventory_items, public.stock_movements from anon;
grant select on public.inventory_overview, public.stock_movement_details, public.supplier_summary to authenticated;
revoke execute on function public.stock_purchase(jsonb), public.stock_usage(uuid, numeric, text, uuid, date),
  public.stock_adjust(uuid, numeric, text) from public, anon;
grant execute on function public.stock_purchase(jsonb), public.stock_usage(uuid, numeric, text, uuid, date),
  public.stock_adjust(uuid, numeric, text) to authenticated;

-- صور المواد وفواتير الشراء: حاوية خاصة
do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('inventory', 'inventory', false, 10 * 1024 * 1024, array['image/jpeg'])
    on conflict (id) do update set public = false;
    execute $p$
      create policy inventory_files_rw on storage.objects for all to authenticated
        using (bucket_id = 'inventory' and (select public.has_role(array['doctor', 'assistant']::public.staff_role[])))
        with check (bucket_id = 'inventory' and (select public.has_role(array['doctor', 'assistant']::public.staff_role[])))
    $p$;
  end if;
end $$;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.inventory_items, public.stock_movements;
  end if;
end $$;
