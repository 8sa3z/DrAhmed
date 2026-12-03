import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/providers.dart';
import '../../data/clinical_repo.dart';
import '../../data/media_repo.dart';
import '../../models/media.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

/// إضافة صور/أشعة: من الكاميرا (موبايل) أو المعرض أو ملف من الكمبيوتر.
/// الصور تُضغط قبل الرفع، ولا تُحفظ في معرض صور الجهاز.
Future<void> showMediaUploadDialog(BuildContext context, Patient patient, {String? sessionId}) => showDialog(
  context: context,
  barrierDismissible: false,
  builder: (_) => _UploadDialog(patient: patient, sessionId: sessionId),
);

class _UploadDialog extends ConsumerStatefulWidget {
  const _UploadDialog({required this.patient, this.sessionId});
  final Patient patient;
  final String? sessionId;
  @override
  ConsumerState<_UploadDialog> createState() => _UploadDialogState();
}

class _UploadDialogState extends ConsumerState<_UploadDialog> {
  MediaKind _kind = MediaKind.intraoralFront;
  late int _stage = widget.patient.stage;
  DateTime _date = Baghdad.today();
  String? _sessionId;
  bool _sessionTouched = false;
  final _notes = TextEditingController();
  final List<(String, Uint8List)> _files = [];
  bool _busy = false;
  int _done = 0;
  String? _error;
  final _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _sessionId = widget.sessionId;
    _sessionTouched = widget.sessionId != null;
  }

  Future<void> _pick(ImageSource source) async {
    try {
      final List<XFile> picked;
      if (source == ImageSource.camera) {
        final x = await _picker.pickImage(source: ImageSource.camera, preferredCameraDevice: CameraDevice.rear);
        picked = x == null ? [] : [x];
      } else {
        picked = await _picker.pickMultiImage();
      }
      for (final x in picked) {
        final bytes = await x.readAsBytes();
        _files.add((x.name, bytes));
      }
      setState(() {});
    } catch (e) {
      setState(() => _error = 'تعذر فتح الصور: ${friendlyError(e)}');
    }
  }

  Future<void> _upload() async {
    if (_files.isEmpty) return;
    setState(() {
      _busy = true;
      _done = 0;
      _error = null;
    });
    try {
      for (final f in List.of(_files)) {
        await MediaRepo.upload(
          patientId: widget.patient.id,
          bytes: f.$2,
          kind: _kind,
          stage: _stage,
          takenOn: _date,
          sessionId: _sessionId,
          notes: _notes.text,
        );
        setState(() {
          _files.remove(f);
          _done++;
        });
      }
      ref.read(mediaTickProvider.notifier).bump();
      if (mounted) {
        Navigator.pop(context);
        showSnack(context, 'تم رفع $_done صورة');
      }
    } catch (e) {
      ref.read(mediaTickProvider.notifier).bump();
      setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final sessions = ref.watch(patientSessionsProvider(widget.patient.id)).value ?? [];
    // اقتراح ربط الصور بجلسة نفس اليوم
    if (!_sessionTouched) {
      final sameDay = sessions.where((s) => s.date == _date).firstOrNull;
      _sessionId = sameDay?.id;
    }
    final mobile =
        !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

    return AlertDialog(
      title: Text('إضافة صور — ${widget.patient.fullName}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final g in MediaGroup.values) ...[
                Text(g.label, style: t.textTheme.labelLarge),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final k in MediaKind.values.where((k) => k.group == g))
                      ChoiceChip(
                        label: Text(k.label),
                        selected: _kind == k,
                        onSelected: _busy ? null : (_) => setState(() => _kind = k),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () async {
                              final d = await showDatePicker(
                                context: context,
                                initialDate: _date,
                                firstDate: DateTime(2015),
                                lastDate: Baghdad.today(),
                              );
                              if (d != null) setState(() => _date = DateTime.utc(d.year, d.month, d.day));
                            },
                      icon: const Icon(Icons.event),
                      label: Text(Fmt.date(_date)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _stage,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'المرحلة', isDense: true),
                      items: [
                        for (final st in TreatmentStage.optionsFor(_stage))
                          DropdownMenuItem(
                            value: st.id,
                            child: Text(TreatmentStage.label(st.id), overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: _busy ? null : (v) => setState(() => _stage = v ?? _stage),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String?>(
                initialValue: _sessionId,
                key: ValueKey(_sessionId),
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'ربط بجلسة', isDense: true),
                items: [
                  const DropdownMenuItem(value: null, child: Text('بدون ربط')),
                  for (final s in sessions.take(30))
                    DropdownMenuItem(
                      value: s.id,
                      child: Text(
                        '${Fmt.date(s.date)} — ${TreatmentStage.name(s.stage)}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _busy
                    ? null
                    : (v) => setState(() {
                        _sessionId = v;
                        _sessionTouched = true;
                      }),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _notes,
                enabled: !_busy,
                decoration: const InputDecoration(labelText: 'ملاحظات (اختياري)', isDense: true),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (mobile)
                    FilledButton.tonalIcon(
                      onPressed: _busy ? null : () => _pick(ImageSource.camera),
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('الكاميرا'),
                    ),
                  FilledButton.tonalIcon(
                    onPressed: _busy ? null : () => _pick(ImageSource.gallery),
                    icon: Icon(kIsWeb ? Icons.upload_file : Icons.photo_library_outlined),
                    label: Text(kIsWeb ? 'رفع ملفات من الكمبيوتر' : 'اختيار من المعرض'),
                  ),
                ],
              ),
              if (_files.isNotEmpty) ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 84,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _files.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) => Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.memory(_files[i].$2, width: 84, height: 84, fit: BoxFit.cover, cacheWidth: 200),
                        ),
                        if (!_busy)
                          PositionedDirectional(
                            top: 2,
                            end: 2,
                            child: InkWell(
                              onTap: () => setState(() => _files.removeAt(i)),
                              child: const CircleAvatar(
                                radius: 11,
                                backgroundColor: Colors.black54,
                                child: Icon(Icons.close, size: 14, color: Colors.white),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
              if (_busy) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(value: (_done + _files.length) == 0 ? null : _done / (_done + _files.length)),
                const SizedBox(height: 4),
                Text('جارٍ الضغط والرفع… ($_done من ${_done + _files.length})', style: t.textTheme.bodySmall),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(color: t.colorScheme.error, fontWeight: FontWeight.w600),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                'تُضغط الصور مع الحفاظ على جودة التشخيص، وتُحفظ في تخزين خاص ولا تُحفظ في معرض صور الجهاز.',
                style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.outline),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('إغلاق')),
        FilledButton.icon(
          onPressed: _busy || _files.isEmpty ? null : _upload,
          icon: const Icon(Icons.cloud_upload_outlined),
          label: Text(_files.isEmpty ? 'رفع' : 'رفع ${_files.length}'),
        ),
      ],
    );
  }
}
