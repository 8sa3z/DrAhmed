import '../core/format.dart';
import 'enums.dart';

export 'enums.dart';

int _int(dynamic v) => v == null ? 0 : (v is int ? v : (v as num).toInt());

class Profile {
  Profile({
    required this.id,
    required this.fullName,
    required this.email,
    required this.role,
    required this.isActive,
    this.phone,
    this.createdAt,
  });

  final String id;
  final String fullName;
  final String email;
  final StaffRole role;
  final bool isActive;
  final String? phone;
  final DateTime? createdAt;

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
    id: j['id'] as String,
    fullName: j['full_name'] as String,
    email: j['email'] as String,
    role: StaffRole.parse(j['role'] as String),
    isActive: j['is_active'] as bool,
    phone: j['phone'] as String?,
    createdAt: j['created_at'] == null ? null : Baghdad.parseInstant(j['created_at'] as String),
  );

  bool get isDoctor => role == StaffRole.doctor;
  bool get isSecretary => role == StaffRole.secretary;
  bool get isAssistant => role == StaffRole.assistant;
}

class Patient {
  Patient({
    required this.id,
    required this.fileNo,
    required this.fullName,
    required this.gender,
    required this.phone,
    required this.stage,
    this.birthYear,
    this.age,
    this.guardianPhone,
    this.address,
    this.referralSource,
    this.portalToken,
    this.nextDueAmount,
    this.medicalNotes,
    this.applianceType,
    this.jaw,
    this.expectedDurationMonths,
    this.treatmentStartDate,
    this.isArchived = false,
    this.totalCost = 0,
    this.paid = 0,
    this.remaining = 0,
    this.overdueCount = 0,
    this.overdueAmount = 0,
    this.nextDueDate,
    this.paymentState = PaymentState.noPlan,
    this.nextAppointmentAt,
    this.lastVisitAt,
    this.lastNoShowAt,
    this.sessionsCount = 0,
    this.adjustmentSessionsCount = 0,
  });

  final String id;
  final int fileNo;
  final String fullName;
  final Gender gender;
  final String phone;
  final int stage;
  final int? birthYear;
  final int? age;
  final String? guardianPhone;
  final String? address;
  final String? referralSource;
  final String? portalToken;
  final int? nextDueAmount;
  final String? medicalNotes;
  final ApplianceType? applianceType;
  final JawType? jaw;
  final int? expectedDurationMonths;
  final DateTime? treatmentStartDate;
  final bool isArchived;
  final int totalCost;
  final int paid;
  final int remaining;
  final int overdueCount;
  final int overdueAmount;
  final DateTime? nextDueDate;
  final PaymentState paymentState;
  final DateTime? nextAppointmentAt;
  final DateTime? lastVisitAt;
  final DateTime? lastNoShowAt;
  final int sessionsCount;
  final int adjustmentSessionsCount;

  bool get isMinor => age != null && age! < 18;

  /// نسبة تقدم العلاج: كل مرحلة 1/8، ومرحلة الشد تتقدم حسب الجلسات المنجزة والوقت المنقضي
  /// مقارنة بالمدة المتوقعة (جلسة شد تقريباً كل شهر).
  double get progress {
    final n = TreatmentStage.count;
    final pos = TreatmentStage.position(stage);
    if (n == 0 || pos == 0) return 0;
    var p = (pos - 1) / n;
    if (TreatmentStage.isAdjustment(stage) && (expectedDurationMonths ?? 0) > 0) {
      final bySessions = adjustmentSessionsCount / expectedDurationMonths!;
      var byTime = 0.0;
      if (treatmentStartDate != null) {
        byTime = Baghdad.today().difference(treatmentStartDate!).inDays / (expectedDurationMonths! * 30.4);
      }
      final f = bySessions > byTime ? bySessions : byTime;
      p += f.clamp(0.0, 0.95) / n;
    } else if (TreatmentStage.isFinal(stage)) {
      p = 1;
    }
    return p.clamp(0.0, 1.0);
  }

  /// فاته موعد ولا يوجد موعد قادم بعده
  bool get missedWithoutRebook =>
      lastNoShowAt != null && nextAppointmentAt == null && (lastVisitAt == null || lastNoShowAt!.isAfter(lastVisitAt!));

  bool get hasNoUpcoming => nextAppointmentAt == null && !TreatmentStage.isFinal(stage) && !isArchived;

  factory Patient.fromJson(Map<String, dynamic> j) => Patient(
    id: j['id'] as String,
    fileNo: _int(j['file_no']),
    fullName: j['full_name'] as String,
    gender: Gender.values.byName(j['gender'] as String),
    phone: j['phone'] as String,
    stage: _int(j['stage']),
    birthYear: j['birth_year'] as int?,
    age: j['age'] as int?,
    guardianPhone: j['guardian_phone'] as String?,
    address: j['address'] as String?,
    referralSource: j['referral_source'] as String?,
    portalToken: j['portal_token'] as String?,
    nextDueAmount: (j['next_due_amount'] as num?)?.toInt(),
    medicalNotes: j['medical_notes'] as String?,
    applianceType: j['appliance_type'] == null ? null : ApplianceType.values.byName(j['appliance_type'] as String),
    jaw: j['jaw'] == null ? null : JawType.values.byName(j['jaw'] as String),
    expectedDurationMonths: j['expected_duration_months'] as int?,
    treatmentStartDate: j['treatment_start_date'] == null
        ? null
        : Baghdad.parseDate(j['treatment_start_date'] as String),
    isArchived: (j['is_archived'] as bool?) ?? false,
    totalCost: _int(j['total_cost']),
    paid: _int(j['paid']),
    remaining: _int(j['remaining']),
    overdueCount: _int(j['overdue_count']),
    overdueAmount: _int(j['overdue_amount']),
    nextDueDate: j['next_due_date'] == null ? null : Baghdad.parseDate(j['next_due_date'] as String),
    paymentState: PaymentState.parse(j['payment_state'] as String?),
    nextAppointmentAt: j['next_appointment_at'] == null
        ? null
        : Baghdad.parseInstant(j['next_appointment_at'] as String),
    lastVisitAt: j['last_visit_at'] == null ? null : Baghdad.parseInstant(j['last_visit_at'] as String),
    lastNoShowAt: j['last_no_show_at'] == null ? null : Baghdad.parseInstant(j['last_no_show_at'] as String),
    sessionsCount: _int(j['sessions_count']),
    adjustmentSessionsCount: _int(j['adjustment_sessions_count']),
  );
}

class Appointment {
  Appointment({
    required this.id,
    required this.patientId,
    required this.startsAt,
    required this.endsAt,
    required this.type,
    required this.status,
    this.notes,
    this.cancelReason,
    this.patientName,
    this.patientPhone,
    this.patientFileNo,
  });

  final String id;
  final String patientId;
  final DateTime startsAt; // وقت بغداد
  final DateTime endsAt;
  final AppointmentType type;
  final AppointmentStatus status;
  final String? notes;
  final String? cancelReason;
  final String? patientName;
  final String? patientPhone;
  final int? patientFileNo;

  int get durationMinutes => endsAt.difference(startsAt).inMinutes;

  factory Appointment.fromJson(Map<String, dynamic> j) {
    final p = j['patients'] as Map<String, dynamic>?;
    return Appointment(
      id: j['id'] as String,
      patientId: j['patient_id'] as String,
      startsAt: Baghdad.parseInstant(j['starts_at'] as String),
      endsAt: Baghdad.parseInstant(j['ends_at'] as String),
      type: AppointmentType.parse(j['type'] as String),
      status: AppointmentStatus.parse(j['status'] as String),
      notes: j['notes'] as String?,
      cancelReason: j['cancel_reason'] as String?,
      patientName: p?['full_name'] as String?,
      patientPhone: p?['phone'] as String?,
      patientFileNo: p?['file_no'] as int?,
    );
  }
}

class PaymentPlan {
  PaymentPlan({
    required this.id,
    required this.planType,
    required this.totalCost,
    required this.downPayment,
    required this.installmentsCount,
    required this.installmentAmount,
    required this.startDate,
    required this.intervalMonths,
    this.notes,
  });

  final String id;
  final String planType; // full | installments
  final int totalCost;
  final int downPayment;
  final int installmentsCount;
  final int installmentAmount;
  final DateTime startDate;
  final int intervalMonths;
  final String? notes;

  bool get isFull => planType == 'full';

  factory PaymentPlan.fromJson(Map<String, dynamic> j) => PaymentPlan(
    id: j['id'] as String,
    planType: j['plan_type'] as String,
    totalCost: _int(j['total_cost']),
    downPayment: _int(j['down_payment']),
    installmentsCount: _int(j['installments_count']),
    installmentAmount: _int(j['installment_amount']),
    startDate: Baghdad.parseDate(j['start_date'] as String),
    intervalMonths: _int(j['interval_months']),
    notes: j['notes'] as String?,
  );
}

class Installment {
  Installment({required this.seq, required this.dueDate, required this.amount});
  final int seq;
  final DateTime dueDate;
  final int amount;

  factory Installment.fromJson(Map<String, dynamic> j) =>
      Installment(seq: _int(j['seq']), dueDate: Baghdad.parseDate(j['due_date'] as String), amount: _int(j['amount']));
}

enum InstallmentState { paid, partial, overdue, upcoming }

class InstallmentView {
  InstallmentView(this.installment, this.state, this.covered);
  final Installment installment;
  final InstallmentState state;
  final int covered; // المبلغ المغطى من هذا القسط
}

/// توزيع المدفوع على الأقساط بالترتيب لمعرفة حالة كل قسط
List<InstallmentView> allocateInstallments(List<Installment> items, int paid) {
  var left = paid;
  final today = Baghdad.today();
  return [
    for (final i in items)
      () {
        final covered = left >= i.amount ? i.amount : (left > 0 ? left : 0);
        left -= covered;
        final state = covered >= i.amount
            ? InstallmentState.paid
            : i.dueDate.isBefore(today)
            ? InstallmentState.overdue
            : covered > 0
            ? InstallmentState.partial
            : InstallmentState.upcoming;
        return InstallmentView(i, state, covered);
      }(),
  ];
}

class Payment {
  Payment({
    required this.id,
    required this.receiptNo,
    required this.patientId,
    required this.amount,
    required this.paidOn,
    required this.method,
    required this.status,
    required this.createdAt,
    this.referenceNo,
    this.notes,
    this.patientName,
    this.patientFileNo,
    this.patientPhone,
    this.receivedByName,
    this.cancelReason,
    this.cancelledByName,
    this.cancelledAt,
    this.createdByName,
  });

  final String id;
  final int receiptNo;
  final String patientId;
  final int amount;
  final DateTime paidOn;
  final PaymentMethod method;
  final String status;
  final DateTime createdAt;
  final String? referenceNo;
  final String? notes;
  final String? patientName;
  final int? patientFileNo;
  final String? patientPhone;
  final String? receivedByName;
  final String? cancelReason;
  final String? cancelledByName;
  final DateTime? cancelledAt;
  final String? createdByName;

  bool get isCancelled => status == 'cancelled';

  factory Payment.fromJson(Map<String, dynamic> j) => Payment(
    id: j['id'] as String,
    receiptNo: _int(j['receipt_no']),
    patientId: j['patient_id'] as String,
    amount: _int(j['amount']),
    paidOn: Baghdad.parseDate(j['paid_on'] as String),
    method: PaymentMethod.parse(j['method'] as String),
    status: j['status'] as String,
    createdAt: Baghdad.parseInstant(j['created_at'] as String),
    referenceNo: j['reference_no'] as String?,
    notes: j['notes'] as String?,
    patientName: j['patient_name'] as String?,
    patientFileNo: j['file_no'] as int?,
    patientPhone: j['patient_phone'] as String?,
    receivedByName: j['received_by_name'] as String?,
    cancelReason: j['cancel_reason'] as String?,
    cancelledByName: j['cancelled_by_name'] as String?,
    cancelledAt: j['cancelled_at'] == null ? null : Baghdad.parseInstant(j['cancelled_at'] as String),
    createdByName: j['created_by_name'] as String?,
  );
}

class AuditEntry {
  AuditEntry({
    required this.id,
    required this.at,
    required this.action,
    this.actorName,
    this.actorRole,
    this.tableName,
    this.recordId,
    this.summary,
    this.oldData,
    this.newData,
    this.device,
  });

  final int id;
  final DateTime at;
  final String action;
  final String? actorName;
  final String? actorRole;
  final String? tableName;
  final String? recordId;
  final String? summary;
  final Map<String, dynamic>? oldData;
  final Map<String, dynamic>? newData;
  final String? device;

  factory AuditEntry.fromJson(Map<String, dynamic> j) => AuditEntry(
    id: _int(j['id']),
    at: Baghdad.parseInstant(j['at'] as String),
    action: j['action'] as String,
    actorName: j['actor_name'] as String?,
    actorRole: j['actor_role'] as String?,
    tableName: j['table_name'] as String?,
    recordId: j['record_id'] as String?,
    summary: j['summary'] as String?,
    oldData: (j['old_data'] as Map?)?.cast<String, dynamic>(),
    newData: (j['new_data'] as Map?)?.cast<String, dynamic>(),
    device: j['device'] as String?,
  );
}
