import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

class ApiException implements Exception {
  final String message;
  final int? status;
  ApiException(this.message, [this.status]);
  @override
  String toString() => message;
}

/// Cliente das APIs do ERP usadas pelo Inventário Mobile
/// (backend/public/inventoryMobile).
class ApiService {
  ApiService._();
  static final ApiService instance = ApiService._();

  static const defaultServer = 'https://erp.consart.com.br';
  static const _kServer = 'server_url';
  static const _kToken = 'token';
  static const _kUserName = 'user_name';
  static const _kInventory = 'inventory_id';
  static const _kUseLots = 'use_lots';

  String serverUrl = '';
  String? token;
  String? userName;
  String? lastInventoryId;

  /// Trabalhar com lotes (Menu > Usar lotes). Desligado, o app esconde o
  /// campo Lote na contagem e na transferência e conta sem lote.
  bool useLots = true;

  bool get isLoggedIn => token != null && token!.isNotEmpty;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    serverUrl = p.getString(_kServer) ?? defaultServer;
    token = p.getString(_kToken);
    userName = p.getString(_kUserName);
    lastInventoryId = p.getString(_kInventory);
    useLots = p.getBool(_kUseLots) ?? true;
  }

  Future<void> setUseLots(bool value) async {
    useLots = value;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kUseLots, value);
  }

  Future<void> rememberInventory(String? id) async {
    lastInventoryId = id;
    final p = await SharedPreferences.getInstance();
    if (id == null) {
      await p.remove(_kInventory);
    } else {
      await p.setString(_kInventory, id);
    }
  }

  Future<void> logout() async {
    token = null;
    userName = null;
    final p = await SharedPreferences.getInstance();
    await p.remove(_kToken);
    await p.remove(_kUserName);
  }

  /// Troca o endereço do ERP (Configurar acesso). Se mudou, sai da sessão,
  /// porque o login de um ERP não vale no outro.
  Future<void> setServer(String url) async {
    final u = normalizeServer(url);
    if (u.isEmpty) return;
    final changed = u != serverUrl;
    serverUrl = u;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kServer, u);
    if (changed) await logout();
  }

  static String normalizeServer(String url) {
    var u = url.trim();
    if (u.isEmpty) return u;
    if (!u.startsWith('http://') && !u.startsWith('https://')) {
      u = 'https://$u';
    }
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    if (serverUrl.isEmpty) {
      throw ApiException('Configure o endereço do servidor.');
    }
    return Uri.parse('$serverUrl$path').replace(queryParameters: query);
  }

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (isLoggedIn) 'Authorization': 'Bearer $token',
      };

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool allow404 = false,
  }) async {
    final uri = _uri(path, query);
    final req = http.Request(method, uri)..headers.addAll(_headers);
    if (body != null) req.body = jsonEncode(body);

    http.Response res;
    try {
      res = await http.Response.fromStream(
        await req.send().timeout(const Duration(seconds: 20)),
      );
    } on TimeoutException {
      throw ApiException('Servidor não respondeu. Verifique a conexão.');
    } catch (_) {
      throw ApiException('Sem conexão com o ERP. Verifique a internet.');
    }

    Map<String, dynamic> json = {};
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map<String, dynamic>) json = decoded;
    } catch (_) {}

    if (res.statusCode == 404 && allow404) return json;
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final msg = json['error'] ?? json['message'] ?? json['erro'];
      throw ApiException(
        msg is String && msg.isNotEmpty
            ? msg
            : 'Erro na requisição (${res.statusCode}).',
        res.statusCode,
      );
    }
    return json;
  }

  // ── Login ────────────────────────────────────────────────────────────
  Future<void> login(String server, String login, String password) async {
    final url = normalizeServer(server);
    serverUrl = url;
    final json = await _send('POST', '/api/login',
        body: {'login': login.trim(), 'password': password});
    final t = json['token'];
    if (t is! String || t.isEmpty) {
      throw ApiException('Login sem token na resposta.');
    }
    token = t;
    final user = json['user'];
    userName = user is Map ? (user['name']?.toString() ?? login) : login;

    final p = await SharedPreferences.getInstance();
    await p.setString(_kServer, url);
    await p.setString(_kToken, t);
    await p.setString(_kUserName, userName!);
  }

  // ── Inventários ──────────────────────────────────────────────────────
  Future<List<Inventory>> listOpenInventories({int limit = 50}) async {
    final json = await _send('GET', '/api/inventories',
        query: {'status': 'OPEN', 'limit': '$limit'});
    return _rows(json).map((e) => Inventory.fromJson(e)).toList();
  }

  Future<List<InventoryItem>> listInventoryItems(String inventoryId) async {
    final json = await _send('GET', '/api/inventories/$inventoryId/items');
    return _rows(json).map((e) => InventoryItem.fromJson(e)).toList();
  }

  /// Nome automático: INV-MOBILE-AAAAMMDD-HHMM.
  static String autoInventoryCode([DateTime? at]) {
    final now = at ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'INV-MOBILE-${now.year}${two(now.month)}${two(now.day)}'
        '-${two(now.hour)}${two(now.minute)}';
  }

  /// true se já existe inventário com exatamente este código.
  Future<bool> inventoryCodeExists(String code) async {
    final json = await _send('GET', '/api/inventories',
        query: {'search': code.trim(), 'limit': '20'});
    final c = code.trim().toUpperCase();
    return _rows(json)
        .any((r) => (r['code'] ?? '').toString().trim().toUpperCase() == c);
  }

  Future<String?> createInventory({
    required String code,
    required String description,
  }) async {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final iso = '${now.year}-${two(now.month)}-${two(now.day)}';

    final json = await _send('POST', '/api/inventories', body: {
      'code': code.trim(),
      'description':
          description.trim().isEmpty ? 'Inventário Mobile' : description.trim(),
      'type': 'GENERAL',
      'status': 'OPEN',
      'reference_date': iso,
      'notes': 'Inventário criado pelo app coletor.',
    });
    final row = json['data'] ?? json['row'] ?? json['inventory'] ?? json;
    final id = row is Map ? (row['inventory_id'] ?? row['id']) : null;
    return id?.toString();
  }

  static List<Map<String, dynamic>> _rows(Map<String, dynamic> json) {
    final raw = json['rows'] ?? json['items'] ?? json['data'] ?? [];
    return (raw is List ? raw : const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
  }

  Future<void> saveCount(String inventoryId, Map<String, dynamic> payload) =>
      _send('POST', '/api/inventories/$inventoryId/items', body: payload);

  // ── Produtos ─────────────────────────────────────────────────────────
  /// Busca por código de barras ou SKU. Retorna null se não encontrado.
  Future<Product?> findProduct(String code) async {
    final json = await _send(
      'GET',
      '/api/products-mobile/search/${Uri.encodeComponent(code.trim())}',
      allow404: true,
    );
    final p = json['product'];
    if (p is! Map) return null;
    return Product.fromJson(p.cast<String, dynamic>());
  }

  Future<void> createLot(Product product, String lotCode, String? expiresAt) =>
      _send('POST', '/api/productsStockLots', body: {
        'product_code': product.productCode,
        'product_stock_id': product.productStockId,
        'lot_code': lotCode.trim().isEmpty ? 'LOTE PADRÃO' : lotCode.trim(),
        'expires_at': expiresAt,
        'qty_on_hand': 0,
      });

  // ── Unidades ─────────────────────────────────────────────────────────
  /// Cadastro geral de unidades (UN, CX, PCT...) do ERP.
  Future<List<UnitOption>> listUnits() async {
    final json = await _send(
      'GET',
      '/api/units',
      query: {'onlyActive': 'true', 'limit': '500'},
    );
    final data = json['data'];
    final raw = data is Map ? data['rows'] : (data ?? json['rows']);
    return (raw is List ? raw : const [])
        .whereType<Map>()
        .map((e) => UnitOption.fromJson(e.cast<String, dynamic>()))
        .where((u) => u.unit.isNotEmpty)
        .toList();
  }

  /// Cria uma unidade do produto direto em productsBarCode, como a aba
  /// Unidades do cadastro de produtos do ERP: product_unit_id é o unit_id do
  /// cadastro geral. Sem código de barras, gera o código interno do ERP
  /// (2 + SKU(6) + unidade(2) + fator×10(3) + dígito EAN-13).
  Future<String> createProductUnit({
    required String productCode,
    required UnitOption unit,
    required double factor,
    String barcode = '',
  }) async {
    if (unit.id == null) {
      throw ApiException('Unidade ${unit.unit} sem id no cadastro do ERP.');
    }
    var code = barcode.replaceAll(RegExp(r'\D'), '');
    if (code.isEmpty) {
      code = autoUnitBarcode(productCode, unit.id!, factor);
    }

    try {
      await _send(
        'POST',
        '/api/barcodes',
        body: {
          'product_code': productCode,
          'product_unit_id': unit.id,
          'unit_id': unit.id,
          'unit': unit.unit,
          'fator': factor,
          'description': unit.description.isEmpty ? null : unit.description,
          'barcode': code,
          'standard': false,
          'is_active': true,
        },
      );
    } on ApiException catch (e) {
      if (e.status == 409) {
        throw ApiException(
          'O código de barras $code já pertence a outro produto ou unidade.',
          409,
        );
      }
      rethrow;
    }
    return code;
  }

  /// Edita uma unidade do produto (linha de productsBarCode), como a aba
  /// Unidades do ERP: PUT /api/barcodes/:barcode_id só com o que mudou.
  Future<void> updateProductUnit(
    String barcodeId, {
    UnitOption? unit,
    double? factor,
    String? barcode,
    bool? standard,
    bool? isActive,
  }) async {
    final code = barcode?.replaceAll(RegExp(r'\D'), '') ?? '';
    final body = <String, dynamic>{
      if (unit != null && unit.id != null) ...{
        'product_unit_id': unit.id,
        'unit_id': unit.id,
      },
      if (unit != null) 'unit': unit.unit,
      if (unit != null && unit.description.isNotEmpty)
        'description': unit.description,
      if (factor != null) 'fator': factor,
      if (code.isNotEmpty) 'barcode': code,
      if (standard != null) 'standard': standard,
      if (isActive != null) 'is_active': isActive,
    };
    try {
      await _send(
        'PUT',
        '/api/barcodes/${Uri.encodeComponent(barcodeId)}',
        body: body,
      );
    } on ApiException catch (e) {
      final m = e.message.toLowerCase();
      if (e.status == 409 || m.contains('duplicate') || m.contains('unique')) {
        throw ApiException(
          'O código de barras $code já pertence a outro produto ou unidade.',
          e.status,
        );
      }
      rethrow;
    }
  }

  /// Mesmo código automático do ERP (editProducts/js/tabUnits.js).
  static String autoUnitBarcode(String sku, int unitId, double factor) {
    String digits(String s, int n) {
      final d = s.replaceAll(RegExp(r'\D'), '').padLeft(n, '0');
      return d.substring(d.length - n);
    }

    final f = factor > 0 ? factor : 1;
    final base12 = '2${digits(sku, 6)}${digits('$unitId', 2)}'
        '${digits('${(f * 10).round()}', 3)}';
    var sum = 0;
    for (var i = 0; i < 12; i++) {
      sum += (base12.codeUnitAt(i) - 48) * (i.isEven ? 1 : 3);
    }
    return '$base12${(10 - sum % 10) % 10}';
  }

  // ── Localizações ─────────────────────────────────────────────────────
  Future<List<LocationOption>> listLocations() async {
    final json = await _send('GET', '/api/products-mobile/locations/options');
    final rows = (json['rows'] as List?) ?? [];
    return rows
        .whereType<Map>()
        .map((e) => LocationOption.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  Future<LocationOption?> findLocation(String barcode) async {
    final json = await _send(
      'GET',
      '/api/products-mobile/locations/barcode/${Uri.encodeComponent(barcode.trim())}',
      allow404: true,
    );
    final row = json['data'] ?? json['location'] ?? json['row'];
    if (row is! Map) return null;
    return LocationOption.fromJson(row.cast<String, dynamic>());
  }

  Future<void> updateProductLocation(String productCode, String locationId) =>
      _send(
        'PUT',
        '/api/products-mobile/${Uri.encodeComponent(productCode)}/location',
        body: {
          'location_barcode_id': locationId,
          'location_id': locationId,
          'product_location_id': locationId,
        },
      );

  // ── Estoque por localização (funcionalidade STOCK_BY_LOCATION) ───────
  /// true se o ERP está com o saldo por localização ligado.
  Future<bool> stockByLocationOn() async {
    try {
      final json = await _send('GET', '/api/products-stock-locations/status');
      return json['on'] == true;
    } catch (_) {
      return false;
    }
  }

  /// Etiqueta LOC- → endereço. null se não existe.
  Future<StockPlace?> stockPlaceByBarcode(String barcode) async {
    final json = await _send(
      'GET',
      '/api/products-stock-locations/location/${Uri.encodeComponent(barcode.trim())}',
      allow404: true,
    );
    final loc = json['location'];
    if (loc is! Map) return null;
    return StockPlace.fromJson(loc.cast<String, dynamic>());
  }

  /// Saldo do produto no local da etiqueta [barcode] (Fase 3: contagem por
  /// local). Com [lotId], só daquele lote.
  Future<double> qtyAtLocation(String productCode, String barcode,
      {String? lotId}) async {
    final json = await _send('GET',
        '/api/products-stock-locations/product/${Uri.encodeComponent(productCode)}/at-location',
        query: {'barcode': barcode});
    final rows = (json['rows'] as List?) ?? const [];
    var total = 0.0;
    for (final r in rows.whereType<Map>()) {
      if (lotId != null && '${r['lot_id']}' != lotId) continue;
      total += double.tryParse('${r['qty_on_hand'] ?? 0}') ?? 0;
    }
    return total;
  }

  /// Localizações que o produto já tem, com o saldo (principal primeiro).
  Future<List<ProductPlace>> productPlaces(String productCode) async {
    final json = await _send('GET',
        '/api/products-stock-locations/product/${Uri.encodeComponent(productCode)}/destinations');
    final rows = (json['rows'] as List?) ?? const [];
    return rows
        .whereType<Map>()
        .map((e) => ProductPlace.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  /// Saldos do produto: só no local da etiqueta (origem) ou em todos.
  Future<List<StockLocationRow>> productStockRows(String productCode,
      {StockPlace? at}) async {
    final code = Uri.encodeComponent(productCode);
    final json = at == null
        ? await _send('GET', '/api/products-stock-locations/product/$code')
        : await _send(
            'GET', '/api/products-stock-locations/product/$code/at-location',
            query: {'barcode': at.barcode});
    final rows = (json['rows'] as List?) ?? const [];
    return rows
        .whereType<Map>()
        .map((e) => StockLocationRow.fromJson(e.cast<String, dynamic>(),
            fallbackLabel: at?.label))
        .toList();
  }

  /// Transfere [qty] do saldo [stockLocationId] para a etiqueta [toBarcode].
  /// Devolve o texto "origem → destino".
  Future<String> transferStock({
    required String stockLocationId,
    required double qty,
    required String toBarcode,
    String reason = '',
  }) async {
    final json =
        await _send('POST', '/api/products-stock-locations/transfer', body: {
      'origin': 'app',
      'user_name': userName ?? '',
      'items': [
        {'stock_location_id': int.tryParse(stockLocationId), 'qty': qty}
      ],
      'to': {'location_barcode': toBarcode},
      'reason': reason.trim(),
    });
    final list = json['transferred'];
    if (list is List && list.isNotEmpty && list.first is Map) {
      final t = (list.first as Map);
      return '${t['from']} → ${t['to']}';
    }
    return 'Transferido.';
  }
}
