-- =====================================================================
--  المرحلة 3: الصور والأشعة
--  تخزين خاص (Private bucket) والعرض بروابط مؤقتة فقط.
--  الصلاحيات: الطبيب والمساعد رفع، الكل عرض، الحذف للطبيب فقط.
-- =====================================================================

create type public.media_kind as enum (
  'intraoral_front', 'intraoral_right', 'intraoral_left', 'intraoral_upper', 'intraoral_lower',
  'face_front', 'face_profile', 'face_smile',
  'xray_panoramic', 'xray_ceph',
  'other'
);

create table public.patient_media (
  id            uuid primary key default gen_random_uuid(),
  patient_id    uuid not null references public.patients(id) on delete cascade,
  session_id    uuid references public.clinical_sessions(id) on delete set null,
  kind          public.media_kind not null,
  stage         smallint not null check (stage between 1 and 8),
  taken_on      date not null,
  storage_path  text not null unique,   -- {patient_id}/{id}.jpg  (نسخة التشخيص)
  thumb_path    text not null unique,   -- {patient_id}/thumbs/{id}.jpg
  width         int,
  height        int,
  size_bytes    bigint,
  notes         text,
  created_by    uuid references public.profiles(id) default auth.uid(),
  created_at    timestamptz not null default now(),
  constraint patient_media_path_matches_patient check (
    split_part(storage_path, '/', 1) = patient_id::text and split_part(thumb_path, '/', 1) = patient_id::text)
);
create index patient_media_patient_idx on public.patient_media (patient_id, taken_on desc, created_at desc);
create index patient_media_session_idx on public.patient_media (session_id);

create or replace function public.media_is_xray(k public.media_kind)
returns boolean language sql immutable as $$ select k in ('xray_panoramic', 'xray_ceph') $$;

-- عرض مع اسم من رفعها وتاريخ الجلسة
create or replace view public.media_details
with (security_invoker = true) as
select m.*, public.media_is_xray(m.kind) as is_xray,
       pr.full_name as created_by_name, s.session_date
  from public.patient_media m
  left join public.profiles pr on pr.id = m.created_by
  left join public.clinical_sessions s on s.id = m.session_id;

create trigger audit_patient_media after insert or update or delete on public.patient_media
  for each row execute function public.audit_trigger();

alter table public.patient_media enable row level security;
create policy media_select on public.patient_media for select to authenticated
  using ((select public.is_staff()));
create policy media_insert on public.patient_media for insert to authenticated
  with check ((select public.has_role(array['doctor', 'assistant']::public.staff_role[])));
create policy media_update on public.patient_media for update to authenticated
  using ((select public.has_role(array['doctor', 'assistant']::public.staff_role[])))
  with check ((select public.has_role(array['doctor', 'assistant']::public.staff_role[])));
create policy media_delete on public.patient_media for delete to authenticated
  using ((select public.is_doctor()));

revoke all on public.patient_media from anon;
grant select on public.media_details to authenticated;
grant execute on function public.media_is_xray(public.media_kind) to authenticated;

-- ---------------------------------------------------------------------
-- Storage: حاوية خاصة + سياسات (المجلد الأول في المسار = رقم المريض)
-- ---------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('patient-media', 'patient-media', false, 15 * 1024 * 1024, array['image/jpeg', 'image/png', 'image/webp'])
    on conflict (id) do update set public = false;

    execute $p$
      create policy patient_media_read on storage.objects for select to authenticated
        using (bucket_id = 'patient-media' and (select public.is_staff()))
    $p$;
    execute $p$
      create policy patient_media_upload on storage.objects for insert to authenticated
        with check (
          bucket_id = 'patient-media'
          and (select public.has_role(array['doctor', 'assistant']::public.staff_role[]))
          and exists (select 1 from public.patients p where p.id::text = (storage.foldername(name))[1])
        )
    $p$;
    execute $p$
      create policy patient_media_delete on storage.objects for delete to authenticated
        using (bucket_id = 'patient-media' and (select public.is_doctor()))
    $p$;
  end if;
end $$;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.patient_media;
  end if;
end $$;
