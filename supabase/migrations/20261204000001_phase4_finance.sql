-- =====================================================================
--  المرحلة 4: النظام المالي — الحسابات، المصروفات، التحويلات،
--  الصندوق اليومي والإغلاق، والتقارير.
--  كل العمليات المالية عبر دوال داخل Transaction، والأيام المغلقة مقفلة.
--  الطبيب فقط، عدا تسجيل المصروف (السكرتارية تسجل وترى مصروفاتها فقط).
-- =====================================================================

-- ---------------------------------------------------------------------
-- تصنيفات المصروفات
-- ---------------------------------------------------------------------
create table public.expense_categories (
  id          uuid primary key default gen_random_uuid(),
  name        text not null unique check (length(trim(name)) >= 2),
  is_active   boolean not null default true,
  sort_order  smallint not null default 100,
  created_at  timestamptz not null default now()
);
insert into public.expense_categories (name, sort_order) values
  ('إيجار', 1), ('مواد طبية', 2), ('كهرباء ومولدة', 3), ('صيانة', 4), ('رواتب', 5), ('أخرى', 99);

-- ---------------------------------------------------------------------
-- المصروفات
-- ---------------------------------------------------------------------
create table public.expenses (
  id             uuid primary key default gen_random_uuid(),
  amount         numeric(16,2) not null check (amount > 0),
  currency       public.currency_code not null,
  exchange_rate  numeric(12,4) check (exchange_rate is null or exchange_rate > 0), -- دينار لكل دولار
  amount_iqd     bigint not null check (amount_iqd > 0),                           -- للتقارير
  category_id    uuid not null references public.expense_categories(id),
  description    text not null check (length(trim(description)) >= 2),
  account_id     uuid not null references public.accounts(id),
  spent_on       date not null,
  receipt_path   text,                                   -- صورة الفاتورة (اختياري)
  source         text not null default 'manual' check (source in ('manual', 'inventory')),
  source_id      uuid,
  status         public.payment_status not null default 'active',
  cancel_reason  text,
  cancelled_by   uuid references public.profiles(id),
  cancelled_at   timestamptz,
  created_by     uuid not null references public.profiles(id) default auth.uid(),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  constraint expenses_rate_for_usd check (currency = 'IQD' or exchange_rate is not null),
  constraint expenses_cancel_consistency check (
    (status = 'active' and cancelled_at is null) or
    (status = 'cancelled' and cancelled_at is not null and coalesce(trim(cancel_reason), '') <> ''))
);
create index expenses_spent_on_idx on public.expenses (spent_on);
create index expenses_created_by_idx on public.expenses (created_by, spent_on desc);
create trigger expenses_touch before update on public.expenses
  for each row execute function public.touch_updated_at();

create or replace function public.expenses_no_delete()
returns trigger language plpgsql as $$
begin raise exception 'لا يمكن حذف المصروفات، استخدم الإلغاء مع ذكر السبب' using errcode = '42501'; end $$;
create trigger expenses_no_delete before delete on public.expenses
  for each row execute function public.expenses_no_delete();

-- ---------------------------------------------------------------------
-- التحويلات بين الحسابات (إيداع نقد بالبنك، تصريف دولار...)
-- ---------------------------------------------------------------------
create table public.account_transfers (
  id             uuid primary key default gen_random_uuid(),
  from_account   uuid not null references public.accounts(id),
  to_account     uuid not null references public.accounts(id),
  amount_from    numeric(16,2) not null check (amount_from > 0),
  amount_to      numeric(16,2) not null check (amount_to > 0),
  exchange_rate  numeric(12,4),
  transfer_on    date not null,
  notes          text,
  status         public.payment_status not null default 'active',
  cancel_reason  text,
  cancelled_by   uuid references public.profiles(id),
  cancelled_at   timestamptz,
  created_by     uuid not null references public.profiles(id) default auth.uid(),
  created_at     timestamptz not null default now(),
  constraint transfers_distinct check (from_account <> to_account)
);
create index transfers_on_idx on public.account_transfers (transfer_on);
create trigger transfers_no_delete before delete on public.account_transfers
  for each row execute function public.expenses_no_delete();

-- ---------------------------------------------------------------------
-- الصندوق اليومي: الإغلاقات
-- ---------------------------------------------------------------------
create table public.day_closings (
  id             uuid primary key default gen_random_uuid(),
  closing_date   date not null unique,
  status         text not null default 'closed' check (status in ('closed', 'reopened')),
  notes          text,
  closed_by      uuid not null references public.profiles(id) default auth.uid(),
  closed_at      timestamptz not null default now(),
  reopened_by    uuid references public.profiles(id),
  reopened_at    timestamptz,
  reopen_reason  text
);

create table public.day_closing_lines (
  closing_id     uuid not null references public.day_closings(id) on delete cascade,
  account_id     uuid not null references public.accounts(id),
  opening        numeric(16,2) not null,
  receipts       numeric(16,2) not null,
  expenses       numeric(16,2) not null,
  transfers_in   numeric(16,2) not null,
  transfers_out  numeric(16,2) not null,
  expected       numeric(16,2) not null,
  actual         numeric(16,2) not null,
  difference     numeric(16,2) not null,
  reason         text,
  primary key (closing_id, account_id),
  constraint closing_reason_required check (difference = 0 or coalesce(trim(reason), '') <> '')
);

-- ---------------------------------------------------------------------
-- قفل الأيام المغلقة: أي إضافة/تعديل بتاريخ يوم مغلق مرفوض
-- ---------------------------------------------------------------------
create or replace function public.is_day_closed(p_date date)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.day_closings where closing_date = p_date and status = 'closed')
$$;

create or replace function public.guard_closed_day()
returns trigger language plpgsql as $$
declare
  v_col text := case tg_table_name when 'payments' then 'paid_on' when 'expenses' then 'spent_on' else 'transfer_on' end;
  v_new date := (to_jsonb(new) ->> v_col)::date;
  v_old date;
begin
  if tg_op = 'UPDATE' then
    v_old := (to_jsonb(old) ->> v_col)::date;
    if public.is_day_closed(v_old) then
      raise exception 'يوم % مغلق، يجب فتحه من الطبيب أولاً لتعديل عملياته', v_old using errcode = '42501';
    end if;
  end if;
  if public.is_day_closed(v_new) then
    raise exception 'يوم % مغلق، يجب فتحه من الطبيب أولاً', v_new using errcode = '42501';
  end if;
  return new;
end $$;

create trigger payments_closed_day before insert or update on public.payments
  for each row execute function public.guard_closed_day();
create trigger expenses_closed_day before insert or update on public.expenses
  for each row execute function public.guard_closed_day();
create trigger transfers_closed_day before insert or update on public.account_transfers
  for each row execute function public.guard_closed_day();

-- ---------------------------------------------------------------------
-- حركات الحسابات: كل الحركات في عرض واحد (المصدر الوحيد للأرصدة)
-- ---------------------------------------------------------------------
create or replace view public.account_movements
with (security_invoker = true) as
  select p.account_id, p.paid_on as on_date, 'receipt'::text as kind, p.amount::numeric as amount, p.id as ref_id
    from public.payments p where p.status = 'active'
  union all
  select e.account_id, e.spent_on, 'expense', -e.amount, e.id
    from public.expenses e where e.status = 'active'
  union all
  select t.to_account, t.transfer_on, 'transfer_in', t.amount_to, t.id
    from public.account_transfers t where t.status = 'active'
  union all
  select t.from_account, t.transfer_on, 'transfer_out', -t.amount_from, t.id
    from public.account_transfers t where t.status = 'active'
  union all
  -- فروقات الإغلاق (زيادة/عجز) تُعدّل الرصيد ليطابق المعدود فعلياً
  select l.account_id, c.closing_date, 'closing_diff', l.difference, c.id
    from public.day_closing_lines l join public.day_closings c on c.id = l.closing_id
   where c.status = 'closed' and l.difference <> 0;

-- ملخص يوم لكل حساب: الافتتاحي (نهاية اليوم السابق) + حركات اليوم
create or replace function public.day_summary(p_date date)
returns table (
  account_id uuid, account_name text, kind public.account_kind, currency public.currency_code, is_active boolean,
  opening numeric, receipts numeric, expenses numeric, transfers_in numeric, transfers_out numeric,
  expected numeric, closing_actual numeric, closing_difference numeric, closing_reason text)
language plpgsql stable security definer set search_path = public
as $$
begin
  if not public.is_doctor() then raise exception 'الصندوق للطبيب فقط' using errcode = '42501'; end if;
  return query
  select x.id, x.name, x.kind, x.currency, x.is_active,
         x.opening, x.receipts, x.expenses, x.transfers_in, x.transfers_out,
         x.opening + x.receipts - x.expenses + x.transfers_in - x.transfers_out,
         x.actual, x.difference, x.reason
    from (
      select a.id, a.name, a.kind, a.currency, a.is_active, a.sort_order,
             a.opening_balance
               + coalesce((select sum(m.amount) from public.account_movements m
                            where m.account_id = a.id and m.on_date < p_date and m.on_date >= a.opening_date), 0) as opening,
             coalesce((select sum(m.amount) from public.account_movements m where m.account_id = a.id and m.on_date = p_date and m.kind = 'receipt'), 0) as receipts,
             coalesce((select -sum(m.amount) from public.account_movements m where m.account_id = a.id and m.on_date = p_date and m.kind = 'expense'), 0) as expenses,
             coalesce((select sum(m.amount) from public.account_movements m where m.account_id = a.id and m.on_date = p_date and m.kind = 'transfer_in'), 0) as transfers_in,
             coalesce((select -sum(m.amount) from public.account_movements m where m.account_id = a.id and m.on_date = p_date and m.kind = 'transfer_out'), 0) as transfers_out,
             l.actual, l.difference, l.reason
        from public.accounts a
        left join public.day_closings c on c.closing_date = p_date and c.status = 'closed'
        left join public.day_closing_lines l on l.closing_id = c.id and l.account_id = a.id
       where a.opening_date <= p_date
    ) x
   order by x.sort_order, x.name;
end $$;

-- الرصيد الحالي لكل حساب
create or replace function public.account_balances()
returns table (account_id uuid, account_name text, kind public.account_kind, currency public.currency_code,
               is_active boolean, balance numeric, balance_iqd_estimate numeric)
language plpgsql stable security definer set search_path = public
as $$
declare v_rate numeric;
begin
  if not public.is_doctor() then raise exception 'الأرصدة للطبيب فقط' using errcode = '42501'; end if;
  v_rate := coalesce((select (value ->> 'usd_rate')::numeric from public.app_settings where key = 'finance'), 1310);
  return query
  select a.id, a.name, a.kind, a.currency, a.is_active,
         a.opening_balance + coalesce((select sum(m.amount) from public.account_movements m
                                        where m.account_id = a.id and m.on_date >= a.opening_date), 0),
         (a.opening_balance + coalesce((select sum(m.amount) from public.account_movements m
                                         where m.account_id = a.id and m.on_date >= a.opening_date), 0))
           * case when a.currency = 'USD' then v_rate else 1 end
    from public.accounts a
   order by a.sort_order, a.name;
end $$;

insert into public.app_settings (key, value) values ('finance', jsonb_build_object('usd_rate', 1310, 'close_reminder_time', '22:00'))
on conflict (key) do nothing;

-- ---------------------------------------------------------------------
-- دوال العمليات
-- ---------------------------------------------------------------------
-- قائمة الحسابات بدون أرصدة (للسكرتارية عند تسجيل مصروف)
create or replace function public.list_accounts_basic()
returns table (id uuid, name text, currency public.currency_code, kind public.account_kind)
language sql stable security definer set search_path = public as $$
  select a.id, a.name, a.currency, a.kind from public.accounts a
   where a.is_active and public.has_role(array['doctor', 'secretary']::public.staff_role[])
   order by a.sort_order, a.name
$$;

create or replace function public.record_expense(
  p_amount numeric, p_account_id uuid, p_category_id uuid, p_description text,
  p_spent_on date default null, p_exchange_rate numeric default null, p_receipt_path text default null)
returns public.expenses
language plpgsql security definer set search_path = public
as $$
declare v_acc public.accounts; v_row public.expenses; v_date date := coalesce(p_spent_on, public.baghdad_today());
begin
  if not public.has_role(array['doctor', 'secretary']::public.staff_role[]) then
    raise exception 'ليس لديك صلاحية تسجيل المصروفات' using errcode = '42501';
  end if;
  if v_date > public.baghdad_today() then raise exception 'لا يمكن تسجيل مصروف بتاريخ مستقبلي'; end if;
  select * into v_acc from public.accounts where id = p_account_id and is_active;
  if v_acc.id is null then raise exception 'الحساب غير موجود أو موقوف'; end if;
  if v_acc.currency = 'USD' and (p_exchange_rate is null or p_exchange_rate <= 0) then
    raise exception 'أدخل سعر صرف الدولار وقت العملية';
  end if;
  if p_receipt_path is not null and p_receipt_path !~ '^expenses/[0-9a-f-]+\.jpg$' then
    raise exception 'مسار صورة الفاتورة غير صالح';
  end if;
  insert into public.expenses (amount, currency, exchange_rate, amount_iqd, category_id, description, account_id,
                               spent_on, receipt_path)
  values (p_amount, v_acc.currency, case when v_acc.currency = 'USD' then p_exchange_rate end,
          round(p_amount * case when v_acc.currency = 'USD' then p_exchange_rate else 1 end)::bigint,
          p_category_id, trim(p_description), p_account_id, v_date, p_receipt_path)
  returning * into v_row;
  return v_row;
end $$;

-- تعديل مصروف (الطبيب فقط) — مسجل بسجل النشاط بالقيم قبل وبعد
create or replace function public.update_expense(
  p_id uuid, p_amount numeric, p_category_id uuid, p_description text, p_spent_on date, p_exchange_rate numeric default null)
returns public.expenses
language plpgsql security definer set search_path = public
as $$
declare v_row public.expenses;
begin
  if not public.is_doctor() then raise exception 'تعديل المصروفات للطبيب فقط' using errcode = '42501'; end if;
  update public.expenses e set
    amount = p_amount, category_id = p_category_id, description = trim(p_description), spent_on = p_spent_on,
    exchange_rate = case when e.currency = 'USD' then coalesce(p_exchange_rate, e.exchange_rate) end,
    amount_iqd = round(p_amount * case when e.currency = 'USD' then coalesce(p_exchange_rate, e.exchange_rate) else 1 end)::bigint
  where id = p_id and status = 'active' and source = 'manual'
  returning * into v_row;
  if v_row.id is null then raise exception 'المصروف غير موجود أو ملغى أو مرتبط بالمخزون'; end if;
  return v_row;
end $$;

create or replace function public.cancel_expense(p_id uuid, p_reason text)
returns public.expenses
language plpgsql security definer set search_path = public
as $$
declare v_row public.expenses;
begin
  if not public.is_doctor() then raise exception 'إلغاء المصروفات للطبيب فقط' using errcode = '42501'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'يجب ذكر سبب الإلغاء'; end if;
  update public.expenses set status = 'cancelled', cancel_reason = trim(p_reason), cancelled_by = auth.uid(), cancelled_at = now()
   where id = p_id and status = 'active' returning * into v_row;
  if v_row.id is null then raise exception 'المصروف غير موجود أو ملغى مسبقاً'; end if;
  return v_row;
end $$;

create or replace function public.create_transfer(
  p_from uuid, p_to uuid, p_amount_from numeric, p_transfer_on date default null,
  p_exchange_rate numeric default null, p_notes text default null)
returns public.account_transfers
language plpgsql security definer set search_path = public
as $$
declare a public.accounts; b public.accounts; v_to numeric; v_row public.account_transfers;
begin
  if not public.is_doctor() then raise exception 'التحويلات للطبيب فقط' using errcode = '42501'; end if;
  select * into a from public.accounts where id = p_from and is_active;
  select * into b from public.accounts where id = p_to and is_active;
  if a.id is null or b.id is null then raise exception 'الحساب غير موجود أو موقوف'; end if;
  if a.currency = b.currency then
    v_to := p_amount_from;
  else
    if p_exchange_rate is null or p_exchange_rate <= 0 then raise exception 'أدخل سعر الصرف'; end if;
    v_to := case when a.currency = 'USD' then round(p_amount_from * p_exchange_rate) else round(p_amount_from / p_exchange_rate, 2) end;
  end if;
  insert into public.account_transfers (from_account, to_account, amount_from, amount_to, exchange_rate, transfer_on, notes)
  values (p_from, p_to, p_amount_from, v_to, case when a.currency <> b.currency then p_exchange_rate end,
          coalesce(p_transfer_on, public.baghdad_today()), nullif(trim(p_notes), ''))
  returning * into v_row;
  return v_row;
end $$;

create or replace function public.cancel_transfer(p_id uuid, p_reason text)
returns public.account_transfers
language plpgsql security definer set search_path = public
as $$
declare v_row public.account_transfers;
begin
  if not public.is_doctor() then raise exception 'للطبيب فقط' using errcode = '42501'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'يجب ذكر سبب الإلغاء'; end if;
  update public.account_transfers set status = 'cancelled', cancel_reason = trim(p_reason), cancelled_by = auth.uid(), cancelled_at = now()
   where id = p_id and status = 'active' returning * into v_row;
  if v_row.id is null then raise exception 'التحويل غير موجود أو ملغى مسبقاً'; end if;
  return v_row;
end $$;

-- إغلاق الصندوق: p_lines = [{account_id, actual, reason}] — الحسابات غير المرسلة تُغلق على المتوقع
create or replace function public.close_day(p_date date, p_lines jsonb default '[]'::jsonb, p_notes text default null)
returns public.day_closings
language plpgsql security definer set search_path = public
as $$
declare v_closing public.day_closings; r record; v_line jsonb; v_actual numeric; v_reason text; v_expected numeric;
begin
  if not public.is_doctor() then raise exception 'إغلاق الصندوق للطبيب فقط' using errcode = '42501'; end if;
  if p_date > public.baghdad_today() then raise exception 'لا يمكن إغلاق يوم مستقبلي'; end if;
  if public.is_day_closed(p_date) then raise exception 'هذا اليوم مغلق مسبقاً'; end if;
  if exists (select 1 from public.day_closings where closing_date > p_date and status = 'closed') then
    raise exception 'يوجد يوم لاحق مغلق؛ الإغلاق يجب أن يكون بالتسلسل';
  end if;
  -- قفل لمنع إغلاقين متزامنين
  perform pg_advisory_xact_lock(hashtext('day_close'));

  delete from public.day_closings where closing_date = p_date and status = 'reopened';
  insert into public.day_closings (closing_date, notes) values (p_date, nullif(trim(p_notes), '')) returning * into v_closing;

  for r in select * from public.day_summary(p_date) loop
    v_expected := r.opening + r.receipts - r.expenses + r.transfers_in - r.transfers_out;
    select x into v_line from jsonb_array_elements(p_lines) x where (x ->> 'account_id')::uuid = r.account_id;
    v_actual := coalesce((v_line ->> 'actual')::numeric, v_expected);
    v_reason := nullif(trim(v_line ->> 'reason'), '');
    if v_actual <> v_expected and v_reason is null then
      raise exception 'يوجد فرق في حساب "%" (% ) — اكتب سبب الفرق', r.account_name, v_actual - v_expected;
    end if;
    insert into public.day_closing_lines (closing_id, account_id, opening, receipts, expenses, transfers_in, transfers_out,
                                          expected, actual, difference, reason)
    values (v_closing.id, r.account_id, r.opening, r.receipts, r.expenses, r.transfers_in, r.transfers_out,
            v_expected, v_actual, v_actual - v_expected, v_reason);
  end loop;
  return v_closing;
end $$;

-- فتح يوم مغلق (آخر يوم مغلق فقط حتى لا تختل الأرصدة الافتتاحية اللاحقة)
create or replace function public.reopen_day(p_date date, p_reason text)
returns public.day_closings
language plpgsql security definer set search_path = public
as $$
declare v_row public.day_closings;
begin
  if not public.is_doctor() then raise exception 'فتح اليوم للطبيب فقط' using errcode = '42501'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'يجب ذكر سبب فتح اليوم'; end if;
  if exists (select 1 from public.day_closings where closing_date > p_date and status = 'closed') then
    raise exception 'يمكن فتح آخر يوم مغلق فقط';
  end if;
  update public.day_closings set status = 'reopened', reopened_by = auth.uid(), reopened_at = now(), reopen_reason = trim(p_reason)
   where closing_date = p_date and status = 'closed' returning * into v_row;
  if v_row.id is null then raise exception 'هذا اليوم غير مغلق'; end if;
  return v_row;
end $$;

-- ---------------------------------------------------------------------
-- التقارير المالية (بالدينار؛ الدولار محوّل بسعر الصرف وقت العملية)
-- ---------------------------------------------------------------------
create or replace function public.finance_report(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare v jsonb;
begin
  if not public.is_doctor() then raise exception 'التقارير المالية للطبيب فقط' using errcode = '42501'; end if;
  select jsonb_build_object(
    'from', p_from, 'to', p_to,
    'receipts', coalesce((select sum(amount) from public.payments where status = 'active' and paid_on between p_from and p_to), 0),
    'receipts_count', (select count(*) from public.payments where status = 'active' and paid_on between p_from and p_to),
    'expenses', coalesce((select sum(amount_iqd) from public.expenses where status = 'active' and spent_on between p_from and p_to), 0),
    'expenses_count', (select count(*) from public.expenses where status = 'active' and spent_on between p_from and p_to),
    'by_category', coalesce((select jsonb_agg(x order by x.total desc) from (
        select c.name, sum(e.amount_iqd) as total from public.expenses e join public.expense_categories c on c.id = e.category_id
         where e.status = 'active' and e.spent_on between p_from and p_to group by c.name) x), '[]'::jsonb),
    'by_method', coalesce((select jsonb_agg(x order by x.total desc) from (
        select method, sum(amount) as total, count(*) as count from public.payments
         where status = 'active' and paid_on between p_from and p_to group by method) x), '[]'::jsonb),
    -- آخر 12 شهراً حتى نهاية الفترة مع نفس الأشهر من السنة السابقة
    'monthly', (select jsonb_agg(jsonb_build_object(
        'month', to_char(m, 'YYYY-MM'),
        'receipts', coalesce((select sum(amount) from public.payments where status = 'active' and date_trunc('month', paid_on) = m), 0),
        'expenses', coalesce((select sum(amount_iqd) from public.expenses where status = 'active' and date_trunc('month', spent_on) = m), 0),
        'receipts_prev_year', coalesce((select sum(amount) from public.payments where status = 'active'
                                         and date_trunc('month', paid_on) = m - interval '1 year'), 0)
      ) order by m)
      from generate_series(date_trunc('month', p_to::timestamp) - interval '11 months', date_trunc('month', p_to::timestamp), interval '1 month') m),
    'debts_total', coalesce((select sum(remaining) from public.patient_financials), 0),
    'overdue_total', coalesce((select sum(overdue_amount) from public.patient_financials), 0),
    'overdue_patients', (select count(*) from public.patient_financials where payment_state = 'overdue'),
    'closing_differences', coalesce((select sum(l.difference) from public.day_closing_lines l join public.day_closings c on c.id = l.closing_id
                                      where c.status = 'closed' and c.closing_date between p_from and p_to), 0)
  ) into v;
  return v;
end $$;

-- ---------------------------------------------------------------------
-- العروض
-- ---------------------------------------------------------------------
create or replace view public.expense_details
with (security_invoker = true) as
select e.*, c.name as category_name, a.name as account_name, pr.full_name as created_by_name,
       pr.role as created_by_role, cb.full_name as cancelled_by_name
  from public.expenses e
  join public.expense_categories c on c.id = e.category_id
  left join public.accounts a on a.id = e.account_id
  left join public.profiles pr on pr.id = e.created_by
  left join public.profiles cb on cb.id = e.cancelled_by;

create or replace view public.transfer_details
with (security_invoker = true) as
select t.*, fa.name as from_name, fa.currency as from_currency, ta.name as to_name, ta.currency as to_currency,
       pr.full_name as created_by_name
  from public.account_transfers t
  join public.accounts fa on fa.id = t.from_account
  join public.accounts ta on ta.id = t.to_account
  left join public.profiles pr on pr.id = t.created_by;

create or replace view public.closing_details
with (security_invoker = true) as
select c.*, pr.full_name as closed_by_name, ro.full_name as reopened_by_name,
       (select sum(l.difference) from public.day_closing_lines l where l.closing_id = c.id) as total_difference,
       (select count(*) from public.day_closing_lines l where l.closing_id = c.id and l.difference <> 0) as accounts_with_difference
  from public.day_closings c
  left join public.profiles pr on pr.id = c.closed_by
  left join public.profiles ro on ro.id = c.reopened_by;

-- ---------------------------------------------------------------------
-- سجل النشاط + RLS
-- ---------------------------------------------------------------------
create trigger audit_expense_categories after insert or update or delete on public.expense_categories for each row execute function public.audit_trigger();
create trigger audit_expenses after insert or update or delete on public.expenses for each row execute function public.audit_trigger();
create trigger audit_transfers after insert or update or delete on public.account_transfers for each row execute function public.audit_trigger();
create trigger audit_day_closings after insert or update or delete on public.day_closings for each row execute function public.audit_trigger();

alter table public.expense_categories enable row level security;
alter table public.expenses enable row level security;
alter table public.account_transfers enable row level security;
alter table public.day_closings enable row level security;
alter table public.day_closing_lines enable row level security;

create policy categories_select on public.expense_categories for select to authenticated
  using ((select public.has_role(array['doctor', 'secretary']::public.staff_role[])));
create policy categories_write on public.expense_categories for all to authenticated
  using ((select public.is_doctor())) with check ((select public.is_doctor()));

-- السكرتارية ترى مصروفاتها هي فقط
create policy expenses_select on public.expenses for select to authenticated
  using ((select public.is_doctor()) or (created_by = auth.uid() and (select public.has_role(array['secretary']::public.staff_role[]))));

create policy transfers_select on public.account_transfers for select to authenticated using ((select public.is_doctor()));
create policy closings_select on public.day_closings for select to authenticated using ((select public.is_doctor()));
create policy closing_lines_select on public.day_closing_lines for select to authenticated using ((select public.is_doctor()));

revoke insert, update, delete, truncate on public.expenses, public.account_transfers, public.day_closings, public.day_closing_lines from authenticated;
revoke all on public.expense_categories, public.expenses, public.account_transfers, public.day_closings, public.day_closing_lines from anon;
grant select on public.expense_details, public.transfer_details, public.closing_details, public.account_movements to authenticated;
revoke execute on function public.day_summary(date), public.account_balances(), public.list_accounts_basic(),
  public.record_expense(numeric, uuid, uuid, text, date, numeric, text), public.update_expense(uuid, numeric, uuid, text, date, numeric),
  public.cancel_expense(uuid, text), public.create_transfer(uuid, uuid, numeric, date, numeric, text), public.cancel_transfer(uuid, text),
  public.close_day(date, jsonb, text), public.reopen_day(date, text), public.finance_report(date, date), public.is_day_closed(date)
  from public, anon;
grant execute on function public.day_summary(date), public.account_balances(), public.list_accounts_basic(),
  public.record_expense(numeric, uuid, uuid, text, date, numeric, text), public.update_expense(uuid, numeric, uuid, text, date, numeric),
  public.cancel_expense(uuid, text), public.create_transfer(uuid, uuid, numeric, date, numeric, text), public.cancel_transfer(uuid, text),
  public.close_day(date, jsonb, text), public.reopen_day(date, text), public.finance_report(date, date), public.is_day_closed(date)
  to authenticated;

-- ---------------------------------------------------------------------
-- صور الفواتير: حاوية خاصة
-- ---------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('finance-docs', 'finance-docs', false, 10 * 1024 * 1024, array['image/jpeg'])
    on conflict (id) do update set public = false;
    execute $p$
      create policy finance_docs_upload on storage.objects for insert to authenticated
        with check (bucket_id = 'finance-docs' and (storage.foldername(name))[1] = 'expenses'
                    and (select public.has_role(array['doctor', 'secretary']::public.staff_role[])))
    $p$;
    execute $p$
      create policy finance_docs_read on storage.objects for select to authenticated
        using (bucket_id = 'finance-docs' and (
          (select public.is_doctor())
          or exists (select 1 from public.expenses e where e.receipt_path = name and e.created_by = auth.uid())
          or (owner = auth.uid() and (select public.has_role(array['secretary']::public.staff_role[])))))
    $p$;
  end if;
end $$;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.expenses, public.account_transfers, public.day_closings;
  end if;
end $$;
