import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'access_service.dart';
import 'api_service.dart';
import 'models.dart';
import 'scanner_page.dart';

/// Tela de contagem de um produto: localização, unidade, lote,
/// quantidade e observação. Faz pop(true) quando a contagem é salva.
class ProdutoPage extends StatefulWidget {
  final Product product;
  final String inventoryId;

  /// Código lido/digitado na busca. Se for o código de barras de uma
  /// unidade do produto (ex.: caixa), essa unidade já vem selecionada.
  final String? scannedCode;

  const ProdutoPage({
    super.key,
    required this.product,
    required this.inventoryId,
    this.scannedCode,
  });

  @override
  State<ProdutoPage> createState() => _ProdutoPageState();
}

class _ProdutoPageState extends State<ProdutoPage> {
  final _api = ApiService.instance;
  late Product _product = widget.product;

  final _qty = TextEditingController();
  final _notes = TextEditingController();
  final _locationInput = TextEditingController();
  final _qtyFocus = FocusNode();

  List<LocationOption> _locations = [];
  String? _locationId;
  String? _unitId;
  String? _lotId;
  bool _busy = false;

  // Estoque por localização (Fase 3): a contagem fica no local escolhido.
  bool _byLocation = false;
  String? _locBalance;

  // Locais que o produto já tem (escolha direta, sem etiqueta)
  List<ProductPlace> _places = [];
  String? _placeId;
  int _locFieldKey = 0; // recria o campo de busca ao limpar

  @override
  void initState() {
    super.initState();
    _applyProduct(_product);
    _loadLocations();
    _api.stockByLocationOn().then((on) {
      if (!mounted) return;
      setState(() => _byLocation = on);
      _refreshLocBalance();
      if (on) _loadPlaces();
    });
  }

  LocationOption? get _selectedLocation {
    for (final l in _locations) {
      if (l.id == _locationId) return l;
    }
    return null;
  }

  Future<void> _loadPlaces() async {
    try {
      final list = await _api.productPlaces(_product.productCode);
      if (mounted) setState(() => _places = list);
    } catch (_) {/* sem a lista, segue só com a busca */}
  }

  ProductPlace? get _selectedPlace {
    for (final p in _places) {
      if (p.id == _placeId) return p;
    }
    return null;
  }

  /// Local escolhido pela busca/etiqueta (limpa a escolha da lista do produto).
  void _pickLocation(String? id) {
    setState(() {
      _locationId = id;
      if (id != null) _placeId = null;
    });
    _refreshLocBalance();
  }

  /// Local escolhido entre os que o produto já tem (limpa a busca).
  void _pickPlace(String? id) {
    setState(() {
      _placeId = id;
      if (id != null) {
        _locationId = null;
        _locFieldKey++;
      }
    });
    _refreshLocBalance();
  }

  Future<void> _refreshLocBalance() async {
    final place = _selectedPlace;
    if (_byLocation && place != null) {
      setState(
          () => _locBalance = 'Saldo neste local: ${formatQty(place.qty)}');
      return;
    }
    final bc = _selectedLocation?.barcode;
    if (!_byLocation || bc == null || bc.isEmpty) {
      if (mounted) setState(() => _locBalance = null);
      return;
    }
    try {
      final q =
          await _api.qtyAtLocation(_product.productCode, bc, lotId: _lotId);
      if (!mounted) return;
      setState(() => _locBalance =
          'Saldo neste local${_lotId != null ? ' (lote)' : ''}: ${formatQty(q)}');
    } catch (_) {
      if (mounted) setState(() => _locBalance = null);
    }
  }

  @override
  void dispose() {
    _qty.dispose();
    _notes.dispose();
    _locationInput.dispose();
    _qtyFocus.dispose();
    super.dispose();
  }

  void _applyProduct(Product p) {
    _product = p;
    // O seletor lista etiquetas LOC- (locationsBarCode); p.locationId é da
    // localização do produto (outra tabela), então não pré-seleciona.
    final scanned = _unitForBarcode(p, widget.scannedCode);
    final std = p.units.where((u) => u.standard);
    _unitId = scanned?.id ??
        (p.units.isEmpty
            ? null
            : (std.isNotEmpty ? std.first.id : p.units.first.id));
    // Mantém o lote escolhido se ainda existe; se o produto tem um lote só,
    // ele já vem preenchido.
    // Sem lotes (opção "Usar lotes" desligada para a empresa), conta sempre sem lote.
    if (!AccessService.instance.useLots) {
      _lotId = null;
    } else if (_lotId == null || !p.lots.any((l) => l.id == _lotId)) {
      _lotId = p.lots.length == 1 ? p.lots.first.id : null;
    }
  }

  /// Unidade do produto cujo código de barras é [code] (ignora zeros à
  /// esquerda, ex.: EAN-13 x GTIN-14, e o dígito verificador faltando).
  static ProductUnit? _unitForBarcode(Product p, String? code) {
    String norm(String s) =>
        s.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0+'), '');
    final raw = (code ?? '').replaceAll(RegExp(r'\D'), '');
    if (raw.isEmpty) return null;
    final fixed = withGtinCheckDigit(raw);
    final wanted = {norm(raw), if (fixed != null) norm(fixed)}..remove('');
    if (wanted.isEmpty) return null;
    for (final u in p.units) {
      final bc = u.barcode;
      if (bc != null && wanted.contains(norm(bc))) return u;
    }
    return null;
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

  Future<void> _run(Future<void> Function() fn) async {
    setState(() => _busy = true);
    try {
      await fn();
    } catch (e) {
      if (mounted) _snack(e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadLocations() async {
    try {
      final list = await _api.listLocations();
      if (!mounted) return;
      setState(() {
        _locations = list;
        if (_locationId != null && !list.any((l) => l.id == _locationId)) {
          _locationId = null;
        }
      });
    } catch (e) {
      if (mounted) _snack('Erro ao carregar localizações: $e', error: true);
    }
  }

  Future<void> _reloadProduct() async {
    final p = await _api.findProduct(_product.productCode);
    if (p != null && mounted) setState(() => _applyProduct(p));
  }

  // ── Localização ──────────────────────────────────────────────────────
  Future<void> _scanLocation() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(
          builder: (_) => const ScannerPage(title: 'Ler localização')),
    );
    if (code != null) await _applyLocationBarcode(code);
  }

  Future<void> _applyLocationBarcode(String raw) async {
    final code = raw.trim();
    if (code.isEmpty) return;
    if (!isLocationBarcode(code)) {
      _snack('Código de localização deve começar com LOC-.', error: true);
      return;
    }
    await _run(() async {
      final loc = await _api.findLocation(code);
      if (loc == null) {
        _snack('Localização não encontrada.', error: true);
        return;
      }
      setState(() {
        if (!_locations.any((l) => l.id == loc.id)) {
          _locations = [..._locations, loc];
        }
        _locationId = loc.id;
        _placeId = null;
        _locFieldKey++;
        _locationInput.clear();
      });
      _refreshLocBalance();
      _snack('Localização: ${loc.label}');
      _qtyFocus.requestFocus();
    });
  }

  Future<void> _updateLocation() async {
    final id = _locationId;
    if (id == null) {
      _snack('Selecione uma localização.', error: true);
      return;
    }
    await _run(() async {
      await _api.updateProductLocation(_product.productCode, id);
      await _reloadProduct();
      _snack('Localização atualizada com sucesso.');
    });
  }

  // ── Unidade ──────────────────────────────────────────────────────────
  List<UnitOption>? _unitOptions;

  static String _normUnit(String s) =>
      s.trim().toUpperCase().replaceAll(RegExp(r'\.$'), '');

  ProductUnit? get _selectedUnit {
    for (final u in _product.units) {
      if (u.id == _unitId) return u;
    }
    return null;
  }

  Future<List<UnitOption>?> _loadUnitOptions() async {
    if (_unitOptions == null) {
      await _run(() async {
        _unitOptions = await _api.listUnits();
      });
      if (!mounted || _unitOptions == null) return null;
    }
    if (_unitOptions!.isEmpty) {
      _snack('Nenhuma unidade cadastrada no ERP.', error: true);
      return null;
    }
    return _unitOptions;
  }

  /// Formulário de unidade, para criar ([editing] null) ou editar.
  Future<_UnitForm?> _unitDialog(
    List<UnitOption> options, {
    ProductUnit? editing,
  }) async {
    UnitOption? selected;
    if (editing != null) {
      for (final o in options) {
        if (_normUnit(o.unit) == _normUnit(editing.unit)) {
          selected = o;
          break;
        }
      }
    }
    var standard = editing?.standard ?? false;
    final factor = TextEditingController(
      text: editing == null ? '' : formatQty(editing.factor),
    );
    final barcode = TextEditingController(text: editing?.barcode ?? '');
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(editing == null ? 'Nova unidade' : 'Editar unidade'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<UnitOption>(
                  isExpanded: true,
                  initialValue: selected,
                  decoration: const InputDecoration(labelText: 'Unidade'),
                  hint: const Text('Selecione (CX, PCT, FD...)'),
                  items: options
                      .map(
                        (u) => DropdownMenuItem(
                          value: u,
                          child: Text(u.label, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (u) => setD(() {
                    selected = u;
                    if (editing == null && u != null && u.factor > 1) {
                      factor.text = formatQty(u.factor);
                    }
                  }),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: factor,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Fator (qtd. de UN por unidade)',
                    hintText: '12',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: barcode,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: editing == null
                        ? 'Código de barras (opcional)'
                        : 'Código de barras',
                    helperText: editing == null
                        ? 'Em branco: o ERP gera um código interno'
                        : 'Em branco: mantém o código atual',
                    suffixIcon: IconButton(
                      tooltip: 'Câmera',
                      icon: const Icon(Icons.qr_code_scanner),
                      onPressed: () async {
                        final code = await Navigator.of(ctx).push<String>(
                          MaterialPageRoute(
                            builder: (_) => const ScannerPage(
                              title: 'Ler código da unidade',
                            ),
                          ),
                        );
                        if (code != null) barcode.text = code.trim();
                      },
                    ),
                  ),
                ),
                if (editing != null)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: standard,
                    title: const Text('Unidade padrão'),
                    onChanged: (v) => setD(() => standard = v ?? false),
                  ),
              ],
            ),
          ),
          actions: [
            if (editing != null)
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(ctx).colorScheme.error,
                ),
                onPressed: () => Navigator.of(ctx).pop('deactivate'),
                child: const Text('Desativar'),
              ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop('save'),
              child: Text(editing == null ? 'Criar' : 'Salvar'),
            ),
          ],
        ),
      ),
    );
    final form = _UnitForm(
      deactivate: action == 'deactivate',
      unit: selected,
      factor: double.tryParse(factor.text.trim().replaceAll(',', '.')),
      barcode: barcode.text.trim(),
      standard: standard,
    );
    factor.dispose();
    barcode.dispose();
    if (action == null) return null;
    if (form.deactivate) return form;

    if (form.unit == null) {
      _snack('Selecione a unidade.', error: true);
      return null;
    }
    final f = form.factor;
    if (f == null || f <= 0) {
      _snack('Informe um fator maior que zero.', error: true);
      return null;
    }
    if (_product.units.any(
      (u) =>
          u != editing &&
          _normUnit(u.unit) == _normUnit(form.unit!.unit) &&
          (u.factor - f).abs() < 0.0001,
    )) {
      _snack(
        'O produto já tem a unidade ${_normUnit(form.unit!.unit)} x '
        '${formatQty(f)}.',
        error: true,
      );
      return null;
    }
    return form;
  }

  void _selectUnit(String unit, double factor) {
    final match = _product.units.where(
      (u) =>
          _normUnit(u.unit) == _normUnit(unit) &&
          (u.factor - factor).abs() < 0.0001,
    );
    if (match.isNotEmpty) setState(() => _unitId = match.first.id);
  }

  Future<void> _createUnit() async {
    final options = await _loadUnitOptions();
    if (options == null) return;
    final form = await _unitDialog(options);
    if (form == null) return;
    final unit = form.unit!;
    final f = form.factor!;

    await _run(() async {
      final code = await _api.createProductUnit(
        productCode: _product.productCode,
        unit: unit,
        factor: f,
        barcode: form.barcode,
      );
      await _reloadProduct();
      if (!mounted) return;
      _selectUnit(unit.unit, f);
      _snack('Unidade ${_normUnit(unit.unit)} x ${formatQty(f)} criada '
          '(código $code).');
    });
  }

  Future<void> _editUnit() async {
    final current = _selectedUnit;
    if (current == null) {
      _snack('Selecione a unidade que quer editar.', error: true);
      return;
    }
    final barcodeId = current.barcodeId;
    if (barcodeId == null) {
      _snack('Esta unidade não pode ser editada pelo app.', error: true);
      return;
    }
    final options = await _loadUnitOptions();
    if (options == null || !mounted) return;
    final form = await _unitDialog(options, editing: current);
    if (form == null || !mounted) return;

    if (form.deactivate) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Desativar unidade?'),
          content: Text(
            '${current.label} deixa de aparecer para este produto. '
            'Dá para reativar no cadastro do ERP.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Desativar'),
            ),
          ],
        ),
      );
      if (sure != true) return;
      await _run(() async {
        await _api.updateProductUnit(barcodeId, isActive: false);
        await _reloadProduct();
        _snack('Unidade ${current.label} desativada.');
      });
      return;
    }

    final unit = form.unit!;
    final f = form.factor!;
    await _run(() async {
      await _api.updateProductUnit(
        barcodeId,
        unit: unit,
        factor: f,
        barcode: form.barcode,
        standard: form.standard,
      );
      if (form.standard && !current.standard) {
        for (final u in _product.units) {
          final id = u.barcodeId;
          if (u.standard && id != null && id != barcodeId) {
            await _api.updateProductUnit(id, standard: false);
          }
        }
      }
      await _reloadProduct();
      if (!mounted) return;
      _selectUnit(unit.unit, f);
      _snack('Unidade ${_normUnit(unit.unit)} x ${formatQty(f)} salva.');
    });
  }

  // ── Lote ─────────────────────────────────────────────────────────────
  Future<void> _createLot() async {
    final code = TextEditingController(text: 'LOTE PADRÃO');
    DateTime? expires;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Novo lote'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: code,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Código do lote'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.event),
                label: Text(expires == null
                    ? 'Validade (opcional)'
                    : 'Validade: ${formatDateBR(expires!.toIso8601String())}'),
                onPressed: () async {
                  final d = await showDatePicker(
                    context: ctx,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                    initialDate: DateTime.now(),
                  );
                  if (d != null) setD(() => expires = d);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancelar')),
            FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Criar')),
          ],
        ),
      ),
    );
    final lotCode = code.text;
    code.dispose();
    if (ok != true) return;

    final exp = expires;
    final expIso = exp == null
        ? null
        : '${exp.year}-${exp.month.toString().padLeft(2, '0')}-${exp.day.toString().padLeft(2, '0')}';
    await _run(() async {
      await _api.createLot(_product, lotCode, expIso);
      await _reloadProduct();
      _snack('Lote criado com sucesso.');
    });
  }

  // ── Salvar contagem ──────────────────────────────────────────────────
  Future<void> _save() async {
    final qty = double.tryParse(_qty.text.trim().replaceAll(',', '.'));
    if (qty == null || qty < 0) {
      _snack('Informe uma quantidade contada válida.', error: true);
      _qtyFocus.requestFocus();
      return;
    }

    ProductUnit? unit;
    for (final u in _product.units) {
      if (u.id == _unitId) {
        unit = u;
        break;
      }
    }
    final loc = _selectedLocation;
    final hasLabel = (loc?.barcode ?? '').isNotEmpty;
    final place = _selectedPlace;

    final payload = <String, dynamic>{
      'product_code': _product.productCode,
      'barcode': _product.barcode,
      'counted_qty': qty,
      // Sem product_unit_id o ERP acha a unidade do produto pela sigla.
      'product_unit_id': unit?.productUnitId,
      'unit': unit?.unit ?? 'UN',
      'fator': unit?.factor ?? 1,
      // Sem etiqueta escolhida, conta na localização atual do produto.
      'product_location_id':
          place?.id ?? (hasLabel ? null : _product.locationId),
      'location_barcode_id': place == null ? loc?.id : null,
      'location': place?.label ??
          loc?.label ??
          (_product.locationLabel.isEmpty ? null : _product.locationLabel),
      'location_barcode': place == null ? loc?.barcode : null,
      'lot_id': _lotId,
      'notes': _notes.text.trim().isEmpty
          ? 'Contagem via app coletor'
          : _notes.text.trim(),
    };

    await _run(() async {
      await _api.saveCount(widget.inventoryId, payload);
      if (mounted) Navigator.of(context).pop(true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = _product;
    final currentLocation =
        p.locationLabel.isEmpty ? 'Sem localização' : p.locationLabel;

    return Scaffold(
      appBar: AppBar(title: const Text('Contagem')),
      body: AbsorbPointer(
        absorbing: _busy,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_busy) const LinearProgressIndicator(),
              Text(p.description, style: theme.textTheme.titleLarge),
              const SizedBox(height: 12),
              Row(
                children: [
                  _InfoTile(label: 'SKU', value: p.productCode),
                  const SizedBox(width: 12),
                  _InfoTile(
                    label: 'Estoque',
                    value: formatQty(p.stockQty),
                    highlight: p.stockStatus == 'SEM_ESTOQUE' ||
                        p.stockStatus == 'ABAIXO_MINIMO',
                  ),
                ],
              ),
              if (p.barcode != null) ...[
                const SizedBox(height: 8),
                Text('Barcode: ${p.barcode}', style: theme.textTheme.bodySmall),
              ],
              const Divider(height: 32),

              // Localização
              Text('Localização', style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text('Atual: $currentLocation'),
              const SizedBox(height: 12),
              TextField(
                controller: _locationInput,
                textCapitalization: TextCapitalization.characters,
                onSubmitted: _applyLocationBarcode,
                decoration: InputDecoration(
                  labelText: 'Escanear localização',
                  hintText: 'LOC-BIN-000343',
                  prefixIcon: const Icon(Icons.place_outlined),
                  suffixIcon: IconButton(
                    tooltip: 'Câmera',
                    icon: const Icon(Icons.qr_code_scanner),
                    onPressed: _scanLocation,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _LocationSearchField(
                key: ValueKey('locsearch-$_locFieldKey-${_locations.length}'),
                locations: _locations,
                initial: _selectedLocation,
                onSelected: (l) => _pickLocation(l?.id),
              ),
              if (_byLocation && _places.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('place-$_placeId-${_places.length}'),
                  isExpanded: true,
                  initialValue: _placeId,
                  decoration: const InputDecoration(
                    labelText: 'Locais deste produto',
                    prefixIcon: Icon(Icons.inventory_2_outlined),
                  ),
                  hint: const Text('Escolher um local que o produto já tem'),
                  items: _places
                      .map((pl) => DropdownMenuItem(
                            value: pl.id,
                            child: Text(
                              '${pl.isPrimary ? '★ ' : ''}${pl.label} — saldo ${formatQty(pl.qty)}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ))
                      .toList(),
                  onChanged: _pickPlace,
                ),
              ],
              if (_locBalance != null) ...[
                const SizedBox(height: 6),
                Text('$_locBalance · a contagem fica neste local',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.primary)),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _updateLocation,
                  icon: const Icon(Icons.edit_location_alt_outlined),
                  label: const Text('Gravar como localização do produto'),
                ),
              ),
              const Divider(height: 32),

              // Unidade e lote
              DropdownButtonFormField<String>(
                key: ValueKey('unit-$_unitId-${p.units.length}'),
                isExpanded: true,
                initialValue: _unitId,
                decoration: const InputDecoration(labelText: 'Unidade'),
                hint: const Text('UN x 1'),
                items: p.units
                    .map((u) =>
                        DropdownMenuItem(value: u.id, child: Text(u.label)))
                    .toList(),
                onChanged: (v) => setState(() => _unitId = v),
              ),
              Wrap(
                children: [
                  TextButton.icon(
                    onPressed: _createUnit,
                    icon: const Icon(Icons.add),
                    label: const Text('Criar unidade'),
                  ),
                  TextButton.icon(
                    onPressed: _selectedUnit == null ? null : _editUnit,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Editar unidade'),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              if (AccessService.instance.useLots) ...[
                DropdownButtonFormField<String?>(
                  key: ValueKey('lot-$_lotId-${p.lots.length}'),
                  isExpanded: true,
                  initialValue: _lotId,
                  decoration: const InputDecoration(labelText: 'Lote'),
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                          p.lots.isEmpty ? 'Sem lote encontrado' : 'Sem lote'),
                    ),
                    ...p.lots.map((l) => DropdownMenuItem<String?>(
                          value: l.id,
                          child: Text(l.label, overflow: TextOverflow.ellipsis),
                        )),
                  ],
                  onChanged: (v) {
                    setState(() => _lotId = v);
                    _refreshLocBalance();
                  },
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _createLot,
                    icon: const Icon(Icons.add),
                    label: const Text('Criar lote para este produto'),
                  ),
                ),
              ],
              const Divider(height: 32),

              // Quantidade
              TextField(
                controller: _qty,
                focusNode: _qtyFocus,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                style: theme.textTheme.headlineSmall,
                decoration: const InputDecoration(
                  labelText: 'Quantidade contada',
                ),
                onSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                maxLines: 2,
                decoration:
                    const InputDecoration(labelText: 'Observação (opcional)'),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56)),
                onPressed: _save,
                icon: const Icon(Icons.check),
                label: const Text('Salvar contagem'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _InfoTile({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: theme.textTheme.labelMedium),
            const SizedBox(height: 4),
            Text(
              value,
              style: theme.textTheme.titleMedium?.copyWith(
                color: highlight ? theme.colorScheme.error : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UnitForm {
  final bool deactivate;
  final UnitOption? unit;
  final double? factor;
  final String barcode;
  final bool standard;

  _UnitForm({
    required this.deactivate,
    required this.unit,
    required this.factor,
    required this.barcode,
    required this.standard,
  });
}

/// "Localização da contagem": digite parte do nome (local, corredor,
/// prateleira…) ou da etiqueta LOC- e escolha na lista.
class _LocationSearchField extends StatelessWidget {
  final List<LocationOption> locations;
  final LocationOption? initial;
  final ValueChanged<LocationOption?> onSelected;

  const _LocationSearchField({
    super.key,
    required this.locations,
    required this.initial,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Autocomplete<LocationOption>(
      initialValue: TextEditingValue(text: initial?.label ?? ''),
      displayStringForOption: (l) => l.label,
      optionsBuilder: (value) {
        final words = foldText(value.text.trim())
            .split(RegExp(r'\s+'))
            .where((w) => w.isNotEmpty)
            .toList();
        if (words.isEmpty) return locations.take(50);
        return locations.where((l) {
          final hay = foldText('${l.label} ${l.barcode}');
          return words.every(hay.contains);
        }).take(50);
      },
      onSelected: onSelected,
      fieldViewBuilder: (context, controller, focus, onSubmit) =>
          ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, _, __) => TextField(
          controller: controller,
          focusNode: focus,
          onChanged: (t) {
            if (t.isEmpty) onSelected(null);
          },
          decoration: InputDecoration(
            labelText: 'Localização da contagem',
            hintText: 'Digite para buscar (ex.: depósito corredor 2)',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Limpar',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      controller.clear();
                      onSelected(null);
                    },
                  ),
          ),
        ),
      ),
    );
  }
}
