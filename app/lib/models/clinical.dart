import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';

/// حالات السن على مخطط الأسنان — لكل حالة لون ورمز مختلف
enum ToothStatus {
  healthy('healthy', 'سليم', '✓', Color(0xFF2E7D4F), Icons.check_circle_outline),
  caries('caries', 'تسوس', 'C', Color(0xFFC0392B), Icons.coronavirus_outlined),
  filling('filling', 'حشوة', 'F', Color(0xFF2F8FB5), Icons.square_rounded),
  rootCanal('root_canal', 'علاج عصب', 'RC', Color(0xFF8474A1), Icons.linear_scale),
  crown('crown', 'تاج (كراون)', 'Cr', Color(0xFFB7791F), Icons.workspace_premium_outlined),
  bridge('bridge', 'جسر', 'Br', Color(0xFF8C6A2A), Icons.straighten),
  implant('implant', 'زرعة', 'I', Color(0xFF055B5C), Icons.hardware_outlined),
  veneer('veneer', 'فينير', 'V', Color(0xFFCC7FB0), Icons.auto_awesome_outlined),
  needsExtraction('needs_extraction', 'يحتاج قلع', '!', Color(0xFFD35400), Icons.report_gmailerrorred),
  extracted('extracted', 'مقلوع', '✕', Color(0xFF5B2C2C), Icons.close),
  missing('missing', 'مفقود', '∅', Color(0xFF6B6F76), Icons.block),
  unerupted('unerupted', 'غير بازغ', '↓', Color(0xFF6A4FB3), Icons.south),
  note('note', 'ملاحظة', '•', AppColors.info, Icons.sticky_note_2_outlined),
  // حالات قديمة (تقويم) — تنقرا بس ما تنعرض للاختيار
  bracketBonded('bracket_bonded', 'براكت مركب', 'B', Color(0xFF2E7D4F), Icons.crop_square),
  bracketDebonded('bracket_debonded', 'براكت طايح', '!', Color(0xFFC0392B), Icons.report_gmailerrorred),
  bracketReplaced('bracket_replaced', 'براكت مستبدل', 'R', Color(0xFF0E7490), Icons.autorenew),
  bracketAdded('bracket_added', 'براكت مضاف', '+', Color(0xFF4F7A28), Icons.add_box_outlined),
  bracketRemoved('bracket_removed', 'براكت مشال', '−', Color(0xFF7A7F87), Icons.indeterminate_check_box_outlined),
  band('band', 'حلقة (Band)', 'O', Color(0xFF8C6A2A), Icons.radio_button_unchecked),
  tube('tube', 'أنبوب (Tube)', 'T', Color(0xFFB7791F), Icons.view_stream_outlined),
  extractedOrtho('extracted_ortho', 'مقلوع', '✕', Color(0xFF5B2C2C), Icons.cancel_outlined);

  const ToothStatus(this.db, this.label, this.symbol, this.color, this.icon);
  final String db;
  final String label;
  final String symbol;
  final Color color;
  final IconData icon;

  static ToothStatus parse(String s) => ToothStatus.values.firstWhere((e) => e.db == s);

  /// هل السن غائب (لا يُرسم كسن طبيعي)
  bool get isAbsent => this == extracted || this == missing || this == extractedOrtho || this == unerupted;

  /// حالات تُسجل كتغيير على السن (كل شيء عدا الملاحظة)
  static List<ToothStatus> get changes => current.where((e) => e != note).toList();

  /// الحالات المستعملة بطب الأسنان العام
  static List<ToothStatus> get current => values.sublist(0, note.index + 1);
}

enum Dentition {
  permanent('دائمة'),
  mixed('مختلطة'),
  deciduous('لبنية');

  const Dentition(this.label);
  final String label;

  static Dentition forAge(int? age) {
    if (age == null || age >= 13) return permanent;
    if (age < 6) return deciduous;
    return mixed;
  }
}

/// ترقيم FDI بترتيب العرض: يمين المريض على يسار الشاشة
class Fdi {
  static const upperPermanent = [18, 17, 16, 15, 14, 13, 12, 11, 21, 22, 23, 24, 25, 26, 27, 28];
  static const lowerPermanent = [48, 47, 46, 45, 44, 43, 42, 41, 31, 32, 33, 34, 35, 36, 37, 38];
  static const upperDeciduous = [55, 54, 53, 52, 51, 61, 62, 63, 64, 65];
  static const lowerDeciduous = [85, 84, 83, 82, 81, 71, 72, 73, 74, 75];

  static bool isDeciduous(int t) => t >= 51;

  static String name(int t) {
    final q = t ~/ 10;
    final n = t % 10;
    final side = (q == 1 || q == 4 || q == 5 || q == 8) ? 'يمين' : 'يسار';
    final jaw = (q == 1 || q == 2 || q == 5 || q == 6) ? 'علوي' : 'سفلي';
    const permNames = [
      '',
      'قاطع مركزي',
      'قاطع جانبي',
      'ناب',
      'ضاحك أول',
      'ضاحك ثاني',
      'رحى أولى',
      'رحى ثانية',
      'رحى ثالثة (عقل)',
    ];
    const decNames = ['', 'قاطع مركزي لبني', 'قاطع جانبي لبني', 'ناب لبني', 'رحى أولى لبنية', 'رحى ثانية لبنية'];
    return '${isDeciduous(t) ? decNames[n] : permNames[n]} $jaw $side';
  }
}

class WireEntry {
  WireEntry({required this.jaw, required this.material, required this.shape, required this.size});
  String jaw; // upper | lower
  String material;
  String shape; // round | rectangular
  String size;

  factory WireEntry.fromJson(Map<String, dynamic> j) => WireEntry(
    jaw: j['jaw'] as String,
    material: j['material'] as String,
    shape: j['shape'] as String,
    size: j['size'] as String,
  );
  Map<String, dynamic> toJson() => {'jaw': jaw, 'material': material, 'shape': shape, 'size': size};

  String get jawLabel => jaw == 'upper' ? 'علوي' : 'سفلي';
  String get shapeLabel => shape == 'round' ? 'دائري' : 'مستطيل';
  String get summary => '$material $size ($shapeLabel)';
}

class ElasticEntry {
  ElasticEntry({required this.type, this.size, this.force, this.placement, this.instructions});
  String type;
  String? size;
  String? force;
  String? placement;
  String? instructions;

  factory ElasticEntry.fromJson(Map<String, dynamic> j) => ElasticEntry(
    type: j['elastic_type'] as String,
    size: j['size'] as String?,
    force: j['force'] as String?,
    placement: j['placement'] as String?,
    instructions: j['instructions'] as String?,
  );
  Map<String, dynamic> toJson() => {
    'elastic_type': type,
    'size': size,
    'force': force,
    'placement': placement,
    'instructions': instructions,
  };

  String get summary => [type, ?size, ?force, if (placement != null) '($placement)'].join(' · ');
}

class ProcedureType {
  ProcedureType(this.id, this.name);
  final String id;
  final String name;
}

class SessionProcedure {
  SessionProcedure(this.typeId, this.name, this.notes);
  final String typeId;
  final String name;
  final String? notes;
}

class ToothEvent {
  ToothEvent({
    required this.tooth,
    required this.status,
    this.note,
    this.sessionId,
    this.sessionDate,
    this.createdByName,
  });
  final int tooth;
  final ToothStatus status;
  final String? note;
  final String? sessionId;
  final DateTime? sessionDate;
  final String? createdByName;

  factory ToothEvent.fromJson(Map<String, dynamic> j, {DateTime? date}) => ToothEvent(
    tooth: (j['tooth'] as num).toInt(),
    status: ToothStatus.parse(j['status'] as String),
    note: j['note'] as String?,
    sessionId: j['session_id'] as String?,
    sessionDate: date ?? (j['session_date'] == null ? null : Baghdad.parseDate(j['session_date'] as String)),
    createdByName: j['created_by_name'] as String?,
  );
  Map<String, dynamic> toJson() => {'tooth': tooth, 'status': status.db, 'note': note};
}

class ClinicalSession {
  ClinicalSession({
    required this.id,
    required this.patientId,
    required this.date,
    required this.stage,
    required this.createdAt,
    this.doctorId,
    this.assistantId,
    this.doctorName,
    this.assistantName,
    this.createdByName,
    this.assistantNotes,
    this.doctorNotes,
    this.privateNote,
    this.nextAppointmentAt,
    this.wires = const [],
    this.elastics = const [],
    this.procedures = const [],
    this.teeth = const [],
  });

  final String id;
  final String patientId;
  final DateTime date;
  final int stage;
  final DateTime createdAt;
  final String? doctorId;
  final String? assistantId;
  final String? doctorName;
  final String? assistantName;
  final String? createdByName;
  final String? assistantNotes;
  final String? doctorNotes;
  final String? privateNote;
  final DateTime? nextAppointmentAt;
  final List<WireEntry> wires;
  final List<ElasticEntry> elastics;
  final List<SessionProcedure> procedures;
  final List<ToothEvent> teeth;

  bool get hasNotes =>
      (assistantNotes ?? '').isNotEmpty ||
      (doctorNotes ?? '').isNotEmpty ||
      (privateNote ?? '').isNotEmpty ||
      teeth.any((t) => t.status == ToothStatus.note);

  static String? _name(dynamic v) => v is Map ? v['full_name'] as String? : null;

  factory ClinicalSession.fromJson(Map<String, dynamic> j, {String? privateNote}) {
    final date = Baghdad.parseDate(j['session_date'] as String);
    final next = j['next'];
    return ClinicalSession(
      id: j['id'] as String,
      patientId: j['patient_id'] as String,
      date: date,
      stage: (j['stage'] as num).toInt(),
      createdAt: Baghdad.parseInstant(j['created_at'] as String),
      doctorId: j['doctor_id'] as String?,
      assistantId: j['assistant_id'] as String?,
      doctorName: _name(j['doctor']),
      assistantName: _name(j['assistant']),
      createdByName: _name(j['creator']),
      assistantNotes: j['assistant_notes'] as String?,
      doctorNotes: j['doctor_notes'] as String?,
      privateNote: privateNote,
      nextAppointmentAt: next is Map && next['starts_at'] != null
          ? Baghdad.parseInstant(next['starts_at'] as String)
          : null,
      wires: ((j['session_wires'] as List?) ?? []).map((e) => WireEntry.fromJson(e as Map<String, dynamic>)).toList()
        ..sort((a, b) => a.jaw.compareTo(b.jaw) * -1),
      elastics: ((j['session_elastics'] as List?) ?? [])
          .map((e) => ElasticEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
      procedures: ((j['session_procedures'] as List?) ?? [])
          .map(
            (e) => SessionProcedure(
              e['procedure_type_id'] as String,
              (e['procedure_types'] as Map?)?['name'] as String? ?? '',
              e['notes'] as String?,
            ),
          )
          .toList(),
      teeth:
          ((j['tooth_events'] as List?) ?? [])
              .map((e) => ToothEvent.fromJson(e as Map<String, dynamic>, date: date))
              .toList()
            ..sort((a, b) => a.tooth.compareTo(b.tooth)),
    );
  }
}

/// حالة المخطط كما كانت بعد جلسة معينة: آخر تغيير (غير الملاحظة) لكل سن
class ChartState {
  ChartState(this.status, this.notes);
  final Map<int, ToothStatus> status;
  final Map<int, List<ToothEvent>> notes;

  /// [sessionsAsc] مرتبة من الأقدم للأحدث، [upTo] فهرس آخر جلسة تُحتسب (شامل)
  factory ChartState.compute(List<ClinicalSession> sessionsAsc, int upTo) {
    final status = <int, ToothStatus>{};
    final notes = <int, List<ToothEvent>>{};
    for (var i = 0; i <= upTo && i < sessionsAsc.length; i++) {
      for (final e in sessionsAsc[i].teeth) {
        if (e.status == ToothStatus.note) {
          notes.putIfAbsent(e.tooth, () => []).add(e);
        } else {
          status[e.tooth] = e.status;
        }
      }
    }
    return ChartState(status, notes);
  }
}

/// خيارات جاهزة لإدخال سريع
class ClinicalOptions {
  static const wireMaterials = ['NiTi', 'Heat-activated NiTi', 'Stainless Steel', 'TMA', 'Copper NiTi', 'Braided SS'];
  static const roundSizes = ['0.012', '0.014', '0.016', '0.018', '0.020'];
  static const rectSizes = ['0.016×0.016', '0.016×0.022', '0.017×0.025', '0.018×0.025', '0.019×0.025', '0.021×0.025'];
  static const elasticTypes = ['Class II', 'Class III', 'Box', 'Cross', 'Triangle', 'Vertical', 'Zig-zag', 'Midline'];
  static const elasticSizes = ['1/8"', '3/16"', '1/4"', '5/16"', '3/8"'];
  static const elasticForces = ['خفيف 2oz', 'متوسط 3.5oz', 'قوي 4.5oz', 'قوي جداً 6oz'];
  static const defaultInstructions = 'طول اليوم ما عدا وقت الأكل، وتغييرها كل 12 ساعة';
}
