-- =====================================================================
-- المواعيد بدون مدة: الموعد = وقت فقط، ويُسمح بأكثر من مريض بنفس الوقت
-- (المعمول به بالعيادات عندنا). ends_at يبقى داخلياً ويُضبط تلقائياً.
-- =====================================================================
alter table public.appointments drop constraint if exists appointments_no_overlap;

create or replace function public.appointments_fill_end()
returns trigger language plpgsql as $$
begin
  new.ends_at := new.starts_at + interval '15 minutes';
  return new;
end $$;

create trigger appointments_fill_end before insert or update of starts_at, ends_at on public.appointments
  for each row execute function public.appointments_fill_end();
