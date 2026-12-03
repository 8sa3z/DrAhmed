import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../data/repositories.dart';
import '../../models/models.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/common.dart';

/// إدارة حسابات الكادر — للطبيب فقط
class UsersScreen extends ConsumerWidget {
  const UsersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentProfileProvider).value!;
    final async = ref.watch(staffProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('حسابات الكادر'), actions: const [SearchAction()]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showDialog(context: context, builder: (_) => const _UserDialog()),
        icon: const Icon(Icons.person_add_alt),
        label: const Text('حساب جديد'),
      ),
      body: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(staffProvider)),
        data: (list) => PageBody(
          maxWidth: 900,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              Text(
                'كل موظف له حساب مستقل. إيقاف الحساب يُخرجه فوراً من كل الأجهزة.',
                style: TextStyle(color: Theme.of(context).colorScheme.outline),
              ),
              const SizedBox(height: 12),
              for (final u in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: (u.isActive ? AppColors.goldDeep : Colors.grey).withValues(alpha: 0.14),
                        child: Icon(u.role.icon, color: u.isActive ? AppColors.goldDeep : Colors.grey),
                      ),
                      title: Row(
                        children: [
                          Flexible(child: Text(u.fullName, overflow: TextOverflow.ellipsis)),
                          const SizedBox(width: 8),
                          StatusChip(label: u.role.label, color: AppColors.info, dense: true),
                          if (!u.isActive) ...[
                            const SizedBox(width: 6),
                            const StatusChip(label: 'موقوف', color: AppColors.danger, dense: true),
                          ],
                          if (u.id == me.id) ...[
                            const SizedBox(width: 6),
                            const StatusChip(label: 'أنت', color: AppColors.success, dense: true),
                          ],
                        ],
                      ),
                      subtitle: Text(
                        [
                          u.email,
                          if (u.phone != null) u.phone!,
                          if (u.createdAt != null) 'أُضيف ${Fmt.date(u.createdAt!)}',
                        ].join(' · '),
                      ),
                      trailing: PopupMenuButton<String>(
                        onSelected: (v) async {
                          switch (v) {
                            case 'edit':
                              await showDialog(
                                context: context,
                                builder: (_) => _UserDialog(existing: u),
                              );
                            case 'password':
                              await _resetPassword(context, u);
                            case 'toggle':
                              final ok = await confirmDialog(
                                context,
                                u.isActive ? 'إيقاف الحساب' : 'تفعيل الحساب',
                                u.isActive
                                    ? 'سيتم إخراج ${u.fullName} فوراً من كل الأجهزة ولن يتمكن من الدخول.'
                                    : 'سيتمكن ${u.fullName} من الدخول مجدداً.',
                                danger: u.isActive,
                                confirm: u.isActive ? 'إيقاف' : 'تفعيل',
                              );
                              if (ok && context.mounted) {
                                await runAction(
                                  context,
                                  () => AdminRepo.setActive(u.id, !u.isActive),
                                  success: u.isActive ? 'تم إيقاف الحساب' : 'تم تفعيل الحساب',
                                );
                                ref.invalidate(staffProvider);
                              }
                          }
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(value: 'edit', child: Text('تعديل الاسم والدور')),
                          const PopupMenuItem(value: 'password', child: Text('تعيين كلمة سر جديدة')),
                          if (u.id != me.id)
                            PopupMenuItem(value: 'toggle', child: Text(u.isActive ? 'إيقاف الحساب' : 'تفعيل الحساب')),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _resetPassword(BuildContext context, Profile u) async {
    final ctrl = TextEditingController();
    final key = GlobalKey<FormState>();
    final pw = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('كلمة سر جديدة — ${u.fullName}'),
        content: Form(
          key: key,
          child: TextFormField(
            controller: ctrl,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(labelText: 'كلمة السر (8 أحرف على الأقل)'),
            validator: (v) => (v ?? '').length < 8 ? 'قصيرة جداً' : null,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () => key.currentState!.validate() ? Navigator.pop(c, ctrl.text) : null,
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (pw != null && context.mounted) {
      await runAction(context, () => AdminRepo.resetPassword(u.id, pw), success: 'تم تغيير كلمة السر');
    }
  }
}

class _UserDialog extends ConsumerStatefulWidget {
  const _UserDialog({this.existing});
  final Profile? existing;
  @override
  ConsumerState<_UserDialog> createState() => _UserDialogState();
}

class _UserDialogState extends ConsumerState<_UserDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.fullName);
  late final _email = TextEditingController(text: widget.existing?.email);
  late final _phone = TextEditingController(text: widget.existing?.phone);
  final _password = TextEditingController();
  late StaffRole _role = widget.existing?.role ?? StaffRole.secretary;
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.existing == null) {
        await AdminRepo.createUser(
          email: _email.text.trim(),
          password: _password.text,
          fullName: _name.text.trim(),
          role: _role,
          phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
        );
      } else {
        await AdminRepo.updateUser(
          widget.existing!.id,
          _name.text.trim(),
          _role,
          _phone.text.trim().isEmpty ? null : _phone.text.trim(),
        );
      }
      ref.invalidate(staffProvider);
      if (mounted) {
        Navigator.pop(context);
        showSnack(context, widget.existing == null ? 'تم إنشاء الحساب' : 'تم حفظ التعديلات');
      }
    } catch (e) {
      setState(
        () => _error = e is Exception && e.toString().startsWith('Exception: ')
            ? e.toString().substring(11)
            : friendlyError(e),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.existing == null;
    final isMe = widget.existing?.id == ref.read(currentProfileProvider).value?.id;
    return AlertDialog(
      title: Text(isNew ? 'حساب موظف جديد' : 'تعديل الحساب'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'الاسم الكامل'),
                  validator: (v) => (v ?? '').trim().length < 3 ? 'مطلوب' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _email,
                  enabled: isNew,
                  textDirection: TextDirection.ltr,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'البريد الإلكتروني (للدخول)'),
                  validator: (v) => (v ?? '').contains('@') ? null : 'بريد غير صالح',
                ),
                if (isNew) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _password,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(labelText: 'كلمة السر الأولية (8 أحرف على الأقل)'),
                    validator: (v) => (v ?? '').length < 8 ? 'قصيرة جداً' : null,
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: _phone,
                  textDirection: TextDirection.ltr,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'الهاتف (اختياري)'),
                ),
                const SizedBox(height: 14),
                Text('الدور', style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: 6),
                SegmentedButton<StaffRole>(
                  segments: [
                    for (final r in StaffRole.values) ButtonSegment(value: r, label: Text(r.label), icon: Icon(r.icon)),
                  ],
                  selected: {_role},
                  onSelectionChanged: isMe ? null : (s) => setState(() => _role = s.first),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.w600),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'جارٍ الحفظ…' : 'حفظ')),
      ],
    );
  }
}
