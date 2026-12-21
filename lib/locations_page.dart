import 'package:flutter/material.dart';
import 'api_service.dart';
import 'models.dart';
import 'scanner_page.dart';

/// Consultar locais: lê o código de barras (ou SKU) do produto e mostra em
/// quais localizações ele está e o saldo em cada uma.
class LocationsPage extends StatefulWidget {
  const LocationsPage({super.key});

  @override
  State<LocationsPage> createState() => _LocationsPageState();
}

class _LocationsPageState extends State<LocationsPage> {
  final _api = ApiService.instance;
  final _code = TextEditingController();
  Product? _product;
  List<ProductPlace> _places = [];
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const ScannerPage()),
    );
    if (code != null) {
      _code.text = code;
      await _lookup(code);
    }
  }

  Future<void> _lookup(String raw) async {
    final code = raw.trim();
    if (code.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final p = await _api.findProduct(code);
      if (p == null) {
        setState(() {
          _product = null;
          _places = [];
          _error = 'Produto não encontrado: $code';
        });
        return;
      }
      final places = await _api.productPlaces(p.productCode);
      if (!mounted) return;
      setState(() {
        _product = p;
        _places = places;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = _product;
    final total = _places.fold<double>(0, (a, x) => a + x.qty);
    return Scaffold(
      appBar: AppBar(title: const Text('Consultar locais')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(64),
                  textStyle: theme.textTheme.titleMedium),
              onPressed: _busy ? null : _scan,
              icon: const Icon(Icons.qr_code_scanner, size: 28),
              label: const Text('Ler código de barras do produto'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _code,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: _lookup,
              decoration: InputDecoration(
                labelText: 'Barcode ou SKU do produto',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_forward),
                  onPressed: () => _lookup(_code.text),
                ),
              ),
            ),
            if (_busy) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
            ],
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            if (p != null) ...[
              const SizedBox(height: 20),
              Text(p.description, style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text('SKU ${p.productCode} · Estoque ${formatQty(p.stockQty)}'
                  ' · Nos locais ${formatQty(total)}'),
              const SizedBox(height: 12),
              if (_places.isEmpty)
                const Text('Este produto ainda não tem localização.')
              else
                ..._places.map((pl) => Card(
                      child: ListTile(
                        leading: Icon(
                          pl.isPrimary ? Icons.star : Icons.place_outlined,
                          color: pl.isPrimary ? Colors.amber : null,
                        ),
                        title: Text(pl.label),
                        subtitle: pl.isPrimary
                            ? const Text('Localização principal')
                            : null,
                        trailing: Text(formatQty(pl.qty),
                            style: theme.textTheme.titleLarge),
                      ),
                    )),
            ],
          ],
        ),
      ),
    );
  }
}
