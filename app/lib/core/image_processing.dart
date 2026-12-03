import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// نتيجة ضغط الصورة: نسخة تشخيصية + صورة مصغرة
class ProcessedImage {
  ProcessedImage(this.full, this.thumb, this.width, this.height);
  final Uint8List full;
  final Uint8List thumb;
  final int width;
  final int height;
}

/// ضغط الصور قبل الرفع مع الاحتفاظ بجودة كافية للتشخيص:
/// أطول ضلع حتى 2560px بجودة JPEG 88، وصورة مصغرة 480px للمعرض.
class ImageProcessing {
  static const maxSide = 2560;
  static const thumbSide = 480;
  static const quality = 88;

  static Future<ProcessedImage> process(Uint8List bytes) =>
      kIsWeb ? Future(() => _process(bytes)) : compute(_process, bytes);

  static ProcessedImage _process(Uint8List bytes) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) throw const FormatException('ملف الصورة غير صالح');
    // تطبيق اتجاه الكاميرا (EXIF) ثم إزالة بيانات EXIF (الموقع وغيره) للخصوصية
    var image = img.bakeOrientation(decoded);
    image.exif = img.ExifData();
    if (image.width > maxSide || image.height > maxSide) {
      image = image.width >= image.height
          ? img.copyResize(image, width: maxSide, interpolation: img.Interpolation.cubic)
          : img.copyResize(image, height: maxSide, interpolation: img.Interpolation.cubic);
    }
    final thumb = image.width >= image.height
        ? img.copyResize(image, width: thumbSide, interpolation: img.Interpolation.average)
        : img.copyResize(image, height: thumbSide, interpolation: img.Interpolation.average);
    return ProcessedImage(
      Uint8List.fromList(img.encodeJpg(image, quality: quality)),
      Uint8List.fromList(img.encodeJpg(thumb, quality: 75)),
      image.width,
      image.height,
    );
  }
}
