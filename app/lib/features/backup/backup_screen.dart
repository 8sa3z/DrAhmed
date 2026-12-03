import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/file_saver.dart';
import '../../core/format.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/common.dart';

class BackupInfo {
  BackupInfo(this.id, this.kind, this.createdAt, this.sizeBytes, this.rowCounts, this.createdByName);
  final String id;
  final String kind;
  final DateTime createdAt;
  final int sizeBytes;
  final Map<String, dynamic> rowCounts;
  final String? createdByName;

  String get kindLabel => switch (kind) {
    'auto' => 'تلقائية (ليلية)',
    'manual' => 'يدوية',
    _ => 'أمان قبل الاسترجاع',
  };
  int count(String t) => (rowCounts[t] as num?)?.toInt() ?? 0;
}

final backupsProvider = FutureProvider.autoDispose<List<BackupInfo>>((ref) async {
  final rows = await supa
      .from('backups')
      .select('id, kind, created_at, size_bytes, row_counts, profiles(full_name)')
      .order('created_at', ascending: false)
      .limit(60);
  return rows
      .map(
        (r) => BackupInfo(
          r['id'] as String,
          r['kind'] as String,
          Baghdad.parseInstant(r['created_at'] as String),
          (r['size_bytes'] as num).toInt(),
          (r['row_counts'] as Map).cast<String, dynamic>(),
          (r['profiles'] as Map?)?['full_name'] as String?,
        ),
      )
      .toList();
});

class BackupRepo {
  static Future<String> create() async => await supa.rpc('create_backup', params: {'p_kind': 'manual'}) as String;

  static Future<Map<String, dynamic>> fetch(String id) async =>
      ((await supa.rpc('get_backup', params: {'p_id': id})) as Map).cast<String, dynamic>();

  static Future<void> resetClinic() => supa.rpc('reset_clinic_data', params: {'p_confirm': 'تصفير'});

  static Future<Map<String, dynamic>> restore(Map<String, dynamic> data) async =>
      ((await supa.rpc('restore_backup', params: {'p_data': data, 'p_confirm': 'استرجاع'})) as Map)
          .cast<String, dynamic>();

  /// ملف مضغوط فيه backup.json
  static Uint8List toZip(Map<String, dynamic> data) {
    final bytes = utf8.encode(jsonEncode(data));
    final archive = Archive()..addFile(ArchiveFile('backup.json', bytes.length, bytes));
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  static Map<String, dynamic> fromFile(Uint8List bytes) {
    String text;
    if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
      final archive = ZipDecoder().decodeBytes(bytes);
      final f = archive.files.firstWhere(
        (f) => f.name.endsWith('.json'),
        orElse: () => throw const FormatException('الملف المضغوط ما بيه نسخة احتياطية'),
      );
      text = utf8.decode(f.content);
    } else {
      text = utf8.decode(bytes);
    }
    final data = jsonDecode(text);
    if (data is! Map || data['format'] != 'saber-clinic-backup') {
      throw const FormatException('هذا الملف مو نسخة احتياطية من نظام العيادة');
    }
    return data.cast<String, dynamic>();
  }

  static String fileName(DateTime at) {
    String two(int v) => v.toString().padLeft(2, '0');
    return 'saber-backup-${at.year}-${two(at.month)}-${two(at.day)}_${two(at.hour)}${two(at.minute)}.zip';
  }
}

String _size(int b) => b < 1024 * 1024 ? '${(b / 1024).ceil()} KB' : '${(b / 1024 / 1024).toStringAsFixed(1)} MB';

/// النسخ الاحتياطي والاسترجاع (الطبيب فقط)
class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});
  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool _busy = false;
  String? _busyText;

  Future<void> _run(String text, Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _busyText = text;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _download(String id, DateTime at) => _run('جارٍ تجهيز الملف…', () async {
    final data = await BackupRepo.fetch(id);
    await FileSaver.save(BackupRepo.toZip(data), BackupRepo.fileName(at), 'application/zip');
  });

  Future<void> _createNow() => _run('جارٍ أخذ نسخة…', () async {
    final id = await BackupRepo.create();
    ref.invalidate(backupsProvider);
    if (!mounted) return;
    showSnack(context, 'تم حفظ النسخة بالسيرفر');
    final dl = await confirmDialog(
      context,
      'تنزيل النسخة',
      'تريد تنزيل نسخة على جهازك هم؟ يفضل تحتفظ بنسخة خارج السيرفر (فلاش أو Google Drive).',
      confirm: 'تنزيل',
    );
    if (dl) await _download(id, Baghdad.now());
  });

  Future<void> _restore(Map<String, dynamic> data, String source) async {
    final counts = (data['row_counts'] as Map?)?.cast<String, dynamic>() ?? {};
    final at = data['created_at'] is String ? Baghdad.parseInstant(data['created_at'] as String) : null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _RestoreConfirmDialog(source: source, at: at, counts: counts),
    );
    if (ok != true) return;
    await _run('جارٍ الاسترجاع… لا تسكّر الصفحة', () async {
      await BackupRepo.restore(data);
      ref.invalidate(backupsProvider);
      // كل البيانات تغيرت: تحديث كل الشاشات
      for (final p in [
        appointmentsTickProvider,
        patientsTickProvider,
        paymentsTickProvider,
        sessionsTickProvider,
        mediaTickProvider,
        financeTickProvider,
        inventoryTickProvider,
        messagesTickProvider,
      ]) {
        ref.read(p.notifier).bump();
      }
      ref.invalidate(settingsProvider);
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            icon: const Icon(Icons.check_circle, color: AppColors.success, size: 40),
            title: const Text('تم الاسترجاع'),
            content: const Text(
              'رجعت البيانات مثل ما كانت بوقت النسخة. وقبل الاسترجاع انحفظت نسخة «أمان» من الوضع السابق، إذا احتجت ترجع.',
            ),
            actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('تمام'))],
          ),
        );
      }
    });
  }

  Future<void> _restoreFromFile() async {
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['zip', 'json']);
    if (f == null) return;
    Map<String, dynamic> data;
    try {
      data = BackupRepo.fromFile(await f.readAsBytes());
    } catch (e) {
      if (mounted) showSnack(context, e is FormatException ? e.message : 'تعذر قراءة الملف', error: true);
      return;
    }
    await _restore(data, 'الملف ${f.name}');
  }

  /// كل الصور والأشعة بملف مضغوط، مجلد لكل مريض
  Future<void> _downloadPhotos() async {
    final rows = await supa
        .from('patient_media')
        .select('storage_path, kind, taken_on, patients(file_no, full_name)')
        .order('taken_on', ascending: true);
    if (rows.isEmpty) {
      if (mounted) showSnack(context, 'ماكو صور لحد الآن');
      return;
    }
    final archive = Archive();
    var done = 0;
    var failed = 0;
    setState(() {
      _busy = true;
      _busyText = 'جارٍ تنزيل الصور… 0 / ${rows.length}';
    });
    try {
      final store = supa.storage.from('patient-media');
      final used = <String>{};
      for (final r in rows) {
        final pt = (r['patients'] as Map?) ?? {};
        final folder =
            'ملف-${pt['file_no']}-${(pt['full_name'] as String? ?? '').replaceAll(RegExp(r'[\\/:*?"<>|]'), '')}';
        var name = '$folder/${r['taken_on']}-${r['kind']}.jpg';
        for (var i = 2; used.contains(name); i++) {
          name = '$folder/${r['taken_on']}-${r['kind']}-$i.jpg';
        }
        used.add(name);
        try {
          final bytes = await store.download(r['storage_path'] as String);
          archive.addFile(ArchiveFile(name, bytes.length, bytes));
        } catch (_) {
          failed++;
        }
        done++;
        if (mounted) setState(() => _busyText = 'جارٍ تنزيل الصور… $done / ${rows.length}');
      }
      final zip = Uint8List.fromList(ZipEncoder().encode(archive));
      final now = Baghdad.now();
      await FileSaver.save(
        zip,
        'saber-photos-${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}.zip',
        'application/zip',
      );
      if (mounted) {
        showSnack(
          context,
          failed == 0 ? 'نزلت ${rows.length} صورة' : 'نزلت ${rows.length - failed} صورة، وتعذر $failed',
          error: failed > 0,
        );
      }
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetClinic() async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) => AlertDialog(
          icon: const Icon(Icons.warning_amber_rounded, color: AppColors.danger, size: 40),
          title: const Text('تصفير بيانات العيادة'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('كل المرضى والمواعيد والدفعات والجلسات والمصروفات والمخزن راح تنمسح.'),
                const SizedBox(height: 12),
                TextField(
                  controller: c,
                  onChanged: (_) => setD(() {}),
                  decoration: const InputDecoration(labelText: 'للتأكيد اكتب: تصفير'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
              onPressed: c.text.trim() == 'تصفير' ? () => Navigator.pop(d, true) : null,
              child: const Text('تصفير'),
            ),
          ],
        ),
      ),
    );
    c.dispose();
    if (ok != true) return;
    await _run('جارٍ التصفير… لا تسكّر الصفحة', () async {
      await BackupRepo.resetClinic();
      ref.invalidate(backupsProvider);
      for (final p in [
        appointmentsTickProvider,
        patientsTickProvider,
        paymentsTickProvider,
        sessionsTickProvider,
        mediaTickProvider,
        financeTickProvider,
        inventoryTickProvider,
        messagesTickProvider,
        notificationsTickProvider,
      ]) {
        ref.read(p.notifier).bump();
      }
      if (mounted) showSnack(context, 'تم التصفير. انحفظت نسخة أمان قبلها');
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final list = ref.watch(backupsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('النسخ الاحتياطي'), actions: const [SearchAction()]),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              PageBody(
                maxWidth: 860,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor: AppColors.gold.withValues(alpha: 0.15),
                                  child: const Icon(Icons.backup_outlined, color: AppColors.goldDeep),
                                ),
                                const SizedBox(width: 12),
                                Expanded(child: Text('بيانات العيادة بأمان', style: t.textTheme.titleMedium)),
                              ],
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              '• كل ليلة الساعة 12 تنحفظ نسخة تلقائية بالسيرفر، وتبقى آخر 30 نسخة.\n'
                              '• النسخة تشمل المرضى، المواعيد، الدفعات، السجل السريري، المالية، المخزن والإعدادات.\n'
                              '• الصور والأشعة محفوظة بالتخزين ولا تنمسح عند الاسترجاع، ونسختها تنزل بزر «تنزيل نسخة من الصور».\n'
                              '• يُنصح تنزّل نسخة على جهازك مرة بالأسبوع وتحفظها بمكان ثاني.',
                            ),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                FilledButton.icon(
                                  onPressed: _busy ? null : _createNow,
                                  icon: const Icon(Icons.cloud_upload_outlined),
                                  label: const Text('نسخة احتياطية الآن'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _busy ? null : _downloadPhotos,
                                  icon: const Icon(Icons.photo_library_outlined),
                                  label: const Text('تنزيل نسخة من الصور والأشعة'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _busy ? null : _restoreFromFile,
                                  icon: const Icon(Icons.file_open_outlined),
                                  label: const Text('استرجاع من ملف'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text('النسخ المحفوظة بالسيرفر', style: t.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    list.when(
                      loading: () => const LoadingView(),
                      error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(backupsProvider)),
                      data: (items) {
                        if (items.isEmpty) {
                          return const EmptyState(
                            message: 'ماكو نسخ لحد الآن. أول نسخة تلقائية الليلة.',
                            icon: Icons.cloud_off_outlined,
                          );
                        }
                        return Column(
                          children: [
                            for (final b in items)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _BackupTile(
                                  b: b,
                                  busy: _busy,
                                  onDownload: () => _download(b.id, b.createdAt),
                                  onRestore: () => _run('جارٍ تحميل النسخة…', () async {
                                    final data = await BackupRepo.fetch(b.id);
                                    if (mounted) {
                                      setState(() => _busy = false);
                                      await _restore(data, 'نسخة ${Fmt.dateTime(b.createdAt)}');
                                    }
                                  }),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 28),
                    Card(
                      color: AppColors.danger.withValues(alpha: 0.06),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(color: AppColors.danger.withValues(alpha: 0.3)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.restart_alt, color: AppColors.danger),
                                const SizedBox(width: 8),
                                Text(
                                  'تصفير بيانات العيادة',
                                  style: t.textTheme.titleMedium?.copyWith(color: AppColors.danger),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'يمسح كل المرضى والمواعيد والدفعات والجلسات والمصروفات والمخزن، حتى تبدي من الصفر (مثلاً بعد التجربة). '
                              'يبقى: حسابات الموظفين، الإعدادات، مراحل العلاج، الحسابات المالية والتصنيفات. '
                              'قبل التصفير تنحفظ نسخة «أمان» تلقائياً.',
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                              onPressed: _busy ? null : _resetClinic,
                              icon: const Icon(Icons.delete_sweep_outlined),
                              label: const Text('تصفير البيانات'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_busy)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black38,
                child: Center(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [const CircularProgressIndicator(), const SizedBox(width: 16), Text(_busyText ?? '')],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BackupTile extends StatelessWidget {
  const _BackupTile({required this.b, required this.busy, required this.onDownload, required this.onRestore});
  final BackupInfo b;
  final bool busy;
  final VoidCallback onDownload;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final color = switch (b.kind) {
      'auto' => AppColors.info,
      'manual' => AppColors.goldDeep,
      _ => AppColors.warning,
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: color.withValues(alpha: 0.13),
              child: Icon(
                b.kind == 'auto'
                    ? Icons.schedule
                    : b.kind == 'manual'
                    ? Icons.touch_app_outlined
                    : Icons.shield_outlined,
                color: color,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(Fmt.dateTime(b.createdAt), style: t.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    [
                      b.kindLabel,
                      ?b.createdByName,
                      '${Fmt.number(b.count('patients'))} مريض',
                      '${Fmt.number(b.count('payments'))} دفعة',
                      _size(b.sizeBytes),
                    ].join(' · '),
                    style: t.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'تنزيل',
              onPressed: busy ? null : onDownload,
              icon: const Icon(Icons.download_outlined),
            ),
            IconButton(
              tooltip: 'استرجاع هذي النسخة',
              onPressed: busy ? null : onRestore,
              icon: const Icon(Icons.settings_backup_restore),
            ),
          ],
        ),
      ),
    );
  }
}

class _RestoreConfirmDialog extends StatefulWidget {
  const _RestoreConfirmDialog({required this.source, required this.at, required this.counts});
  final String source;
  final DateTime? at;
  final Map<String, dynamic> counts;
  @override
  State<_RestoreConfirmDialog> createState() => _RestoreConfirmDialogState();
}

class _RestoreConfirmDialogState extends State<_RestoreConfirmDialog> {
  final _c = TextEditingController();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  int _n(String k) => (widget.counts[k] as num?)?.toInt() ?? 0;

  @override
  Widget build(BuildContext context) {
    final ok = _c.text.trim() == 'استرجاع';
    return AlertDialog(
      icon: const Icon(Icons.warning_amber_rounded, color: AppColors.danger, size: 40),
      title: const Text('استرجاع نسخة احتياطية'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('المصدر: ${widget.source}'),
            if (widget.at != null) Text('تاريخ النسخة: ${Fmt.dateTime(widget.at!)}'),
            const SizedBox(height: 6),
            Text(
              'فيها: ${Fmt.number(_n('patients'))} مريض · ${Fmt.number(_n('appointments'))} موعد · '
              '${Fmt.number(_n('payments'))} دفعة · ${Fmt.number(_n('clinical_sessions'))} جلسة',
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                'كل البيانات الحالية راح تتبدل ببيانات هذي النسخة، وأي شي انضاف بعدها يروح. '
                'قبل الاسترجاع تنحفظ نسخة «أمان» تلقائياً حتى تكدر ترجع إذا احتجت.',
                style: TextStyle(color: AppColors.danger),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _c,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'للتأكيد اكتب: استرجاع'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: ok ? () => Navigator.pop(context, true) : null,
          child: const Text('استرجاع'),
        ),
      ],
    );
  }
}
