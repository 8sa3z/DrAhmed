import 'dart:typed_data';

import 'file_saver_io.dart' if (dart.library.js_interop) 'file_saver_web.dart' as impl;

/// حفظ/مشاركة ملف: على الويب تنزيل مباشر، وعلى الموبايل قائمة المشاركة
class FileSaver {
  static Future<void> save(Uint8List bytes, String fileName, String mimeType) =>
      impl.saveFile(bytes, fileName, mimeType);
}
