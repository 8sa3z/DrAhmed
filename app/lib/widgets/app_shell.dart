import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/providers.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../features/settings/stages_screen.dart';
import 'common.dart';
import 'global_search.dart';
import 'notification_bell.dart';

class NavItem {
  const NavItem(this.path, this.label, this.icon, this.selectedIcon, {this.roles});
  final String path;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Set<StaffRole>? roles; // null = الكل

  bool allowed(StaffRole r) => roles == null || roles!.contains(r);
}

/// أقسام التطبيق — كل قسم يظهر فقط لمن عنده صلاحية عليه.
const navItems = <NavItem>[
  NavItem('/', 'الرئيسية', Icons.space_dashboard_outlined, Icons.space_dashboard),
  NavItem('/patients', 'المرضى', Icons.people_alt_outlined, Icons.people_alt),
  NavItem('/appointments', 'المواعيد', Icons.calendar_month_outlined, Icons.calendar_month),
  NavItem('/payments', 'الدفعات', Icons.receipt_long_outlined, Icons.receipt_long),
  NavItem('/stats', 'الأرقام', Icons.insights_outlined, Icons.insights, roles: {StaffRole.doctor}),
  NavItem('/finance', 'المالية', Icons.account_balance_outlined, Icons.account_balance, roles: {StaffRole.doctor}),
  NavItem('/expenses', 'المصروفات', Icons.receipt_outlined, Icons.receipt, roles: {StaffRole.secretary}),
  NavItem(
    '/inventory',
    'المخزن',
    Icons.inventory_2_outlined,
    Icons.inventory_2,
    roles: {StaffRole.doctor, StaffRole.assistant},
  ),
  NavItem(
    '/reminders',
    'التذكيرات',
    Icons.mark_chat_unread_outlined,
    Icons.mark_chat_unread,
    roles: {StaffRole.doctor, StaffRole.secretary},
  ),
  NavItem('/admin/users', 'الحسابات', Icons.manage_accounts_outlined, Icons.manage_accounts, roles: {StaffRole.doctor}),
  NavItem('/admin/audit', 'سجل النشاط', Icons.history_outlined, Icons.history, roles: {StaffRole.doctor}),
  NavItem('/settings', 'الإعدادات', Icons.settings_outlined, Icons.settings),
];

/// على الموبايل: شريط سفلي بأهم الأقسام + "المزيد". على الشاشات العريضة: قائمة جانبية.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.child, required this.location});
  final Widget child;
  final String location;

  static const _mobilePrimary = ['/', '/patients', '/appointments', '/payments'];
  // المساعد لا يسجل دفعات، فالمخزن أهم له بالشريط السفلي
  static const _mobilePrimaryAssistant = ['/', '/patients', '/appointments', '/inventory'];

  int _indexFor(List<NavItem> items) {
    var best = 0;
    var bestLen = -1;
    for (var i = 0; i < items.length; i++) {
      final p = items[i].path;
      final match = p == '/' ? location == '/' : location.startsWith(p);
      if (match && p.length > bestLen) {
        best = i;
        bestLen = p.length;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(currentProfileProvider);
    final profile = profileAsync.value;
    if (profile == null) {
      return Scaffold(
        body: profileAsync.hasError && !profileAsync.isLoading
            ? ErrorView(error: profileAsync.error!, onRetry: () => ref.invalidate(currentProfileProvider))
            : const LoadingView(),
      );
    }
    // مراحل العلاج من قاعدة البيانات (تحدّث القائمة المشتركة بكل الشاشات)
    ref.watch(stagesProvider);
    final items = navItems.where((n) => n.allowed(profile.role)).toList();
    final wide = MediaQuery.sizeOf(context).width >= 900;

    final shortcuts = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.keyK, control: true): () => openGlobalSearch(context),
      const SingleActivator(LogicalKeyboardKey.slash): () => openGlobalSearch(context),
    };

    if (wide) {
      final idx = _indexFor(items);
      return CallbackShortcuts(
        bindings: shortcuts,
        child: Scaffold(
          body: Row(
            children: [
              _SideNav(items: items, selected: idx, profile: profile),
              const VerticalDivider(width: 1),
              Expanded(child: child),
            ],
          ),
        ),
      );
    }

    final primaryPaths = profile.role == StaffRole.assistant ? _mobilePrimaryAssistant : _mobilePrimary;
    final primary = items.where((n) => primaryPaths.contains(n.path)).toList();
    final idx = _indexFor(items);
    final selectedPath = items[idx].path;
    var bottomIdx = primary.indexWhere((n) => n.path == selectedPath);
    if (bottomIdx < 0) bottomIdx = primary.length; // "المزيد"

    return CallbackShortcuts(
      bindings: shortcuts,
      child: Scaffold(
        body: child,
        bottomNavigationBar: NavigationBar(
          selectedIndex: bottomIdx,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          onDestinationSelected: (i) {
            if (i < primary.length) {
              context.go(primary[i].path);
            } else {
              context.go('/settings');
            }
          },
          destinations: [
            for (final n in primary)
              NavigationDestination(icon: Icon(n.icon), selectedIcon: Icon(n.selectedIcon), label: n.label),
            const NavigationDestination(icon: Icon(Icons.menu), selectedIcon: Icon(Icons.menu_open), label: 'المزيد'),
          ],
        ),
      ),
    );
  }
}

class _SideNav extends StatelessWidget {
  const _SideNav({required this.items, required this.selected, required this.profile});
  final List<NavItem> items;
  final int selected;
  final Profile profile;

  @override
  Widget build(BuildContext context) {
    const ink = Colors.white;
    final muted = Colors.white.withValues(alpha: 0.62);
    // لوحة جانبية بهوية الشعار: فحمي غامق مع لمسات ذهبية
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.charcoal, AppColors.charcoalDeep],
        ),
      ),
      child: SizedBox(
        width: 252,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 22, 16, 14),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: const BoxDecoration(shape: BoxShape.circle, color: AppColors.gold),
                      child: ClipOval(child: Image.asset('assets/images/logo.png', width: 50, height: 50)),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'DR.AHMED',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                              color: ink,
                            ),
                          ),
                          Text('عيادة طب الأسنان', style: TextStyle(fontSize: 12, color: AppColors.goldBright)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                height: 1,
                margin: const EdgeInsets.symmetric(horizontal: 16),
                color: AppColors.gold.withValues(alpha: 0.35),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
                child: Material(
                  color: Colors.white.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => openGlobalSearch(context),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      child: Row(
                        children: [
                          Icon(Icons.search, size: 20, color: muted),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text('بحث عن مريض', style: TextStyle(color: muted)),
                          ),
                          Text('Ctrl+K', style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.38))),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (var i = 0; i < items.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: _NavTile(item: items[i], selected: i == selected),
                      ),
                  ],
                ),
              ),
              Container(
                height: 1,
                margin: const EdgeInsets.symmetric(horizontal: 16),
                color: Colors.white.withValues(alpha: 0.08),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: AppColors.gold.withValues(alpha: 0.18),
                      child: Icon(profile.role.icon, size: 19, color: AppColors.goldBright),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile.fullName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: ink, fontWeight: FontWeight.w600),
                          ),
                          Text(profile.role.label, style: TextStyle(color: muted, fontSize: 12)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({required this.item, required this.selected});
  final NavItem item;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.goldBright : Colors.white.withValues(alpha: 0.78);
    return Material(
      color: selected ? AppColors.gold.withValues(alpha: 0.16) : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        hoverColor: Colors.white.withValues(alpha: 0.05),
        onTap: () => context.go(item.path),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: selected ? Border.all(color: AppColors.gold.withValues(alpha: 0.45)) : null,
          ),
          child: Row(
            children: [
              Icon(selected ? item.selectedIcon : item.icon, color: fg, size: 22),
              const SizedBox(width: 12),
              Text(
                item.label,
                style: TextStyle(color: fg, fontWeight: selected ? FontWeight.w700 : FontWeight.w500, fontSize: 15),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// زر البحث في شريط العنوان (للموبايل)
class SearchAction extends StatelessWidget {
  const SearchAction({super.key});
  @override
  Widget build(BuildContext context) {
    // الجرس بكل الشاشات، وزر البحث على الموبايل فقط (القائمة الجانبية فيها بحث)
    final narrow = MediaQuery.sizeOf(context).width < 900;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (narrow)
          IconButton(
            tooltip: 'بحث عن مريض',
            icon: const Icon(Icons.search),
            onPressed: () => openGlobalSearch(context),
          ),
        const NotificationBell(),
        const SizedBox(width: 4),
      ],
    );
  }
}
