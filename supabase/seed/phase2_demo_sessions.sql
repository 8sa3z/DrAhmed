-- =====================================================================
-- بيانات تجريبية للمرحلة 2: جلسات لكل المرضى العشرة مع الأسلاك والمطاطات
-- والإجراءات وتغييرات الأسنان. تُشغّل بعد phase1_demo_data.sql.
-- بيانات وهمية بالكامل.
-- =====================================================================
do $$
declare
  v_doc  uuid := (select id from public.profiles where role = 'doctor' order by created_at limit 1);
  v_asst uuid := (select id from public.profiles where role = 'assistant' order by created_at limit 1);
  v_today date := public.baghdad_today();
  p record;
  v_sid uuid;
  v_date date;
  v_end date;
  n int;
  v_wi int;
  v_teeth int[] := array[15,14,13,12,11,21,22,23,24,25,45,44,43,42,41,31,32,33,34,35];
  t int;
  -- تسلسل الأسلاك حسب رقم الجلسة
  w_mat text[] := array['NiTi','NiTi','NiTi','NiTi','NiTi','NiTi','Stainless Steel'];
  w_shape text[] := array['round','round','round','round','rectangular','rectangular','rectangular'];
  w_size text[] := array['0.014','0.014','0.016','0.018','0.016×0.022','0.017×0.025','0.019×0.025'];
  proc_adjust uuid := (select id from public.procedure_types where name = 'شد');
  proc_wire   uuid := (select id from public.procedure_types where name = 'تغيير سلك');
  proc_chain  uuid := (select id from public.procedure_types where name = 'Power chain');
  proc_ipr    uuid := (select id from public.procedure_types where name = 'IPR');
  proc_bond   uuid := (select id from public.procedure_types where name = 'تركيب براكت');
  proc_rebond uuid := (select id from public.procedure_types where name = 'إعادة لصق براكت');
  proc_clean  uuid := (select id from public.procedure_types where name = 'تنظيف وتلميع');

begin
  if v_doc is null then raise exception 'أنشئ حسابات الكادر أولاً'; end if;
  if exists (select 1 from public.clinical_sessions) then
    raise notice 'توجد جلسات مسبقاً — تم التخطي'; return;
  end if;

  for p in select * from public.patients order by file_no loop
    -- جلسة الاستشارة لكل مريض
    insert into public.clinical_sessions (patient_id, session_date, stage, doctor_id, assistant_id, doctor_notes, created_by, created_at)
    values (p.id, coalesce(p.treatment_start_date, v_today) - case when p.stage >= 3 then 21 else 7 end, 1, v_doc, v_asst,
            'فحص أولي وشرح خطة العلاج للمريض', v_asst, now())
    returning id into v_sid;

    if p.stage >= 2 then
      insert into public.clinical_sessions (patient_id, session_date, stage, doctor_id, assistant_id, assistant_notes, created_by)
      values (p.id, coalesce(p.treatment_start_date, v_today) - case when p.stage >= 3 then 14 else 2 end, 2, v_doc, v_asst,
              'أخذ طبعات الفكين وأشعة بانوراما وسيفالومترك', v_asst)
      returning id into v_sid;
      if p.full_name = 'مريم أحمد يوسف' then
        insert into public.tooth_events (patient_id, session_id, tooth, status, created_by) values
          (p.id, v_sid, 13, 'unerupted', v_asst), (p.id, v_sid, 23, 'unerupted', v_asst);
      end if;
    end if;

    if p.stage >= 3 then
      insert into public.clinical_sessions (patient_id, session_date, stage, doctor_id, assistant_id, doctor_notes, created_by)
      values (p.id, coalesce(p.treatment_start_date, v_today) - case when p.stage = 3 then 0 else 7 end, 3, v_doc, v_asst,
              'شرح خطة العلاج وتمت الموافقة', v_doc)
      returning id into v_sid;
    end if;

    continue when p.stage < 4 or p.treatment_start_date is null;

    -- ---------------- جلسة التركيب
    insert into public.clinical_sessions (patient_id, session_date, stage, doctor_id, assistant_id, assistant_notes, doctor_notes, created_by)
    values (p.id, p.treatment_start_date, 4, v_doc, v_asst,
            case when p.appliance_type = 'aligners' then 'تسليم أول مجموعة Aligners وتركيب Attachments'
                 when p.appliance_type = 'removable' then 'تسليم الجهاز المتحرك وشرح طريقة الاستعمال'
                 else 'تم تركيب البراكتات بدون مشاكل' end,
            'تعليمات النظافة والأكل للمريض', v_asst)
    returning id into v_sid;

    if p.appliance_type in ('metal', 'ceramic') or p.full_name in ('يوسف سلام نعمة', 'سارة مصطفى إبراهيم') then
      -- قلع لغرض التقويم لمريض واحد
      if p.full_name = 'محمد كريم عبدالله' then
        v_teeth := array[15,13,12,11,21,22,23,25,45,44,43,42,41,31,32,33,34,35];
        insert into public.tooth_events (patient_id, session_id, tooth, status, created_by) values
          (p.id, v_sid, 14, 'extracted_ortho', v_asst), (p.id, v_sid, 24, 'extracted_ortho', v_asst);
      else
        v_teeth := array[15,14,13,12,11,21,22,23,24,25,45,44,43,42,41,31,32,33,34,35];
      end if;
      foreach t in array v_teeth loop
        insert into public.tooth_events (patient_id, session_id, tooth, status, created_by) values (p.id, v_sid, t, 'bracket_bonded', v_asst);
      end loop;
      insert into public.tooth_events (patient_id, session_id, tooth, status, created_by) values
        (p.id, v_sid, 16, 'band', v_asst), (p.id, v_sid, 26, 'band', v_asst),
        (p.id, v_sid, 36, 'tube', v_asst), (p.id, v_sid, 46, 'tube', v_asst);
      insert into public.session_wires (session_id, jaw, material, shape, size) values
        (v_sid, 'upper', 'NiTi', 'round', '0.012');
      if p.jaw <> 'upper' then
        insert into public.session_wires (session_id, jaw, material, shape, size) values (v_sid, 'lower', 'NiTi', 'round', '0.012');
      end if;
      insert into public.session_procedures (session_id, procedure_type_id) values (v_sid, proc_bond);
    end if;

    continue when p.stage < 5;

    -- ---------------- جلسات الشد الشهرية
    v_end := case p.full_name
               when 'يوسف سلام نعمة' then v_today - 40
               when 'سارة مصطفى إبراهيم' then v_today - 50
               when 'عمر خالد رشيد' then v_today - 150
               else v_today - 2 end;
    v_date := p.treatment_start_date + 28;
    n := 1;
    while v_date <= v_end loop
      insert into public.clinical_sessions (patient_id, session_date, stage, doctor_id, assistant_id, assistant_notes, doctor_notes, created_by)
      values (p.id, v_date, 5, v_doc, v_asst,
              case when n % 4 = 0 then 'المريض ملتزم بالتعليمات' end,
              case when n % 5 = 0 then 'تقدم جيد في إغلاق الفراغات' end,
              v_asst)
      returning id into v_sid;

      if p.appliance_type = 'aligners' then
        insert into public.session_procedures (session_id, procedure_type_id, notes)
        values (v_sid, proc_adjust, 'تسليم Aligners رقم ' || (n * 2 + 1) || ' و ' || (n * 2 + 2));
        if n = 2 then
          insert into public.session_procedures (session_id, procedure_type_id, notes) values (v_sid, proc_ipr, 'IPR بين 11 و 21');
        end if;
      elsif p.appliance_type = 'removable' then
        insert into public.session_procedures (session_id, procedure_type_id) values (v_sid, proc_adjust);
      else
        v_wi := least(n, 7);
        insert into public.session_wires (session_id, jaw, material, shape, size)
        values (v_sid, 'upper', w_mat[v_wi], w_shape[v_wi]::public.wire_shape, w_size[v_wi]);
        if p.jaw <> 'upper' then
          insert into public.session_wires (session_id, jaw, material, shape, size)
          values (v_sid, 'lower', w_mat[v_wi], w_shape[v_wi]::public.wire_shape, w_size[v_wi]);
        end if;
        insert into public.session_procedures (session_id, procedure_type_id) values (v_sid, proc_adjust);
        if n = 1 or (n <= 7 and w_size[n] is distinct from w_size[n - 1]) then
          insert into public.session_procedures (session_id, procedure_type_id) values (v_sid, proc_wire) on conflict do nothing;
        end if;
        if n >= 6 then
          insert into public.session_procedures (session_id, procedure_type_id) values (v_sid, proc_chain) on conflict do nothing;
          insert into public.session_elastics (session_id, elastic_type, size, force, placement, instructions)
          values (v_sid, 'Class II', '1/4"', 'متوسط 3.5oz', 'من 13 إلى 46 ومن 23 إلى 36',
                  'طول اليوم ما عدا وقت الأكل، وتغييرها كل 12 ساعة');
        end if;
        -- براكت طايح ثم إعادة لصقه
        if p.full_name = 'محمد كريم عبدالله' and n = 3 then
          insert into public.tooth_events (patient_id, session_id, tooth, status, note, created_by)
          values (p.id, v_sid, 22, 'bracket_debonded', 'المريض أكل شيئاً صلباً', v_asst);
        elsif p.full_name = 'محمد كريم عبدالله' and n = 4 then
          insert into public.tooth_events (patient_id, session_id, tooth, status, created_by) values (p.id, v_sid, 22, 'bracket_replaced', v_asst);
          insert into public.session_procedures (session_id, procedure_type_id) values (v_sid, proc_rebond) on conflict do nothing;
        end if;
        if p.full_name = 'زينب علي حسين الجبوري' and n = 7 then
          insert into public.tooth_events (patient_id, session_id, tooth, status, created_by) values (p.id, v_sid, 17, 'tube', v_asst);
          insert into public.tooth_events (patient_id, session_id, tooth, status, note, created_by)
          values (p.id, v_sid, 36, 'note', 'تسوس بسيط — تحويل لطبيب الأسنان العام', v_asst);
        end if;
      end if;

      v_date := v_date + 28 + (n % 3) * 3;
      n := n + 1;
    end loop;

    continue when p.stage < 6;

    -- ---------------- فك التقويم
    insert into public.clinical_sessions (patient_id, session_date, stage, doctor_id, assistant_id, doctor_notes, created_by)
    values (p.id, v_end + 10, 6, v_doc, v_asst, 'فك التقويم وتنظيف بقايا اللاصق', v_asst)
    returning id into v_sid;
    insert into public.session_procedures (session_id, procedure_type_id) values (v_sid, proc_clean);
    if p.appliance_type not in ('removable', 'aligners') then
      foreach t in array v_teeth loop
        insert into public.tooth_events (patient_id, session_id, tooth, status, created_by) values (p.id, v_sid, t, 'bracket_removed', v_asst);
      end loop;
    end if;

    continue when p.stage < 7;

    insert into public.clinical_sessions (patient_id, session_date, stage, doctor_id, assistant_id, assistant_notes, created_by)
    values (p.id, v_end + 20, 7, v_doc, v_asst, 'تسليم المثبت مع تعليمات لبسه ليلاً', v_asst);

    continue when p.stage < 8;

    insert into public.clinical_sessions (patient_id, session_date, stage, doctor_id, assistant_id, doctor_notes, created_by)
    values (p.id, v_end + 110, 8, v_doc, v_asst, 'النتيجة مستقرة — متابعة كل 6 أشهر', v_doc);
  end loop;

  raise notice 'تم إدخال جلسات المرحلة 2: %', (select count(*) from public.clinical_sessions);
end $$;
