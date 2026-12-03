import 'dart:typed_data';

import 'package:dr_ahmed_general/core/image_processing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('large photo is resized for diagnosis and a thumbnail is produced', () async {
    final src = img.Image(width: 4000, height: 3000);
    img.fill(src, color: img.ColorRgb8(200, 160, 120));
    img.fillCircle(src, x: 2000, y: 1500, radius: 600, color: img.ColorRgb8(255, 255, 255));
    final p = await ImageProcessing.process(Uint8List.fromList(img.encodeJpg(src, quality: 95)));
    expect(p.width, 2560);
    expect(p.height, 1920);
    final thumb = img.decodeJpg(p.thumb)!;
    expect(thumb.width, 480);
    expect(p.full.length, lessThan(2 * 1024 * 1024));
  });

  test('small images are not upscaled and EXIF is stripped', () async {
    final src = img.Image(width: 800, height: 1200);
    src.exif.imageIfd['Make'] = img.IfdValueAscii('PhoneMaker');
    final p = await ImageProcessing.process(Uint8List.fromList(img.encodeJpg(src)));
    expect(p.width, 800);
    expect(p.height, 1200);
    expect(img.decodeJpgExif(p.full)?.imageIfd['Make'], isNull);
  });

  test('invalid file is rejected', () async {
    expect(() => ImageProcessing.process(Uint8List.fromList([1, 2, 3])), throwsA(isA<FormatException>()));
  });
}
