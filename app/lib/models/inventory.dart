import '../core/format.dart';

double _d(dynamic v) => v == null ? 0 : (v is num ? v.toDouble() : double.parse(v.toString()));

String qty(double v) => v == v.roundToDouble() ? Fmt.number(v) : v.toStringAsFixed(2);

class InvCategory {
  InvCategory(this.id, this.name);
  final String id;
  final String name;
}

class Supplier {
  Supplier({
    required this.id,
    required this.name,
    required this.isActive,
    this.phone,
    this.address,
    this.notes,
    this.totalPurchasesIqd = 0,
    this.purchasesCount = 0,
    this.itemsCount = 0,
    this.lastPurchaseOn,
  });
  final String id;
  final String name;
  final bool isActive;
  final String? phone;
  final String? address;
  final String? notes;
  final int totalPurchasesIqd;
  final int purchasesCount;
  final int itemsCount;
  final DateTime? lastPurchaseOn;
  factory Supplier.fromJson(Map<String, dynamic> j) => Supplier(
    id: j['id'] as String,
    name: j['name'] as String,
    isActive: j['is_active'] as bool,
    phone: j['phone'] as String?,
    address: j['address'] as String?,
    notes: j['notes'] as String?,
    totalPurchasesIqd: (j['total_purchases_iqd'] as num?)?.toInt() ?? 0,
    purchasesCount: (j['purchases_count'] as num?)?.toInt() ?? 0,
    itemsCount: (j['items_count'] as num?)?.toInt() ?? 0,
    lastPurchaseOn: j['last_purchase_on'] == null ? null : Baghdad.parseDate(j['last_purchase_on'] as String),
  );
}

class InventoryItem {
  InventoryItem({
    required this.id,
    required this.name,
    required this.categoryId,
    required this.categoryName,
    required this.unit,
    required this.quantity,
    required this.minQuantity,
    required this.isActive,
    required this.isLow,
    this.variant,
    this.brand,
    this.supplierId,
    this.supplierName,
    this.supplierPhone,
    this.lastUnitPrice,
    this.lastPriceCurrency,
    this.notes,
  });
  final String id;
  final String name;
  final String categoryId;
  final String categoryName;
  final String unit;
  final double quantity;
  final double minQuantity;
  final bool isActive;
  final bool isLow;
  final String? variant;
  final String? brand;
  final String? supplierId;
  final String? supplierName;
  final String? supplierPhone;
  final double? lastUnitPrice;
  final String? lastPriceCurrency;
  final String? notes;

  String get fullName => variant == null || variant!.isEmpty ? name : '$name — $variant';

  factory InventoryItem.fromJson(Map<String, dynamic> j) => InventoryItem(
    id: j['id'] as String,
    name: j['name'] as String,
    categoryId: j['category_id'] as String,
    categoryName: j['category_name'] as String,
    unit: j['unit'] as String,
    quantity: _d(j['quantity']),
    minQuantity: _d(j['min_quantity']),
    isActive: j['is_active'] as bool,
    isLow: (j['is_low'] as bool?) ?? false,
    variant: j['variant'] as String?,
    brand: j['brand'] as String?,
    supplierId: j['default_supplier_id'] as String?,
    supplierName: j['supplier_name'] as String?,
    supplierPhone: j['supplier_phone'] as String?,
    lastUnitPrice: j['last_unit_price'] == null ? null : _d(j['last_unit_price']),
    lastPriceCurrency: j['last_price_currency'] as String?,
    notes: j['notes'] as String?,
  );
}

enum MoveKind {
  purchase('إدخال (شراء)'),
  usage('إخراج (استخدام)'),
  adjustment('تسوية جرد');

  const MoveKind(this.label);
  final String label;
}

class StockMove {
  StockMove({
    required this.id,
    required this.itemId,
    required this.itemName,
    required this.kind,
    required this.quantity,
    required this.balanceAfter,
    required this.movedOn,
    required this.createdAt,
    this.itemVariant,
    this.itemUnit,
    this.unitPrice,
    this.currency,
    this.exchangeRate,
    this.supplierName,
    this.invoiceNo,
    this.patientName,
    this.reason,
    this.createdByName,
  });
  final String id;
  final String itemId;
  final String itemName;
  final MoveKind kind;
  final double quantity;
  final double balanceAfter;
  final DateTime movedOn;
  final DateTime createdAt;
  final String? itemVariant;
  final String? itemUnit;
  final double? unitPrice;
  final String? currency;
  final double? exchangeRate;
  final String? supplierName;
  final String? invoiceNo;
  final String? patientName;
  final String? reason;
  final String? createdByName;
  factory StockMove.fromJson(Map<String, dynamic> j) => StockMove(
    id: j['id'] as String,
    itemId: j['item_id'] as String,
    itemName: j['item_name'] as String,
    kind: MoveKind.values.byName(j['kind'] as String),
    quantity: _d(j['quantity']),
    balanceAfter: _d(j['balance_after']),
    movedOn: Baghdad.parseDate(j['moved_on'] as String),
    createdAt: Baghdad.parseInstant(j['created_at'] as String),
    itemVariant: j['item_variant'] as String?,
    itemUnit: j['item_unit'] as String?,
    unitPrice: j['unit_price'] == null ? null : _d(j['unit_price']),
    currency: j['currency'] as String?,
    exchangeRate: j['exchange_rate'] == null ? null : _d(j['exchange_rate']),
    supplierName: j['supplier_name'] as String?,
    invoiceNo: j['invoice_no'] as String?,
    patientName: j['patient_name'] as String?,
    reason: j['reason'] as String?,
    createdByName: j['created_by_name'] as String?,
  );
}
