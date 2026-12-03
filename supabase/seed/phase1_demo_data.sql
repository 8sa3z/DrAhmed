-- =====================================================================
-- بيانات تجريبية للمرحلة 1: 10 مرضى بمراحل مختلفة، خطط دفع، دفعات لشهر كامل، ومواعيد.
-- يتطلب وجود حسابات الكادر أولاً (scripts/bootstrap_users.mjs).
-- تشغيل: psql "$DATABASE_URL" -f supabase/seed/phase1_demo_data.sql
-- بيانات وهمية بالكامل — لا تمثل مرضى حقيقيين.
-- =====================================================================
do $$
declare
  v_doctor uuid := (select id from public.profiles where role = 'doctor' order by created_at limit 1);
  v_sec    uuid := (select id from public.profiles where role = 'secretary' order by created_at limit 1);
  v_today  date := public.baghdad_today();
  v_pid    uuid;
  r        record;
  v_day    date;
  v_slot   int := 0;
  i        int;
begin
  if v_doctor is null or v_sec is null then
    raise exception 'أنشئ حسابات الكادر أولاً عبر scripts/bootstrap_users.mjs';
  end if;
  if exists (select 1 from public.patients) then
    raise notice 'يوجد مرضى مسبقاً — تم تخطي البيانات التجريبية';
    return;
  end if;

  for r in
    select * from (values
      -- الاسم، سنة الميلاد، الجنس، الهاتف، ولي الأمر، العنوان، ملاحظات، النوع، الفك، المدة، بدء قبل (يوم)، المرحلة، الكلفة، خطة، دفعة أولى، أقساط
      ('زينب علي حسين الجبوري', 2001, 'female', '07701110001', null, 'بغداد - المنصور', 'حساسية من البنسلين', 'ceramic', 'both', 24, 420, 5, 2500000, 'installments', 500000, 20),
      ('محمد كريم عبدالله', 2011, 'male', '07801110002', '07801119992', 'بغداد - الكرادة', null, 'metal', 'both', 18, 200, 5, 1800000, 'installments', 400000, 14),
      ('فاطمة حسن جاسم', 1996, 'female', '07501110003', null, 'بغداد - زيونة', 'ربو خفيف', 'aligners', 'both', 12, 90, 5, 4500000, 'installments', 1500000, 6),
      ('علي حيدر مهدي', 2012, 'male', '07701110004', '07701119994', 'بغداد - الأعظمية', null, 'metal', 'upper', 15, 10, 4, 1500000, 'installments', 300000, 12),
      ('نور الهدى صباح كاظم', 2004, 'female', '07901110005', null, 'بغداد - اليرموك', null, 'ceramic', 'both', 20, 0, 3, 2200000, 'installments', 600000, 8),
      ('حسين عباس فاضل', 1999, 'male', '07801110006', null, 'بغداد - الشعب', 'سكري نوع 2', null, null, null, null, 1, null, null, null, null),
      ('مريم أحمد يوسف', 2009, 'female', '07701110007', '07701119997', 'بغداد - الحارثية', null, null, 'both', 18, null, 2, null, null, null, null),
      ('يوسف سلام نعمة', 2003, 'male', '07501110008', null, 'بغداد - الدورة', null, 'metal', 'both', 22, 690, 6, 1600000, 'full', null, null),
      ('سارة مصطفى إبراهيم', 1994, 'female', '07701110009', null, 'بغداد - البلديات', 'حامل — تجنب الأشعة', 'retainer', 'both', 24, 160, 7, 1700000, 'installments', 500000, 6),
      ('عمر خالد رشيد', 2000, 'male', '07801110010', null, 'بغداد - الجادرية', null, 'removable', 'lower', 30, 900, 8, 900000, 'full', null, null)
    ) as t(name, byear, g, phone, gphone, addr, notes, app, jaw, dur, started_ago, stage, cost, plan, down, cnt)
  loop
    insert into public.patients (full_name, birth_year, gender, phone, guardian_phone, address, medical_notes,
                                 appliance_type, jaw, expected_duration_months, treatment_start_date, stage,
                                 created_by, created_at)
    values (r.name, r.byear, r.g::public.gender_type, r.phone, r.gphone, r.addr, r.notes,
            r.app::public.appliance_type, r.jaw::public.jaw_type, r.dur,
            case when r.started_ago is not null then v_today - r.started_ago end, r.stage,
            v_sec, now() - make_interval(days => coalesce(r.started_ago, 5) + 7))
    returning id into v_pid;

    -- خطة الدفع والأقساط (إدخال مباشر بصلاحية النظام)
    if r.cost is not null then
      declare
        v_plan uuid; v_start date := v_today - r.started_ago; v_each bigint; v_rest bigint;
      begin
        if r.plan = 'full' then
          insert into public.payment_plans (patient_id, plan_type, total_cost, down_payment, start_date, created_by)
          values (v_pid, 'full', r.cost, r.cost, v_start, v_sec) returning id into v_plan;
          insert into public.installments (plan_id, patient_id, seq, due_date, amount)
          values (v_plan, v_pid, 0, v_start, r.cost);
        else
          v_rest := r.cost - r.down;
          v_each := (v_rest / r.cnt / 250) * 250;
          insert into public.payment_plans (patient_id, plan_type, total_cost, down_payment, installments_count,
                                            installment_amount, start_date, created_by)
          values (v_pid, 'installments', r.cost, r.down, r.cnt, v_each, v_start, v_sec) returning id into v_plan;
          insert into public.installments (plan_id, patient_id, seq, due_date, amount)
          values (v_plan, v_pid, 0, v_start, r.down);
          for i in 1 .. r.cnt loop
            insert into public.installments (plan_id, patient_id, seq, due_date, amount)
            values (v_plan, v_pid, i, (v_start + make_interval(months => i))::date,
                    case when i = r.cnt then v_rest - v_each * (r.cnt - 1) else v_each end);
          end loop;
        end if;
      end;
    end if;
  end loop;

  -- الدفعات: كل الأقساط المستحقة قبل أكثر من 30 يوماً مدفوعة (باستثناء مريضين متأخرين)،
  -- ودفعات الشهر الأخير موزعة على أيامه وطرق دفع مختلفة.
  insert into public.payments (patient_id, amount, paid_on, method, reference_no, account_id, received_by, created_by, created_at)
  select i.patient_id, i.amount,
         i.due_date + (abs(hashtext(i.id::text)) % 3),
         m.method,
         case when m.method <> 'cash' then 'TRX-' || (100000 + abs(hashtext(i.id::text)) % 900000) end,
         (select id from public.accounts a where a.default_for_method = m.method),
         case when abs(hashtext(i.id::text)) % 4 = 0 then v_doctor else v_sec end,
         v_sec,
         (i.due_date + (abs(hashtext(i.id::text)) % 3))::timestamp + time '15:30'
    from public.installments i
    join public.patients p on p.id = i.patient_id
    cross join lateral (select (array['cash','cash','cash','zaincash','card','bank_transfer'])[1 + abs(hashtext(i.id::text || 'm')) % 6]::public.payment_method as method) m
   where i.due_date + (abs(hashtext(i.id::text)) % 3) <= v_today
     and not (p.full_name in ('محمد كريم عبدالله', 'سارة مصطفى إبراهيم') and i.due_date > v_today - 45)
   order by i.due_date;

  -- دفعات إضافية جزئية خلال الشهر الأخير (مقدمة على الأقساط القادمة)
  for i in 0 .. 9 loop
    insert into public.payments (patient_id, amount, paid_on, method, reference_no, account_id, received_by, created_by, created_at)
    select f.patient_id, least(f.remaining, (array[50000, 75000, 100000, 150000])[1 + i % 4]),
           v_today - (3 * i + 1),
           (array['cash','zaincash','cash','card','cash','bank_transfer'])[1 + i % 6]::public.payment_method,
           case when i % 6 in (1, 3, 5) then 'TRX-' || (700000 + i * 37) end,
           (select id from public.accounts a where a.default_for_method = (array['cash','zaincash','cash','card','cash','bank_transfer'])[1 + i % 6]::public.payment_method),
           v_sec, v_sec, (v_today - (3 * i + 1))::timestamp + time '17:10'
      from public.patient_financials f
      join public.patients p on p.id = f.patient_id
     where f.remaining > 0 and p.full_name not in ('محمد كريم عبدالله', 'سارة مصطفى إبراهيم', 'علي حيدر مهدي')
     order by md5(f.patient_id::text || i) limit 1;
  end loop;

  -- إلغاء دفعة واحدة كمثال (تبقى بالسجل)
  update public.payments
     set status = 'cancelled', cancel_reason = 'تم تسجيلها مرتين بالخطأ', cancelled_by = v_doctor, cancelled_at = now() - interval '3 days'
   where id = (select id from public.payments where paid_on > v_today - 20 and amount <= 150000 order by paid_on limit 1);

  -- المواعيد: الشهر الماضي (حضر/ما حضر/ملغي) والأسبوعين القادمين (محجوز/مؤكد)
  for v_day in select d::date from generate_series(v_today - 30, v_today + 14, interval '1 day') d loop
    continue when extract(dow from v_day) = 5; -- الجمعة عطلة
    v_slot := 0;
    for r in
      select id, row_number() over () as rn from (
        select id from public.patients order by md5(id::text || v_day::text) limit 3 + (extract(day from v_day)::int % 3)
      ) s
    loop
      insert into public.appointments (patient_id, starts_at, ends_at, type, status, created_by, cancel_reason)
      values (
        r.id,
        (v_day + time '14:00' + make_interval(mins => v_slot * 45)) at time zone 'Asia/Baghdad',
        (v_day + time '14:00' + make_interval(mins => v_slot * 45 + 30)) at time zone 'Asia/Baghdad',
        (array['adjustment','adjustment','adjustment','follow_up','consultation','emergency','bonding'])[1 + abs(hashtext(r.id::text || v_day::text)) % 7]::public.appointment_type,
        case
          when v_day < v_today then (array['attended','attended','attended','attended','attended','no_show','cancelled'])[1 + abs(hashtext(v_day::text || r.rn)) % 7]
          when v_day = v_today then (array['attended','confirmed','booked','confirmed'])[1 + (r.rn::int % 4)]
          else (array['booked','confirmed'])[1 + abs(hashtext(v_day::text || r.rn)) % 2]
        end::public.appointment_status,
        v_sec, null);
      v_slot := v_slot + 1;
    end loop;
  end loop;
  update public.appointments set cancel_reason = 'اعتذر المريض' where status = 'cancelled';

  -- حالات للمتابعة: مريض فاته موعده ولم يحجز، ومريضة بدون موعد قادم
  delete from public.appointments a using public.patients p
   where p.id = a.patient_id and p.full_name in ('حسين عباس فاضل', 'مريم أحمد يوسف') and a.starts_at >= now();
  update public.appointments set status = 'no_show'
   where id = (select a.id from public.appointments a join public.patients p on p.id = a.patient_id
                where p.full_name = 'حسين عباس فاضل' and a.starts_at < now() order by a.starts_at desc limit 1);
  update public.appointments set status = 'attended'
   where id = (select a.id from public.appointments a join public.patients p on p.id = a.patient_id
                where p.full_name = 'مريم أحمد يوسف' and a.starts_at < now() order by a.starts_at desc limit 1);

  raise notice 'تم إدخال البيانات التجريبية للمرحلة 1';
end $$;
