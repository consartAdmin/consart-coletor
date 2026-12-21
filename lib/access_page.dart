import 'package:flutter/material.dart';

import 'access_service.dart';
import 'api_service.dart';
import 'scanner_page.dart';

/// Configurar acesso: chave de aplicativo da Consart (ou, sem chave, o endereço
/// do ERP à mão). Devolve true (Navigator.pop) se o acesso mudou.
class AccessPage extends StatefulWidget {
  const AccessPage({super.key});

  @override
  State<AccessPage> createState() => _AccessPageState();
}

class _AccessPageState extends State<AccessPage> {
  final _access = AccessService.instance;
  final _api = ApiService.instance;
  final _key = TextEditingController();
  late final _server = TextEditingController(text: _api.serverUrl);
  bool _loading = false;
  bool _changed = false;
  String? _error;

  @override
  void dispose() {
    _key.dispose();
    _server.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, String ok) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await action();
      _changed = true;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok)));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _scan() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(
          builder: (_) => const ScannerPage(title: 'Ler QR Code da chave')),
    );
    if (code == null || !mounted) return;
    _key.text = code.trim();
    await _connect();
  }

  Future<void> _connect() => _run(() => _access.configure(_key.text),
      'Conectado a ${_access.companyName ?? 'empresa'}.');

  Future<void> _remove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remover chave?'),
        content: const Text(
            'O app deixa de conferir a chave na Consart. Para usar outra empresa, configure uma nova chave.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remover')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      await _access.clear();
      await _api.logout();
    }, 'Chave removida.');
  }

  Future<void> _saveServer() => _run(() async {
        if (ApiService.normalizeServer(_server.text).isEmpty) {
          throw ApiException('Informe o endereço do ERP.');
        }
        await _access.clear();
        await _api.setServer(_server.text);
      }, 'Endereço salvo.');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
        appBar: AppBar(
          title: const Text('Configurar acesso'),
          leading: BackButton(
              onPressed: () => Navigator.of(context).pop(_changed)),
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Card(
              child: ListTile(
                leading: Icon(
                    _access.hasKey ? Icons.verified_outlined : Icons.dns_outlined,
                    color: theme.colorScheme.primary),
                title: Text(_access.hasKey
                    ? 'Conectado a ${_access.companyName ?? ''}'
                    : 'Sem chave configurada'),
                subtitle: Text([
                  if (_access.keyLabel?.isNotEmpty == true) _access.keyLabel!,
                  _api.serverUrl,
                ].join('\n')),
              ),
            ),
            const SizedBox(height: 20),
            Text('Chave do aplicativo', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
                'Peça a chave à Consart. Cole aqui ou leia o QR Code. O login do ERP continua sendo pedido.',
                style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
            TextField(
              controller: _key,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Chave',
                hintText: 'app_...',
                prefixIcon: Icon(Icons.key_outlined),
              ),
              onSubmitted: (_) => _connect(),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _loading ? null : _scan,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Ler QR Code'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: _loading ? null : _connect,
                  child: _loading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.5))
                      : const Text('Conectar'),
                ),
              ),
            ]),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            if (_access.hasKey) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: _loading ? null : _remove,
                icon: const Icon(Icons.link_off),
                label: const Text('Remover chave deste aparelho'),
              ),
            ],
            const SizedBox(height: 16),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('Sem chave: informar o endereço do ERP',
                  style: theme.textTheme.bodyMedium),
              children: [
                TextField(
                  controller: _server,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Endereço do ERP',
                    hintText: 'https://erp.consart.com.br/empresa',
                    prefixIcon: Icon(Icons.dns_outlined),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton(
                    onPressed: _loading ? null : _saveServer,
                    child: const Text('Salvar endereço'),
                  ),
                ),
              ],
            ),
          ],
        ),
    );
  }
}
