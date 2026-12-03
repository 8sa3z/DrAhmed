#!/usr/bin/env node
// إنشاء حسابات الكادر الأولى (مرة واحدة عند التشغيل لأول مرة).
// الاستخدام:
//   SUPABASE_URL=https://xxxx.supabase.co SUPABASE_SERVICE_ROLE_KEY=... node scripts/bootstrap_users.mjs users.json
// ملف users.json: [{ "email": "...", "password": "...", "full_name": "...", "role": "doctor|secretary|assistant" }]
// بدون ملف: ينشئ حسابات تجريبية (للتطوير وحساب مراجعي المتاجر) بكلمات سر عشوائية تُطبع مرة واحدة.
import { readFileSync } from 'node:fs';
import { randomBytes } from 'node:crypto';

const url = process.env.SUPABASE_URL;
const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
if (!url || !key) {
  console.error('اضبط SUPABASE_URL و SUPABASE_SERVICE_ROLE_KEY');
  process.exit(1);
}

const pw = () => process.env.DEMO_PASSWORD || randomBytes(9).toString('base64url');
const users = process.argv[2]
  ? JSON.parse(readFileSync(process.argv[2], 'utf8'))
  : [
      { email: 'doctor@demo.clinic', full_name: 'د. أحمد عبدالواحد شيخو', role: 'doctor' },
      { email: 'secretary1@demo.clinic', full_name: 'سارة محمد', role: 'secretary' },
      { email: 'secretary2@demo.clinic', full_name: 'هدى كريم', role: 'secretary' },
      { email: 'assistant1@demo.clinic', full_name: 'علي حسن', role: 'assistant' },
      { email: 'assistant2@demo.clinic', full_name: 'زهراء عباس', role: 'assistant' },
      // حساب مراجعي Apple و Google (بيانات وهمية فقط)
      { email: 'review@demo.clinic', full_name: 'حساب المراجعة', role: 'doctor' },
    ].map((u) => ({ ...u, password: pw() }));

for (const u of users) {
  const res = await fetch(`${url}/auth/v1/admin/users`, {
    method: 'POST',
    headers: { apikey: key, Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      email: u.email,
      password: u.password,
      email_confirm: true,
      app_metadata: { role: u.role },
      user_metadata: { full_name: u.full_name },
    }),
  });
  const body = await res.json().catch(() => ({}));
  if (res.ok) console.log(`✓ ${u.role.padEnd(9)} ${u.email}  كلمة السر: ${u.password}`);
  else console.log(`✗ ${u.email}: ${body.msg || body.message || res.status}`);
}
