import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:dr_ahmed_general/core/xlsx_writer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('xlsx contains workbook, RTL sheets, numbers and escaped Arabic text', () {
    final s = XlsxSheet('الملخص')
      ..add(['البند', 'المبلغ'])
      ..add(['المقبوضات <نقد> & زين كاش', 1500000]);
    final bytes = XlsxWriter.build([s, XlsxSheet('فارغة')]);
    final zip = ZipDecoder().decodeBytes(bytes);
    final names = zip.files.map((f) => f.name).toSet();
    expect(
      names,
      containsAll([
        '[Content_Types].xml',
        'xl/workbook.xml',
        'xl/worksheets/sheet1.xml',
        'xl/worksheets/sheet2.xml',
        'xl/styles.xml',
      ]),
    );
    final sheet = utf8.decode(zip.findFile('xl/worksheets/sheet1.xml')!.content as List<int>);
    expect(sheet, contains('rightToLeft="1"'));
    expect(sheet, contains('<v>1500000</v>'));
    expect(sheet, contains('&lt;نقد&gt; &amp; زين كاش'));
    expect(utf8.decode(zip.findFile('xl/workbook.xml')!.content as List<int>), contains('name="الملخص"'));
  });
}
