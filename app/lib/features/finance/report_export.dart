import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/config.dart';
import '../../core/file_saver.dart';
import '../../core/format.dart';
import '../../core/pdf_kit.dart';
import '../../core/xlsx_writer.dart';
import '../../models/finance.dart';

/// تصدير التقرير المالي PDF و Excel
class ReportExport {
  static String _period(FinanceReport r) =>
      '${Fmt.date(DateTime.parse(r.raw['from'] as String))} – ${Fmt.date(DateTime.parse(r.raw['to'] as String))}';

  static Future<void> pdf(FinanceReport r, List<AccountBalance> balances) async {
    await PdfKit.load();
    final w = PdfKit.words;
    const base = pw.TextStyle(fontSize: 10);
    pw.Widget section(String s) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
      child: w(s, pw.TextStyle(font: PdfKit.heading, fontSize: 13, color: PdfKit.gold)),
    );
    pw.Widget table(List<String> head, List<List<String>> rows) => pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.grey200),
          children: [
            for (final h in head)
              pw.Padding(
                padding: const pw.EdgeInsets.all(4),
                child: w(h, pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
              ),
          ],
        ),
        for (final row in rows)
          pw.TableRow(
            children: [
              for (final c in row)
                pw.Padding(padding: const pw.EdgeInsets.all(4), child: w(c, const pw.TextStyle(fontSize: 9))),
            ],
          ),
      ],
    );
    final doc = pw.Document(title: 'التقرير المالي', theme: PdfKit.theme());
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(32),
        footer: (c) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            w('سري — للطبيب فقط', const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
            pw.Text(
              '${c.pageNumber}/${c.pagesCount}',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
            ),
          ],
        ),
        build: (_) => [
          pw.Row(
            children: [
              pw.Image(PdfKit.logo!, width: 50, height: 50),
              pw.SizedBox(width: 10),
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    w(AppConfig.clinicName, pw.TextStyle(font: PdfKit.heading, fontSize: 13, color: PdfKit.gold)),
                    w('التقرير المالي: ${_period(r)}', pw.TextStyle(font: PdfKit.heading, fontSize: 12)),
                    w(
                      'تاريخ الإصدار: ${Fmt.dateTime(Baghdad.now())}',
                      const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
                    ),
                  ],
                ),
              ),
            ],
          ),
          section('الملخص'),
          table(
            ['البند', 'المبلغ'],
            [
              ['المقبوضات (${r.receiptsCount} دفعة)', Fmt.iqd(r.receipts.round())],
              ['المصروفات (${r.expensesCount})', Fmt.iqd(r.expenses.round())],
              ['صافي الربح', Fmt.iqd(r.net.round())],
              ['ديون المرضى المتبقية', Fmt.iqd(r.debtsTotal.round())],
              ['المتأخرات (${r.overduePatients} مريض)', Fmt.iqd(r.overdueTotal.round())],
              ['فروقات إغلاق الصندوق', Fmt.iqd(r.closingDifferences.round())],
            ],
          ),
          section('المصروفات حسب التصنيف'),
          table(
            ['التصنيف', 'المبلغ'],
            [
              for (final (n, v) in r.byCategory) [n, Fmt.iqd(v.round())],
            ],
          ),
          section('المقبوضات حسب طريقة الدفع'),
          table(
            ['الطريقة', 'العدد', 'المبلغ'],
            [
              for (final (m, v, c) in r.byMethod) [m.label, '$c', Fmt.iqd(v.round())],
            ],
          ),
          section('الإيراد الشهري'),
          table(
            ['الشهر', 'المقبوضات', 'المصروفات', 'الصافي', 'السنة السابقة'],
            [
              for (final d in r.monthly.reversed)
                [
                  Fmt.monthYear(DateTime.utc(int.parse(d.month.substring(0, 4)), int.parse(d.month.substring(5)))),
                  Fmt.number(d.receipts),
                  Fmt.number(d.expenses),
                  Fmt.number(d.receipts - d.expenses),
                  Fmt.number(d.prevYear),
                ],
            ],
          ),
          section('أرصدة الحسابات الحالية'),
          table(
            ['الحساب', 'الرصيد'],
            [
              for (final a in balances) [a.name, money(a.balance, a.currency)],
            ],
          ),
          pw.SizedBox(height: 6),
          w(
            'المصروفات بالدولار محوّلة للدينار بسعر الصرف وقت العملية.',
            base.copyWith(fontSize: 8, color: PdfColors.grey600),
          ),
        ],
      ),
    );
    final bytes = await doc.save();
    await Printing.sharePdf(bytes: bytes, filename: 'finance-report-${r.raw['from']}-${r.raw['to']}.pdf');
  }

  static Future<void> excel(FinanceReport r, List<AccountBalance> balances) async {
    final summary = XlsxSheet('الملخص')
      ..add(['البند', 'المبلغ (د.ع)'])
      ..add(['الفترة', _period(r)])
      ..add(['المقبوضات', r.receipts.round()])
      ..add(['عدد الدفعات', r.receiptsCount])
      ..add(['المصروفات', r.expenses.round()])
      ..add(['صافي الربح', r.net.round()])
      ..add(['ديون المرضى المتبقية', r.debtsTotal.round()])
      ..add(['المتأخرات', r.overdueTotal.round()])
      ..add(['فروقات الإغلاق', r.closingDifferences.round()]);
    final cats = XlsxSheet('المصروفات حسب التصنيف')..add(['التصنيف', 'المبلغ (د.ع)']);
    for (final (n, v) in r.byCategory) {
      cats.add([n, v.round()]);
    }
    final methods = XlsxSheet('طرق الدفع')..add(['الطريقة', 'العدد', 'المبلغ (د.ع)']);
    for (final (m, v, c) in r.byMethod) {
      methods.add([m.label, c, v.round()]);
    }
    final monthly = XlsxSheet('شهري')..add(['الشهر', 'المقبوضات', 'المصروفات', 'الصافي', 'مقبوضات السنة السابقة']);
    for (final d in r.monthly) {
      monthly.add([
        d.month,
        d.receipts.round(),
        d.expenses.round(),
        (d.receipts - d.expenses).round(),
        d.prevYear.round(),
      ]);
    }
    final accounts = XlsxSheet('الأرصدة')..add(['الحساب', 'العملة', 'الرصيد']);
    for (final a in balances) {
      accounts.add([a.name, a.currency == 'USD' ? 'دولار' : 'دينار', a.balance]);
    }
    final bytes = XlsxWriter.build([summary, cats, methods, monthly, accounts]);
    await FileSaver.save(
      bytes,
      'finance-report-${r.raw['from']}-${r.raw['to']}.xlsx',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
  }
}
