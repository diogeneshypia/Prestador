import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'database/app_database.dart';
import 'models/app_models.dart';
import 'repositories/app_repository.dart';
import 'screens/auth_gate.dart';
import 'services/app_preferences.dart';
import 'services/auth_service.dart';
import 'services/seed_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('pt_BR');

  final authService = AuthService();
  await authService.initialize();
  final repository = AppRepository(AppDatabase.instance);
  await repository.initialize();
  await SeedService(repository).seedIfNeeded();
  final settings = await repository.getSettings();
  final preferences = AppPreferences();

  runApp(
    ServicoProApp(
      repository: repository,
      initialSettings: settings,
      authService: authService,
      preferences: preferences,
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
