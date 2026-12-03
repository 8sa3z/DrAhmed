import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/format.dart';
import '../core/providers.dart';
import '../core/theme.dart';
import '../data/notifications_repo.dart';
import 'common.dart';

/// جرس الإشعارات بشريط العنوان مع عدد غير المقروء
class NotificationBell extends ConsumerWidget {
  const NotificationBell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadCountProvider);
    return IconButton(
      tooltip: unread > 0 ? 'الإشعارات ($unread جديد)' : 'الإشعارات',
      onPressed: () => showNotifications(context),
      icon: Badge(
        isLabelVisible: unread > 0,
        label: Text(unread > 99 ? '99+' : '$unread'),
        backgroundColor: AppColors.danger,
        child: Icon(unread > 0 ? Icons.notifications_active : Icons.notifications_none),
      ),
    );
  }
}

IconData notificationIcon(String kind) => switch (kind) {
  'appointment_new' => Icons.event_available,
  'appointment_cancelled' => Icons.event_busy,
  'payment' => Icons.payments_outlined,
  'low_stock' => Icons.production_quantity_limits,
  'out_of_stock' => Icons.remove_shopping_cart_outlined,
  'daily_summary' => Icons.wb_sunny_outlined,
  _ => Icons.notifications_none,
};

Color notificationColor(String kind) => switch (kind) {
  'appointment_new' => AppColors.info,
  'appointment_cancelled' => AppColors.danger,
  'payment' => AppColors.success,
  'low_stock' => AppColors.warning,
  'out_of_stock' => AppColors.danger,
  'daily_summary' => AppColors.goldDeep,
  _ => AppColors.charcoal,
};

String _ago(DateTime d) {
  final diff = Baghdad.now().difference(d);
  if (diff.inMinutes < 1) return 'الآن';
  if (diff.inMinutes < 60) return 'قبل ${diff.inMinutes} د';
  if (diff.inHours < 24) return 'قبل ${diff.inHours} س';
  return Fmt.relativeDay(d);
}

Future<void> showNotifications(BuildContext context) {
  final wide = MediaQuery.sizeOf(context).width >= 700;
  const content = _NotificationsPanel();
  if (wide) {
    return showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        alignment: AlignmentDirectional.topEnd,
        insetPadding: const EdgeInsets.fromLTRB(16, 64, 16, 16),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420, maxHeight: 620), child: content),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => FractionallySizedBox(heightFactor: 0.85, child: content),
  );
}

class _NotificationsPanel extends ConsumerWidget {
  const _NotificationsPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final list = ref.watch(notificationsProvider);
    final unread = ref.watch(unreadCountProvider);
    Future<void> markAll() async {
      await NotificationsRepo.markRead();
      ref.read(notificationsTickProvider.notifier).bump();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
          child: Row(
            children: [
              Expanded(child: Text('الإشعارات', style: t.textTheme.titleLarge)),
              if (unread > 0)
                TextButton.icon(
                  onPressed: markAll,
                  icon: const Icon(Icons.done_all, size: 18),
                  label: const Text('تعليم الكل كمقروء'),
                ),
            ],
          ),
        ),
        const Divider(),
        Expanded(
          child: list.when(
            loading: () => const LoadingView(),
            error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(notificationsProvider)),
            data: (items) {
              if (items.isEmpty) {
                return const EmptyState(message: 'لا توجد إشعارات', icon: Icons.notifications_none);
              }
              return ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: items.length,
                separatorBuilder: (_, _) => const Divider(height: 1, indent: 72),
                itemBuilder: (context, i) {
                  final n = items[i];
                  final c = notificationColor(n.kind);
                  return Material(
                    color: n.isRead ? Colors.transparent : t.colorScheme.primary.withValues(alpha: 0.06),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: c.withValues(alpha: 0.13),
                        child: Icon(notificationIcon(n.kind), color: c, size: 21),
                      ),
                      title: Text(n.title, style: TextStyle(fontWeight: n.isRead ? FontWeight.w500 : FontWeight.w700)),
                      subtitle: n.body == null ? null : Text(n.body!, maxLines: 2, overflow: TextOverflow.ellipsis),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(_ago(n.createdAt), style: t.textTheme.labelSmall),
                          if (!n.isRead) ...[
                            const SizedBox(height: 6),
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(color: t.colorScheme.primary, shape: BoxShape.circle),
                            ),
                          ],
                        ],
                      ),
                      onTap: () async {
                        if (!n.isRead) {
                          NotificationsRepo.markRead([n.id])
                              .then((_) => ref.read(notificationsTickProvider.notifier).bump(), onError: (_) {});
                        }
                        if (n.link != null && context.mounted) {
                          final router = GoRouter.of(context);
                          Navigator.of(context).pop();
                          router.go(n.link!);
                        }
                      },
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
