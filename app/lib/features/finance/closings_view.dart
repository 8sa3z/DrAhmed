import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/finance_repo.dart';
import '../../widgets/common.dart';

/// سجل كل الإغلاقات السابقة مع الفروقات
class ClosingsView extends ConsumerWidget {
  const ClosingsView({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(closingsProvider);
    return async.when(
      loading: () => const LoadingView(),
      error: (e, _) => ErrorView(error: e),
      data: (list) => list.isEmpty
          ? const EmptyState(message: 'لا توجد إغلاقات بعد', icon: Icons.lock_outline)
          : PageBody(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: Column(
                      children: [
                        for (final c in list) ...[
                          ListTile(
                            leading: Icon(
                              c.isClosed ? Icons.lock : Icons.lock_open,
                              color: c.isClosed ? AppColors.success : AppColors.warning,
                            ),
                            title: Text(Fmt.dateLong(c.date)),
                            subtitle: Text(
                              [
                                if (c.isClosed)
                                  'أغلقه ${c.closedByName ?? ''} ${Fmt.time(c.closedAt)}'
                                else
                                  'أُعيد فتحه: ${c.reopenReason ?? ''} (${c.reopenedByName ?? ''})',
                                ?c.notes,
                              ].join(' · '),
                            ),
                            trailing: c.totalDifference == 0
                                ? const StatusChip(label: 'مطابق', color: AppColors.success, dense: true)
                                : StatusChip(
                                    label:
                                        '${c.totalDifference > 0 ? 'زيادة' : 'عجز'} ${Fmt.number(c.totalDifference.abs())}',
                                    color: c.totalDifference > 0 ? AppColors.info : AppColors.danger,
                                    dense: true,
                                  ),
                          ),
                          const Divider(height: 1),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
