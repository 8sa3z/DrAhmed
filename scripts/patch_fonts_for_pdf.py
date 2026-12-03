#!/usr/bin/env python3
"""
يجهز نسخاً من الخطوط خاصة بوصولات PDF (مكتبة pdf في Flutter لا تستخدم HarfBuzz):
1) يضيف رموز الأشكال العربية (Presentation Forms-B) الناقصة في نسخ Google Fonts المضغوطة،
   ويربطها بالشكل الصحيح من جداول GSUB (fina/init/medi) أو بالحرف الأساسي للشكل المعزول.
2) يصفّر الإزاحة اليسرى السالبة للحروف (مثل ذيل "ر")، لأن المكتبة تضيفها لعرض الكلمة
   فتنزاح المسافة ويظهر "دينارعراقي" بدل "دينار عراقي".
خطوط الواجهة نفسها لا تتغير.

الاستخدام: python3 scripts/patch_fonts_for_pdf.py <مجلد الإخراج> <خط1.ttf> <خط2.ttf> ...
يتطلب: pip install fonttools
"""
import os
import sys
import unicodedata

from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

FEATURE_FOR = {'<final>': 'fina', '<initial>': 'init', '<medial>': 'medi'}


def single_subs(font, tag):
    """كل الاستبدالات المفردة لخاصية GSUB معينة"""
    out = {}
    if 'GSUB' not in font:
        return out
    gsub = font['GSUB'].table
    lookups = set()
    for fr in gsub.FeatureList.FeatureRecord:
        if fr.FeatureTag == tag:
            lookups.update(fr.Feature.LookupListIndex)
    for i in lookups:
        lk = gsub.LookupList.Lookup[i]
        for st in lk.SubTable:
            if lk.LookupType == 7:
                st = st.ExtSubTable
            if hasattr(st, 'mapping'):
                out.update(st.mapping)
    return out


def patch(src, out_dir):
    font = TTFont(src)
    original = TTFont(src)
    subs = {tag: single_subs(font, tag) for tag in ('fina', 'init', 'medi')}
    cmap_added = 0
    for table in font['cmap'].tables:
        if not table.isUnicode():
            continue
        cmap = table.cmap
        for cp in range(0xFE70, 0xFEFD):
            if cp in cmap:
                continue
            try:
                decomp = unicodedata.decomposition(chr(cp)).split()
            except ValueError:
                continue
            if len(decomp) != 2 or decomp[0] not in ('<isolated>', *FEATURE_FOR):
                continue
            base = int(decomp[1], 16)
            if base not in cmap:
                continue
            glyph = cmap[base]
            if decomp[0] in FEATURE_FOR:
                glyph = subs[FEATURE_FOR[decomp[0]]].get(glyph, glyph)
            cmap[cp] = glyph
            cmap_added += 1

    glyf, hmtx = font['glyf'], font['hmtx']
    gs = original.getGlyphSet()
    shifted = 0
    for name in font.getGlyphOrder():
        adv, lsb = original['hmtx'][name]
        if lsb >= 0 or original['glyf'][name].numberOfContours == 0:
            continue
        dx = -lsb
        pen = TTGlyphPen(gs)
        gs[name].draw(TransformPen(pen, (1, 0, 0, 1, dx, 0)))
        g = pen.glyph()
        g.recalcBounds(glyf)
        glyf[name] = g
        hmtx[name] = (adv + dx, g.xMin)
        shifted += 1

    os.makedirs(out_dir, exist_ok=True)
    dst = os.path.join(out_dir, os.path.basename(src).replace('.ttf', '-pdf.ttf'))
    font.save(dst)
    print(f'{dst}: +{cmap_added} forms, {shifted} glyphs re-based')


if __name__ == '__main__':
    for path in sys.argv[2:]:
        patch(path, sys.argv[1])
