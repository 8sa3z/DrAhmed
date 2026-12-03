import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/config.dart';
import '../../core/file_saver.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../models/media.dart';
import '../../widgets/common.dart';

/// صورة «قبل / بعد» جاهزة للسوشيال ميديا (4:5) بشعار العيادة
class SocialCollage {
  static const _w = 1080.0, _h = 1350.0;

  static Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    return (await codec.getNextFrame()).image;
  }

  static void _cover(Canvas c, ui.Image img, Rect dst) {
    final srcRatio = img.width / img.height, dstRatio = dst.width / dst.height;
    late Rect src;
    if (srcRatio > dstRatio) {
      final w = img.height * dstRatio;
      src = Rect.fromLTWH((img.width - w) / 2, 0, w, img.height.toDouble());
    } else {
      final h = img.width / dstRatio;
      src = Rect.fromLTWH(0, (img.height - h) / 2, img.width.toDouble(), h);
    }
    c.drawImageRect(img, src, dst, Paint()..filterQuality = FilterQuality.high);
  }

  static ui.Paragraph _text(
    String s,
    double size,
    Color color, {
    double width = _w,
    String font = 'Cairo',
    FontWeight w = FontWeight.w700,
  }) {
    final b =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              textAlign: TextAlign.center,
              textDirection: TextDirection.rtl,
              fontFamily: font,
              fontSize: size,
              fontWeight: w,
            ),
          )
          ..pushStyle(ui.TextStyle(color: color, fontFamily: font, fontSize: size, fontWeight: w))
          ..addText(s);
    return b.build()..layout(ui.ParagraphConstraints(width: width));
  }

  static Future<Uint8List> build(Uint8List beforeBytes, Uint8List afterBytes) async {
    final before = await _decode(beforeBytes);
    final after = await _decode(afterBytes);
    final logo = await _decode((await rootBundle.load('assets/images/logo.png')).buffer.asUint8List());

    final rec = ui.PictureRecorder();
    final c = Canvas(rec, const Rect.fromLTWH(0, 0, _w, _h));
    c.drawRect(const Rect.fromLTWH(0, 0, _w, _h), Paint()..color = const Color(0xFFF4F8F7));

    // الشريط العلوي
    c.drawRect(const Rect.fromLTWH(0, 0, _w, 180), Paint()..color = AppColors.charcoal);
    c.drawRect(const Rect.fromLTWH(0, 176, _w, 4), Paint()..color = AppColors.gold);
    final title = _text('ابتسامة جديدة', 56, AppColors.goldBright);
    c.drawParagraph(title, Offset(0, 14));
    final sub = _text(AppConfig.clinicName, 28, Colors.white70, w: FontWeight.w500, font: 'Tajawal');
    c.drawParagraph(sub, Offset(0, 118));

    // الصورتين: «قبل» يمين و«بعد» يسار (قراءة عربية)
    const top = 214.0, gap = 16.0, side = 40.0;
    const boxW = (_w - side * 2 - gap) / 2, boxH = 880.0;
    final rightRect = const Rect.fromLTWH(side + boxW + gap, top, boxW, boxH);
    final leftRect = const Rect.fromLTWH(side, top, boxW, boxH);
    for (final (img, rect, label, color) in [
      (before, rightRect, 'قبل', AppColors.charcoal),
      (after, leftRect, 'بعد', AppColors.gold),
    ]) {
      c.save();
      c.clipRRect(RRect.fromRectAndRadius(rect, const Radius.circular(28)));
      _cover(c, img, rect);
      c.restore();
      final pill = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(rect.center.dx, rect.bottom - 54), width: 150, height: 64),
        const Radius.circular(32),
      );
      c.drawRRect(pill, Paint()..color = color);
      final p = _text(label, 34, Colors.white, width: 150);
      c.drawParagraph(p, Offset(pill.left, pill.top + 8));
    }

    // الشعار والتذييل
    const logoSize = 130.0;
    final logoRect = Rect.fromCenter(center: const Offset(_w / 2, _h - 120), width: logoSize, height: logoSize);
    c.drawCircle(logoRect.center, logoSize / 2 + 6, Paint()..color = AppColors.gold);
    c.save();
    c.clipPath(Path()..addOval(logoRect));
    c.drawImageRect(
      logo,
      Rect.fromLTWH(0, 0, logo.width.toDouble(), logo.height.toDouble()),
      logoRect,
      Paint()..filterQuality = FilterQuality.high,
    );
    c.restore();
    final foot = _text(
      'نتيجة حقيقية لأحد مرضانا — بموافقته',
      24,
      AppColors.charcoal,
      w: FontWeight.w500,
      font: 'Tajawal',
    );
    c.drawParagraph(foot, Offset(0, _h - 44));

    final img = await rec.endRecording().toImage(_w.toInt(), _h.toInt());
    return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  }
}

/// يحمّل الصورتين الكاملتين ويعرض الصورة الجاهزة مع حفظ/مشاركة
Future<void> showSocialCollage(BuildContext context, PatientMedia before, PatientMedia after) async {
  final ok = await confirmDialog(
    context,
    'صورة للنشر',
    'تتسوى صورة «قبل / بعد» بشعار العيادة جاهزة لانستغرام وفيسبوك.\n\nلازم تاخذ موافقة المريض (أو ولي أمره) قبل النشر.',
    confirm: 'المريض موافق، سوّيها',
  );
  if (!ok || !context.mounted) return;
  Uint8List? png;
  await runAction(context, () async {
    final store = supa.storage.from('patient-media');
    final b = await store.download(before.storagePath);
    final a = await store.download(after.storagePath);
    png = await SocialCollage.build(b, a);
  });
  final bytes = png;
  if (bytes == null || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      content: SizedBox(
        width: 420,
        child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(bytes)),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('سكّر')),
        FilledButton.icon(
          onPressed: () =>
              FileSaver.save(bytes, 'before-after-${DateTime.now().millisecondsSinceEpoch}.png', 'image/png'),
          icon: const Icon(Icons.download_outlined),
          label: const Text('حفظ / مشاركة'),
        ),
      ],
    ),
  );
}
