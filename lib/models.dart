// Modelos usados pelo coletor. Espelham as respostas de
// /api/inventories e /api/products-mobile do ERP.

String _str(dynamic v) => v == null ? '' : v.toString();

double _num(dynamic v) {
  if (v is num) return v.toDouble();
  return double.tryParse(_str(v).replaceAll(',', '.')) ?? 0;
}

String formatQty(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  return v.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');
}

class Inventory {
  final String id;
  final String code;
  final String description;
  final String status;
  final String? referenceDate;
  final int? itemsCount;

  Inventory({
    required this.id,
    required this.code,
    required this.description,
    required this.status,
    this.referenceDate,
    this.itemsCount,
  });

  factory Inventory.fromJson(Map<String, dynamic> j) {
    final id = _str(j['inventory_id'] ?? j['id']);
    final ref = _str(j['reference_date'] ?? j['created_at']);
    final count = j['items_count'] ?? j['total_items'] ?? j['itens'];
    return Inventory(
      id: id,
      code: _str(j['code']).isEmpty ? 'Inventário $id' : _str(j['code']),
      description: _str(j['description']),
      status: _str(j['status']),
      referenceDate: ref.isEmpty ? null : ref,
      itemsCount: count == null ? null : int.tryParse(count.toString()),
    );
  }

  String get label => description.isEmpty ? code : '$code — $description';
}

class InventoryItem {
  final String productCode;
  final String description;
  final double countedQty;
  final String unit;
  final String location;
  final String lot;
  final String notes;
  final String? countedAt;
  final double? systemQty;
  final double? differenceQty;

  InventoryItem({
    required this.productCode,
    required this.description,
    required this.countedQty,
    required this.unit,
    required this.location,
    required this.lot,
    required this.notes,
    required this.countedAt,
    this.systemQty,
    this.differenceQty,
  });

  factory InventoryItem.fromJson(Map<String, dynamic> j) {
    final at = _str(j['updated_at'] ?? j['counted_at'] ?? j['created_at']);
    return InventoryItem(
      productCode: _str(j['product_code']),
      description: _str(
          j['product_description'] ?? j['description'] ?? j['product_name']),
      countedQty: _num(j['counted_qty'] ?? j['quantity'] ?? j['qty']),
      unit: _str(j['unit']).isEmpty ? 'UN' : _str(j['unit']),
      location:
          _str(j['location_name'] ?? j['location'] ?? j['location_label']),
      lot: _str(j['lot_code'] ?? j['lot']),
      notes: _str(j['notes']),
      countedAt: at.isEmpty ? null : at,
      systemQty:
          j['system_stock_qty'] == null ? null : _num(j['system_stock_qty']),
      differenceQty:
          j['difference_qty'] == null ? null : _num(j['difference_qty']),
    );
  }
}

class ProductUnit {
  /// Chave única da opção no seletor (posição na lista). As unidades vêm de
  /// productsBarCode, que nem sempre traz product_unit_id; usar esse campo
  /// como chave deixava todas as opções com o mesmo valor e a contagem saía
  /// sempre com a última unidade da lista.
  final String id;

  /// product_unit_id real do ERP, quando a API envia.
  final String? productUnitId;

  /// Linha em productsBarCode (onde ficam as unidades do produto).
  final String? barcodeId;
  final String? barcode;
  final String unit;
  final double factor;
  final bool standard;

  ProductUnit({
    required this.id,
    this.productUnitId,
    this.barcodeId,
    this.barcode,
    required this.unit,
    required this.factor,
    required this.standard,
  });

  factory ProductUnit.fromJson(Map<String, dynamic> j, int index) {
    final factor = _num(j['factor'] ?? j['fator']);
    final puId =
        _str(j['product_unit_id'] ?? j['productUnitId'] ?? j['product_unitId']);
    final bcId = _str(j['barcode_id']);
    final bc = _str(j['barcode']);
    return ProductUnit(
      id: '$index',
      productUnitId: puId.isEmpty ? null : puId,
      barcodeId: bcId.isEmpty ? null : bcId,
      barcode: bc.isEmpty ? null : bc,
      unit: _str(j['unit'] ?? j['unidade']).isEmpty
          ? 'UN'
          : _str(j['unit'] ?? j['unidade']),
      factor: factor > 0 ? factor : 1,
      standard: j['standard'] == true,
    );
  }

  String get label =>
      '$unit x ${formatQty(factor)}${standard ? ' — padrão' : ''}';
}

class ProductLot {
  final String id;
  final String code;
  final String? expiresAt;
  final double qtyOnHand;

  ProductLot({
    required this.id,
    required this.code,
    required this.expiresAt,
    required this.qtyOnHand,
  });

  factory ProductLot.fromJson(Map<String, dynamic> j) {
    final id = _str(j['lot_id'] ?? j['id']);
    final code = _str(j['lot_code'] ?? j['code']);
    final exp = _str(j['expires_at']);
    return ProductLot(
      id: id,
      code: code.isEmpty ? 'Lote $id' : code,
      expiresAt: exp.isEmpty ? null : exp,
      qtyOnHand: _num(j['qty_on_hand']),
    );
  }

  String get label {
    final parts = <String>[code];
    if (expiresAt != null) parts.add('Val: ${formatDateBR(expiresAt!)}');
    parts.add('Qtd: ${formatQty(qtyOnHand)}');
    return parts.join(' — ');
  }
}

class LocationOption {
  final String id;
  final String label;
  final String barcode;

  LocationOption(
      {required this.id, required this.label, required this.barcode});

  factory LocationOption.fromJson(Map<String, dynamic> j) {
    final id = _str(j['location_barcode_id'] ?? j['id']);
    final barcode = _str(j['barcode']);
    final label = _str(j['label']);
    return LocationOption(
      id: id,
      barcode: barcode,
      label: label.isNotEmpty
          ? label
          : (barcode.isNotEmpty ? barcode : 'Local $id'),
    );
  }
}

class Product {
  final String productCode;
  final String description;
  final String? barcode;
  final String? productStockId;
  final double stockQty;
  final String stockStatus;
  final String locationLabel;
  final String? locationId;
  final List<ProductUnit> units;
  final List<ProductLot> lots;

  Product({
    required this.productCode,
    required this.description,
    required this.barcode,
    required this.productStockId,
    required this.stockQty,
    required this.stockStatus,
    required this.locationLabel,
    required this.locationId,
    required this.units,
    required this.lots,
  });

  factory Product.fromJson(Map<String, dynamic> j) {
    final stock = (j['stock'] as Map?)?.cast<String, dynamic>() ?? {};
    final loc = (j['location'] as Map?)?.cast<String, dynamic>() ?? {};
    final locId = _str(loc['location_barcode_id'] ??
        loc['location_id'] ??
        j['product_location_id']);
    return Product(
      productCode: _str(j['product_code']),
      description:
          _str(j['description']).isEmpty ? 'Produto' : _str(j['description']),
      barcode: _str(j['barcode']).isEmpty ? null : _str(j['barcode']),
      productStockId: _str(stock['product_stock_id']).isEmpty
          ? null
          : _str(stock['product_stock_id']),
      stockQty: _num(stock['quantity']),
      stockStatus: _str(stock['status']),
      locationLabel: _str(loc['label']),
      locationId: locId.isEmpty ? null : locId,
      units: [
        for (final (i, u)
            in ((j['units'] as List?) ?? []).whereType<Map>().indexed)
          ProductUnit.fromJson(u.cast<String, dynamic>(), i),
      ],
      lots: ((j['lots'] as List?) ?? [])
          .whereType<Map>()
          .map((e) => ProductLot.fromJson(e.cast<String, dynamic>()))
          .toList(),
    );
  }
}

String formatDateBR(String value) {
  final d = DateTime.tryParse(value);
  if (d == null) return value.length >= 10 ? value.substring(0, 10) : value;
  final l = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)}/${l.year}';
}

bool isLocationBarcode(String value) =>
    value.trim().toUpperCase().startsWith('LOC-');

/// Se [code] tem 12 ou 13 dígitos (EAN-13 ou DUN-14 sem o último dígito),
/// devolve o código com o dígito verificador GS1 calculado; senão null.
String? withGtinCheckDigit(String code) {
  final c = code.trim();
  if (!RegExp(r'^\d{12,13}$').hasMatch(c)) return null;
  var sum = 0;
  for (var i = 0; i < c.length; i++) {
    final d = c.codeUnitAt(c.length - 1 - i) - 48;
    sum += i.isEven ? d * 3 : d;
  }
  return '$c${(10 - sum % 10) % 10}';
}

/// Unidade do cadastro geral (tabela units do ERP).
class UnitOption {
  final int? id;
  final String unit;
  final String description;
  final double factor;

  UnitOption({
    required this.id,
    required this.unit,
    required this.description,
    required this.factor,
  });

  factory UnitOption.fromJson(Map<String, dynamic> j) {
    final f = _num(j['fator'] ?? j['factor']);
    return UnitOption(
      id: int.tryParse(_str(j['unit_id'] ?? j['id'])),
      unit: _str(j['unit']).trim().toUpperCase(),
      description: _str(j['description']).trim(),
      factor: f > 0 ? f : 1,
    );
  }

  String get label => description.isEmpty || description.toUpperCase() == unit
      ? unit
      : '$unit — $description';
}

/// Endereço lido de uma etiqueta LOC- (/api/products-stock-locations/location).
class StockPlace {
  final String barcode;
  final String label;

  StockPlace({required this.barcode, required this.label});

  factory StockPlace.fromJson(Map<String, dynamic> j) {
    final barcode = _str(j['barcode']);
    final label = _str(j['label']);
    return StockPlace(barcode: barcode, label: label.isEmpty ? barcode : label);
  }
}

/// Saldo de um produto/lote num local (productsStockLocations).
class StockLocationRow {
  final String id;
  final String locationLabel;
  final String lotCode;
  final String gradeName;
  final String? expiresAt;
  final double qty;

  StockLocationRow({
    required this.id,
    required this.locationLabel,
    required this.lotCode,
    required this.gradeName,
    required this.expiresAt,
    required this.qty,
  });

  factory StockLocationRow.fromJson(Map<String, dynamic> j,
      {String? fallbackLabel}) {
    final exp = _str(j['expires_at']);
    final label = _str(j['location_label']);
    return StockLocationRow(
      id: _str(j['stock_location_id']),
      locationLabel: label.isNotEmpty ? label : (fallbackLabel ?? ''),
      lotCode: _str(j['lot_code']),
      gradeName: _str(j['grade_name']),
      expiresAt: exp.isEmpty ? null : exp,
      qty: _num(j['qty_on_hand']),
    );
  }

  String get expiresBR {
    final e = expiresAt;
    if (e == null || e.length < 10) return '';
    return '${e.substring(8, 10)}/${e.substring(5, 7)}/${e.substring(0, 4)}';
  }

  String describe({bool withLocation = true, bool withLot = true}) => [
        if (withLocation && locationLabel.isNotEmpty) locationLabel,
        if (gradeName.isNotEmpty) 'Grade $gradeName',
        if (withLot) lotCode.isNotEmpty ? 'Lote $lotCode' : 'Sem lote',
        if (expiresBR.isNotEmpty) 'vence $expiresBR',
        '${formatQty(qty)} un.',
      ].join(' · ');
}

/// Localização que o produto já tem (productsLocations), com o saldo nela.
class ProductPlace {
  final String id; // product_location_id
  final String label;
  final bool isPrimary;
  final double qty;

  ProductPlace(
      {required this.id,
      required this.label,
      required this.isPrimary,
      required this.qty});

  factory ProductPlace.fromJson(Map<String, dynamic> j) => ProductPlace(
        id: _str(j['product_location_id']),
        label: _str(j['label']),
        isPrimary: j['is_primary'] == true,
        qty: _num(j['qty_on_hand']),
      );
}

/// Busca sem acento e sem diferença de maiúsculas.
String foldText(String s) {
  const from = 'áàâãäéèêëíìîïóòôõöúùûüçÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇ';
  const to = 'aaaaaeeeeiiiiooooouuuucAAAAAEEEEIIIIOOOOOUUUUC';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = from.indexOf(ch);
    b.write(i >= 0 ? to[i] : ch);
  }
  return b.toString().toLowerCase();
}
