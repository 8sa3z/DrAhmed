import 'dart:math' as math;

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/arabic_words.dart';
import '../../core/config.dart';
import '../../core/pdf_kit.dart';
import '../../core/format.dart';
import '../../data/repositories.dart';
import '../../models/models.dart';

enum ReceiptSize { a5, roll80 }

/// وصل القبض PDF بمقاسين: A5 وطابعة حرارية 80mm
class ReceiptPrinter {
  static Future<Uint8List> build(Payment p, int remaining, ReceiptSize size) async {
    await PdfKit.load();
    final roll = size == ReceiptSize.roll80;
    final format = roll ? PdfPageFormat.roll80 : PdfPageFormat.a5;
    final doc = pw.Document(
      title: 'وصل رقم ${p.receiptNo}',
      author: AppConfig.clinicName,
      theme: pw.ThemeData.withFont(base: PdfKit.regular!, bold: PdfKit.bold!),
    );

    final base = roll ? 8.5 : 11.0;

    pw.Widget row(String label, String value, {bool strong = false}) => pw.Padding(
      padding: pw.EdgeInsets.symmetric(vertical: roll ? 2 : 4),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: roll ? 62 : 110,
            child: PdfKit.words(label, pw.TextStyle(fontSize: base, color: PdfColors.grey700)),
          ),
          pw.Expanded(
            child: PdfKit.words(
              value,
              pw.TextStyle(fontSize: strong ? base + 2 : base, fontWeight: strong ? pw.FontWeight.bold : null),
            ),
          ),
        ],
      ),
    );

    final gold = PdfColor.fromHex('#2F6F6B');
    final content = pw.Directionality(
      textDirection: pw.TextDirection.rtl,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Center(
            child: pw.Image(PdfKit.logo!, width: roll ? 54 : 70, height: roll ? 54 : 70),
          ),
          pw.SizedBox(height: 4),
          PdfKit.words(
            AppConfig.clinicName,
            pw.TextStyle(font: PdfKit.heading, fontSize: roll ? 10 : 14, color: gold),
            center: true,
          ),
          if (ClinicInfo.phone.isNotEmpty || ClinicInfo.address.isNotEmpty)
            PdfKit.words(
              [
                if (ClinicInfo.address.isNotEmpty) ClinicInfo.address,
                if (ClinicInfo.phone.isNotEmpty) 'هاتف: ${ClinicInfo.phone}',
              ].join('  ·  '),
              pw.TextStyle(fontSize: roll ? 7.5 : 9, color: PdfColors.grey700),
              center: true,
            ),
          pw.SizedBox(height: roll ? 6 : 10),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(vertical: 4),
            decoration: pw.BoxDecoration(
              border: pw.Border.symmetric(horizontal: pw.BorderSide(color: gold, width: 0.8)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                PdfKit.words('وصل قبض', pw.TextStyle(font: PdfKit.heading, fontSize: roll ? 11 : 15)),
                PdfKit.words(
                  'رقم: ${p.receiptNo}',
                  pw.TextStyle(fontSize: roll ? 10 : 13, fontWeight: pw.FontWeight.bold),
                ),
              ],
            ),
          ),
          if (p.isCancelled)
            pw.Container(
              margin: const pw.EdgeInsets.only(top: 6),
              padding: const pw.EdgeInsets.all(4),
              color: PdfColors.red50,
              child: PdfKit.words(
                'ملغي — ${p.cancelReason ?? ''}',
                pw.TextStyle(color: PdfColors.red800, fontWeight: pw.FontWeight.bold),
                center: true,
              ),
            ),
          pw.SizedBox(height: roll ? 6 : 10),
          row('التاريخ', '${Fmt.date(p.paidOn)}  (${Fmt.dateNumeric(p.paidOn)})'),
          row('اسم المريض', '${p.patientName ?? ''}${p.patientFileNo != null ? '  — ملف ${p.patientFileNo}' : ''}'),
          row('المبلغ', Fmt.iqd(p.amount), strong: true),
          row('كتابةً', ArabicWords.iqd(p.amount)),
          row('طريقة الدفع', '${p.method.label}${p.referenceNo != null ? ' — ${p.referenceNo}' : ''}'),
          row('المتبقي', Fmt.iqd(remaining), strong: true),
          row('المستلم', p.receivedByName ?? ''),
          if ((p.notes ?? '').isNotEmpty) row('ملاحظات', p.notes!),
          pw.SizedBox(height: roll ? 10 : 24),
          if (!roll)
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                PdfKit.words('توقيع المستلم: ..................', const pw.TextStyle(fontSize: 10)),
                PdfKit.words('الختم', const pw.TextStyle(fontSize: 10, color: PdfColors.grey600)),
              ],
            ),
          pw.SizedBox(height: roll ? 6 : 16),
          pw.Divider(color: PdfColors.grey400, thickness: 0.5),
          PdfKit.words(
            ClinicInfo.receiptFooter,
            pw.TextStyle(fontSize: roll ? 7.5 : 9, color: PdfColors.grey700),
            center: true,
          ),
          PdfKit.words(
            'طُبع في ${Fmt.dateTime(Baghdad.now())}',
            pw.TextStyle(fontSize: roll ? 6.5 : 8, color: PdfColors.grey500),
            center: true,
          ),
        ],
      ),
    );

    doc.addPage(
      pw.Page(
        pageFormat: format,
        margin: roll ? const pw.EdgeInsets.fromLTRB(8, 10, 8, 14) : const pw.EdgeInsets.all(28),
        build: (_) => content,
      ),
    );
    return doc.save();
  }

  static String _fileName(Payment p) => 'receipt-${p.receiptNo}.pdf';

  static Future<void> printReceipt(Payment p, int remaining, ReceiptSize size) async {
    await Printing.layoutPdf(
      name: _fileName(p),
      format: size == ReceiptSize.roll80 ? PdfPageFormat.roll80 : PdfPageFormat.a5,
      onLayout: (_) => build(p, remaining, size),
    );
    await AdminRepo.logEvent('print_receipt', 'وصل رقم ${p.receiptNo}');
  }

  static Future<void> shareReceipt(Payment p, int remaining, ReceiptSize size) async {
    final bytes = await build(p, remaining, size);
    await Printing.sharePdf(bytes: bytes, filename: _fileName(p));
    await AdminRepo.logEvent('share_receipt', 'وصل رقم ${p.receiptNo}');
  }
}

/// المتبقي بعد دفعة معينة (لإعادة طباعة وصل قديم بأرقامه الصحيحة وقتها)
int remainingAfter(Payment p, PatientBilling billing) {
  final paidUpTo = billing.payments
      .where((x) => !x.isCancelled && x.receiptNo <= p.receiptNo)
      .fold<int>(0, (s, x) => s + x.amount);
  return math.max(0, billing.total - paidUpTo);
}
