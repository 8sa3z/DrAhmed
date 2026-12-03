#!/usr/bin/env python3
"""
رفع صور وأشعة تجريبية (صور مولّدة مكتوب عليها DEMO) للمرضى التجريبيين.
يُشغّل بعد phase1 و phase2 seeds، ويستخدم Storage و REST الحقيقيين لـ Supabase.

الاستخدام:
  SUPABASE_URL=https://xxxx.supabase.co SUPABASE_SERVICE_ROLE_KEY=... python3 scripts/seed_demo_media.py
يتطلب: pip install pillow
"""
import io
import json
import math
import os
import sys
import urllib.request
import uuid

from PIL import Image, ImageDraw, ImageFilter

URL = os.environ.get('SUPABASE_URL', '').rstrip('/')
KEY = os.environ.get('SUPABASE_SERVICE_ROLE_KEY', '')
BUCKET = 'patient-media'
if not URL or not KEY:
    sys.exit('اضبط SUPABASE_URL و SUPABASE_SERVICE_ROLE_KEY')

HEADERS = {'apikey': KEY, 'Authorization': f'Bearer {KEY}'}


def req(method, path, body=None, headers=None, raw=False):
    h = dict(HEADERS, **(headers or {}))
    data = body if raw else (json.dumps(body).encode() if body is not None else None)
    if not raw and body is not None:
        h['Content-Type'] = 'application/json'
    r = urllib.request.Request(URL + path, data=data, method=method, headers=h)
    with urllib.request.urlopen(r) as resp:
        txt = resp.read()
        return json.loads(txt) if txt else None


# ---------------------------------------------------------------- رسم الصور التجريبية
def teeth_arc(d, w, h, upper=True, progress=0.0, color=(250, 248, 240)):
    """أسنان على قوس؛ progress يقلل التزاحم (لإظهار تحسن قبل/بعد)"""
    cx, cy = w / 2, h * (0.42 if upper else 0.58)
    for i in range(12):
        a = math.pi * (0.15 + 0.7 * i / 11)
        jitter = (1 - progress) * (18 if i % 3 == 1 else -12 if i % 4 == 0 else 6)
        x = cx - math.cos(a) * w * 0.36
        y = cy + (math.sin(a) * h * 0.12 * (-1 if upper else 1)) * 0.6 + jitter
        tw = w * (0.05 if i in (5, 6) else 0.042)
        th = h * (0.13 if upper else 0.11)
        box = [x - tw / 2, y - th / 2, x + tw / 2, y + th / 2]
        d.rounded_rectangle(box, radius=tw * 0.35, fill=color, outline=(200, 190, 175), width=2)
        # براكت
        d.rectangle([x - tw * 0.22, y - th * 0.1, x + tw * 0.22, y + th * 0.12], fill=(170, 175, 185))
    d.line([(cx - w * 0.36, cy), (cx + w * 0.36, cy)], fill=(150, 155, 165), width=3)


def label(d, w, h, text):
    d.rectangle([0, h - 70, w, h], fill=(0, 0, 0, 160))
    d.text((24, h - 56), text, fill=(255, 255, 255))
    d.text((w - 160, 20), 'DEMO', fill=(255, 220, 120))


def make_image(kind, progress):
    if kind.startswith('xray'):
        w, h = (2400, 1200) if kind == 'xray_panoramic' else (1600, 1900)
        im = Image.new('RGB', (w, h), (12, 12, 14))
        d = ImageDraw.Draw(im)
        if kind == 'xray_panoramic':
            d.ellipse([w * 0.08, h * 0.15, w * 0.92, h * 0.95], outline=(90, 90, 95), width=40)
            for upper in (True, False):
                for i in range(16):
                    x = w * (0.18 + 0.64 * i / 15)
                    y = h * (0.38 if upper else 0.62)
                    d.rounded_rectangle([x - 28, y - 110, x + 28, y + 110], radius=20, fill=(205, 205, 210))
        else:
            d.ellipse([w * 0.18, h * 0.08, w * 0.86, h * 0.72], outline=(150, 150, 155), width=30)
            d.polygon([(w * 0.62, h * 0.55), (w * 0.82, h * 0.70), (w * 0.60, h * 0.88)], outline=(170, 170, 175), width=24)
        im = im.filter(ImageFilter.GaussianBlur(3))
        d = ImageDraw.Draw(im)
    elif kind.startswith('face'):
        w, h = 1800, 2400
        im = Image.new('RGB', (w, h), (232, 236, 240))
        d = ImageDraw.Draw(im)
        if kind == 'face_profile':
            d.ellipse([w * 0.25, h * 0.15, w * 0.80, h * 0.75], fill=(224, 186, 160))
            d.polygon([(w * 0.25, h * 0.42), (w * 0.15, h * 0.47), (w * 0.26, h * 0.52)], fill=(224, 186, 160))
        else:
            d.ellipse([w * 0.22, h * 0.12, w * 0.78, h * 0.78], fill=(224, 186, 160))
            d.ellipse([w * 0.36, h * 0.36, w * 0.44, h * 0.40], fill=(60, 45, 40))
            d.ellipse([w * 0.56, h * 0.36, w * 0.64, h * 0.40], fill=(60, 45, 40))
            if kind == 'face_smile':
                d.chord([w * 0.38, h * 0.55, w * 0.62, h * 0.66], 0, 180, fill=(250, 248, 240), outline=(160, 90, 90), width=8)
            else:
                d.line([(w * 0.42, h * 0.60), (w * 0.58, h * 0.60)], fill=(160, 90, 90), width=10)
    else:
        w, h = 2400, 1600
        im = Image.new('RGB', (w, h), (150, 40, 50))
        d = ImageDraw.Draw(im)
        d.ellipse([w * 0.05, h * 0.05, w * 0.95, h * 0.95], fill=(190, 80, 90))
        if kind in ('intraoral_upper', 'intraoral_lower'):
            teeth_arc(d, w, h * 1.6, upper=kind == 'intraoral_upper', progress=progress)
        else:
            teeth_arc(d, w, h, upper=True, progress=progress)
            teeth_arc(d, w, h, upper=False, progress=progress)
    label(d, im.width, im.height, f'{kind}  progress={progress:.1f}')
    full = im.copy()
    full.thumbnail((2560, 2560))
    thumb = im.copy()
    thumb.thumbnail((480, 480))

    def jpg(x, q):
        b = io.BytesIO()
        x.save(b, 'JPEG', quality=q)
        return b.getvalue()

    return jpg(full, 88), jpg(thumb, 75), full.width, full.height


INTRA = ['intraoral_front', 'intraoral_right', 'intraoral_left', 'intraoral_upper', 'intraoral_lower']
FULL_RECORDS = INTRA + ['face_front', 'face_profile', 'face_smile', 'xray_panoramic', 'xray_ceph']


def main():
    existing = req('GET', '/rest/v1/patient_media?select=id&limit=1')
    if existing:
        print('توجد صور مسبقاً — تم التخطي')
        return
    patients = req('GET', '/rest/v1/patients?select=id,full_name,stage&order=file_no')
    total = 0
    for p in patients:
        sessions = req('GET', f"/rest/v1/clinical_sessions?select=id,session_date,stage&patient_id=eq.{p['id']}&order=session_date")
        if not sessions:
            continue
        plan = []
        records = next((s for s in sessions if s['stage'] == 2), None)
        if records:
            plan.append((records, FULL_RECORDS, 0.0))
        adjust = [s for s in sessions if s['stage'] == 5]
        if len(adjust) >= 3:
            plan.append((adjust[len(adjust) // 2], ['intraoral_front', 'intraoral_right', 'intraoral_left'], 0.5))
        last = sessions[-1]
        if last['stage'] >= 5 and last is not records:
            progress = 1.0 if last['stage'] >= 6 else 0.7
            plan.append((last, INTRA + ['face_smile'] + (['xray_panoramic'] if last['stage'] >= 6 else []), progress))
        for session, kinds, progress in plan:
            for kind in kinds:
                full, thumb, w, h = make_image(kind, progress)
                mid = str(uuid.uuid4())
                fp, tp = f"{p['id']}/{mid}.jpg", f"{p['id']}/thumbs/{mid}.jpg"
                for path, data in ((fp, full), (tp, thumb)):
                    req('POST', f'/storage/v1/object/{BUCKET}/{path}', data, {'Content-Type': 'image/jpeg', 'x-upsert': 'true'}, raw=True)
                req('POST', '/rest/v1/patient_media', {
                    'id': mid, 'patient_id': p['id'], 'session_id': session['id'], 'kind': kind,
                    'stage': session['stage'], 'taken_on': session['session_date'],
                    'storage_path': fp, 'thumb_path': tp, 'width': w, 'height': h, 'size_bytes': len(full),
                    'notes': 'صورة تجريبية',
                }, {'Prefer': 'return=minimal'})
                total += 1
        print(f"✓ {p['full_name']}")
    print(f'تم رفع {total} صورة تجريبية')


if __name__ == '__main__':
    main()
