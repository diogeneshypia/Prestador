import 'package:flutter/material.dart';

import '../models/app_models.dart';
import '../repositories/app_repository.dart';
import '../services/attachment_service.dart';
import '../services/app_preferences.dart';
import '../services/auth_service.dart';
import '../services/backup_service.dart';
import '../services/cloud_backup_service.dart';
import '../services/pdf_service.dart';
import '../services/subscription_service.dart';
import '../utils/app_constants.dart';
import '../utils/app_responsive.dart';
import 'agenda_screen.dart';
import 'backup_screen.dart';
import 'contacts_screen.dart';
import 'dashboard_screen.dart';
import 'finance_screen.dart';
import 'materials_screen.dart';
import 'plans_screen.dart';
import 'premium_promo_screen.dart';
import 'quote_calculator_screen.dart';
import 'reports_screen.dart';
import 'services_screen.dart';
import 'settings_screen.dart';
import 'work_orders_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.repository,
    required this.initialSettings,
    required this.authService,
    required this.pdfService,
    required this.attachmentService,
    required this.backupService,
    required this.cloudBackupService,
    required this.subscriptionService,
    required this.preferences,
    required this.onThemeChanged,
  });

  final AppRepository repository;
  final CompanySettings initialSettings;
  final AuthService authService;
  final PdfService pdfService;
  final AttachmentService attachmentService;
  final BackupService backupService;
  final CloudBackupService cloudBackupService;
  final SubscriptionService subscriptionService;
  final AppPreferences preferences;
  final ValueChanged<bool> onThemeChanged;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  late CompanySettings _settings = widget.initialSettings;
  int _index = 0;
  bool _syncingSubscription = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncSubscription();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncSubscription();
    }
  }

  Future<void> _syncSubscription() async {
    if (_syncingSubscription) return;
    _syncingSubscription = true;
    try {
      await widget.subscriptionService.verifySubscription();
      if (mounted) setState(() {});
    } finally {
      _syncingSubscription = false;
    }
  }

  Future<void> _reloadSettings() async {
    final settings = await widget.repository.getSettings();
    if (!mounted) return;
    setState(() => _settings = settings);
    widget.onThemeChanged(settings.isDarkMode);
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      DashboardScreen(
        repository: widget.repository,
        pdfService: widget.pdfService,
        attachmentService: widget.attachmentService,
        subscriptionService: widget.subscriptionService,
        onBlocked: _showPremium,
        onOpenTab: (index) => setState(() => _index = index),
        onOpenFinance: () =>
            _openPage(FinanceScreen(repository: widget.repository)),
        onOpenMaterials: () => _openPage(
          MaterialsScreen(
            repository: widget.repository,
            attachmentService: widget.attachmentService,
          ),
        ),
      ),
      ContactsScreen(
        repository: widget.repository,
        attachmentService: widget.attachmentService,
        subscriptionService: widget.subscriptionService,
        onBlocked: _showPremium,
      ),
      QuoteCalculatorScreen(
        repository: widget.repository,
        subscriptionService: widget.subscriptionService,
        onBlocked: _showPremium,
      ),
      WorkOrdersScreen(
        repository: widget.repository,
        pdfService: widget.pdfService,
        attachmentService: widget.attachmentService,
        subscriptionService: widget.subscriptionService,
        onBlocked: _showPremium,
      ),
      AgendaScreen(
        repository: widget.repository,
        attachmentService: widget.attachmentService,
      ),
      _MoreScreen(
        repository: widget.repository,
        settings: _settings,
        authService: widget.authService,
        pdfService: widget.pdfService,
        backupService: widget.backupService,
        cloudBackupService: widget.cloudBackupService,
        attachmentService: widget.attachmentService,
        subscriptionService: widget.subscriptionService,
        preferences: widget.preferences,
        reloadSettings: _reloadSettings,
        openPage: _openPage,
      ),
    ];

    final res = AppResponsive(context);
    return Scaffold(
      body: SafeArea(child: screens[_index]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        labelBehavior: res.isPhone
            ? NavigationDestinationLabelBehavior.onlyShowSelected
            : NavigationDestinationLabelBehavior.alwaysShow,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'Início',
          ),
          NavigationDestination(
            icon: Icon(Icons.contacts_outlined),
            selectedIcon: Icon(Icons.contacts),
            label: 'Contatos',
          ),
          NavigationDestination(
            icon: Icon(Icons.calculate_outlined),
            selectedIcon: Icon(Icons.calculate),
            label: 'Calcular',
          ),
          NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon: Icon(Icons.assignment),
            label: 'OS',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month),
            label: 'Agenda',
          ),
          NavigationDestination(
            icon: Icon(Icons.menu),
            selectedIcon: Icon(Icons.apps),
            label: 'Mais',
          ),
        ],
      ),
    );
  }

  Future<void> _openPage(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) await _reloadSettings();
  }

  Future<void> _showPremium(String message) async {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PremiumPromoScreen(
          onContinueFree: () async => Navigator.pop(context),
          openPlans: () async {
            await Navigator.of(context).pushReplacement(
              MaterialPageRoute(
                builder: (_) => PlansScreen(
                  subscriptionService: widget.subscriptionService,
                ),
              ),
            );
          },
          onSubscribeNow: () async {
            final result = await widget.subscriptionService.openCheckout(
              MercadoPagoPlan.proMonthly,
            );
            if (!mounted) return;
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(result.message)));
          },
          onVerifyPaid: () async {
            final result = await widget.subscriptionService
                .verifySubscription();
            if (!mounted) return;
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(result.message)));
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }
}

class _MoreScreen extends StatelessWidget {
  const _MoreScreen({
    required this.repository,
    required this.settings,
    required this.authService,
    required this.pdfService,
    required this.backupService,
    required this.cloudBackupService,
    required this.attachmentService,
    required this.subscriptionService,
    required this.preferences,
    required this.reloadSettings,
    required this.openPage,
  });

  final AppRepository repository;
  final CompanySettings settings;
  final AuthService authService;
  final PdfService pdfService;
  final BackupService backupService;
  final CloudBackupService cloudBackupService;
  final AttachmentService attachmentService;
  final SubscriptionService subscriptionService;
  final AppPreferences preferences;
  final Future<void> Function() reloadSettings;
  final Future<void> Function(Widget page) openPage;

  @override
  Widget build(BuildContext context) {
    final items = [
      _MenuItem(
        title: 'Insumos e estoque',
        subtitle: 'Materiais, reposição e histórico',
        icon: Icons.inventory_2_outlined,
        page: MaterialsScreen(
          repository: repository,
          attachmentService: attachmentService,
        ),
      ),
      _MenuItem(
        title: 'Serviços cadastrados',
        subtitle: 'Serviços prontos com custos e materiais',
        icon: Icons.handyman_outlined,
        page: ServicesScreen(repository: repository),
      ),
      _MenuItem(
        title: 'Financeiro',
        subtitle: 'Receitas, despesas, lucro e parcelas',
        icon: Icons.account_balance_wallet_outlined,
        page: FinanceScreen(repository: repository),
      ),
      _MenuItem(
        title: 'Relatórios',
        subtitle: 'Indicadores, rankings e exportação',
        icon: Icons.bar_chart_outlined,
        page: ReportsScreen(
          repository: repository,
          pdfService: pdfService,
          subscriptionService: subscriptionService,
        ),
      ),
      _MenuItem(
        title: 'Planos',
        subtitle: 'Free, Pro e Premium',
        icon: Icons.workspace_premium_outlined,
        page: PlansScreen(subscriptionService: subscriptionService),
      ),
      _MenuItem(
        title: 'Backup e restauração',
        subtitle: settings.lastCloudBackupAt == null
            ? 'Backup manual em nuvem'
            : 'Último backup em nuvem salvo',
        icon: Icons.cloud_upload_outlined,
        page: BackupScreen(
          cloudBackupService: cloudBackupService,
          subscriptionService: subscriptionService,
        ),
      ),
      _MenuItem(
        title: 'Configurações',
        subtitle: 'Dados da empresa, OS, plano e backup',
        icon: Icons.settings_outlined,
        page: SettingsScreen(
          repository: repository,
          authService: authService,
          backupService: backupService,
          cloudBackupService: cloudBackupService,
          attachmentService: attachmentService,
          subscriptionService: subscriptionService,
          preferences: preferences,
          onSaved: reloadSettings,
        ),
      ),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('GestUpSystem Prestador')),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        itemBuilder: (context, index) {
          final item = items[index];
          return Card(
            child: ListTile(
              leading: Icon(item.icon),
              title: Text(item.title),
              subtitle: Text(item.subtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openPage(item.page),
            ),
          );
        },
        separatorBuilder: (_, _) => const SizedBox(height: 6),
        itemCount: items.length,
      ),
    );
  }
}

class _MenuItem {
  _MenuItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.page,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Widget page;
}
