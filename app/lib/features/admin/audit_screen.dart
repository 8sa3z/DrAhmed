import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../data/repositories.dart';
import '../../models/models.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/common.dart';

const _tableLabels = {
  'patients': 'المرضى',
  'appointments': 'المواعيد',
  'payments': 'الدفعات',
  'payment_plans': 'خطط الدفع',
  'profiles': 'الحسابات',
  'app_settings': 'الإعدادات',
  'accounts': 'الحسابات المالية',
};

const _actionLabels = {
  'insert': ('إضافة', Icons.add_circle_outline, AppColors.success),
  'update': ('تعديل', Icons.edit_outlined, AppColors.info),
  'delete': ('حذف', Icons.delete_outline, AppColors.danger),
  'login': ('تسجيل دخول', Icons.login, AppColors.goldDeep),
  'logout': ('تسجيل خروج', Icons.logout, Colors.grey),
  'auto_logout': ('خروج تلقائي', Icons.timer_off_outlined, Colors.grey),
  'print_receipt': ('طباعة وصل', Icons.print_outlined, AppColors.goldDeep),
  'share_receipt': ('مشاركة وصل', Icons.share_outlined, AppColors.goldDeep),
  'reset_password': ('تغيير كلمة سر', Icons.key_outlined, AppColors.warning),
  'create_user': ('إنشاء حساب', Icons.person_add_alt, AppColors.success),
};

const _fieldLabels = {
  'full_name': 'الاسم',
  'phone': 'الهاتف',
  'guardian_phone': 'ولي الأمر',
  'birth_year': 'سنة الميلاد',
  'gender': 'الجنس',
  'address': 'العنوان',
  'medical_notes': 'ملاحظات طبية',
  'appliance_type': 'نوع التقويم',
  'jaw': 'الفك',
  'stage': 'المرحلة',
  'expected_duration_months': 'المدة المتوقعة',
  'treatment_start_date': 'تاريخ البدء',
  'is_archived': 'مؤرشف',
  'starts_at': 'بداية الموعد',
  'ends_at': 'نهاية الموعد',
  'type': 'النوع',
  'status': 'الحالة',
  'notes': 'ملاحظات',
  'cancel_reason': 'سبب الإلغاء',
  'amount': 'المبلغ',
  'paid_on': 'تاريخ الدفع',
  'method': 'طريقة الدفع',
  'reference_no': 'رقم الحوالة',
  'receipt_no': 'رقم الوصل',
  'total_cost': 'الكلفة الكلية',
  'down_payment': 'الدفعة الأولى',
  'installments_count': 'عدد الأقساط',
  'installment_amount': 'مبلغ القسط',
  'role': 'الدور',
  'is_active': 'فعال',
  'value': 'القيمة',
  'email': 'البريد',
};

const _hiddenFields = {
  'id',
  'created_at',
  'updated_at',
  'created_by',
  'patient_id',
  'account_id',
  'received_by',
  'cancelled_by',
  'plan_id',
};

class AuditScreen extends ConsumerStatefulWidget {
  const AuditScreen({super.key});
  @override
  ConsumerState<AuditScreen> createState() => _AuditScreenState();
}

class _AuditScreenState extends ConsumerState<AuditScreen> {
  String? _table;
  String? _actor;
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final q = AuditQuery(table: _table, actorId: _actor, page: _page);
    final async = ref.watch(auditProvider(q));
    final staff = ref.watch(staffProvider).value ?? [];
    return Scaffold(
      appBar: AppBar(
        title: const Text('سجل النشاط'),
        actions: [
          const SearchAction(),
          IconButton(
            tooltip: 'تحديث',
            onPressed: () => ref.invalidate(auditProvider(q)),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: PageBody(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      initialValue: _table,
                      decoration: const InputDecoration(labelText: 'القسم', isDense: true),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('الكل')),
                        for (final e in _tableLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                      ],
                      onChanged: (v) => setState(() {
                        _table = v;
                        _page = 0;
                      }),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      initialValue: _actor,
                      decoration: const InputDecoration(labelText: 'الموظف', isDense: true),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('الكل')),
                        for (final s in staff)
                          DropdownMenuItem(
                            value: s.id,
                            child: Text(s.fullName, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (v) => setState(() {
                        _actor = v;
                        _page = 0;
                      }),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Icon(Icons.lock_outline, size: 14, color: Theme.of(context).colorScheme.outline),
                  const SizedBox(width: 4),
                  Text(
                    'السجل محمي ولا يمكن تعديله أو حذفه من أي أحد',
                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.outline),
                  ),
                ],
              ),
            ),
            Expanded(
              child: async.when(
                loading: () => const LoadingView(),
                error: (e, _) => ErrorView(error: e),
                data: (list) => list.isEmpty
                    ? const EmptyState(message: 'لا توجد عمليات', icon: Icons.history)
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                        itemCount: list.length + 1,
                        itemBuilder: (_, i) {
                          if (i == list.length) {
                            return Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                TextButton.icon(
                                  onPressed: _page == 0 ? null : () => setState(() => _page--),
                                  icon: const Icon(Icons.chevron_right),
                                  label: const Text('الأحدث'),
                                ),
                                Text('صفحة ${_page + 1}'),
                                TextButton.icon(
                                  onPressed: list.length < auditPageSize ? null : () => setState(() => _page++),
                                  icon: const Icon(Icons.chevron_left),
                                  label: const Text('الأقدم'),
                                ),
                              ],
                            );
                          }
                          return _AuditTile(entry: list[i]);
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AuditTile extends StatelessWidget {
  const _AuditTile({required this.entry});
  final AuditEntry entry;

  String _fmt(dynamic v, String key) {
    if (v == null) return '—';
    if (v is bool) return v ? 'نعم' : 'لا';
    if (v is num && (key.contains('amount') || key.contains('cost') || key == 'down_payment')) return Fmt.iqd(v);
    if (v is String && RegExp(r'^\d{4}-\d{2}-\d{2}T').hasMatch(v)) return Fmt.dateTime(Baghdad.parseInstant(v));
    if (v is Map || v is List) return jsonEncode(v);
    return v.toString();
  }

  String _describe() {
    final n = entry.newData ?? entry.oldData ?? {};
    final name = n['full_name'] ?? (n['receipt_no'] != null ? 'وصل ${n['receipt_no']}' : null);
    final parts = [
      if (entry.tableName != null) _tableLabels[entry.tableName] ?? entry.tableName!,
      ?name?.toString(),
      ?entry.summary,
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final a = _actionLabels[entry.action] ?? (entry.action, Icons.circle_outlined, Colors.grey);
    final keys = <String>{
      ...?entry.oldData?.keys,
      ...?entry.newData?.keys,
    }.where((k) => !_hiddenFields.contains(k)).toList();
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        shape: const Border(),
        leading: Icon(a.$2, color: a.$3),
        title: Text(
          '${a.$1} — ${_describe()}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: t.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          '${entry.actorName ?? 'النظام'}${entry.actorRole != null ? ' (${StaffRole.parse(entry.actorRole!).label})' : ''} · ${Fmt.dateTime(entry.at)}',
          style: t.textTheme.bodySmall,
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (entry.device != null) Text('الجهاز: ${entry.device}', style: t.textTheme.bodySmall),
          const SizedBox(height: 6),
          if (keys.isNotEmpty)
            Table(
              columnWidths: const {0: FlexColumnWidth(1.2), 1: FlexColumnWidth(2), 2: FlexColumnWidth(2)},
              border: TableBorder.all(color: t.dividerColor),
              children: [
                TableRow(
                  decoration: BoxDecoration(color: t.colorScheme.surfaceContainerHighest),
                  children: const [
                    Padding(
                      padding: EdgeInsets.all(6),
                      child: Text('الحقل', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    Padding(
                      padding: EdgeInsets.all(6),
                      child: Text('قبل', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    Padding(
                      padding: EdgeInsets.all(6),
                      child: Text('بعد', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
                for (final k in keys)
                  TableRow(
                    children: [
                      Padding(padding: const EdgeInsets.all(6), child: Text(_fieldLabels[k] ?? k)),
                      Padding(padding: const EdgeInsets.all(6), child: Text(_fmt(entry.oldData?[k], k))),
                      Padding(padding: const EdgeInsets.all(6), child: Text(_fmt(entry.newData?[k], k))),
                    ],
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
