import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/format.dart';
import '../core/image_processing.dart';
import '../core/providers.dart';
import '../models/finance.dart';

const financeBucket = 'finance-docs';

final accountsBasicProvider = FutureProvider.autoDispose<List<AccountBasic>>((ref) async {
  ref.watch(financeTickProvider);
  final rows = await supa.rpc('list_accounts_basic') as List;
  return rows.map((e) => AccountBasic.fromJson(e as Map<String, dynamic>)).toList();
});

final accountRowsProvider = FutureProvider.autoDispose<List<AccountRow>>((ref) async {
  ref.watch(financeTickProvider);
  final rows = await supa.from('accounts').select().order('sort_order', ascending: true).order('name', ascending: true);
  return rows.map(AccountRow.fromJson).toList();
});

final accountBalancesProvider = FutureProvider.autoDispose<List<AccountBalance>>((ref) async {
  ref.watch(financeTickProvider);
  ref.watch(paymentsTickProvider);
  final rows = await supa.rpc('account_balances') as List;
  return rows.map((e) => AccountBalance.fromJson(e as Map<String, dynamic>)).toList();
});

final expenseCategoriesProvider = FutureProvider.autoDispose<List<ExpenseCategory>>((ref) async {
  ref.watch(financeTickProvider);
  final rows = await supa
      .from('expense_categories')
      .select()
      .order('sort_order', ascending: true)
      .order('name', ascending: true);
  return rows.map((r) => ExpenseCategory(r['id'] as String, r['name'] as String, r['is_active'] as bool)).toList();
});

class DateSpan {
  const DateSpan(this.from, this.to);
  final DateTime from;
  final DateTime to;
  @override
  bool operator ==(Object other) => other is DateSpan && other.from == from && other.to == to;
  @override
  int get hashCode => Object.hash(from, to);
}

final expensesProvider = FutureProvider.autoDispose.family<List<Expense>, DateSpan>((ref, span) async {
  ref.watch(financeTickProvider);
  final rows = await supa
      .from('expense_details')
      .select()
      .gte('spent_on', Fmt.dbDate(span.from))
      .lte('spent_on', Fmt.dbDate(span.to))
      .order('spent_on', ascending: false)
      .order('created_at', ascending: false);
  return rows.map(Expense.fromJson).toList();
});

final transfersProvider = FutureProvider.autoDispose.family<List<Transfer>, DateSpan>((ref, span) async {
  ref.watch(financeTickProvider);
  final rows = await supa
      .from('transfer_details')
      .select()
      .gte('transfer_on', Fmt.dbDate(span.from))
      .lte('transfer_on', Fmt.dbDate(span.to))
      .order('transfer_on', ascending: false);
  return rows.map(Transfer.fromJson).toList();
});

final daySummaryProvider = FutureProvider.autoDispose.family<List<DayLine>, DateTime>((ref, date) async {
  ref.watch(financeTickProvider);
  ref.watch(paymentsTickProvider);
  final rows = await supa.rpc('day_summary', params: {'p_date': Fmt.dbDate(date)}) as List;
  return rows.map((e) => DayLine.fromJson(e as Map<String, dynamic>)).toList();
});

final dayClosingProvider = FutureProvider.autoDispose.family<Closing?, DateTime>((ref, date) async {
  ref.watch(financeTickProvider);
  final row = await supa.from('closing_details').select().eq('closing_date', Fmt.dbDate(date)).maybeSingle();
  return row == null ? null : Closing.fromJson(row);
});

final closingsProvider = FutureProvider.autoDispose<List<Closing>>((ref) async {
  ref.watch(financeTickProvider);
  final rows = await supa.from('closing_details').select().order('closing_date', ascending: false).limit(200);
  return rows.map(Closing.fromJson).toList();
});

final financeReportProvider = FutureProvider.autoDispose.family<FinanceReport, DateSpan>((ref, span) async {
  ref.watch(financeTickProvider);
  ref.watch(paymentsTickProvider);
  final r = await supa.rpc('finance_report', params: {'p_from': Fmt.dbDate(span.from), 'p_to': Fmt.dbDate(span.to)});
  return FinanceReport((r as Map).cast<String, dynamic>());
});

final usdRateProvider = Provider.autoDispose<double>((ref) {
  final s = ref.watch(settingsProvider).value;
  final v = s?['finance']?['usd_rate'];
  return v is num ? v.toDouble() : 1310;
});

final expenseReceiptUrlProvider = FutureProvider.autoDispose.family<String, String>(
  (ref, path) => supa.storage.from(financeBucket).createSignedUrl(path, 3600),
);

String _uuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

class FinanceRepo {
  static Future<void> recordExpense({
    required double amount,
    required String accountId,
    required String categoryId,
    required String description,
    required DateTime spentOn,
    double? exchangeRate,
    Uint8List? receiptImage,
  }) async {
    String? path;
    if (receiptImage != null) {
      final p = await ImageProcessing.process(receiptImage);
      path = 'expenses/${_uuid()}.jpg';
      await supa.storage
          .from(financeBucket)
          .uploadBinary(path, p.full, fileOptions: const FileOptions(contentType: 'image/jpeg'));
    }
    await supa.rpc(
      'record_expense',
      params: {
        'p_amount': amount,
        'p_account_id': accountId,
        'p_category_id': categoryId,
        'p_description': description,
        'p_spent_on': Fmt.dbDate(spentOn),
        'p_exchange_rate': exchangeRate,
        'p_receipt_path': path,
      },
    );
  }

  static Future<void> updateExpense(
    String id,
    double amount,
    String categoryId,
    String description,
    DateTime spentOn,
    double? rate,
  ) => supa.rpc(
    'update_expense',
    params: {
      'p_id': id,
      'p_amount': amount,
      'p_category_id': categoryId,
      'p_description': description,
      'p_spent_on': Fmt.dbDate(spentOn),
      'p_exchange_rate': rate,
    },
  );

  static Future<void> cancelExpense(String id, String reason) =>
      supa.rpc('cancel_expense', params: {'p_id': id, 'p_reason': reason});

  static Future<void> createTransfer(String from, String to, double amount, DateTime on, double? rate, String? notes) =>
      supa.rpc(
        'create_transfer',
        params: {
          'p_from': from,
          'p_to': to,
          'p_amount_from': amount,
          'p_transfer_on': Fmt.dbDate(on),
          'p_exchange_rate': rate,
          'p_notes': notes,
        },
      );

  static Future<void> cancelTransfer(String id, String reason) =>
      supa.rpc('cancel_transfer', params: {'p_id': id, 'p_reason': reason});

  static Future<void> closeDay(DateTime date, List<Map<String, dynamic>> lines, String? notes) =>
      supa.rpc('close_day', params: {'p_date': Fmt.dbDate(date), 'p_lines': lines, 'p_notes': notes});

  static Future<void> reopenDay(DateTime date, String reason) =>
      supa.rpc('reopen_day', params: {'p_date': Fmt.dbDate(date), 'p_reason': reason});

  static Future<void> saveAccount({
    String? id,
    required String name,
    required String kind,
    required String currency,
    required double openingBalance,
    required DateTime openingDate,
  }) async {
    final data = {
      'name': name.trim(),
      'kind': kind,
      'currency': currency,
      'opening_balance': openingBalance,
      'opening_date': Fmt.dbDate(openingDate),
    };
    if (id == null) {
      await supa.from('accounts').insert(data);
    } else {
      await supa.from('accounts').update(data).eq('id', id);
    }
  }

  static Future<void> setAccountActive(String id, bool active) =>
      supa.from('accounts').update({'is_active': active}).eq('id', id);

  static Future<void> addCategory(String name) => supa.from('expense_categories').insert({'name': name.trim()});
  static Future<void> renameCategory(String id, String name) =>
      supa.from('expense_categories').update({'name': name.trim()}).eq('id', id);
  static Future<void> setCategoryActive(String id, bool v) =>
      supa.from('expense_categories').update({'is_active': v}).eq('id', id);
}
