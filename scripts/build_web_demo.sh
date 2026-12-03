#!/usr/bin/env bash
# يبني موقعاً تجريبياً كاملاً يعمل بدون خادم: التطبيق + قاعدة البيانات داخل المتصفح (PGlite)
# الاستخدام: OUT=/path/to/out PGURI=postgres://... MEDIA_DIR=/path/storage PGLITE_DIST=/path/pglite/dist scripts/build_web_demo.sh
set -euo pipefail
cd "$(dirname "$0")/.."
: "${OUT:?}" "${PGURI:?}" "${PGLITE_DIST:?}"
MEDIA_DIR=${MEDIA_DIR:-}
ANON='eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJyb2xlIjoiYW5vbiIsImlzcyI6ImRlbW8ifQ.demo'

( cd app && flutter build web --release --dart-define=SUPABASE_URL=https://demo.clinic.local --dart-define=SUPABASE_ANON_KEY=$ANON )
rm -rf "$OUT" && cp -r app/build/web "$OUT"
cd "$OUT"
rm -f flutter.js.map canvaskit/*.symbols canvaskit/*/*.symbols canvaskit/wimp.* canvaskit/skwasm* flutter_service_worker.js
rm -rf canvaskit/webparagraph
sed -i 's#<base href="/">##' index.html
sed -i "s#<title>[^<]*</title>#<title>نظام عيادة د. أحمد شيخو</title>#" index.html
rm -f .last_build_id
python3 - "$OLDPWD/web_demo/demo_ui.html" <<'PY'
import sys
ui = open(sys.argv[1]).read()
s = open('index.html').read()
s = s.replace('<script src="flutter_bootstrap.js" async=""></script>', ui)
open('index.html', 'w').write(s)
PY
mkdir -p backend/pglite
cp "$OLDPWD/web_demo/server.js" "$OLDPWD/web_demo/boot.js" backend/
cp "$PGLITE_DIST"/index.js "$PGLITE_DIST"/chunk-*.js "$PGLITE_DIST"/pglite.wasm backend/pglite/
# الاستضافة لا تقبل امتداد .data ولا .sql، فنستخدم امتدادات مسموحة
cp "$PGLITE_DIST"/pglite.data backend/pglite/pglite-fs.wasm

# المخطط: محاكاة Supabase + كل الهجرات
{
  cat "$OLDPWD/supabase/tests/00_supabase_stub.sql"
  echo "alter table auth.users add column if not exists created_at timestamptz default now();"
  echo "create table if not exists auth.demo_passwords (user_id uuid primary key, password text not null);"
  for m in "$OLDPWD"/supabase/migrations/*.sql; do cat "$m"; echo; done
} | sed -E '/^\\/d; s/create extension if not exists (pgcrypto|btree_gist);//' > backend/schema.txt

# البيانات من قاعدة التطوير (مع إزالة صفوف الهجرات الافتراضية أولاً)
{
  echo "delete from public.audit_log; truncate public.app_settings, public.accounts, public.expense_categories, public.procedure_types, public.inventory_categories, public.treatment_stages cascade;"
  psql "$PGURI" -tA -c "select format('insert into auth.users (id, email, raw_app_meta_data, raw_user_meta_data, banned_until) values (%L, %L, %L, %L, %L);', id, email, raw_app_meta_data, raw_user_meta_data, banned_until) from auth.users"
  pg_dump "$PGURI" --data-only --schema=public --inserts --rows-per-insert=200 --no-owner --no-privileges \
    | sed -E '/^SET /d; /^SELECT pg_catalog.set_config/d; /^--/d; /^$/d; /^\\/d'
  psql "$PGURI" -tA -c "select format('insert into storage.objects (bucket_id, name) values (%L, %L), (%L, %L);', 'patient-media', storage_path, 'patient-media', thumb_path) from public.patient_media"
} > backend/data.txt

# صور البيانات التجريبية (مضغوطة)
if [ -n "$MEDIA_DIR" ]; then
  # كل الصور في ملف JSON واحد (الاستضافة تحدد عدد الملفات لكل نشر)
  python3 - "$MEDIA_DIR" backend/media.json <<'PY'
import base64, io, json, os, sys
from PIL import Image
src, dst = sys.argv[1], sys.argv[2]
out = {}
for root, _, files in os.walk(src):
    for f in files:
        p = os.path.join(root, f); rel = os.path.relpath(p, src)
        try:
            im = Image.open(p).convert('RGB')
        except Exception:
            continue  # ملف تالف/غير صورة
        if max(im.size) > 1280: im.thumbnail((1280, 1280))
        b = io.BytesIO(); im.save(b, 'JPEG', quality=70)
        out[rel] = base64.b64encode(b.getvalue()).decode()
json.dump(out, open(dst, 'w'))
PY
fi
du -sh "$OUT"
