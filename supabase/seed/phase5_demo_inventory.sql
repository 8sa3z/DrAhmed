-- =====================================================================
-- بيانات تجريبية للمرحلة 5: 3 موردين، 30 مادة، مشتريات واستخدام وجرد.
-- تُنفذ عبر دوال المخزون الحقيقية باسم الطبيب/المساعد.
-- =====================================================================
do $$
declare
  v_doc uuid := (select id from public.profiles where role = 'doctor' order by created_at limit 1);
  v_asst uuid := (select id from public.profiles where role = 'assistant' order by created_at limit 1);
  v_today date := public.baghdad_today();
  s1 uuid; s2 uuid; s3 uuid;
  r record;
  v_lines jsonb;
  cat_br uuid := (select id from public.inventory_categories where name = 'براكتات');
  cat_wi uuid := (select id from public.inventory_categories where name = 'أسلاك');
  cat_el uuid := (select id from public.inventory_categories where name = 'مطاطات');
  cat_bd uuid := (select id from public.inventory_categories where name = 'حلقات (Bands)');
  cat_ad uuid := (select id from public.inventory_categories where name = 'مواد لصق');
  cat_cs uuid := (select id from public.inventory_categories where name = 'أدوات استهلاكية');
  cat_ot uuid := (select id from public.inventory_categories where name = 'أخرى');
begin
  if exists (select 1 from public.inventory_items) then raise notice 'يوجد مخزون مسبقاً — تم التخطي'; return; end if;

  insert into public.suppliers (name, phone, address, notes) values
    ('شركة الرافدين للمستلزمات الطبية', '07701234001', 'بغداد - شارع السعدون', 'مورد البراكتات والأسلاك الرئيسي، الدفع بالدولار') returning id into s1;
  insert into public.suppliers (name, phone, address, notes) values
    ('مكتب النور لتجهيزات الأسنان', '07801234002', 'بغداد - الكرادة داخل', 'مطاطات ومواد لصق') returning id into s2;
  insert into public.suppliers (name, phone, address, notes) values
    ('مذخر الشفاء', '07501234003', 'بغداد - المنصور', 'أدوات استهلاكية ومواد تعقيم') returning id into s3;

  insert into public.inventory_items (name, category_id, variant, brand, unit, min_quantity, default_supplier_id) values
    ('براكتات معدنية MBT', cat_br, '0.022 علوي (طقم 10)', '3M Victory', 'طقم', 4, s1),
    ('براكتات معدنية MBT', cat_br, '0.022 سفلي (طقم 10)', '3M Victory', 'طقم', 4, s1),
    ('براكتات سيراميك', cat_br, '0.022 علوي (طقم 10)', 'Clarity', 'طقم', 2, s1),
    ('براكتات ذاتية الربط', cat_br, '0.022 (طقم 20)', 'Damon Q', 'طقم', 1, s1),
    ('أنبوب رحى أولى', cat_br, 'علوي يمين/يسار', 'Ortho Organizers', 'قطعة', 10, s1),
    ('سلك NiTi', cat_wi, '0.012 علوي', 'G&H', 'باكيت', 5, s1),
    ('سلك NiTi', cat_wi, '0.014 علوي', 'G&H', 'باكيت', 5, s1),
    ('سلك NiTi', cat_wi, '0.014 سفلي', 'G&H', 'باكيت', 5, s1),
    ('سلك NiTi', cat_wi, '0.016 علوي', 'G&H', 'باكيت', 5, s1),
    ('سلك NiTi', cat_wi, '0.016 سفلي', 'G&H', 'باكيت', 5, s1),
    ('سلك NiTi مستطيل', cat_wi, '0.016×0.022 علوي', 'G&H', 'باكيت', 4, s1),
    ('سلك NiTi مستطيل', cat_wi, '0.017×0.025 سفلي', 'G&H', 'باكيت', 4, s1),
    ('سلك ستانلس ستيل', cat_wi, '0.019×0.025 علوي', 'G&H', 'باكيت', 3, s1),
    ('سلك ستانلس ستيل', cat_wi, '0.019×0.025 سفلي', 'G&H', 'باكيت', 3, s1),
    ('سلك TMA', cat_wi, '0.017×0.025', 'Ormco', 'باكيت', 2, s1),
    ('مطاط Class II', cat_el, '1/4" متوسط 3.5oz', 'Ormco', 'علبة', 5, s2),
    ('مطاط Class III', cat_el, '1/4" متوسط 3.5oz', 'Ormco', 'علبة', 3, s2),
    ('مطاط Box/Cross', cat_el, '3/16" قوي 4.5oz', 'Ormco', 'علبة', 2, s2),
    ('Power chain', cat_el, 'رمادي — قصير', 'American Orthodontics', 'بكرة', 3, s2),
    ('ربطات مطاطية ملونة', cat_el, 'مشكلة الألوان', 'American Orthodontics', 'علبة', 4, s2),
    ('حلقات (Bands)', cat_bd, 'رحى أولى علوي — مقاسات مشكلة', '3M', 'طقم', 2, s1),
    ('حلقات (Bands)', cat_bd, 'رحى أولى سفلي — مقاسات مشكلة', '3M', 'طقم', 2, s1),
    ('لاصق Transbond XT', cat_ad, 'سرنجة 4غم', '3M', 'قطعة', 3, s2),
    ('حمض الإيتشنغ 37%', cat_ad, 'سرنجة', 'Meta', 'قطعة', 4, s2),
    ('برايمر', cat_ad, 'قنينة 6مل', '3M', 'قطعة', 2, s2),
    ('قفازات فحص', cat_cs, 'مقاس M', 'Medicom', 'علبة', 10, s3),
    ('كمامات طبية', cat_cs, '3 طبقات', 'Medicom', 'علبة', 6, s3),
    ('فاتح فم (Cheek retractor)', cat_cs, 'بالغين', 'OptraGate', 'قطعة', 10, s3),
    ('أكياس تعقيم', cat_cs, '90×230مم', 'Euronda', 'علبة', 3, s3),
    ('شمع تقويم للمرضى', cat_ot, 'شفاف', 'GUM', 'علبة', 10, s2);

  -- المشتريات باسم الطبيب (الدولار من صندوق الدولار، الدينار من الصندوق النقدي)
  perform set_config('request.jwt.claim.sub', v_doc::text, true);
  select jsonb_agg(jsonb_build_object('item_id', id, 'quantity', min_quantity * 3, 'unit_price',
           case when name like 'براكتات%' then 35 when name like 'سلك%' then 6 when name like 'حلقات%' then 40 else 3 end))
    into v_lines from public.inventory_items where default_supplier_id = s1;
  perform public.stock_purchase(jsonb_build_object('supplier_id', s1, 'currency', 'USD', 'exchange_rate', 1312,
                                 'invoice_no', 'RF-1022', 'moved_on', v_today - 40, 'lines', v_lines));
  select jsonb_agg(jsonb_build_object('item_id', id, 'quantity', min_quantity * 3, 'unit_price',
           case when name like 'لاصق%' then 45000 when name like 'مطاط%' then 12000 else 8000 end))
    into v_lines from public.inventory_items where default_supplier_id = s2;
  perform public.stock_purchase(jsonb_build_object('supplier_id', s2, 'currency', 'IQD', 'invoice_no', 'N-558', 'moved_on', v_today - 35, 'lines', v_lines));
  select jsonb_agg(jsonb_build_object('item_id', id, 'quantity', min_quantity * 2, 'unit_price', 6500))
    into v_lines from public.inventory_items where default_supplier_id = s3;
  perform public.stock_purchase(jsonb_build_object('supplier_id', s3, 'currency', 'IQD', 'invoice_no', 'SH-91', 'moved_on', v_today - 33, 'lines', v_lines));

  -- استخدام باسم المساعد خلال الشهر؛ بعض المواد تصل الحد الأدنى
  perform set_config('request.jwt.claim.sub', v_asst::text, true);
  for r in select id, name, quantity, min_quantity from public.inventory_items loop
    perform public.stock_usage(r.id,
      case when r.name in ('سلك NiTi', 'مطاط Class II', 'قفازات فحص', 'لاصق Transbond XT') then r.quantity - r.min_quantity + 1
           else greatest(1, floor(r.quantity * 0.4)) end,
      'استخدام جلسات الشهر', null, v_today - (abs(hashtext(r.id::text)) % 25) - 1);
  end loop;
  perform public.stock_adjust((select id from public.inventory_items where name = 'كمامات طبية'),
                              (select quantity - 2 from public.inventory_items where name = 'كمامات طبية'), 'جرد شهري: علبتان تالفتان بسبب الرطوبة');
  raise notice 'تم إدخال بيانات المرحلة 5: % مادة، منها % تحتاج طلب',
    (select count(*) from public.inventory_items), (select count(*) from public.inventory_overview where is_low);
end $$;
