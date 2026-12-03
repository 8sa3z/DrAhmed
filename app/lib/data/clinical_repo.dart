import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/format.dart';
import '../core/providers.dart';
import '../models/clinical.dart';
import '../models/models.dart';

const _sessionSelect =
    '*, '
    'doctor:profiles!clinical_sessions_doctor_id_fkey(full_name), '
    'assistant:profiles!clinical_sessions_assistant_id_fkey(full_name), '
    'creator:profiles!clinical_sessions_created_by_fkey(full_name), '
    'next:appointments!clinical_sessions_next_appointment_id_fkey(starts_at), '
    'session_wires(*), session_elastics(*), '
    'session_procedures(procedure_type_id, notes, procedure_types(name)), '
    'tooth_events(*)';

/// جلسات المريض من الأحدث للأقدم، مع الملاحظات الخاصة للطبيب فقط
final patientSessionsProvider = FutureProvider.autoDispose.family<List<ClinicalSession>, String>((ref, pid) async {
  ref.watch(sessionsTickProvider);
  final profile = await ref.watch(currentProfileProvider.future);
  final rows = await supa
      .from('clinical_sessions')
      .select(_sessionSelect)
      .eq('patient_id', pid)
      .order('session_date', ascending: false)
      .order('created_at', ascending: false);
  final privates = <String, String>{};
  if (profile?.isDoctor ?? false) {
    final ids = rows.map((r) => r['id'] as String).toList();
    if (ids.isNotEmpty) {
      final notes = await supa.from('session_private_notes').select('session_id, note').inFilter('session_id', ids);
      for (final n in notes) {
        privates[n['session_id'] as String] = n['note'] as String;
      }
    }
  }
  return rows.map((r) => ClinicalSession.fromJson(r, privateNote: privates[r['id']])).toList();
});

final procedureTypesProvider = FutureProvider.autoDispose<List<ProcedureType>>((ref) async {
  ref.watch(sessionsTickProvider);
  final rows = await supa
      .from('procedure_types')
      .select('id, name')
      .eq('is_active', true)
      .order('sort_order', ascending: true)
      .order('name', ascending: true);
  return rows.map((r) => ProcedureType(r['id'] as String, r['name'] as String)).toList();
});

class ClinicalRepo {
  static Future<String> saveSession({
    String? id,
    required String patientId,
    required DateTime date,
    required int stage,
    String? doctorId,
    String? assistantId,
    String? assistantNotes,
    String? doctorNotes,
    String? privateNote,
    bool includePrivateNote = false,
    required List<WireEntry> wires,
    required List<ElasticEntry> elastics,
    required List<SessionProcedure> procedures,
    required List<ToothEvent> teeth,
    DateTime? nextAppointment,
    int nextMinutes = 30,
    AppointmentType nextType = AppointmentType.adjustment,
  }) async {
    final payload = {
      'id': ?id,
      'patient_id': patientId,
      'session_date': Fmt.dbDate(date),
      'stage': stage,
      'doctor_id': doctorId,
      'assistant_id': assistantId,
      'assistant_notes': assistantNotes,
      'doctor_notes': doctorNotes,
      if (includePrivateNote) 'private_note': privateNote ?? '',
      'wires': wires.map((w) => w.toJson()).toList(),
      'elastics': elastics.map((e) => e.toJson()).toList(),
      'procedures': procedures.map((p) => {'procedure_type_id': p.typeId, 'notes': p.notes}).toList(),
      'teeth': teeth.map((t) => t.toJson()).toList(),
      if (nextAppointment != null)
        'next_appointment': {
          'starts_at': Baghdad.isoInstant(nextAppointment),
          'minutes': nextMinutes,
          'type': nextType.db,
        },
    };
    final res = await supa.rpc('save_session', params: {'p': payload});
    return res as String;
  }

  static Future<void> deleteSession(String id) => supa.rpc('delete_session', params: {'p_session_id': id});

  static Future<ProcedureType> addProcedureType(String name) async {
    final r = await supa.from('procedure_types').insert({'name': name.trim()}).select('id, name').single();
    return ProcedureType(r['id'] as String, r['name'] as String);
  }
}
