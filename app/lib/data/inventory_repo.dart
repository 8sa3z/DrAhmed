import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/format.dart';
import '../core/providers.dart';
import '../models/inventory.dart';

final invCategoriesProvider = FutureProvider.autoDispose<List<InvCategory>>((ref) async {
  ref.watch(inventoryTickProvider);
  final rows = await supa
      .from('inventory_categories')
      .select()
      .eq('is_active', true)
      .order('sort_order', ascending: true);
  return rows.map((r) => InvCategory(r['id'] as String, r['name'] as String)).toList();
});

final inventoryProvider = FutureProvider.autoDispose<List<InventoryItem>>((ref) async {
  ref.watch(inventoryTickProvider);
  final rows = await supa
      .from('inventory_overview')
      .select()
      .order('name', ascending: true)
      .order('variant', ascending: true);
  return rows.map(InventoryItem.fromJson).toList();
});

final suppliersProvider = FutureProvider.autoDispose<List<Supplier>>((ref) async {
  ref.watch(inventoryTickProvider);
  final rows = await supa.from('supplier_summary').select().order('name', ascending: true);
  return rows.map(Supplier.fromJson).toList();
});

class MovesQuery {
  const MovesQuery({this.itemId, this.supplierId});
  final String? itemId;
  final String? supplierId;
  @override
  bool operator ==(Object other) => other is MovesQuery && other.itemId == itemId && other.supplierId == supplierId;
  @override
  int get hashCode => Object.hash(itemId, supplierId);
}

final movesProvider = FutureProvider.autoDispose.family<List<StockMove>, MovesQuery>((ref, q) async {
  ref.watch(inventoryTickProvider);
  var f = supa.from('stock_movement_details').select();
  if (q.itemId != null) f = f.eq('item_id', q.itemId!);
  if (q.supplierId != null) f = f.eq('supplier_id', q.supplierId!);
  final rows = await f.order('created_at', ascending: false).limit(300);
  return rows.map(StockMove.fromJson).toList();
});

class InventoryRepo {
  static Future<void> saveItem(String? id, Map<String, dynamic> data) async {
    if (id == null) {
      await supa.from('inventory_items').insert(data);
    } else {
      await supa.from('inventory_items').update(data).eq('id', id);
    }
  }

  static Future<void> saveSupplier(String? id, Map<String, dynamic> data) async {
    if (id == null) {
      await supa.from('suppliers').insert(data);
    } else {
      await supa.from('suppliers').update(data).eq('id', id);
    }
  }

  static Future<void> addCategory(String name) => supa.from('inventory_categories').insert({'name': name.trim()});

  static Future<void> purchase({
    required String supplierId,
    required String currency,
    double? exchangeRate,
    String? invoiceNo,
    required DateTime movedOn,
    String? accountId,
    required List<({String itemId, double quantity, double unitPrice})> lines,
  }) => supa.rpc(
    'stock_purchase',
    params: {
      'p': {
        'supplier_id': supplierId,
        'currency': currency,
        'exchange_rate': exchangeRate,
        'invoice_no': invoiceNo,
        'moved_on': Fmt.dbDate(movedOn),
        'account_id': ?accountId,
        'lines': [
          for (final l in lines) {'item_id': l.itemId, 'quantity': l.quantity, 'unit_price': l.unitPrice},
        ],
      },
    },
  );

  static Future<void> usage(String itemId, double quantity, String? reason, String? patientId) => supa.rpc(
    'stock_usage',
    params: {'p_item_id': itemId, 'p_quantity': quantity, 'p_reason': reason, 'p_patient_id': patientId},
  );

  static Future<void> adjust(String itemId, double newQuantity, String reason) =>
      supa.rpc('stock_adjust', params: {'p_item_id': itemId, 'p_new_quantity': newQuantity, 'p_reason': reason});
}
