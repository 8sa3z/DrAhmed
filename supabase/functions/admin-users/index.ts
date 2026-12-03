// دالة إدارة الحسابات: إنشاء موظف جديد وإعادة تعيين كلمة السر — للطبيب فقط.
// تعديل الدور والإيقاف يتمان عبر دوال قاعدة البيانات (admin_update_user / admin_set_user_active).
import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-device",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const ROLES = ["doctor", "secretary", "assistant"];

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "طريقة غير مسموحة" }, 405);

  const url = Deno.env.get("SUPABASE_URL")!;
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const authHeader = req.headers.get("Authorization") ?? "";
  const device = req.headers.get("x-device") ?? "";

  // عميل بصلاحية المتصل للتحقق أنه طبيب فعال
  const caller = createClient(url, anonKey, {
    global: { headers: { Authorization: authHeader, "x-device": device } },
  });
  const { data: isDoctor, error: roleErr } = await caller.rpc("is_doctor");
  if (roleErr || isDoctor !== true) return json({ error: "هذه العملية للطبيب فقط" }, 403);

  const admin = createClient(url, serviceKey, { auth: { persistSession: false } });

  let body: Record<string, string>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "طلب غير صالح" }, 400);
  }

  try {
    switch (body.action) {
      case "create": {
        const email = (body.email ?? "").trim().toLowerCase();
        const fullName = (body.full_name ?? "").trim();
        const password = body.password ?? "";
        const role = body.role ?? "";
        if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return json({ error: "البريد الإلكتروني غير صالح" }, 400);
        if (fullName.length < 3) return json({ error: "الاسم قصير جداً" }, 400);
        if (password.length < 8) return json({ error: "كلمة السر يجب أن تكون 8 أحرف على الأقل" }, 400);
        if (!ROLES.includes(role)) return json({ error: "الدور غير صالح" }, 400);

        const { data, error } = await admin.auth.admin.createUser({
          email,
          password,
          email_confirm: true,
          app_metadata: { role },
          user_metadata: { full_name: fullName, phone: body.phone ?? null },
        });
        if (error) {
          const msg = error.message.includes("already") ? "البريد مستخدم لحساب آخر" : error.message;
          return json({ error: msg }, 400);
        }
        await caller.rpc("log_admin_action", { p_action: "create_user", p_user_id: data.user?.id });
        return json({ id: data.user?.id });
      }
      case "reset_password": {
        const password = body.password ?? "";
        if (password.length < 8) return json({ error: "كلمة السر يجب أن تكون 8 أحرف على الأقل" }, 400);
        const { error } = await admin.auth.admin.updateUserById(body.user_id, { password });
        if (error) return json({ error: error.message }, 400);
        // تسجيل العملية بسجل النشاط باسم الطبيب
        await caller.rpc("log_admin_action", {
          p_action: "reset_password",
          p_user_id: body.user_id,
        });
        return json({ ok: true });
      }
      default:
        return json({ error: "إجراء غير معروف" }, 400);
    }
  } catch (e) {
    return json({ error: String(e) }, 500);
  }
});
