import 'package:flutter/material.dart';

import 'access_service.dart';
import 'api_service.dart';
import 'models.dart';
import 'scanner_page.dart';

/// Transferir saldo entre localizações (funcionalidade STOCK_BY_LOCATION).
/// Passos: 1 origem (LOC-, opcional) · 2 produto · 3 lote/saldo ·
/// 4 quantidade · 5 destino (LOC-) → Confirmar. Mesmo fluxo do coletor web
/// (backend/public/inventoryMobile, aba Transferir).
class TransferPage extends StatefulWidget {
  const TransferPage({super.key});

  @override
  State<TransferPage> createState() => _TransferPageState();
}

class _TransferPageState extends State<TransferPage> {
  final _api = ApiService.instance;
  final _origin = TextEditingController();
  final _product = TextEditingController();
  final _qty = TextEditingController();
  final _dest = TextEditingController();
  final _reason = TextEditingController();
  final _productFocus = FocusNode();
  final _qtyFocus = FocusNode();
  final _destFocus = FocusNode();

  StockPlace? _originPlace;
  String? _originError;
  Product? _prod;
  String? _productError;
  List<StockLocationRow> _rows = [];
  String? _rowId;
  StockPlace? _destPlace;
  String? _destError;
  bool _busy = false;
  String? _lastResult;

  @override
  void dispose() {
    for (final c in [_origin, _product, _qty, _dest, _reason]) {
      c.dispose();
    }
    _productFocus.dispose();
    _qtyFocus.dispose();
    _destFocus.dispose();
    super.dispose();
  }

  void _snack(String msg, {bool error = false}) {
    final cs = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        backgroundColor: error ? cs.error : null,
      ));
  }

  Future<String?> _scan(String title) => Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => ScannerPage(title: title)),
      );

  StockLocationRow? get _row {
    for (final r in _rows) {
      if (r.id == _rowId) return r;
    }
    return null;
  }

  Future<void> _readOrigin(String raw) async {
    final code = raw.trim();
    _origin.text = code;
    setState(() {
      _originPlace = null;
      _originError = null;
    });
    if (code.isNotEmpty) {
      try {
        final place = await _api.stockPlaceByBarcode(code);
        if (!mounted) return;
        setState(() {
          _originPlace = place;
          _originError = place == null ? 'Etiqueta $code não encontrada.' : null;
        });
      } catch (e) {
        if (mounted) setState(() => _originError = e.toString());
      }
    }
    await _loadRows();
    if (mounted && _prod == null) _productFocus.requestFocus();
  }

  Future<void> _readProduct(String raw) async {
    final code = raw.trim();
    _product.text = code;
    setState(() {
      _prod = null;
      _productError = null;
      _rows = [];
      _rowId = null;
    });
    if (code.isEmpty) return;
    try {
      final p = await _api.findProduct(code);
      if (!mounted) return;
      if (p == null) {
        setState(() => _productError = 'Produto não encontrado.');
        return;
      }
      setState(() => _prod = p);
      await _loadRows();
      if (mounted) _qtyFocus.requestFocus();
    } catch (e) {
      if (mounted) setState(() => _productError = e.toString());
    }
  }

  Future<void> _loadRows() async {
    final p = _prod;
    if (p == null) return;
    try {
      final rows = await _api.productStockRows(p.productCode, at: _originPlace);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _rowId = rows.isNotEmpty ? rows.first.id : null;
        _qty.text = rows.isNotEmpty ? formatQty(rows.first.qty) : '';
      });
    } catch (e) {
      if (mounted) _snack(e.toString(), error: true);
    }
  }

  Future<void> _readDest(String raw) async {
    final code = raw.trim();
    _dest.text = code;
    setState(() {
      _destPlace = null;
      _destError = null;
    });
    if (code.isEmpty) return;
    try {
      final place = await _api.stockPlaceByBarcode(code);
      if (!mounted) return;
      setState(() {
        _destPlace = place;
        _destError = place == null ? 'Etiqueta $code não encontrada.' : null;
      });
    } catch (e) {
      if (mounted) setState(() => _destError = e.toString());
    }
  }

  Future<void> _confirm() async {
    if (_busy) return;
    if (_dest.text.trim().isNotEmpty && _destPlace == null) {
      await _readDest(_dest.text);
      if (!mounted) return;
    }
    final row = _row;
    final qty = double.tryParse(_qty.text.replaceAll(',', '.')) ?? 0;
    if (_prod == null) {
      _snack('Leia o produto.', error: true);
      return;
    }
    if (row == null) {
      _snack(
          AccessService.instance.useLots
              ? 'Escolha o lote / saldo de origem.'
              : 'Escolha o saldo de origem.',
          error: true);
      return;
    }
    if (qty <= 0) {
      _snack('Informe a quantidade.', error: true);
      return;
    }
    if (qty > row.qty) {
      _snack('Só há ${formatQty(row.qty)} na origem.', error: true);
      return;
    }
    final dest = _destPlace;
    if (dest == null) {
      _snack('Escaneie a etiqueta do local de destino.', error: true);
      return;
    }
    if (_originPlace != null &&
        _originPlace!.barcode.toUpperCase() == dest.barcode.toUpperCase()) {
      _snack('Origem e destino são o mesmo local.', error: true);
      return;
    }

    setState(() => _busy = true);
    try {
      final text = await _api.transferStock(
        stockLocationId: row.id,
        qty: qty,
        toBarcode: dest.barcode,
        reason: _reason.text,
      );
      if (!mounted) return;
      final done =
          '${formatQty(qty)} un. de ${_prod!.productCode}${AccessService.instance.useLots && row.lotCode.isNotEmpty ? ' (lote ${row.lotCode})' : ''}: $text';
      setState(() {
        _lastResult = done;
        // pronto para o próximo produto do mesmo local de origem
        _product.clear();
        _qty.clear();
        _reason.clear();
        _prod = null;
        _rows = [];
        _rowId = null;
      });
      _snack('Transferido ✓');
      _productFocus.requestFocus();
    } catch (e) {
      if (mounted) _snack(e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _scanField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required Future<void> Function(String) onRead,
    required String scanTitle,
    FocusNode? focusNode,
    bool autofocus = false,
  }) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            focusNode: focusNode,
            autofocus: autofocus,
            textInputAction: TextInputAction.next,
            onSubmitted: (v) async {
              // leitores físicos às vezes mandam o Enter antes do fim
              await Future.delayed(const Duration(milliseconds: 200));
              await onRead(controller.text);
            },
            decoration: InputDecoration(labelText: label, hintText: hint),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          tooltip: 'Câmera',
          icon: const Icon(Icons.qr_code_scanner),
          onPressed: () async {
            final code = await _scan(scanTitle);
            if (code != null) await onRead(code);
          },
        ),
      ],
    );
  }

  Widget _info(String? text, {bool ok = true}) {
    if (text == null || text.isEmpty) return const SizedBox(height: 12);
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 12),
      child: Text(text,
          style: TextStyle(
              color: ok ? Colors.teal.shade700 : cs.error,
              fontWeight: FontWeight.w600)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = _rows.fold<double>(0, (s, r) => s + r.qty);
    final where = _originPlace != null ? 'neste local' : 'em estoque';
    return Scaffold(
      appBar: AppBar(title: const Text('Transferir entre locais')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_lastResult != null)
              Card(
                color: Colors.green.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text('✅ $_lastResult',
                      style: TextStyle(
                          color: Colors.green.shade900,
                          fontWeight: FontWeight.w600)),
                ),
              ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('1. Local de origem',
                        style: theme.textTheme.titleSmall),
                    const SizedBox(height: 6),
                    _scanField(
                      controller: _origin,
                      label: 'Etiqueta LOC- (opcional)',
                      hint: 'LOC-…',
                      onRead: _readOrigin,
                      scanTitle: 'Etiqueta do local de origem',
                      autofocus: true,
                    ),
                    _originError != null
                        ? _info(_originError, ok: false)
                        : _info(_originPlace != null
                            ? '✓ ${_originPlace!.label}'
                            : 'Sem origem: escolha o saldo em qualquer local.'),
                    Text('2. Produto', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 6),
                    _scanField(
                      controller: _product,
                      focusNode: _productFocus,
                      label: 'Barcode ou SKU',
                      hint: '789…',
                      onRead: _readProduct,
                      scanTitle: 'Código do produto',
                    ),
                    _productError != null
                        ? _info(_productError, ok: false)
                        : _info(
                            _prod == null
                                ? null
                                : '✓ ${_prod!.productCode} · ${_prod!.description} — $where: ${formatQty(total)} un.',
                            ok: total > 0),
                    Text(
                        AccessService.instance.useLots
                            ? '3. Lote / saldo de origem'
                            : '3. Saldo de origem',
                        style: theme.textTheme.titleSmall),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      key: ValueKey('rows-${_prod?.productCode}-${_rows.length}-${_originPlace?.barcode}'),
                      isExpanded: true,
                      initialValue: _rowId,
                      hint: Text(_prod == null
                          ? 'Leia o produto primeiro'
                          : 'Sem saldo $where'),
                      items: _rows
                          .map((r) => DropdownMenuItem(
                                value: r.id,
                                child: Text(
                                    r.describe(
                                        withLocation: _originPlace == null,
                                        withLot: AccessService.instance.useLots),
                                    overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) => setState(() {
                        _rowId = v;
                        final r = _row;
                        if (r != null) _qty.text = formatQty(r.qty);
                      }),
                    ),
                    const SizedBox(height: 16),
                    Text('4. Quantidade', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _qty,
                      focusNode: _qtyFocus,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      textInputAction: TextInputAction.next,
                      onSubmitted: (_) => _destFocus.requestFocus(),
                      decoration: const InputDecoration(labelText: 'Quantidade'),
                    ),
                    const SizedBox(height: 16),
                    Text('5. Local de destino',
                        style: theme.textTheme.titleSmall),
                    const SizedBox(height: 6),
                    _scanField(
                      controller: _dest,
                      focusNode: _destFocus,
                      label: 'Etiqueta LOC-',
                      hint: 'LOC-…',
                      onRead: _readDest,
                      scanTitle: 'Etiqueta do local de destino',
                    ),
                    _destError != null
                        ? _info(_destError, ok: false)
                        : _info(_destPlace != null ? '✓ ${_destPlace!.label}' : null),
                    TextField(
                      controller: _reason,
                      maxLength: 200,
                      decoration:
                          const InputDecoration(labelText: 'Motivo (opcional)'),
                    ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: _busy ? null : _confirm,
                      icon: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.swap_horiz),
                      label: const Text('Confirmar transferência'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
