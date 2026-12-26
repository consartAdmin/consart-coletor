import 'dart:async';

import 'package:flutter/material.dart';

import 'access_page.dart';
import 'access_service.dart';
import 'api_service.dart';
import 'home_page.dart';
import 'login_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ApiService.instance.load();
  await AccessService.instance.load();
  // Confere a chave na Consart sem segurar a abertura. Chave revogada: a sessão
  // cai e a próxima chamada ao ERP leva o usuário de volta ao login.
  unawaited(AccessService.instance.recheck());
  runApp(const ColetorApp());
}

/// Sem chave de aplicativo válida o Coletor não abre: fica na tela da chave.
/// Se a chave for removida ou revogada (conferência na abertura), volta para ela.
class ColetorApp extends StatefulWidget {
  const ColetorApp({super.key});

  /// Primeira tela: chave → login → início.
  static Widget startPage() {
    if (!AccessService.instance.hasKey) return const AccessPage(required: true);
    return ApiService.instance.isLoggedIn ? const HomePage() : const LoginPage();
  }

  @override
  State<ColetorApp> createState() => _ColetorAppState();
}

class _ColetorAppState extends State<ColetorApp> {
  final _navigator = GlobalKey<NavigatorState>();
  late bool _hadKey;

  @override
  void initState() {
    super.initState();
    _hadKey = AccessService.instance.hasKey;
    AccessService.instance.addListener(_onAccess);
  }

  @override
  void dispose() {
    AccessService.instance.removeListener(_onAccess);
    super.dispose();
  }

  void _onAccess() {
    final hasKey = AccessService.instance.hasKey;
    if (_hadKey && !hasKey) {
      _navigator.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AccessPage(required: true)),
        (_) => false,
      );
    }
    _hadKey = hasKey;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF1F4E8C));
    return MaterialApp(
      navigatorKey: _navigator,
      title: 'CONSART Coletor',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: scheme,
        useMaterial3: true,
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          isDense: true,
        ),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1F4E8C),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          isDense: true,
        ),
      ),
      home: ColetorApp.startPage(),
    );
  }
}
