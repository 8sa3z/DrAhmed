import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/pdf_kit.dart';
import '../../models/clinical.dart';
import '../../models/models.dart';

/// تصدير السجل السريري الكامل للمريض PDF (A4)
class RecordPdf {
  static Future<Uint8List> build(Patient p, List<ClinicalSession> sessionsDesc, {required bool includePrivate}) async {
    await PdfKit.load();
    final w = PdfKit.words;
    final asc = sessionsDesc.reversed.toList();
    final current = ChartState.compute(asc, asc.length - 1);
    final grey = PdfColors.grey700;
    const base = 10.0;

    pw.Widget kv(String k, String v) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 95,
            child: w(k, pw.TextStyle(fontSize: base, color: grey)),
          ),
          pw.Expanded(child: w(v, const pw.TextStyle(fontSize: base))),
        ],
      ),
    );

    pw.Widget section(String title) => pw.Container(
      margin: const pw.EdgeInsets.only(top: 14, bottom: 6),
      padding: const pw.EdgeInsets.only(bottom: 3),
      decoration: pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: PdfKit.gold, width: 0.8)),
      ),
      child: w(title, pw.TextStyle(font: PdfKit.heading, fontSize: 13, color: PdfKit.gold)),
    );

    // ملخص المخطط الحالي: كل حالة والأسنان التي عليها
    final byStatus = <ToothStatus, List<int>>{};
    current.status.forEach((tooth, st) => byStatus.putIfAbsent(st, () => []).add(tooth));

    final doc = pw.Document(
      title: 'السجل السريري — ${p.fullName}',
      author: AppConfig.clinicName,
      theme: PdfKit.theme(),
    );
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(36, 32, 36, 36),
        textDirection: pw.TextDirection.rtl,
        header: (ctx) => ctx.pageNumber == 1
            ? pw.SizedBox()
            : pw.Container(
                margin: const pw.EdgeInsets.only(bottom: 8),
                child: w('${p.fullName} — السجل السريري', pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
              ),
        footer: (ctx) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            w('سري — للاستخدام الطبي فقط', const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
            pw.Text(
              '${ctx.pageNumber} / ${ctx.pagesCount}',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
            ),
          ],
        ),
        build: (ctx) => [
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Image(PdfKit.logo!, width: 56, height: 56),
              pw.SizedBox(width: 12),
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    w(AppConfig.clinicName, pw.TextStyle(font: PdfKit.heading, fontSize: 14, color: PdfKit.gold)),
                    w('السجل السريري الكامل', pw.TextStyle(font: PdfKit.heading, fontSize: 12)),
                    w('تاريخ التصدير: ${Fmt.dateTime(Baghdad.now())}', pw.TextStyle(fontSize: 8, color: grey)),
                  ],
                ),
              ),
            ],
          ),
          section('بيانات المريض'),
          kv('الاسم', '${p.fullName} — ملف ${p.fileNo}'),
          kv('العمر والجنس', '${p.age != null ? '${p.age} سنة' : '—'} · ${p.gender.label}'),
          kv('الهاتف', p.phone),
          if ((p.medicalNotes ?? '').isNotEmpty) kv('ملاحظات طبية', p.medicalNotes!),
          kv('نوع التقويم', '${p.applianceType?.label ?? '—'} · الفك: ${p.jaw?.label ?? '—'}'),
          kv('بدء العلاج', p.treatmentStartDate == null ? '—' : Fmt.date(p.treatmentStartDate!)),
          kv('المرحلة الحالية', '${TreatmentStage.label(p.stage)} (${(p.progress * 100).round()}%)'),
          kv('عدد الجلسات', '${asc.length}'),
          section('حالة الأسنان الحالية'),
          if (byStatus.isEmpty)
            w('لا توجد حالات مسجلة', pw.TextStyle(fontSize: base, color: grey))
          else
            for (final e in byStatus.entries) kv(e.key.label, (e.value..sort()).join('، ')),
          if (current.notes.isNotEmpty)
            for (final e in current.notes.entries)
              kv('ملاحظة سن ${e.key}', e.value.map((n) => n.note ?? '').join(' / ')),
          section('الجلسات'),
          for (var i = 0; i < asc.length; i++) _sessionBlock(asc[i], i + 1, includePrivate),
        ],
      ),
    );
    return doc.save();
  }

  static pw.Widget _sessionBlock(ClinicalSession s, int n, bool includePrivate) {
    final w = PdfKit.words;
    const small = pw.TextStyle(fontSize: 9);
    final grey = PdfColors.grey700;
    final changes = s.teeth.where((e) => e.status != ToothStatus.note).toList();
    final notes = s.teeth.where((e) => e.status == ToothStatus.note).toList();
    pw.Widget line(String k, String v) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 2),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(width: 80, child: w(k, pw.TextStyle(fontSize: 9, color: grey))),
          pw.Expanded(child: w(v, small)),
        ],
      ),
    );
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 8),
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey300, width: 0.6),
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          w(
            '$n. ${Fmt.dateLong(s.date)} — ${TreatmentStage.name(s.stage)}',
            pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold),
          ),
          if (s.doctorName != null || s.assistantName != null)
            line('الحاضرون', [?s.doctorName, if (s.assistantName != null) 'المساعد: ${s.assistantName}'].join(' · ')),
          for (final wi in s.wires) line('سلك ${wi.jawLabel}', wi.summary),
          for (final e in s.elastics)
            line('مطاط', '${e.summary}${(e.instructions ?? '').isNotEmpty ? ' — ${e.instructions}' : ''}'),
          if (s.procedures.isNotEmpty) line('الإجراءات', s.procedures.map((p) => p.name).join('، ')),
          if (changes.isNotEmpty) line('الأسنان', changes.map((e) => 'سن ${e.tooth} ${e.status.label}').join('، ')),
          for (final e in notes) line('سن ${e.tooth}', e.note ?? ''),
          if ((s.assistantNotes ?? '').isNotEmpty) line('ملاحظات المساعد', s.assistantNotes!),
          if ((s.doctorNotes ?? '').isNotEmpty) line('ملاحظات الطبيب', s.doctorNotes!),
          if (includePrivate && (s.privateNote ?? '').isNotEmpty) line('ملاحظة خاصة', s.privateNote!),
          if (s.createdByName != null) line('سجلها', s.createdByName!),
        ],
      ),
    );
  }

  static Future<void> share(Patient p, List<ClinicalSession> sessionsDesc, bool includePrivate) async {
    final bytes = await build(p, sessionsDesc, includePrivate: includePrivate);
    await Printing.sharePdf(bytes: bytes, filename: 'record-${p.fileNo}.pdf');
  }
}
