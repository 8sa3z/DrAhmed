import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/arabic_words.dart';
import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/providers.dart';
import '../../core/pdf_kit.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import 'signature_pad.dart';

/// عرض سعر وخطة علاج (للطبيب فقط — فيه الكلفة)
class TreatmentQuote {
  TreatmentQuote({
    required this.id,
    required this.patientId,
    required this.totalCost,
    required this.downPayment,
    required this.installmentsCount,
    required this.createdAt,
    this.appliance,
    this.jaw,
    this.durationMonths,
    this.notes,
    this.signerName,
    this.signaturePng,
    this.signedAt,
  });
  final String id;
  final String patientId;
  final int totalCost;
  final int downPayment;
  final int installmentsCount;
  final DateTime createdAt;
  final String? appliance;
  final String? jaw;
  final int? durationMonths;
  final String? notes;
  final String? signerName;
  final String? signaturePng;
  final DateTime? signedAt;

  bool get isSigned => signedAt != null;
  int get monthly => installmentsCount == 0 ? 0 : ((totalCost - downPayment) / installmentsCount).ceil();

  factory TreatmentQuote.fromJson(Map<String, dynamic> j) => TreatmentQuote(
    id: j['id'] as String,
    patientId: j['patient_id'] as String,
    totalCost: (j['total_cost'] as num).toInt(),
    downPayment: (j['down_payment'] as num).toInt(),
    installmentsCount: (j['installments_count'] as num).toInt(),
    createdAt: Baghdad.parseInstant(j['created_at'] as String),
    appliance: j['appliance'] as String?,
    jaw: j['jaw'] as String?,
    durationMonths: (j['duration_months'] as num?)?.toInt(),
    notes: j['notes'] as String?,
    signerName: j['signer_name'] as String?,
    signaturePng: j['signature_png'] as String?,
    signedAt: j['signed_at'] == null ? null : Baghdad.parseInstant(j['signed_at'] as String),
  );
}

final quotesProvider = FutureProvider.autoDispose.family<List<TreatmentQuote>, String>((ref, pid) async {
  ref.watch(paymentsTickProvider);
  final rows = await supa.from('treatment_quotes').select().eq('patient_id', pid).order('created_at', ascending: false);
  return rows.map(TreatmentQuote.fromJson).toList();
});

const consentText =
    'أقرّ أنا الموقّع أدناه بأن الطبيب شرح لي خطة العلاج المقترحة ومدتها التقريبية وكلفتها وطريقة الدفع، '
    'وأن مدة العلاج تقديرية وقد تتغير حسب استجابة الأسنان والتزام المريض بالمواعيد والتعليمات '
    '(تنظيف الأسنان، المطاط، تجنب الأطعمة الصلبة). وأوافق على بدء العلاج وعلى الالتزام بمواعيد الأقساط المتفق عليها.';

class QuotePdf {
  static Future<Uint8List> build(Patient p, TreatmentQuote q) async {
    await PdfKit.load();
    final w = PdfKit.words;
    final grey = PdfColors.grey700;
    pw.Widget row(String k, String v, {bool strong = false}) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 3),
      child: pw.Row(
        children: [
          pw.SizedBox(width: 130, child: w(k, pw.TextStyle(fontSize: 11, color: grey))),
          pw.Expanded(
            child: w(v, pw.TextStyle(fontSize: strong ? 13 : 11, font: strong ? PdfKit.heading : null)),
          ),
        ],
      ),
    );
    final sig = q.signaturePng == null ? null : pw.MemoryImage(base64Decode(q.signaturePng!));
    final doc = pw.Document(title: 'خطة العلاج — ${p.fullName}', author: AppConfig.clinicName, theme: PdfKit.theme());
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(40, 36, 40, 36),
        textDirection: pw.TextDirection.rtl,
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Row(
              children: [
                pw.Image(PdfKit.logo!, width: 64, height: 64),
                pw.SizedBox(width: 12),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      w(AppConfig.clinicName, pw.TextStyle(font: PdfKit.heading, fontSize: 15, color: PdfKit.gold)),
                      w('خطة العلاج وعرض السعر', pw.TextStyle(font: PdfKit.heading, fontSize: 13)),
                      w('التاريخ: ${Fmt.date(q.createdAt)}', pw.TextStyle(fontSize: 9, color: grey)),
                    ],
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 18),
            pw.Container(height: 1.2, color: PdfKit.gold),
            pw.SizedBox(height: 12),
            row('اسم المريض', '${p.fullName} — ملف ${p.fileNo}', strong: true),
            if (p.age != null) row('العمر', '${p.age} سنة'),
            pw.SizedBox(height: 10),
            w('تفاصيل العلاج', pw.TextStyle(font: PdfKit.heading, fontSize: 13, color: PdfKit.gold)),
            pw.SizedBox(height: 4),
            if (q.appliance != null) row('نوع التقويم', q.appliance!),
            if (q.jaw != null) row('الفك', q.jaw!),
            if (q.durationMonths != null) row('المدة التقريبية', '${q.durationMonths} شهر'),
            pw.SizedBox(height: 10),
            w('الكلفة وطريقة الدفع', pw.TextStyle(font: PdfKit.heading, fontSize: 13, color: PdfKit.gold)),
            pw.SizedBox(height: 4),
            row('الكلفة الكلية', '${Fmt.iqd(q.totalCost)} (${ArabicWords.iqd(q.totalCost)})', strong: true),
            if (q.installmentsCount == 0)
              row('طريقة الدفع', 'دفعة واحدة')
            else ...[
              row('الدفعة الأولى', Fmt.iqd(q.downPayment)),
              row('الأقساط', '${q.installmentsCount} قسط شهري، كل قسط تقريباً ${Fmt.iqd(q.monthly)}'),
            ],
            if ((q.notes ?? '').isNotEmpty) ...[pw.SizedBox(height: 8), row('ملاحظات', q.notes!)],
            pw.SizedBox(height: 18),
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
              ),
              child: w(consentText, const pw.TextStyle(fontSize: 10, lineSpacing: 3)),
            ),
            pw.Spacer(),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      w('توقيع المريض أو ولي الأمر', pw.TextStyle(fontSize: 10, color: grey)),
                      pw.SizedBox(height: 4),
                      sig == null
                          ? pw.Container(
                              height: 60,
                              width: 200,
                              decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide())),
                            )
                          : pw.Image(sig, height: 70, width: 200, fit: pw.BoxFit.contain),
                      if (q.signerName != null) w(q.signerName!, const pw.TextStyle(fontSize: 10)),
                      if (q.signedAt != null)
                        w('وقّع بتاريخ ${Fmt.dateTime(q.signedAt!)}', pw.TextStyle(fontSize: 8, color: grey)),
                    ],
                  ),
                ),
                pw.SizedBox(width: 30),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      w('الطبيب المعالج', pw.TextStyle(fontSize: 10, color: grey)),
                      pw.SizedBox(height: 50),
                      w('د. أحمد عبدالواحد شيخو', const pw.TextStyle(fontSize: 11)),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    return doc.save();
  }

  static Future<void> share(Patient p, TreatmentQuote q) async =>
      Printing.sharePdf(bytes: await build(p, q), filename: 'treatment-plan-${p.fileNo}.pdf');
  static Future<void> printIt(Patient p, TreatmentQuote q) async =>
      Printing.layoutPdf(onLayout: (_) => build(p, q), name: 'خطة العلاج ${p.fullName}');
}

/// إنشاء عرض جديد ثم (اختيارياً) التوقيع عليه
Future<void> showNewQuoteDialog(BuildContext context, WidgetRef ref, Patient p) async {
  final q = await showDialog<TreatmentQuote>(
    context: context,
    builder: (_) => _QuoteForm(patient: p),
  );
  if (q == null || !context.mounted) return;
  ref.invalidate(quotesProvider(p.id));
  await showQuoteActions(context, ref, p, q);
}

Future<void> showQuoteActions(BuildContext context, WidgetRef ref, Patient p, TreatmentQuote q) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('خطة العلاج — ${Fmt.iqd(q.totalCost)}', style: Theme.of(c).textTheme.titleMedium),
            Text(q.isSigned ? 'موقّعة ${Fmt.dateTime(q.signedAt!)}' : 'غير موقّعة بعد'),
            const SizedBox(height: 14),
            if (!q.isSigned)
              FilledButton.icon(
                onPressed: () async {
                  Navigator.pop(c);
                  final signed = await showDialog<TreatmentQuote>(
                    context: context,
                    builder: (_) => _SignDialog(patient: p, quote: q),
                  );
                  if (signed != null && context.mounted) {
                    ref.invalidate(quotesProvider(p.id));
                    await showQuoteActions(context, ref, p, signed);
                  }
                },
                icon: const Icon(Icons.draw_outlined),
                label: const Text('توقيع المريض أو ولي الأمر'),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => QuotePdf.printIt(p, q),
                    icon: const Icon(Icons.print_outlined),
                    label: const Text('طباعة'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => QuotePdf.share(p, q),
                    icon: const Icon(Icons.share_outlined),
                    label: const Text('مشاركة PDF'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _QuoteForm extends StatefulWidget {
  const _QuoteForm({required this.patient});
  final Patient patient;
  @override
  State<_QuoteForm> createState() => _QuoteFormState();
}

class _QuoteFormState extends State<_QuoteForm> {
  late ApplianceType? _appliance = widget.patient.applianceType ?? ApplianceType.metal;
  late JawType? _jaw = widget.patient.jaw ?? JawType.both;
  late final _months = TextEditingController(text: '${widget.patient.expectedDurationMonths ?? 18}');
  final _total = TextEditingController();
  final _down = TextEditingController();
  final _count = TextEditingController(text: '12');
  final _notes = TextEditingController();
  bool _busy = false;
  String? _error;

  int get total => Fmt.parseAmount(_total.text) ?? 0;
  int get down => Fmt.parseAmount(_down.text) ?? 0;
  int get count => int.tryParse(Fmt.toWesternDigits(_count.text)) ?? 0;

  Future<void> _save() async {
    if (total <= 0) return setState(() => _error = 'اكتب الكلفة الكلية');
    if (down > total) return setState(() => _error = 'الدفعة الأولى أكبر من الكلفة');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final row = await supa
          .from('treatment_quotes')
          .insert({
            'patient_id': widget.patient.id,
            'appliance': _appliance?.label,
            'jaw': _jaw?.label,
            'duration_months': int.tryParse(Fmt.toWesternDigits(_months.text)),
            'total_cost': total,
            'down_payment': count == 0 ? total : down,
            'installments_count': count,
            'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
          })
          .select()
          .single();
      if (mounted) Navigator.pop(context, TreatmentQuote.fromJson(row));
    } catch (e) {
      setState(() {
        _busy = false;
        _error = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final monthly = count == 0 ? 0 : ((total - down) / count).ceil();
    return AlertDialog(
      title: Text('خطة علاج وعرض سعر — ${widget.patient.fullName}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<ApplianceType>(
                      initialValue: _appliance,
                      decoration: const InputDecoration(labelText: 'نوع التقويم'),
                      items: [for (final a in ApplianceType.values) DropdownMenuItem(value: a, child: Text(a.label))],
                      onChanged: (v) => setState(() => _appliance = v),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<JawType>(
                      initialValue: _jaw,
                      decoration: const InputDecoration(labelText: 'الفك'),
                      items: [for (final j in JawType.values) DropdownMenuItem(value: j, child: Text(j.label))],
                      onChanged: (v) => setState(() => _jaw = v),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _months,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'المدة التقريبية', suffixText: 'شهر'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _total,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'الكلفة الكلية',
                  suffixText: 'د.ع',
                  helperText: total > 0 ? ArabicWords.iqd(total) : null,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _down,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: 'الدفعة الأولى', suffixText: 'د.ع'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _count,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: 'عدد الأقساط', helperText: '0 = دفعة واحدة'),
                    ),
                  ),
                ],
              ),
              if (count > 0 && total > 0) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.gold.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text('القسط الشهري تقريباً: ${Fmt.iqd(monthly)}', style: t.textTheme.titleSmall),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'ملاحظات (اختياري)'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: TextStyle(color: t.colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(onPressed: _busy ? null : _save, child: const Text('حفظ العرض')),
      ],
    );
  }
}

class _SignDialog extends StatefulWidget {
  const _SignDialog({required this.patient, required this.quote});
  final Patient patient;
  final TreatmentQuote quote;
  @override
  State<_SignDialog> createState() => _SignDialogState();
}

class _SignDialogState extends State<_SignDialog> {
  final _pad = SignatureController();
  late final _name = TextEditingController(text: widget.patient.isMinor ? '' : widget.patient.fullName);
  bool _busy = false;

  @override
  void dispose() {
    _pad.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final png = await _pad.toPng();
    if (png == null) return;
    setState(() => _busy = true);
    try {
      final row = await supa
          .from('treatment_quotes')
          .update({
            'signer_name': _name.text.trim(),
            'signature_png': base64Encode(png),
            'signed_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', widget.quote.id)
          .select()
          .single();
      if (mounted) Navigator.pop(context, TreatmentQuote.fromJson(row));
    } catch (e) {
      setState(() => _busy = false);
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return AlertDialog(
      title: const Text('موافقة على خطة العلاج'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${widget.quote.appliance ?? ''} · ${Fmt.iqd(widget.quote.totalCost)}'
                '${widget.quote.installmentsCount > 0 ? ' · ${widget.quote.installmentsCount} قسط' : ''}',
                style: t.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Text(consentText, style: t.textTheme.bodySmall?.copyWith(height: 1.6)),
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(labelText: widget.patient.isMinor ? 'اسم ولي الأمر' : 'اسم الموقّع'),
              ),
              const SizedBox(height: 12),
              SignaturePad(controller: _pad),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: _pad.clear,
                  icon: const Icon(Icons.refresh),
                  label: const Text('مسح التوقيع'),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        AnimatedBuilder(
          animation: _pad,
          builder: (_, _) => FilledButton(
            onPressed: _busy || _pad.isEmpty || _name.text.trim().length < 3 ? null : _save,
            child: const Text('حفظ التوقيع'),
          ),
        ),
      ],
    );
  }
}

/// قائمة عروض المريض (تبويب الدفعات عند الطبيب)
class QuotesSection extends ConsumerWidget {
  const QuotesSection({super.key, required this.patient});
  final Patient patient;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(quotesProvider(patient.id));
    return SectionCard(
      title: 'خطط العلاج وعروض السعر',
      icon: Icons.description_outlined,
      trailing: TextButton.icon(
        onPressed: () => showNewQuoteDialog(context, ref, patient),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('عرض جديد'),
      ),
      child: list.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(error: e),
        data: (items) => items.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(8),
                child: Text('ماكو عروض. سوّي عرض بعد الاستشارة حتى ياخذه المريض.'),
              )
            : Column(
                children: [
                  for (final q in items)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: (q.isSigned ? AppColors.success : AppColors.warning).withValues(alpha: 0.13),
                        child: Icon(
                          q.isSigned ? Icons.verified_outlined : Icons.edit_document,
                          color: q.isSigned ? AppColors.success : AppColors.warning,
                        ),
                      ),
                      title: Text('${q.appliance ?? 'خطة علاج'} · ${Fmt.iqd(q.totalCost)}'),
                      subtitle: Text(
                        '${Fmt.date(q.createdAt)} · ${q.isSigned ? 'موقّعة من ${q.signerName ?? ''}' : 'غير موقّعة'}',
                      ),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => showQuoteActions(context, ref, patient, q),
                    ),
                ],
              ),
      ),
    );
  }
}
