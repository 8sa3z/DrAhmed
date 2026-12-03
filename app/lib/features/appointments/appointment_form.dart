import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/providers.dart';
import '../../data/repositories.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/global_search.dart';

Future<bool?> showAppointmentForm(
  BuildContext context, {
  Appointment? existing,
  String? patientId,
  String? patientName,
  DateTime? initialDate,
}) {
  return showDialog<bool>(
    context: context,
    builder: (_) => AppointmentFormDialog(
      existing: existing,
      patientId: patientId,
      patientName: patientName,
      initialDate: initialDate,
    ),
  );
}

class AppointmentFormDialog extends ConsumerStatefulWidget {
  const AppointmentFormDialog({super.key, this.existing, this.patientId, this.patientName, this.initialDate});
  final Appointment? existing;
  final String? patientId;
  final String? patientName;
  final DateTime? initialDate;

  @override
  ConsumerState<AppointmentFormDialog> createState() => _AppointmentFormDialogState();
}

class _AppointmentFormDialogState extends ConsumerState<AppointmentFormDialog> {
  String? _patientId;
  String? _patientName;
  late DateTime _date;
  late TimeOfDay _time;
  int _minutes = 30;
  AppointmentType _type = AppointmentType.bonding;
  final _notes = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final settings = ref.read(settingsProvider).value;
    final defDur = settings?['appointments']?['default_duration_minutes'];
    if (e != null) {
      _patientId = e.patientId;
      _patientName = e.patientName;
      _date = DateTime.utc(e.startsAt.year, e.startsAt.month, e.startsAt.day);
      _time = TimeOfDay(hour: e.startsAt.hour, minute: e.startsAt.minute);
      _minutes = e.durationMinutes;
      _type = e.type;
      _notes.text = e.notes ?? '';
    } else {
      _patientId = widget.patientId;
      _patientName = widget.patientName;
      final d = widget.initialDate ?? Baghdad.today();
      _date = DateTime.utc(d.year, d.month, d.day);
      final now = Baghdad.now();
      final isToday = _date == Baghdad.today();
      var h = isToday ? (now.minute < 30 ? now.hour : now.hour + 1) : 16;
      h = h.clamp(8, 22);
      _time = TimeOfDay(hour: h, minute: isToday && now.minute < 30 ? 30 : 0);
      if (defDur is num) _minutes = defDur.toInt();
    }
  }

  DateTime get _start => DateTime.utc(_date.year, _date.month, _date.day, _time.hour, _time.minute);

  Future<void> _pickPatient() async {
    final p = await showDialog<Patient>(context: context, builder: (_) => const PatientPickerDialog());
    if (p != null) {
      setState(() {
        _patientId = p.id;
        _patientName = p.fullName;
      });
    }
  }

  Future<void> _save() async {
    if (_patientId == null) {
      setState(() => _error = 'اختر المريض');
      return;
    }
    if (widget.existing == null &&
        Baghdad.toInstant(_start).isBefore(DateTime.now().toUtc().subtract(const Duration(minutes: 5)))) {
      final ok = await confirmDialog(context, 'موعد بوقت سابق', 'الوقت المختار قد مضى. هل تريد تسجيله؟');
      if (!ok) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppointmentsRepo.save(
        id: widget.existing?.id,
        patientId: _patientId!,
        start: _start,
        minutes: _minutes,
        type: _type,
        notes: _notes.text,
      );
      if (mounted) {
        Navigator.pop(context, true);
        showSnack(context, widget.existing == null ? 'تم حجز الموعد' : 'تم تعديل الموعد');
      }
    } catch (e) {
      setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return AlertDialog(
      title: Text(widget.existing == null ? 'موعد جديد' : 'تعديل الموعد'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(alignment: AlignmentDirectional.centerStart),
                onPressed: widget.existing == null && widget.patientId == null ? _pickPatient : null,
                icon: const Icon(Icons.person_search_outlined),
                label: Text(_patientName ?? 'اختر المريض…'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: _date,
                          firstDate: Baghdad.today().subtract(const Duration(days: 365)),
                          lastDate: Baghdad.today().add(const Duration(days: 730)),
                        );
                        if (d != null) setState(() => _date = DateTime.utc(d.year, d.month, d.day));
                      },
                      icon: const Icon(Icons.event),
                      label: Text(Fmt.dateLong(_date)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final tm = await showTimePicker(context: context, initialTime: _time);
                      if (tm != null) setState(() => _time = tm);
                    },
                    icon: const Icon(Icons.schedule),
                    label: Text(Fmt.time(_start)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text('نوع الموعد', style: t.textTheme.labelLarge),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final ty in AppointmentType.values)
                    ChoiceChip(
                      avatar: Icon(ty.icon, size: 16),
                      label: Text(ty.label),
                      selected: _type == ty,
                      onSelected: (_) => setState(() => _type = ty),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'ملاحظات',
                  hintText: _type == AppointmentType.emergency ? 'مثال: ألم شديد / حشوة طايحة / تورم' : null,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(color: t.colorScheme.error, fontWeight: FontWeight.w600),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
        FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'جارٍ الحفظ…' : 'حفظ')),
      ],
    );
  }
}
