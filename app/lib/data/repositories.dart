import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/format.dart';
import '../core/providers.dart';
import '../models/models.dart';

// =====================================================================
// المرضى
// =====================================================================
class PatientFilter {
  const PatientFilter({
    this.query = '',
    this.stage,
    this.appliance,
    this.paymentState,
    this.followUp,
    this.includeArchived = false,
  });

  final String query;
  final int? stage;
  final ApplianceType? appliance;
  final PaymentState? paymentState;
  final String? followUp; // missed | no_upcoming
  final bool includeArchived;

  PatientFilter copyWith({
    String? query,
    int? Function()? stage,
    ApplianceType? Function()? appliance,
    PaymentState? Function()? paymentState,
    String? Function()? followUp,
    bool? includeArchived,
  }) => PatientFilter(
    query: query ?? this.query,
    stage: stage != null ? stage() : this.stage,
    appliance: appliance != null ? appliance() : this.appliance,
    paymentState: paymentState != null ? paymentState() : this.paymentState,
    followUp: followUp != null ? followUp() : this.followUp,
    includeArchived: includeArchived ?? this.includeArchived,
  );

  bool get hasFilters => stage != null || appliance != null || paymentState != null || followUp != null;

  @override
  bool operator ==(Object other) =>
      other is PatientFilter &&
      other.query == query &&
      other.stage == stage &&
      other.appliance == appliance &&
      other.paymentState == paymentState &&
      other.followUp == followUp &&
      other.includeArchived == includeArchived;

  @override
  int get hashCode => Object.hash(query, stage, appliance, paymentState, followUp, includeArchived);
}

String _escapeLike(String s) => s.replaceAll(RegExp(r'[%_,()\\]'), ' ').trim();

final patientsProvider = FutureProvider.autoDispose.family<List<Patient>, PatientFilter>((ref, f) async {
  ref.watch(patientsTickProvider);
  ref.watch(appointmentsTickProvider);
  ref.watch(paymentsTickProvider);
  var q = supa.from('patient_overview').select();
  // «الملفات المنتهية» تعرض المنتهين فقط، وغير ذلك المرضى الحاليين فقط
  q = q.eq('is_archived', f.includeArchived);
  final term = _escapeLike(Fmt.toWesternDigits(f.query));
  if (term.isNotEmpty) {
    final digits = term.replaceAll(RegExp(r'[^0-9]'), '');
    q = digits.length >= 3 && digits.length == term.replaceAll(' ', '').length
        ? q.or('phone.ilike.%$digits%,guardian_phone.ilike.%$digits%,file_no.eq.${int.tryParse(digits) ?? 0}')
        : q.ilike('full_name', '%$term%');
  }
  if (f.stage != null) q = q.eq('stage', f.stage!);
  if (f.appliance != null) q = q.eq('appliance_type', f.appliance!.name);
  if (f.paymentState != null) q = q.eq('payment_state', f.paymentState!.db);
  final rows = await q.order('full_name', ascending: true).limit(500);
  var list = rows.map(Patient.fromJson).toList();
  if (f.followUp == 'missed') list = list.where((p) => p.missedWithoutRebook).toList();
  if (f.followUp == 'no_upcoming') list = list.where((p) => p.hasNoUpcoming).toList();
  return list;
});

final patientProvider = FutureProvider.autoDispose.family<Patient, String>((ref, id) async {
  ref.watch(patientsTickProvider);
  ref.watch(appointmentsTickProvider);
  ref.watch(paymentsTickProvider);
  final row = await supa.from('patient_overview').select().eq('id', id).single();
  return Patient.fromJson(row);
});

class PatientsRepo {
  static Future<String> save(String? id, Map<String, dynamic> data) async {
    if (id == null) {
      final row = await supa.from('patients').insert(data).select('id').single();
      return row['id'] as String;
    }
    await supa.from('patients').update(data).eq('id', id);
    return id;
  }

  static Future<void> setStage(String id, int stage) => supa.from('patients').update({'stage': stage}).eq('id', id);

  static Future<void> setArchived(String id, bool archived) => archived ? archive(id) : unarchive(id);

  /// إنهاء ملف المريض: يختفي من القوائم والتذكيرات وتنلغي مواعيده القادمة، ويكدر يرجع
  static Future<void> archive(String id, [String? reason]) =>
      supa.rpc('archive_patient', params: {'p_id': id, 'p_reason': reason});

  static Future<void> unarchive(String id) => supa.rpc('unarchive_patient', params: {'p_id': id});

  /// حذف نهائي (للطبيب، ولمن ما عنده دفعات): يمسح صوره من التخزين ثم الملف
  static Future<void> deletePermanently(String id) async {
    final media = await supa.from('patient_media').select('storage_path, thumb_path').eq('patient_id', id);
    final paths = <String>[
      for (final m in media) ...[m['storage_path'] as String, ?(m['thumb_path'] as String?)],
    ];
    await supa.rpc('delete_patient', params: {'p_id': id});
    if (paths.isNotEmpty) {
      try {
        await supa.storage.from('patient-media').remove(paths);
      } catch (_) {
        // الملف انحذف؛ الصور المتبقية بالتخزين ما تبين لأحد
      }
    }
  }

  static Future<List<Patient>> search(String term, {int limit = 20}) async {
    final t = _escapeLike(Fmt.toWesternDigits(term));
    if (t.isEmpty) return [];
    final digits = t.replaceAll(RegExp(r'[^0-9]'), '');
    var q = supa.from('patient_overview').select();
    q = digits.length >= 3 && digits.length == t.replaceAll(' ', '').length
        ? q.or('phone.ilike.%$digits%,guardian_phone.ilike.%$digits%,file_no.eq.${int.tryParse(digits) ?? 0}')
        : q.ilike('full_name', '%$t%');
    final rows = await q.order('full_name', ascending: true).limit(limit);
    return rows.map(Patient.fromJson).toList();
  }
}

// =====================================================================
// المواعيد
// =====================================================================
const _apptSelect = '*, patients(full_name, phone, file_no)';

class DateRange {
  const DateRange(this.from, this.to);
  final DateTime from; // وقت بغداد (بداية اليوم)
  final DateTime to; // حصري
  @override
  bool operator ==(Object other) => other is DateRange && other.from == from && other.to == to;
  @override
  int get hashCode => Object.hash(from, to);
}

final appointmentsInRangeProvider = FutureProvider.autoDispose.family<List<Appointment>, DateRange>((ref, r) async {
  ref.watch(appointmentsTickProvider);
  final rows = await supa
      .from('appointments')
      .select(_apptSelect)
      .gte('starts_at', Baghdad.isoInstant(r.from))
      .lt('starts_at', Baghdad.isoInstant(r.to))
      .order('starts_at', ascending: true);
  return rows.map(Appointment.fromJson).toList();
});

final todayAppointmentsProvider = FutureProvider.autoDispose<List<Appointment>>((ref) {
  final t = Baghdad.today();
  return ref.watch(appointmentsInRangeProvider(DateRange(t, t.add(const Duration(days: 1)))).future);
});

final patientAppointmentsProvider = FutureProvider.autoDispose.family<List<Appointment>, String>((ref, pid) async {
  ref.watch(appointmentsTickProvider);
  final rows = await supa
      .from('appointments')
      .select(_apptSelect)
      .eq('patient_id', pid)
      .order('starts_at', ascending: false);
  return rows.map(Appointment.fromJson).toList();
});

class AppointmentsRepo {
  static Future<void> save({
    String? id,
    required String patientId,
    required DateTime start,
    required int minutes,
    required AppointmentType type,
    AppointmentStatus? status,
    String? notes,
  }) async {
    final data = {
      'patient_id': patientId,
      'starts_at': Baghdad.isoInstant(start),
      'ends_at': Baghdad.isoInstant(start.add(Duration(minutes: minutes))),
      'type': type.db,
      'notes': (notes ?? '').trim().isEmpty ? null : notes!.trim(),
      'status': ?status?.db,
    };
    if (id == null) {
      await supa.from('appointments').insert(data);
    } else {
      await supa.from('appointments').update(data).eq('id', id);
    }
  }

  /// حذف نهائي (حجز غلط أو مكرر) — للطبيب والسكرتارية
  static Future<void> delete(String id) => supa.from('appointments').delete().eq('id', id);

  static Future<void> setStatus(String id, AppointmentStatus status, {String? reason}) => supa
      .from('appointments')
      .update({'status': status.db, 'cancel_reason': status == AppointmentStatus.cancelled ? reason : null})
      .eq('id', id);
}

// =====================================================================
// الدفعات
// =====================================================================
class PatientBilling {
  PatientBilling({
    required this.plan,
    required this.installments,
    required this.payments,
    this.limited = false,
    this.window = const [],
    this.hasPlan = false,
    this.fullyPaid = false,
    this.limitedOverdue = 0,
  });
  final PaymentPlan? plan;
  final List<Installment> installments;
  final List<Payment> payments;

  /// للسكرتارية والمساعد: بدون مجاميع، والأقساط السابق والحالي والقادم فقط
  final bool limited;
  final List<InstallmentView> window;
  final bool hasPlan;
  final bool fullyPaid;
  final int limitedOverdue;

  bool get planExists => limited ? hasPlan : plan != null;
  int get paid => payments.where((p) => !p.isCancelled).fold(0, (s, p) => s + p.amount);
  int get total => plan?.totalCost ?? 0;
  int get remaining => math.max(0, total - paid);
  bool get canPay => limited ? hasPlan && !fullyPaid : plan != null && remaining > 0;
  List<InstallmentView> get schedule => limited ? window : allocateInstallments(installments, paid);
  int get overdueAmount => limited
      ? limitedOverdue
      : schedule
            .where((v) => v.state == InstallmentState.overdue)
            .fold(0, (s, v) => s + v.installment.amount - v.covered);

  /// القسط الحالي (أول قسط غير مكتمل)
  InstallmentView? get current => schedule.where((v) => v.state != InstallmentState.paid).firstOrNull;
}

final patientBillingProvider = FutureProvider.autoDispose.family<PatientBilling, String>((ref, pid) async {
  ref.watch(paymentsTickProvider);
  final profile = await ref.watch(currentProfileProvider.future);
  if (profile == null || profile.isAssistant) {
    // المساعد: نافذة الأقساط من الخادم + الدفعات المسموحة (آخر دفعة ودفعات اليوم)
    final r = await Future.wait(<Future<dynamic>>[
      supa.rpc('patient_installments_window', params: {'p_patient_id': pid}),
      supa.from('payment_details').select().eq('patient_id', pid).order('receipt_no', ascending: false),
      supa.from('patient_financials').select('payment_state, overdue_amount').eq('patient_id', pid).maybeSingle(),
    ]);
    final fin = r[2] as Map<String, dynamic>?;
    final state = fin?['payment_state'] as String? ?? 'no_plan';
    return PatientBilling(
      plan: null,
      installments: const [],
      payments: (r[1] as List).map((e) => Payment.fromJson(e as Map<String, dynamic>)).toList(),
      limited: true,
      hasPlan: state != 'no_plan',
      fullyPaid: state == 'paid',
      limitedOverdue: (fin?['overdue_amount'] as num?)?.toInt() ?? 0,
      window: [
        for (final w in (r[0] as List).cast<Map<String, dynamic>>())
          InstallmentView(Installment.fromJson(w), switch (w['state']) {
            'paid' => InstallmentState.paid,
            'overdue' => InstallmentState.overdue,
            'partial' => InstallmentState.partial,
            _ => InstallmentState.upcoming,
          }, (w['covered'] as num).toInt()),
      ],
    );
  }
  final results = await Future.wait([
    supa.from('payment_plans').select().eq('patient_id', pid).maybeSingle(),
    supa.from('installments').select().eq('patient_id', pid).order('seq', ascending: true),
    supa.from('payment_details').select().eq('patient_id', pid).order('receipt_no', ascending: false),
  ]);
  return PatientBilling(
    plan: results[0] == null ? null : PaymentPlan.fromJson(results[0] as Map<String, dynamic>),
    installments: (results[1] as List).map((e) => Installment.fromJson(e as Map<String, dynamic>)).toList(),
    payments: (results[2] as List).map((e) => Payment.fromJson(e as Map<String, dynamic>)).toList(),
  );
});

class PaymentsQuery {
  const PaymentsQuery(this.from, this.to);
  final DateTime from;
  final DateTime to; // شامل
  @override
  bool operator ==(Object other) => other is PaymentsQuery && other.from == from && other.to == to;
  @override
  int get hashCode => Object.hash(from, to);
}

final paymentsInRangeProvider = FutureProvider.autoDispose.family<List<Payment>, PaymentsQuery>((ref, q) async {
  ref.watch(paymentsTickProvider);
  final rows = await supa
      .from('payment_details')
      .select()
      .gte('paid_on', Fmt.dbDate(q.from))
      .lte('paid_on', Fmt.dbDate(q.to))
      .order('receipt_no', ascending: false)
      .limit(1000);
  return rows.map(Payment.fromJson).toList();
});

final overduePatientsProvider = FutureProvider.autoDispose<List<Patient>>((ref) async {
  ref.watch(paymentsTickProvider);
  final rows = await supa
      .from('patient_overview')
      .select()
      .eq('payment_state', 'overdue')
      .order('overdue_amount', ascending: false);
  return rows.map(Patient.fromJson).toList();
});

class PaymentsRepo {
  /// تصحيح مبلغ دفعة (الطبيب فقط) مع سبب
  static Future<void> updateAmount(String paymentId, int amount, String reason) =>
      supa.rpc('update_payment_amount', params: {'p_payment_id': paymentId, 'p_amount': amount, 'p_reason': reason});

  static Future<void> setPlan({
    required String patientId,
    required bool full,
    required int total,
    required DateTime start,
    int down = 0,
    int count = 0,
    int intervalMonths = 1,
    String? notes,
  }) => supa.rpc(
    'set_payment_plan',
    params: {
      'p_patient_id': patientId,
      'p_plan_type': full ? 'full' : 'installments',
      'p_total_cost': total,
      'p_start_date': Fmt.dbDate(start),
      'p_down_payment': down,
      'p_installments_count': count,
      'p_interval_months': intervalMonths,
      'p_notes': notes,
    },
  );

  static Future<Payment> record({
    required String patientId,
    required int amount,
    required PaymentMethod method,
    required DateTime paidOn,
    String? reference,
    String? receivedBy,
    String? notes,
  }) async {
    final row = await supa.rpc(
      'record_payment',
      params: {
        'p_patient_id': patientId,
        'p_amount': amount,
        'p_method': method.db,
        'p_paid_on': Fmt.dbDate(paidOn),
        'p_reference_no': reference,
        'p_received_by': receivedBy,
        'p_notes': notes,
      },
    );
    final id = (row as Map)['id'] as String;
    return byId(id);
  }

  static Future<Payment> byId(String id) async =>
      Payment.fromJson(await supa.from('payment_details').select().eq('id', id).single());

  static Future<void> cancel(String id, String reason) =>
      supa.rpc('cancel_payment', params: {'p_payment_id': id, 'p_reason': reason});

  /// المتبقي على المريض بعد هذه الدفعة (للوصل)
  /// المتبقي بعد وصل معين (يُطبع على الوصل) — يحسبه الخادم لكل الكادر
  static Future<int> remainingAfterReceipt(String paymentId) async =>
      ((await supa.rpc('receipt_remaining', params: {'p_payment_id': paymentId})) as num?)?.toInt() ?? 0;
}

// =====================================================================
// الإدارة: الحسابات وسجل النشاط والإعدادات
// =====================================================================
class AdminRepo {
  static Future<void> createUser({
    required String email,
    required String password,
    required String fullName,
    required StaffRole role,
    String? phone,
  }) async {
    final res = await supa.functions.invoke(
      'admin-users',
      body: {
        'action': 'create',
        'email': email,
        // الأرقام العربية (١٢٣) تتحول لإنكليزية حتى تطابق الدخول من أي كيبورد
        'password': Fmt.toWesternDigits(password),
        'full_name': fullName,
        'role': role.name,
        'phone': phone,
      },
    );
    final data = res.data;
    if (data is Map && data['error'] != null) throw Exception(data['error']);
  }

  static Future<void> resetPassword(String userId, String password) async {
    final res = await supa.functions.invoke(
      'admin-users',
      body: {'action': 'reset_password', 'user_id': userId, 'password': Fmt.toWesternDigits(password)},
    );
    final data = res.data;
    if (data is Map && data['error'] != null) throw Exception(data['error']);
  }

  static Future<void> updateUser(String id, String name, StaffRole role, String? phone) => supa.rpc(
    'admin_update_user',
    params: {'p_user_id': id, 'p_full_name': name, 'p_role': role.name, 'p_phone': phone},
  );

  static Future<void> setActive(String id, bool active) =>
      supa.rpc('admin_set_user_active', params: {'p_user_id': id, 'p_active': active});

  static Future<void> updateSetting(String key, Map<String, dynamic> value) =>
      supa.rpc('update_setting', params: {'p_key': key, 'p_value': value});

  static Future<void> logEvent(String action, [String? summary]) async {
    try {
      await supa.rpc('log_event', params: {'p_action': action, 'p_summary': summary});
    } catch (_) {}
  }
}

class AuditQuery {
  const AuditQuery({this.table, this.actorId, this.page = 0, this.recordId});
  final String? table;
  final String? actorId;
  final String? recordId;
  final int page;
  @override
  bool operator ==(Object other) =>
      other is AuditQuery &&
      other.table == table &&
      other.actorId == actorId &&
      other.page == page &&
      other.recordId == recordId;
  @override
  int get hashCode => Object.hash(table, actorId, page, recordId);
}

const auditPageSize = 50;

final auditProvider = FutureProvider.autoDispose.family<List<AuditEntry>, AuditQuery>((ref, q) async {
  var f = supa.from('audit_log').select();
  if (q.table != null) f = f.eq('table_name', q.table!);
  if (q.actorId != null) f = f.eq('actor_id', q.actorId!);
  if (q.recordId != null) f = f.eq('record_id', q.recordId!);
  final rows = await f.order('id', ascending: false).range(q.page * auditPageSize, (q.page + 1) * auditPageSize - 1);
  return rows.map(AuditEntry.fromJson).toList();
});
