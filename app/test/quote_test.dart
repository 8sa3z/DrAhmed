import 'dart:convert';
import 'dart:io';

import 'package:dr_ahmed_general/features/quotes/quotes.dart';
import 'package:dr_ahmed_general/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final patient = Patient(
    id: 'p',
    fileNo: 7,
    fullName: 'حسن كريم جاسم',
    gender: Gender.male,
    phone: '07701234500',
    stage: 1,
    birthYear: 2012,
    age: 14,
  );
  // صورة PNG صغيرة (1×1) بدل التوقيع
  const pngB64 = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

  test('quote monthly amount', () {
    final q = TreatmentQuote(
      id: 'q',
      patientId: 'p',
      totalCost: 1500000,
      downPayment: 300000,
      installmentsCount: 12,
      createdAt: DateTime.utc(2026, 12, 2),
    );
    expect(q.monthly, 100000);
    expect(q.isSigned, isFalse);
  });

  test('builds signed treatment plan PDF', () async {
    final q = TreatmentQuote(
      id: 'q',
      patientId: 'p',
      totalCost: 1500000,
      downPayment: 300000,
      installmentsCount: 12,
      createdAt: DateTime.utc(2026, 12, 2),
      appliance: 'معدني',
      jaw: 'الفكين',
      durationMonths: 18,
      signerName: 'كريم جاسم',
      signaturePng: pngB64,
      signedAt: DateTime.utc(2026, 12, 2, 15),
    );
    final bytes = await QuotePdf.build(patient, q);
    expect(bytes.length, greaterThan(5000));
    expect(base64Decode(pngB64).length, greaterThan(10));
    final out = Platform.environment['RECEIPT_OUT'];
    if (out != null) File('$out/quote.pdf').writeAsBytesSync(bytes);
  });
}
