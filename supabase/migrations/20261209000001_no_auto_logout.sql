-- تسجيل الخروج التلقائي متوقف افتراضياً (الطبيب يكدر يفعّله من الإعدادات)
update public.app_settings set value = value || jsonb_build_object('inactivity_minutes', 0) where key = 'security';
