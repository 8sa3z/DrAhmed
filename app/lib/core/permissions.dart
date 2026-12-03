import '../models/models.dart';

/// صلاحيات الواجهة — مطابقة لجدول الصلاحيات. الحماية الفعلية تُفرض من RLS بقاعدة البيانات.
extension Permissions on Profile {
  bool get canEditPatients => role == StaffRole.doctor || role == StaffRole.secretary;
  bool get canManageAppointments => canEditPatients;
  bool get canRecordPayments => canEditPatients;

  /// السكرتارية تُنشئ خطة الدفع، وتعديلها بعد الإنشاء للطبيب فقط
  /// خطة الدفع (الكلفة الكلية والأقساط) للطبيب فقط
  bool get canCreatePaymentPlan => isDoctor;
  bool get canEditPaymentPlan => isDoctor;
  bool get canEditClinical => isDoctor || isAssistant;
  bool get canCancelPayments => isDoctor;
  bool get canDeletePatients => isDoctor;
  bool get canViewFinancialTotals => isDoctor || isSecretary;
  bool get canManageUsers => isDoctor;
  bool get canViewAudit => isDoctor;
  bool get canEditSettings => isDoctor;
  bool get canSendWhatsApp => canEditPatients;
}
