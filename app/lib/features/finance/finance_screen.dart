import 'package:flutter/material.dart';

import '../../widgets/app_shell.dart';
import 'accounts_view.dart';
import 'cashbox_view.dart';
import 'closings_view.dart';
import 'expenses_view.dart';
import 'reports_view.dart';
import 'transfers_view.dart';

/// النظام المالي (الطبيب فقط)
class FinanceScreen extends StatelessWidget {
  const FinanceScreen({super.key, this.initialTab = 0});
  final int initialTab;
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 6,
      initialIndex: initialTab.clamp(0, 5),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('المالية'),
          actions: const [SearchAction()],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.center,
            tabs: [
              Tab(text: 'الصندوق اليومي', icon: Icon(Icons.point_of_sale_outlined)),
              Tab(text: 'المصروفات', icon: Icon(Icons.receipt_outlined)),
              Tab(text: 'التحويلات', icon: Icon(Icons.swap_horiz)),
              Tab(text: 'الحسابات', icon: Icon(Icons.account_balance_wallet_outlined)),
              Tab(text: 'التقارير', icon: Icon(Icons.insights_outlined)),
              Tab(text: 'سجل الإغلاقات', icon: Icon(Icons.lock_clock_outlined)),
            ],
          ),
        ),
        body: const TabBarView(
          children: [CashboxView(), ExpensesView(), TransfersView(), AccountsView(), ReportsView(), ClosingsView()],
        ),
      ),
    );
  }
}

/// مصروفات السكرتارية: تسجيل وعرض مصروفاتها فقط
class SecretaryExpensesScreen extends StatelessWidget {
  const SecretaryExpensesScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('المصروفات'), actions: const [SearchAction()]),
    body: const ExpensesView(),
  );
}
