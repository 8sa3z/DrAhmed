// صور «قبل وبعد» لصفحة المريض: يتأكد من رمز الرابط، ويرجع روابط مؤقتة (ساعة) للصور اللي اختارها الطبيب فقط.
// يُستدعى بدون تسجيل دخول (verify_jwt = false)؛ الحماية برمز الرابط الخاص بالمريض.
import { createClient } from 'npm:@supabase/supabase-js@2.45.4';

const cors = {
  'access-control-allow-origin': '*',
  'access-control-allow-headers': 'authorization, x-client-info, apikey, content-type, x-device',
  'access-control-allow-methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'content-type': 'application/json' } });

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'method' }, 405);
  let token = '';
  try {
    token = String((await req.json())?.token ?? '');
  } catch (_) { /* جسم غير صالح */ }
  if (token.length < 32) return json({ photos: [] });

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false },
  });
  const { data: patient } = await admin.from('patients').select('id')
    .eq('portal_token', token).eq('is_archived', false).maybeSingle();
  if (!patient) return json({ photos: [] });

  const { data: media, error } = await admin.from('patient_media')
    .select('id, portal_role, taken_on, storage_path, notes')
    .eq('patient_id', patient.id).not('portal_role', 'is', null)
    .order('taken_on').order('created_at').limit(20);
  if (error || !media?.length) return json({ photos: [] });

  const { data: signed } = await admin.storage.from('patient-media')
    .createSignedUrls(media.map((m) => m.storage_path), 3600);
  const urls = new Map((signed ?? []).map((s) => [s.path, s.signedUrl]));
  return json({
    photos: media
      .filter((m) => urls.get(m.storage_path))
      .map((m) => ({ role: m.portal_role, taken_on: m.taken_on, notes: m.notes, url: urls.get(m.storage_path) })),
  });
});
