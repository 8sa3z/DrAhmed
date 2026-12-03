import 'dart:io';

import 'package:dr_ahmed_general/features/payments/receipt.dart';
import 'package:dr_ahmed_general/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final payment = Payment(
    id: 'x',
    receiptNo: 1042,
    patientId: 'p',
    amount: 1500000,
    paidOn: DateTime.utc(2026, 12, 1),
    method: PaymentMethod.zaincash,
    status: 'active',
    createdAt: DateTime.utc(2026, 12, 1, 15),
    referenceNo: 'ZC-778899',
    patientName: 'زينب علي حسين الجبوري',
    patientFileNo: 1,
    receivedByName: 'سارة محمد',
  );

  for (final size in ReceiptSize.values) {
    test('builds ${size.name} receipt PDF', () async {
      final bytes = await ReceiptPrinter.build(payment, 1000000, size);
      expect(bytes.length, greaterThan(5000));
      final out = Platform.environment['RECEIPT_OUT'];
      if (out != null) File('$out/receipt_${size.name}.pdf').writeAsBytesSync(bytes);
    });
  }
}
