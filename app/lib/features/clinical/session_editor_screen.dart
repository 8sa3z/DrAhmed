import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/providers.dart';
import '../../data/clinical_repo.dart';
import '../../data/repositories.dart';
import '../../models/clinical.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../media/media_tab.dart';
import '../media/upload_dialog.dart';
import 'dental_chart.dart';

class SessionEditorScreen extends ConsumerWidget {
  const SessionEditorScreen({super.key, required this.patientId, this.sessionId});
  final String patientId;
  final String? sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final patient = ref.watch(patientProvider(patientId));
    final sessions = ref.watch(patientSessionsProvider(patientId));
    final types = ref.watch(procedureTypesProvider);
    final staff = ref.watch(staffProvider);
    final err = patient.error ?? sessions.error;
    if (err != null) {
      return Scaffold(
        appBar: AppBar(),
        body: ErrorView(error: err),
      );
    }
    if (!patient.hasValue || !sessions.hasValue || !types.hasValue || !staff.hasValue) {
      return Scaffold(appBar: AppBar(), body: const LoadingView());
    }
    final asc = sessions.value!.reversed.toList();
    ClinicalSession? existing;
    var baseUpTo = asc.length - 1;
    if (sessionId != null) {
      final idx = asc.indexWhere((s) => s.id == sessionId);
      if (idx < 0) {
        return Scaffold(
          appBar: AppBar(),
          body: const EmptyState(message: 'الجلسة غير موجودة'),
        );
      }
      existing = asc[idx];
      baseUpTo = idx - 1;
    }
    return _SessionForm(
      key: ValueKey('${sessionId ?? 'new'}-$patientId'),
      patient: patient.value!,
      existing: existing,
      previous: baseUpTo >= 0 ? asc[baseUpTo] : null,
      base: ChartState.compute(asc, baseUpTo),
      types: types.value!,
      staff: staff.value!,
    );
  }
}

class _SessionForm extends ConsumerStatefulWidget {
  const _SessionForm({
    super.key,
    required this.patient,
    required this.existing,
    required this.previous,
    required this.base,
    required this.types,
    required this.staff,
  });

  final Patient patient;
  final ClinicalSession? existing;
  final ClinicalSession? previous;
  final ChartState base;
  final List<ProcedureType> types;
  final List<Profile> staff;

  @override
  ConsumerState<_SessionForm> createState() => _SessionFormState();
}

class _SessionFormState extends ConsumerState<_SessionForm> {
  late DateTime _date;
  late int _stage;
  String? _doctorId;
  String? _assistantId;
  final Map<String, WireEntry?> _wires = {'upper': null, 'lower': null};
  final List<ElasticEntry> _elastics = [];
  final Map<String, SessionProcedure> _procedures = {};
  late List<ProcedureType> _types = widget.types;
  // تغييرات الأسنان في هذه الجلسة: سن → (حالة، ملاحظة)
  final Map<int, ToothStatus?> _toothChange = {};
  final Map<int, String> _toothNote = {};
  final _assistantNotes = TextEditingController();
  final _doctorNotes = TextEditingController();
  final _privateNote = TextEditingController();
  late Dentition _dentition = Dentition.forAge(widget.patient.age);
  bool _bookNext = false;
  late DateTime _nextDate;
  TimeOfDay _nextTime = const TimeOfDay(hour: 16, minute: 0);
  AppointmentType _nextType = AppointmentType.adjustment;
  bool _busy = false;

  bool get _isNew => widget.existing == null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final me = ref.read(currentProfileProvider).value!;
    final doctors = widget.staff.where((s) => s.isDoctor && s.isActive).toList();
    if (e != null) {
      _date = e.date;
      _stage = e.stage;
      _doctorId = e.doctorId;
      _assistantId = e.assistantId;
      for (final w in e.wires) {
        _wires[w.jaw] = WireEntry(jaw: w.jaw, material: w.material, shape: w.shape, size: w.size);
      }
      _elastics.addAll(e.elastics.map((x) => ElasticEntry.fromJson(x.toJson())));
      for (final p in e.procedures) {
        _procedures[p.typeId] = p;
      }
      for (final t in e.teeth) {
        if (t.status == ToothStatus.note) {
          _toothNote[t.tooth] = t.note ?? '';
        } else {
          _toothChange[t.tooth] = t.status;
          if ((t.note ?? '').isNotEmpty) _toothNote[t.tooth] = t.note!;
        }
      }
      _assistantNotes.text = e.assistantNotes ?? '';
      _doctorNotes.text = e.doctorNotes ?? '';
      _privateNote.text = e.privateNote ?? '';
    } else {
      _date = Baghdad.today();
      // بعد تركيب التقويم تبدي جلسات الشد تلقائياً، وغير ذلك نفس مرحلة المريض الحالية
      final cur = widget.patient.stage;
      final pos = TreatmentStage.position(cur);
      final next = pos > 0 && pos < TreatmentStage.count ? TreatmentStage.active[pos] : null;
      _stage = next != null && next.kind == 'adjustment' && !TreatmentStage.isAdjustment(cur) && pos >= 2
          ? next.id
          : cur;
      _doctorId = me.isDoctor ? me.id : (doctors.isNotEmpty ? doctors.first.id : null);
      _assistantId = me.isAssistant ? me.id : null;
      // نسخ السلك والمطاط من الجلسة السابقة (غالباً لا تتغير)
      final prev = widget.previous;
      if (prev != null) {
        for (final w in prev.wires) {
          _wires[w.jaw] = WireEntry(jaw: w.jaw, material: w.material, shape: w.shape, size: w.size);
        }
        _elastics.addAll(prev.elastics.map((x) => ElasticEntry.fromJson(x.toJson())));
      }
      _bookNext = widget.patient.nextAppointmentAt == null;
    }
    _nextDate = _date.add(const Duration(days: 28));
  }

  // حالة المخطط المعروضة = الحالة السابقة + تغييرات هذه الجلسة
  Map<int, ToothStatus> get _displayStatus {
    final m = Map<int, ToothStatus>.from(widget.base.status);
    _toothChange.forEach((k, v) {
      if (v != null) m[k] = v;
    });
    return m;
  }

  Map<int, List<ToothEvent>> get _displayNotes {
    final m = {
      for (final e in widget.base.notes.entries) e.key: [...e.value],
    };
    _toothNote.forEach((k, v) {
      if (v.trim().isNotEmpty) m.putIfAbsent(k, () => []).add(ToothEvent(tooth: k, status: ToothStatus.note, note: v));
    });
    return m;
  }

  List<ToothEvent> get _teethEvents {
    final out = <ToothEvent>[];
    final teeth = {..._toothChange.keys, ..._toothNote.keys};
    for (final t in teeth) {
      final st = _toothChange[t];
      final note = _toothNote[t]?.trim();
      if (st != null) out.add(ToothEvent(tooth: t, status: st));
      if (note != null && note.isNotEmpty) out.add(ToothEvent(tooth: t, status: ToothStatus.note, note: note));
    }
    return out;
  }

  Future<void> _editTooth(int tooth) async {
    final res = await showDialog<(ToothStatus?, String)>(
      context: context,
      builder: (_) => _ToothDialog(
        tooth: tooth,
        current: widget.base.status[tooth],
        change: _toothChange[tooth],
        note: _toothNote[tooth] ?? '',
        history: widget.base.notes[tooth] ?? const [],
      ),
    );
    if (res == null) return;
    setState(() {
      if (res.$1 == null) {
        _toothChange.remove(tooth);
      } else {
        _toothChange[tooth] = res.$1;
      }
      if (res.$2.trim().isEmpty) {
        _toothNote.remove(tooth);
      } else {
        _toothNote[tooth] = res.$2.trim();
      }
    });
  }

  /// تطبيق حالة على مجموعة أسنان دفعة واحدة (مثلاً تركيب براكتات لكل الأسنان من 5 إلى 5)
  Future<void> _bulkBond() async {
    final jaw = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('تركيب براكتات دفعة واحدة'),
        children: [
          for (final e in const {
            'upper': 'الفك العلوي (15 إلى 25)',
            'lower': 'الفك السفلي (45 إلى 35)',
            'both': 'الفكين',
          }.entries)
            SimpleDialogOption(onPressed: () => Navigator.pop(c, e.key), child: Text(e.value)),
        ],
      ),
    );
    if (jaw == null) return;
    final upper = [15, 14, 13, 12, 11, 21, 22, 23, 24, 25];
    final lower = [45, 44, 43, 42, 41, 31, 32, 33, 34, 35];
    final teeth = [if (jaw != 'lower') ...upper, if (jaw != 'upper') ...lower];
    setState(() {
      for (final t in teeth) {
        final cur = _displayStatus[t];
        if (cur == null || cur == ToothStatus.bracketRemoved || cur == ToothStatus.bracketDebonded) {
          _toothChange[t] = ToothStatus.bracketBonded;
        }
      }
    });
  }

  Future<void> _addProcedureType() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('نوع إجراء جديد'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'اسم الإجراء'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Text('إضافة')),
        ],
      ),
    );
    if (name == null || name.length < 2 || !mounted) return;
    try {
      final t = await ClinicalRepo.addProcedureType(name);
      setState(() {
        _types = [..._types, t];
        _procedures[t.id] = SessionProcedure(t.id, t.name, null);
      });
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    }
  }

  Future<void> _save() async {
    for (final w in _wires.values) {
      if (w != null && (w.material.trim().isEmpty || w.size.trim().isEmpty)) {
        showSnack(context, 'أكمل بيانات السلك (النوع والمقاس)', error: true);
        return;
      }
    }
    if (_elastics.any((e) => e.type.trim().isEmpty)) {
      showSnack(context, 'حدد نوع المطاط', error: true);
      return;
    }
    final me = ref.read(currentProfileProvider).value!;
    setState(() => _busy = true);
    try {
      await ClinicalRepo.saveSession(
        id: widget.existing?.id,
        patientId: widget.patient.id,
        date: _date,
        stage: _stage,
        doctorId: _doctorId,
        assistantId: _assistantId,
        assistantNotes: _assistantNotes.text,
        doctorNotes: _doctorNotes.text,
        privateNote: _privateNote.text,
        includePrivateNote: me.isDoctor,
        wires: _wires.values.whereType<WireEntry>().toList(),
        elastics: _elastics,
        procedures: _procedures.values.toList(),
        teeth: _teethEvents,
        nextAppointment: _bookNext
            ? DateTime.utc(_nextDate.year, _nextDate.month, _nextDate.day, _nextTime.hour, _nextTime.minute)
            : null,
        nextType: _nextType,
      );
      ref.read(sessionsTickProvider.notifier).bump();
      ref.read(patientsTickProvider.notifier).bump();
      if (_bookNext) ref.read(appointmentsTickProvider.notifier).bump();
      if (!mounted) return;
      showSnack(context, _bookNext ? 'تم حفظ الجلسة وحجز الموعد القادم' : 'تم حفظ الجلسة');
      context.pop();
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final me = ref.watch(currentProfileProvider).value!;
    final doctors = widget.staff.where((s) => s.isDoctor && (s.isActive || s.id == _doctorId)).toList();
    final assistants = widget.staff.where((s) => s.isAssistant && (s.isActive || s.id == _assistantId)).toList();

    return Scaffold(
      appBar: AppBar(title: Text('${_isNew ? 'جلسة جديدة' : 'تعديل الجلسة'} — ${widget.patient.fullName}')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _busy ? null : _save,
            icon: const Icon(Icons.save_outlined),
            label: Text(_busy ? 'جارٍ الحفظ…' : 'حفظ الجلسة'),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PageBody(
            maxWidth: 900,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ---------------- البيانات الأساسية
                SectionCard(
                  title: 'بيانات الجلسة',
                  icon: Icons.event_note_outlined,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                              onPressed: () async {
                                final d = await showDatePicker(
                                  context: context,
                                  initialDate: _date,
                                  firstDate: DateTime(2015),
                                  lastDate: Baghdad.today(),
                                );
                                if (d != null) {
                                  setState(() {
                                    _date = DateTime.utc(d.year, d.month, d.day);
                                    _nextDate = _date.add(const Duration(days: 28));
                                  });
                                }
                              },
                              icon: const Icon(Icons.event),
                              label: Text(Fmt.dateLong(_date)),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<int>(
                              initialValue: _stage,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'المرحلة'),
                              items: [
                                for (final st in TreatmentStage.optionsFor(_stage))
                                  DropdownMenuItem(
                                    value: st.id,
                                    child: Text(TreatmentStage.label(st.id), overflow: TextOverflow.ellipsis),
                                  ),
                              ],
                              onChanged: (v) => setState(() => _stage = v ?? _stage),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String?>(
                              initialValue: _doctorId,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'الطبيب'),
                              items: [
                                const DropdownMenuItem(value: null, child: Text('—')),
                                for (final d in doctors)
                                  DropdownMenuItem(
                                    value: d.id,
                                    child: Text(d.fullName, overflow: TextOverflow.ellipsis),
                                  ),
                              ],
                              onChanged: (v) => setState(() => _doctorId = v),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<String?>(
                              initialValue: _assistantId,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'المساعد'),
                              items: [
                                const DropdownMenuItem(value: null, child: Text('—')),
                                for (final a in assistants)
                                  DropdownMenuItem(
                                    value: a.id,
                                    child: Text(a.fullName, overflow: TextOverflow.ellipsis),
                                  ),
                              ],
                              onChanged: (v) => setState(() => _assistantId = v),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // ---------------- الأسلاك
                SectionCard(
                  title: 'السلك',
                  icon: Icons.linear_scale,
                  child: Column(
                    children: [
                      for (final jaw in const ['upper', 'lower'])
                        _WireEditor(jaw: jaw, wire: _wires[jaw], onChanged: (w) => setState(() => _wires[jaw] = w)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // ---------------- المطاطات
                SectionCard(
                  title: 'المطاطات',
                  icon: Icons.all_inclusive,
                  trailing: TextButton.icon(
                    onPressed: () => setState(
                      () => _elastics.add(
                        ElasticEntry(type: 'Class II', instructions: ClinicalOptions.defaultInstructions),
                      ),
                    ),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('إضافة'),
                  ),
                  child: _elastics.isEmpty
                      ? Text('لا توجد مطاطات', style: TextStyle(color: t.colorScheme.outline))
                      : Column(
                          children: [
                            for (var i = 0; i < _elastics.length; i++)
                              _ElasticEditor(
                                key: ObjectKey(_elastics[i]),
                                entry: _elastics[i],
                                onRemove: () => setState(() => _elastics.removeAt(i)),
                                onChanged: () => setState(() {}),
                              ),
                          ],
                        ),
                ),
                const SizedBox(height: 12),
                // ---------------- الإجراءات
                SectionCard(
                  title: 'الإجراءات والتعديلات',
                  icon: Icons.handyman_outlined,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final ty in _types)
                        FilterChip(
                          label: Text(ty.name),
                          selected: _procedures.containsKey(ty.id),
                          onSelected: (s) => setState(() {
                            if (s) {
                              _procedures[ty.id] = SessionProcedure(ty.id, ty.name, null);
                            } else {
                              _procedures.remove(ty.id);
                            }
                          }),
                        ),
                      ActionChip(
                        avatar: const Icon(Icons.add, size: 18),
                        label: const Text('نوع جديد'),
                        onPressed: _addProcedureType,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // ---------------- مخطط الأسنان
                SectionCard(
                  title: 'مخطط الأسنان',
                  icon: Icons.grid_view,
                  trailing: TextButton.icon(
                    onPressed: _bulkBond,
                    icon: const Icon(Icons.done_all, size: 18),
                    label: const Text('تركيب دفعة واحدة'),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'اضغط على أي سن لتسجيل حالته في هذه الجلسة. الأسنان المتغيرة تظهر بإطار ملون.',
                        style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.outline),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: SegmentedButton<Dentition>(
                          segments: [for (final d in Dentition.values) ButtonSegment(value: d, label: Text(d.label))],
                          selected: {_dentition},
                          onSelectionChanged: (s) => setState(() => _dentition = s.first),
                        ),
                      ),
                      const SizedBox(height: 12),
                      DentalChart(
                        status: _displayStatus,
                        notes: _displayNotes,
                        changed: {..._toothChange.keys, ..._toothNote.keys},
                        dentition: _dentition,
                        onTap: _editTooth,
                      ),
                      if (_teethEvents.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final e in _teethEvents)
                              InputChip(
                                avatar: Icon(e.status.icon, size: 16, color: e.status.color),
                                label: Text('${e.tooth}: ${e.status == ToothStatus.note ? e.note : e.status.label}'),
                                onPressed: () => _editTooth(e.tooth),
                                onDeleted: () => setState(() {
                                  if (e.status == ToothStatus.note) {
                                    _toothNote.remove(e.tooth);
                                  } else {
                                    _toothChange.remove(e.tooth);
                                  }
                                }),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 12),
                      const ChartLegend(),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (!_isNew) ...[
                  SectionCard(
                    title: 'صور وأشعة الجلسة',
                    icon: Icons.photo_library_outlined,
                    trailing: TextButton.icon(
                      onPressed: () => showMediaUploadDialog(context, widget.patient, sessionId: widget.existing!.id),
                      icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                      label: const Text('إضافة'),
                    ),
                    child: SessionMediaStrip(patientId: widget.patient.id, sessionId: widget.existing!.id),
                  ),
                  const SizedBox(height: 12),
                ],
                // ---------------- الملاحظات
                SectionCard(
                  title: 'الملاحظات',
                  icon: Icons.notes,
                  child: Column(
                    children: [
                      TextField(
                        controller: _assistantNotes,
                        maxLines: 2,
                        decoration: const InputDecoration(labelText: 'ملاحظات المساعد'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _doctorNotes,
                        maxLines: 2,
                        enabled: me.isDoctor,
                        decoration: InputDecoration(
                          labelText: 'ملاحظات الطبيب (يشوفها الكادر)',
                          helperText: me.isDoctor ? null : 'يكتبها الطبيب فقط',
                        ),
                      ),
                      if (me.isDoctor) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _privateNote,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'ملاحظة خاصة (للطبيب فقط)',
                            prefixIcon: Icon(Icons.lock_outline),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // ---------------- الموعد القادم
                if (_isNew)
                  SectionCard(
                    title: 'الجلسة القادمة',
                    icon: Icons.event_repeat,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _bookNext,
                          onChanged: (v) => setState(() => _bookNext = v),
                          title: const Text('حجز الموعد القادم الآن'),
                          subtitle: widget.patient.nextAppointmentAt != null
                              ? Text(
                                  'لدى المريض موعد قادم: ${Fmt.relativeDay(widget.patient.nextAppointmentAt!)} ${Fmt.time(widget.patient.nextAppointmentAt!)}',
                                )
                              : null,
                        ),
                        if (_bookNext) ...[
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final w in const [2, 3, 4, 6, 8])
                                ChoiceChip(
                                  label: Text('بعد $w أسابيع'),
                                  selected: _nextDate == _date.add(Duration(days: w * 7)),
                                  onSelected: (_) => setState(() => _nextDate = _date.add(Duration(days: w * 7))),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () async {
                                    final d = await showDatePicker(
                                      context: context,
                                      initialDate: _nextDate,
                                      firstDate: Baghdad.today(),
                                      lastDate: Baghdad.today().add(const Duration(days: 365)),
                                    );
                                    if (d != null) setState(() => _nextDate = DateTime.utc(d.year, d.month, d.day));
                                  },
                                  icon: const Icon(Icons.event),
                                  label: Text(Fmt.dateLong(_nextDate)),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final tm = await showTimePicker(context: context, initialTime: _nextTime);
                                  if (tm != null) setState(() => _nextTime = tm);
                                },
                                icon: const Icon(Icons.schedule),
                                label: Text(Fmt.time(DateTime.utc(2000, 1, 1, _nextTime.hour, _nextTime.minute))),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final ty in const [
                                AppointmentType.adjustment,
                                AppointmentType.followUp,
                                AppointmentType.debonding,
                              ])
                                ChoiceChip(
                                  label: Text(ty.label),
                                  selected: _nextType == ty,
                                  onSelected: (_) => setState(() => _nextType = ty),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WireEditor extends StatefulWidget {
  const _WireEditor({required this.jaw, required this.wire, required this.onChanged});
  final String jaw;
  final WireEntry? wire;
  final ValueChanged<WireEntry?> onChanged;
  @override
  State<_WireEditor> createState() => _WireEditorState();
}

class _WireEditorState extends State<_WireEditor> {
  late final _material = TextEditingController(text: widget.wire?.material ?? '');
  late final _size = TextEditingController(text: widget.wire?.size ?? '');

  void _emit({String? shape}) {
    final w = widget.wire;
    if (w == null) return;
    widget.onChanged(WireEntry(jaw: widget.jaw, material: _material.text, shape: shape ?? w.shape, size: _size.text));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final w = widget.wire;
    final sizes = (w?.shape ?? 'round') == 'round' ? ClinicalOptions.roundSizes : ClinicalOptions.rectSizes;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(widget.jaw == 'upper' ? 'الفك العلوي' : 'الفك السفلي', style: t.textTheme.titleSmall),
            subtitle: w == null ? const Text('بدون سلك') : Text(w.summary),
            value: w != null,
            onChanged: (v) {
              if (v) {
                _material.text = _material.text.isEmpty ? 'NiTi' : _material.text;
                _size.text = _size.text.isEmpty ? '0.014' : _size.text;
                widget.onChanged(
                  WireEntry(jaw: widget.jaw, material: _material.text, shape: 'round', size: _size.text),
                );
              } else {
                widget.onChanged(null);
              }
            },
          ),
          if (w != null) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in ClinicalOptions.wireMaterials)
                  ChoiceChip(
                    label: Text(m),
                    selected: _material.text == m,
                    onSelected: (_) {
                      _material.text = m;
                      _emit();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _material,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'نوع السلك (أو اكتب نوعاً آخر)', isDense: true),
              onChanged: (_) => _emit(),
            ),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'round', label: Text('دائري')),
                ButtonSegment(value: 'rectangular', label: Text('مستطيل')),
              ],
              selected: {w.shape},
              onSelectionChanged: (s) {
                _size.text = s.first == 'round' ? '0.016' : '0.016×0.022';
                _emit(shape: s.first);
              },
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final sz in sizes)
                  ChoiceChip(
                    label: Text(sz, textDirection: TextDirection.ltr),
                    selected: _size.text == sz,
                    onSelected: (_) {
                      _size.text = sz;
                      _emit();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _size,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'المقاس', isDense: true),
              onChanged: (_) => _emit(),
            ),
            const Divider(height: 24),
          ],
        ],
      ),
    );
  }
}

class _ElasticEditor extends StatefulWidget {
  const _ElasticEditor({super.key, required this.entry, required this.onRemove, required this.onChanged});
  final ElasticEntry entry;
  final VoidCallback onRemove;
  final VoidCallback onChanged;
  @override
  State<_ElasticEditor> createState() => _ElasticEditorState();
}

class _ElasticEditorState extends State<_ElasticEditor> {
  late final _placement = TextEditingController(text: widget.entry.placement ?? '');
  late final _instructions = TextEditingController(text: widget.entry.instructions ?? '');

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text('النوع', style: TextStyle(fontWeight: FontWeight.w700)),
              const Spacer(),
              IconButton(tooltip: 'حذف', onPressed: widget.onRemove, icon: const Icon(Icons.delete_outline)),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final ty in ClinicalOptions.elasticTypes)
                ChoiceChip(
                  label: Text(ty),
                  selected: e.type == ty,
                  onSelected: (_) => setState(() {
                    e.type = ty;
                    widget.onChanged();
                  }),
                ),
            ],
          ),
          const SizedBox(height: 8),
          const Text('المقاس', style: TextStyle(fontWeight: FontWeight.w700)),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final s in ClinicalOptions.elasticSizes)
                ChoiceChip(
                  label: Text(s, textDirection: TextDirection.ltr),
                  selected: e.size == s,
                  onSelected: (sel) => setState(() {
                    e.size = sel ? s : null;
                    widget.onChanged();
                  }),
                ),
            ],
          ),
          const SizedBox(height: 8),
          const Text('القوة', style: TextStyle(fontWeight: FontWeight.w700)),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final f in ClinicalOptions.elasticForces)
                ChoiceChip(
                  label: Text(f),
                  selected: e.force == f,
                  onSelected: (sel) => setState(() {
                    e.force = sel ? f : null;
                    widget.onChanged();
                  }),
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _placement,
            decoration: const InputDecoration(labelText: 'مكان التركيب', hintText: 'مثال: من 13 إلى 46', isDense: true),
            onChanged: (v) => e.placement = v,
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _instructions,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'تعليمات الاستخدام للمريض', isDense: true),
            onChanged: (v) => e.instructions = v,
          ),
        ],
      ),
    );
  }
}

class _ToothDialog extends StatefulWidget {
  const _ToothDialog({required this.tooth, this.current, this.change, required this.note, required this.history});
  final int tooth;
  final ToothStatus? current;
  final ToothStatus? change;
  final String note;
  final List<ToothEvent> history;
  @override
  State<_ToothDialog> createState() => _ToothDialogState();
}

class _ToothDialogState extends State<_ToothDialog> {
  late ToothStatus? _status = widget.change;
  late final _note = TextEditingController(text: widget.note);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return AlertDialog(
      title: Text('سن ${widget.tooth}'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                Fdi.name(widget.tooth),
                style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              Text('الحالة قبل هذه الجلسة: ${widget.current?.label ?? 'طبيعي'}', style: t.textTheme.bodySmall),
              const SizedBox(height: 14),
              Text('التغيير في هذه الجلسة', style: t.textTheme.labelLarge),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('بدون تغيير'),
                    selected: _status == null,
                    onSelected: (_) => setState(() => _status = null),
                  ),
                  for (final s in ToothStatus.changes)
                    ChoiceChip(
                      avatar: Text(
                        s.symbol,
                        style: TextStyle(color: s.color, fontWeight: FontWeight.w900),
                      ),
                      label: Text(s.label),
                      selected: _status == s,
                      onSelected: (_) => setState(() => _status = s),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _note,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'ملاحظة على السن (اختياري)'),
              ),
              if (widget.history.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('ملاحظات سابقة', style: t.textTheme.labelLarge),
                for (final h in widget.history)
                  Text(
                    '• ${h.sessionDate != null ? Fmt.date(h.sessionDate!) : ''}: ${h.note}',
                    style: t.textTheme.bodySmall,
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(context, (_status, _note.text)), child: const Text('تم')),
      ],
    );
  }
}
