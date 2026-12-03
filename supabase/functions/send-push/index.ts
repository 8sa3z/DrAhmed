// يرسل إشعار موبايل (FCM HTTP v1) لكل جهاز مسجل للموظف عند إضافة صف في public.notifications.
// يُستدعى من Database Webhook (INSERT على notifications) مع ترويسة x-webhook-secret.
// الأسرار المطلوبة (supabase secrets set):
//   FCM_SERVICE_ACCOUNT = محتوى ملف حساب الخدمة JSON من Firebase (Project settings → Service accounts)
//   WEBHOOK_SECRET      = نص عشوائي طويل يُوضع نفسه بترويسة الـ Webhook
import { createClient } from 'npm:@supabase/supabase-js@2.45.4';

type ServiceAccount = { client_email: string; private_key: string; project_id: string };
let cached: { token: string; exp: number } | null = null;

const b64url = (data: ArrayBuffer | string) =>
  btoa(typeof data === 'string' ? data : String.fromCharCode(...new Uint8Array(data)))
    .replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

async function accessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cached && cached.exp - 60 > now) return cached.token;
  const header = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claims = b64url(JSON.stringify({
    iss: sa.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600,
  }));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const key = await crypto.subtle.importKey('pkcs8', Uint8Array.from(atob(pem), (c) => c.charCodeAt(0)),
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(`${header}.${claims}`));
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${header}.${claims}.${b64url(sig)}` }),
  });
  if (!res.ok) throw new Error(`oauth ${res.status}`);
  const j = await res.json();
  cached = { token: j.access_token, exp: now + (j.expires_in ?? 3600) };
  return cached.token;
}

Deno.serve(async (req) => {
  if (req.headers.get('x-webhook-secret') !== Deno.env.get('WEBHOOK_SECRET')) return new Response('forbidden', { status: 403 });
  const payload = await req.json().catch(() => null);
  const n = payload?.record;
  if (payload?.type !== 'INSERT' || !n?.recipient_id) return new Response('ignored');

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { data: tokens } = await admin.from('device_tokens').select('token, platform').eq('user_id', n.recipient_id);
  if (!tokens?.length) return new Response('no devices');
  const { count } = await admin.from('notifications').select('id', { count: 'exact', head: true })
    .eq('recipient_id', n.recipient_id).is('read_at', null);

  const sa: ServiceAccount = JSON.parse(Deno.env.get('FCM_SERVICE_ACCOUNT')!);
  const bearer = await accessToken(sa);
  let sent = 0;
  for (const t of tokens) {
    const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
      method: 'POST',
      headers: { authorization: `Bearer ${bearer}`, 'content-type': 'application/json' },
      body: JSON.stringify({
        message: {
          token: t.token,
          notification: { title: n.title, body: n.body ?? '' },
          data: { link: n.link ?? '', kind: n.kind, id: n.id },
          android: { priority: 'high', notification: { sound: 'default' } },
          apns: { payload: { aps: { sound: 'default', badge: count ?? 1 } } },
        },
      }),
    });
    if (res.ok) sent++;
    else if (res.status === 404 || res.status === 400) {
      // رمز منتهي أو غير صالح → نحذفه
      await admin.from('device_tokens').delete().eq('token', t.token);
    }
  }
  return new Response(JSON.stringify({ sent }), { headers: { 'content-type': 'application/json' } });
});
