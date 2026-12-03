import '../core/format.dart';
import 'enums.dart';

double _d(dynamic v) => v == null ? 0 : (v is num ? v.toDouble() : double.parse(v.toString()));

/// عرض مبلغ حسب العملة
String money(num v, String currency) => currency == 'USD' ? Fmt.usd(v) : Fmt.iqd(v);

String accountKindLabel(String k) => switch (k) {
  'cash_iqd' => 'صندوق نقدي (دينار)',
  'cash_usd' => 'صندوق نقدي (دولار)',
  'zaincash' => 'زين كاش',
  'card' => 'كي كارد / ماستر',
  'bank' => 'حساب بنكي',
  _ => 'أخرى',
};

class AccountBasic {
  AccountBasic(this.id, this.name, this.currency, this.kind);
  final String id;
  final String name;
  final String currency;
  final String kind;
  factory AccountBasic.fromJson(Map<String, dynamic> j) =>
      AccountBasic(j['id'] as String, j['name'] as String, j['currency'] as String, j['kind'] as String);
  bool get isCash => kind == 'cash_iqd' || kind == 'cash_usd';
}

class AccountBalance {
  AccountBalance({
    required this.id,
    required this.name,
    required this.kind,
    required this.currency,
    required this.isActive,
    required this.balance,
    required this.balanceIqd,
  });
  final String id;
  final String name;
  final String kind;
  final String currency;
  final bool isActive;
  final double balance;
  final double balanceIqd;
  factory AccountBalance.fromJson(Map<String, dynamic> j) => AccountBalance(
    id: j['account_id'] as String,
    name: j['account_name'] as String,
    kind: j['kind'] as String,
    currency: j['currency'] as String,
    isActive: j['is_active'] as bool,
    balance: _d(j['balance']),
    balanceIqd: _d(j['balance_iqd_estimate']),
  );
}

class AccountRow {
  AccountRow({
    required this.id,
    required this.name,
    required this.kind,
    required this.currency,
    required this.isActive,
    required this.openingBalance,
    required this.openingDate,
    this.defaultForMethod,
  });
  final String id;
  final String name;
  final String kind;
  final String currency;
  final bool isActive;
  final double openingBalance;
  final DateTime openingDate;
  final String? defaultForMethod;
  factory AccountRow.fromJson(Map<String, dynamic> j) => AccountRow(
    id: j['id'] as String,
    name: j['name'] as String,
    kind: j['kind'] as String,
    currency: j['currency'] as String,
    isActive: j['is_active'] as bool,
    openingBalance: _d(j['opening_balance']),
    openingDate: Baghdad.parseDate(j['opening_date'] as String),
    defaultForMethod: j['default_for_method'] as String?,
  );
}

class ExpenseCategory {
  ExpenseCategory(this.id, this.name, this.isActive);
  final String id;
  final String name;
  final bool isActive;
}

class Expense {
  Expense({
    required this.id,
    required this.amount,
    required this.currency,
    required this.amountIqd,
    required this.categoryId,
    required this.categoryName,
    required this.description,
    required this.accountId,
    required this.accountName,
    required this.spentOn,
    required this.status,
    required this.source,
    required this.createdAt,
    this.exchangeRate,
    this.receiptPath,
    this.createdByName,
    this.createdByRole,
    this.cancelReason,
    this.cancelledByName,
  });
  final String id;
  final double amount;
  final String currency;
  final int amountIqd;
  final String categoryId;
  final String categoryName;
  final String description;
  final String accountId;
  final String? accountName;
  final DateTime spentOn;
  final String status;
  final String source;
  final DateTime createdAt;
  final double? exchangeRate;
  final String? receiptPath;
  final String? createdByName;
  final StaffRole? createdByRole;
  final String? cancelReason;
  final String? cancelledByName;
  bool get isCancelled => status == 'cancelled';

  factory Expense.fromJson(Map<String, dynamic> j) => Expense(
    id: j['id'] as String,
    amount: _d(j['amount']),
    currency: j['currency'] as String,
    amountIqd: (j['amount_iqd'] as num).toInt(),
    categoryId: j['category_id'] as String,
    categoryName: j['category_name'] as String,
    description: j['description'] as String,
    accountId: j['account_id'] as String,
    accountName: j['account_name'] as String?,
    spentOn: Baghdad.parseDate(j['spent_on'] as String),
    status: j['status'] as String,
    source: j['source'] as String,
    createdAt: Baghdad.parseInstant(j['created_at'] as String),
    exchangeRate: j['exchange_rate'] == null ? null : _d(j['exchange_rate']),
    receiptPath: j['receipt_path'] as String?,
    createdByName: j['created_by_name'] as String?,
    createdByRole: j['created_by_role'] == null ? null : StaffRole.parse(j['created_by_role'] as String),
    cancelReason: j['cancel_reason'] as String?,
    cancelledByName: j['cancelled_by_name'] as String?,
  );
}

class Transfer {
  Transfer({
    required this.id,
    required this.fromName,
    required this.toName,
    required this.fromCurrency,
    required this.toCurrency,
    required this.amountFrom,
    required this.amountTo,
    required this.transferOn,
    required this.status,
    this.exchangeRate,
    this.notes,
    this.createdByName,
    this.cancelReason,
  });
  final String id;
  final String fromName;
  final String toName;
  final String fromCurrency;
  final String toCurrency;
  final double amountFrom;
  final double amountTo;
  final DateTime transferOn;
  final String status;
  final double? exchangeRate;
  final String? notes;
  final String? createdByName;
  final String? cancelReason;
  bool get isCancelled => status == 'cancelled';
  factory Transfer.fromJson(Map<String, dynamic> j) => Transfer(
    id: j['id'] as String,
    fromName: j['from_name'] as String,
    toName: j['to_name'] as String,
    fromCurrency: j['from_currency'] as String,
    toCurrency: j['to_currency'] as String,
    amountFrom: _d(j['amount_from']),
    amountTo: _d(j['amount_to']),
    transferOn: Baghdad.parseDate(j['transfer_on'] as String),
    status: j['status'] as String,
    exchangeRate: j['exchange_rate'] == null ? null : _d(j['exchange_rate']),
    notes: j['notes'] as String?,
    createdByName: j['created_by_name'] as String?,
    cancelReason: j['cancel_reason'] as String?,
  );
}

class DayLine {
  DayLine({
    required this.accountId,
    required this.accountName,
    required this.kind,
    required this.currency,
    required this.opening,
    required this.receipts,
    required this.expenses,
    required this.transfersIn,
    required this.transfersOut,
    required this.expected,
    this.actual,
    this.difference,
    this.reason,
  });
  final String accountId;
  final String accountName;
  final String kind;
  final String currency;
  final double opening;
  final double receipts;
  final double expenses;
  final double transfersIn;
  final double transfersOut;
  final double expected;
  final double? actual;
  final double? difference;
  final String? reason;
  bool get isCash => kind == 'cash_iqd' || kind == 'cash_usd';
  factory DayLine.fromJson(Map<String, dynamic> j) => DayLine(
    accountId: j['account_id'] as String,
    accountName: j['account_name'] as String,
    kind: j['kind'] as String,
    currency: j['currency'] as String,
    opening: _d(j['opening']),
    receipts: _d(j['receipts']),
    expenses: _d(j['expenses']),
    transfersIn: _d(j['transfers_in']),
    transfersOut: _d(j['transfers_out']),
    expected: _d(j['expected']),
    actual: j['closing_actual'] == null ? null : _d(j['closing_actual']),
    difference: j['closing_difference'] == null ? null : _d(j['closing_difference']),
    reason: j['closing_reason'] as String?,
  );
}

class Closing {
  Closing({
    required this.id,
    required this.date,
    required this.status,
    required this.closedAt,
    this.closedByName,
    this.totalDifference = 0,
    this.accountsWithDifference = 0,
    this.reopenReason,
    this.reopenedByName,
    this.notes,
  });
  final String id;
  final DateTime date;
  final String status;
  final DateTime closedAt;
  final String? closedByName;
  final double totalDifference;
  final int accountsWithDifference;
  final String? reopenReason;
  final String? reopenedByName;
  final String? notes;
  bool get isClosed => status == 'closed';
  factory Closing.fromJson(Map<String, dynamic> j) => Closing(
    id: j['id'] as String,
    date: Baghdad.parseDate(j['closing_date'] as String),
    status: j['status'] as String,
    closedAt: Baghdad.parseInstant(j['closed_at'] as String),
    closedByName: j['closed_by_name'] as String?,
    totalDifference: _d(j['total_difference']),
    accountsWithDifference: (j['accounts_with_difference'] as num?)?.toInt() ?? 0,
    reopenReason: j['reopen_reason'] as String?,
    reopenedByName: j['reopened_by_name'] as String?,
    notes: j['notes'] as String?,
  );
}

class FinanceReport {
  FinanceReport(this.raw);
  final Map<String, dynamic> raw;
  double get receipts => _d(raw['receipts']);
  double get expenses => _d(raw['expenses']);
  double get net => receipts - expenses;
  int get receiptsCount => (raw['receipts_count'] as num).toInt();
  int get expensesCount => (raw['expenses_count'] as num).toInt();
  double get debtsTotal => _d(raw['debts_total']);
  double get overdueTotal => _d(raw['overdue_total']);
  int get overduePatients => (raw['overdue_patients'] as num).toInt();
  double get closingDifferences => _d(raw['closing_differences']);
  List<(String, double)> get byCategory => [
    for (final e in (raw['by_category'] as List)) (e['name'] as String, _d(e['total'])),
  ];
  List<(PaymentMethod, double, int)> get byMethod => [
    for (final e in (raw['by_method'] as List))
      (PaymentMethod.parse(e['method'] as String), _d(e['total']), (e['count'] as num).toInt()),
  ];
  List<({String month, double receipts, double expenses, double prevYear})> get monthly => [
    for (final e in (raw['monthly'] as List))
      (
        month: e['month'] as String,
        receipts: _d(e['receipts']),
        expenses: _d(e['expenses']),
        prevYear: _d(e['receipts_prev_year']),
      ),
  ];
}
