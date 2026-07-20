import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'database/app_database.dart';
import 'models/app_models.dart';
import 'repositories/app_repository.dart';
import 'screens/auth_gate.dart';
import 'services/app_preferences.dart';
import 'services/auth_service.dart';
import 'services/backend_auth_service.dart';
import 'services/seed_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  AppPreferences preferences;
  AuthService authService;
  AppRepository repository;
  CompanySettings settings;

  try {
    await initializeDateFormatting('pt_BR');
  } catch (_) {}

  try {
    preferences = AppPreferences();
    authService = AuthService(BackendAuthService(preferences: preferences));
  } catch (_) {
    preferences = AppPreferences();
    authService = AuthService(BackendAuthService(preferences: preferences));
  }

  authService.initialize().catchError((_) {});

  try {
    repository = AppRepository(AppDatabase.instance);
    await repository.initialize();
  } catch (e) {
    try {
      repository = AppRepository(AppDatabase.instance);
      await repository.initialize();
    } catch (_) {
      runApp(_errorApp('Erro ao abrir o banco de dados.\nReinstale o app e tente novamente.'));
      return;
    }
  }

  try {
    await SeedService(repository).seedIfNeeded();
  } catch (_) {}

  try {
    settings = await repository.getSettings();
  } catch (_) {
    settings = CompanySettings(
      id: 'default',
      name: 'GestUpSystem Prestador',
      osPrefix: 'OS-',
      nextOsNumber: 1,
      whatsappMessage: 'Olá, segue a Ordem de Serviço nº {{numero}} da GestUpSystem Prestador.',
      isDarkMode: false,
      currency: 'BRL',
      useDefaultSignature: false,
      plan: 'free',
    );
  }

  await authService.initialize();

  runApp(
    ServicoProApp(
      repository: repository,
      initialSettings: settings,
      authService: authService,
      preferences: preferences,
    ),
  );
}

Widget _errorApp(String message) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.red),
              const SizedBox(height: 16),
              Text(message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () => SystemNavigator.pop(),
                icon: const Icon(Icons.close),
                label: const Text('Fechar'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class ServicoProApp extends StatefulWidget {
  const ServicoProApp({
    super.key,
    required this.repository,
    required this.initialSettings,
    required this.authService,
    required this.preferences,
  });

  final AppRepository repository;
  final CompanySettings initialSettings;
  final AuthService authService;
  final AppPreferences preferences;

  @override
  State<ServicoProApp> createState() => _ServicoProAppState();
}

class _ServicoProAppState extends State<ServicoProApp> {
  late bool _darkMode = widget.initialSettings.isDarkMode;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GestUpSystem Prestador',
      debugShowCheckedModeBanner: false,
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      themeMode: _darkMode ? ThemeMode.dark : ThemeMode.light,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      home: AuthGate(
        repository: widget.repository,
        initialSettings: widget.initialSettings,
        authService: widget.authService,
        preferences: widget.preferences,
        onThemeChanged: (value) => setState(() => _darkMode = value),
      ),
    );
  }

  ThemeData _theme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0F766E),
      brightness: brightness,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      ),
      cardTheme: CardThemeData(
        margin: EdgeInsets.zero,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );
  }
}
