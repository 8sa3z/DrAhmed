import 'package:flutter/material.dart';

import '../core/theme.dart';

enum StaffRole {
  doctor('الطبيب', Icons.medical_services_outlined),
  secretary('السكرتارية', Icons.support_agent_outlined),
  assistant('المساعد', Icons.health_and_safety_outlined);

  const StaffRole(this.label, this.icon);
  final String label;
  final IconData icon;

  static StaffRole parse(String s) => StaffRole.values.byName(s);
}

enum Gender {
  male('ذكر'),
  female('أنثى');

  const Gender(this.label);
  final String label;
}

enum ApplianceType {
  metal('معدني'),
  ceramic('سيراميك'),
  aligners('شفاف (Aligners)'),
  removable('متحرك'),
  retainer('مثبت');

  const ApplianceType(this.label);
  final String label;
}

enum JawType {
  upper('علوي'),
  lower('سفلي'),
  both('الفكين');

  const JawType(this.label);
  final String label;
}

/// مراحل التقويم الثمانية
/// مرحلة علاج (من جدول treatment_stages — الطبيب يضيف ويرتب من الإعدادات)
class StageInfo {
  const StageInfo(this.id, this.name, this.order, {this.kind = 'normal', this.active = true});
  final int id;
  final String name;
  final int order;
  final String kind; // normal · adjustment (جلسات الشد) · final (آخر مرحلة)
  final bool active;

  factory StageInfo.fromJson(Map<String, dynamic> j) => StageInfo(
    (j['id'] as num).toInt(),
    j['name'] as String,
    (j['sort_order'] as num).toInt(),
    kind: j['kind'] as String? ?? 'normal',
    active: j['is_active'] as bool? ?? true,
  );
}

/// قائمة المراحل الحالية (تتحدث من قاعدة البيانات بعد الدخول، وقبلها القيم الافتراضية)
class TreatmentStage {
  static const _defaults = <StageInfo>[
    StageInfo(1, 'استشارة وفحص', 1),
    StageInfo(2, 'الطبعات والأشعة والصور', 2),
    StageInfo(3, 'خطة العلاج والموافقة', 3),
    StageInfo(4, 'تركيب التقويم', 4),
    StageInfo(5, 'جلسات الشد والمتابعة', 5, kind: 'adjustment'),
    StageInfo(6, 'فك التقويم', 6),
    StageInfo(7, 'تركيب المثبت', 7),
    StageInfo(8, 'متابعة ما بعد العلاج', 8, kind: 'final'),
  ];
  static List<StageInfo> _all = _defaults;

  static void update(List<StageInfo> stages) {
    if (stages.isEmpty) return;
    _all = [...stages]..sort((a, b) => a.order.compareTo(b.order));
  }

  static List<StageInfo> get all => _all;
  static List<StageInfo> get active => _all.where((s) => s.active).toList();
  static int get count => active.length;
  static StageInfo? byId(int id) => _all.where((s) => s.id == id).firstOrNull;

  /// المراحل المتاحة للاختيار + المرحلة الحالية حتى لو موقوفة
  static List<StageInfo> optionsFor(int? current) {
    final list = active;
    final cur = current == null ? null : byId(current);
    if (cur != null && !cur.active) list.add(cur);
    return list;
  }

  static String name(int id) => byId(id)?.name ?? 'مرحلة محذوفة';

  /// رقم المرحلة بالترتيب الحالي (1 = أول مرحلة)، صفر إذا موقوفة
  static int position(int id) => active.indexWhere((s) => s.id == id) + 1;

  static String label(int id) {
    final p = position(id);
    return p == 0 ? name(id) : '$p. ${name(id)}';
  }

  static bool isFinal(int id) => byId(id)?.kind == 'final';
  static bool isAdjustment(int id) => byId(id)?.kind == 'adjustment';
  static int get firstId => active.isEmpty ? 1 : active.first.id;
}

enum AppointmentType {
  consultation('استشارة', Icons.chat_bubble_outline),
  bonding('تركيب', Icons.build_circle_outlined),
  adjustment('شد', Icons.tune),
  emergency('طوارئ', Icons.warning_amber_rounded),
  debonding('فك', Icons.layers_clear_outlined),
  followUp('متابعة', Icons.event_repeat);

  const AppointmentType(this.label, this.icon);
  final String label;
  final IconData icon;

  String get db => this == followUp ? 'follow_up' : name;
  static AppointmentType parse(String s) => s == 'follow_up' ? followUp : AppointmentType.values.byName(s);
}

enum AppointmentStatus {
  booked('محجوز', AppColors.info),
  confirmed('مؤكد', AppColors.goldDeep),
  attended('حضر', AppColors.success),
  noShow('ما حضر', AppColors.warning),
  cancelled('ملغي', AppColors.danger);

  const AppointmentStatus(this.label, this.color);
  final String label;
  final Color color;

  String get db => this == noShow ? 'no_show' : name;
  static AppointmentStatus parse(String s) => s == 'no_show' ? noShow : AppointmentStatus.values.byName(s);
  bool get isActive => this == booked || this == confirmed;
}

enum PaymentMethod {
  cash('نقد', Icons.payments_outlined),
  zaincash('زين كاش', Icons.phone_android),
  card('كي كارد / ماستر', Icons.credit_card),
  bankTransfer('تحويل بنكي', Icons.account_balance_outlined);

  const PaymentMethod(this.label, this.icon);
  final String label;
  final IconData icon;

  String get db => this == bankTransfer ? 'bank_transfer' : name;
  static PaymentMethod parse(String s) => s == 'bank_transfer' ? bankTransfer : PaymentMethod.values.byName(s);
  bool get needsReference => this != cash;
}

enum PaymentState {
  noPlan('بدون خطة', Colors.grey),
  onTrack('منتظم', AppColors.info),
  overdue('متأخر', AppColors.danger),
  paid('مسدد بالكامل', AppColors.success);

  const PaymentState(this.label, this.color);
  final String label;
  final Color color;

  static PaymentState parse(String? s) => switch (s) {
    'on_track' => onTrack,
    'overdue' => overdue,
    'paid' => paid,
    _ => noPlan,
  };
  String get db => switch (this) {
    noPlan => 'no_plan',
    onTrack => 'on_track',
    overdue => 'overdue',
    paid => 'paid',
  };
}
