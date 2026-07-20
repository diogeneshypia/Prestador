import 'dart:io';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../models/app_models.dart';
import '../repositories/app_repository.dart';
import '../services/app_preferences.dart';
import '../services/attachment_service.dart';
import '../services/auth_service.dart';
import '../services/backup_service.dart';
import '../services/cloud_backup_service.dart';
import '../services/location_service.dart';
import '../services/subscription_service.dart';
import '../utils/app_constants.dart';
import '../utils/app_formatters.dart';
import '../utils/app_launchers.dart';
import '../utils/app_responsive.dart';
import 'backup_screen.dart';
import 'onboarding_screen.dart';
import 'plans_screen.dart';
import '../widgets/update_dialog.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.repository,
    required this.authService,
    required this.backupService,
    required this.cloudBackupService,
    this.attachmentService,
    required this.subscriptionService,
    required this.preferences,
    required this.onSaved,
  });

  final AppRepository repository;
  final AuthService authService;
  final BackupService backupService;
  final CloudBackupService cloudBackupService;
  final AttachmentService? attachmentService;
  final SubscriptionService subscriptionService;
  final AppPreferences preferences;
  final Future<void> Function() onSaved;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _locationService = LocationService();
  CompanySettings? _settings;
  PackageInfo? _packageInfo;
  late final _name = TextEditingController();
  late final _document = TextEditingController();
  late final _phone = TextEditingController();
  late final _whatsapp = TextEditingController();
  late final _email = TextEditingController();
  late final _address = TextEditingController();
  late final _zipCode = TextEditingController();
  late final _mapLink = TextEditingController();
  late final _legal = TextEditingController();
  late final _prefix = TextEditingController();
  late final _nextNumber = TextEditingController();
  late final _message = TextEditingController();
  String _currency = 'BRL';
  String _plan = 'free';
  bool _darkMode = false;
  bool _useDefaultSignature = false;
  String? _logoPath;
  String? _signaturePath;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in [
      _name, _document, _phone, _whatsapp, _email,
      _address, _zipCode, _mapLink,
      _legal, _prefix, _nextNumber, _message,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final settings = await widget.repository.getSettings();
    final packageInfo = await PackageInfo.fromPlatform();
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _packageInfo = packageInfo;
      _name.text = settings.name.isEmpty ? AppConstants.appName : settings.name;
      _document.text = settings.document ?? '';
      _phone.text = settings.phone ?? '';
      _whatsapp.text = settings.whatsapp ?? '';
      _email.text = settings.email ?? '';
      _address.text = settings.address ?? '';
      _zipCode.text = settings.zipCode ?? '';
      _mapLink.text = settings.mapLink ?? '';
      _legal.text = settings.legalNotes ?? AppConstants.defaultLegalNotes;
      _prefix.text = settings.osPrefix;
      _nextNumber.text = settings.nextOsNumber.toString();
      _message.text = settings.whatsappMessage.isEmpty
          ? AppConstants.defaultWhatsappMessage
          : settings.whatsappMessage;
      _currency = settings.currency;
      _darkMode = settings.isDarkMode;
      _useDefaultSignature = settings.useDefaultSignature;
      _logoPath = settings.logoPath;
      _signaturePath = settings.defaultSignaturePath;
      _plan = settings.plan;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_settings == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Configurações'),
        actions: [
          IconButton(
            tooltip: 'Salvar',
            onPressed: _save,
            icon: const Icon(Icons.save),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            _buildCompanyCard(scheme),
            const SizedBox(height: 16),
            _buildOsNumbering(),
            const SizedBox(height: 16),
            _buildMessagesAndSignature(),
            const SizedBox(height: 16),
            _buildPreferences(),
            const SizedBox(height: 16),
            _buildBackupAndAccount(),
            const SizedBox(height: 16),
            _buildAppInfo(),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save),
            label: const Text('Salvar configurações'),
          ),
        ),
      ),
    );
  }

  Widget _buildCompanyCard(ColorScheme scheme) {
    return Card(
      elevation: 2,
      shadowColor: scheme.primary.withValues(alpha: 0.3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.primary.withValues(alpha: 0.4), width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.business, color: scheme.primary, size: 28),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Dados da empresa',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const Icon(Icons.badge_outlined, color: Colors.grey),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Nome, documentos, contato e logo do prestador',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
            ),
            const SizedBox(height: 16),
            _LogoPicker(
              path: _logoPath,
              onPick: () => _pickStandalone('logo'),
              onRemove: () => setState(() => _logoPath = null),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'Nome da empresa/prestador',
                prefixIcon: Icon(Icons.business_outlined),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Informe o nome.'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _document,
              decoration: const InputDecoration(
                labelText: 'CPF/CNPJ',
                prefixIcon: Icon(Icons.article_outlined),
              ),
              inputFormatters: [AppFormatters.cpfCnpjMask()],
              validator: (value) =>
                  AppFormatters.isValidCpfCnpjSize(value ?? '')
                  ? null
                  : 'CPF/CNPJ incompleto.',
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _phone,
                    decoration: const InputDecoration(labelText: 'Telefone'),
                    keyboardType: TextInputType.phone,
                    inputFormatters: [AppFormatters.phoneMask()],
                    validator: (value) =>
                        AppFormatters.isValidPhoneSize(value ?? '')
                        ? null
                        : 'Telefone deve ter DDD.',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _whatsapp,
                    decoration: const InputDecoration(labelText: 'WhatsApp'),
                    keyboardType: TextInputType.phone,
                    inputFormatters: [AppFormatters.phoneMask()],
                    validator: (value) =>
                        AppFormatters.isValidPhoneSize(value ?? '')
                        ? null
                        : 'WhatsApp deve ter DDD.',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _email,
              decoration: const InputDecoration(
                labelText: 'E-mail',
                prefixIcon: Icon(Icons.mail_outlined),
              ),
              keyboardType: TextInputType.emailAddress,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _address,
              decoration: const InputDecoration(
                labelText: 'Endereço',
                prefixIcon: Icon(Icons.home_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _zipCode,
              decoration: const InputDecoration(
                labelText: 'CEP',
                prefixIcon: Icon(Icons.markunread_mailbox_outlined),
                hintText: '00000-000',
              ),
              keyboardType: TextInputType.number,
              inputFormatters: [AppFormatters.cepMask()],
              validator: (value) => AppFormatters.isValidCepSize(value ?? '')
                  ? null
                  : 'CEP incompleto.',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _mapLink,
              decoration: const InputDecoration(
                labelText: 'Link/localização',
                prefixIcon: Icon(Icons.location_on_outlined),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => AppLaunchers.maps(
                    _mapLink.text.trim().isNotEmpty
                        ? _mapLink.text
                        : _address.text,
                  ),
                  icon: const Icon(Icons.map_outlined),
                  label: const Text('Abrir no mapa'),
                ),
                OutlinedButton.icon(
                  onPressed: _useCurrentLocation,
                  icon: const Icon(Icons.my_location_outlined),
                  label: const Text('Usar localização atual'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOsNumbering() {
    return Card(
      child: ExpansionTile(
        leading: const Icon(Icons.tag),
        title: const Text('Numeração da OS'),
        subtitle: const Text('Prefixo e próximo número'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _prefix,
                  decoration: const InputDecoration(labelText: 'Prefixo'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _nextNumber,
                  decoration: const InputDecoration(labelText: 'Próximo número'),
                  keyboardType: TextInputType.number,
                  inputFormatters: AppFormatters.integerInput,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMessagesAndSignature() {
    return Card(
      child: ExpansionTile(
        leading: const Icon(Icons.message_outlined),
        title: const Text('Mensagens e documentos'),
        subtitle: const Text('WhatsApp, termos legais e assinatura'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          TextFormField(
            controller: _message,
            decoration: const InputDecoration(
              labelText: 'Modelo de mensagem para WhatsApp',
              prefixIcon: Icon(Icons.message_outlined),
            ),
            minLines: 2,
            maxLines: 4,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _legal,
            decoration: const InputDecoration(
              labelText: 'Observações legais para PDF',
              prefixIcon: Icon(Icons.gavel_outlined),
            ),
            minLines: 3,
            maxLines: 5,
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _useDefaultSignature,
            onChanged: (value) => setState(() => _useDefaultSignature = value),
            title: const Text('Usar assinatura padrão da empresa'),
            secondary: const Icon(Icons.draw_outlined),
          ),
          if (_useDefaultSignature)
            OutlinedButton.icon(
              onPressed: () => _pickStandalone('signature'),
              icon: const Icon(Icons.draw_outlined),
              label: Text(
                _signaturePath == null
                    ? 'Selecionar assinatura padrão'
                    : 'Alterar assinatura padrão',
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPreferences() {
    return Card(
      child: ExpansionTile(
        leading: const Icon(Icons.tune),
        title: const Text('Preferências e plano'),
        subtitle: const Text('Moeda, tema e assinatura'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        initiallyExpanded: true,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _currency,
            decoration: const InputDecoration(
              labelText: 'Moeda padrão',
              prefixIcon: Icon(Icons.currency_exchange),
            ),
            items: const [
              DropdownMenuItem(value: 'BRL', child: Text('Real')),
              DropdownMenuItem(value: 'EUR', child: Text('Euro')),
              DropdownMenuItem(value: 'USD', child: Text('Dólar')),
            ],
            onChanged: (value) => setState(() => _currency = value ?? 'BRL'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _darkMode,
            onChanged: (value) => setState(() => _darkMode = value),
            title: const Text('Tema escuro'),
            secondary: const Icon(Icons.dark_mode_outlined),
          ),
          _SubscriptionSettingsCard(
            snapshotFuture: widget.subscriptionService.snapshot(),
            accountEmail: widget.authService.currentUser?.email,
            onOpenPlans: _openPlans,
            onVerify: _verifySubscription,
            onManage: _openManageSubscription,
            onSupportEmail: _openSupportEmail,
            onSupportWhatsapp: _openSupportWhatsapp,
          ),
        ],
      ),
    );
  }

  Widget _buildBackupAndAccount() {
    return Card(
      child: ExpansionTile(
        leading: const Icon(Icons.cloud_outlined),
        title: const Text('Backup e conta'),
        subtitle: Text(
          widget.authService.currentUser?.email ?? 'Conta',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _exportBackup,
                icon: const Icon(Icons.backup_outlined),
                label: const Text('Backup local JSON'),
              ),
              OutlinedButton.icon(
                onPressed: _importBackup,
                icon: const Icon(Icons.restore_outlined),
                label: const Text('Restaurar local'),
              ),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => BackupScreen(
                      cloudBackupService: widget.cloudBackupService,
                      subscriptionService: widget.subscriptionService,
                    ),
                  ),
                ),
                icon: const Icon(Icons.cloud_upload_outlined),
                label: const Text('Backup na nuvem'),
              ),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => OnboardingScreen(
                      onFinish: () async => Navigator.pop(context),
                    ),
                  ),
                ),
                icon: const Icon(Icons.school_outlined),
                label: const Text('Rever tutorial'),
              ),
              OutlinedButton.icon(
                onPressed: _signOut,
                icon: const Icon(Icons.logout),
                label: const Text('Sair da conta'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(widget.authService.currentUser?.email ?? 'Conta'),
              subtitle: FutureBuilder<DateTime?>(
                future: widget.authService.backendConnectedAt(),
                builder: (context, snapshot) {
                  final warning = widget.authService.backendConnectionWarning;
                  if (warning != null) {
                    return Text(
                      warning,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    );
                  }
                  if (snapshot.data != null) {
                    return const Text('Servidor GestUpSystem conectado');
                  }
                  return const Text('Sessão do servidor não encontrada.');
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppInfo() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Sobre o app',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            leading: const Icon(Icons.system_update),
            title: const Text('Verificar atualização'),
            subtitle: Text(
              'Versão ${_packageInfo?.version ?? '1.0.0'}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showUpdateDialog(context),
          ),
        ),
        const SizedBox(height: 8),
        const Card(
          child: ListTile(
            leading: Icon(Icons.policy_outlined),
            title: Text('Política de privacidade'),
            subtitle: Text(AppConstants.privacyPolicyTodo),
          ),
        ),
      ],
    );
  }

  Future<void> _pickStandalone(String type) async {
    if (widget.attachmentService == null) return;
    final path = await widget.attachmentService!.pickStandaloneFile();
    if (path == null) return;
    final ext = path.toLowerCase();
    if (type == 'logo' &&
        !(ext.endsWith('.png') ||
            ext.endsWith('.jpg') ||
            ext.endsWith('.jpeg'))) {
      _showMessage('Selecione uma imagem PNG, JPG ou JPEG.');
      return;
    }
    final copied = await widget.attachmentService!.copyStandaloneFile(
      path,
      type,
    );
    setState(() {
      if (type == 'logo') {
        _logoPath = copied;
      } else {
        _signaturePath = copied;
      }
    });
  }

  Future<void> _useCurrentLocation() async {
    final result = await _locationService.currentLocationLink();
    if (!mounted) return;
    if (result.isSuccess) {
      setState(() => _mapLink.text = result.link!);
      _showMessage('Localização atual adicionada.');
    } else {
      _showMessage(result.error!);
    }
  }

  Future<void> _exportBackup() async {
    final file = await widget.backupService.exportBackup();
    await widget.backupService.shareBackup(file);
    _showMessage('Backup exportado: ${file.path}');
  }

  Future<void> _importBackup() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restaurar backup local'),
        content: const Text(
          'A restauração substitui os dados locais atuais pelo conteúdo do arquivo selecionado.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.restore),
            label: const Text('Restaurar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.backupService.importBackupFromPicker();
    await _load();
    _showMessage('Backup restaurado.');
  }

  Future<void> _openPlans() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            PlansScreen(subscriptionService: widget.subscriptionService),
      ),
    );
    await _load();
  }

  Future<void> _verifySubscription() async {
    final result = await widget.subscriptionService.verifySubscription();
    await _load();
    _showMessage(result.message);
  }

  Future<void> _openManageSubscription() async {
    final snapshot = await widget.subscriptionService.snapshot();
    final manageUrl = snapshot.manageUrl;
    if (manageUrl == null || manageUrl.trim().isEmpty) {
      _showMessage('Link de gerenciamento ainda não disponível.');
      return;
    }
    await AppLaunchers.web(manageUrl);
  }

  Future<void> _openSupportWhatsapp() async {
    if (AppConstants.subscriptionSupportWhatsapp.isEmpty) {
      _showMessage('WhatsApp de suporte ainda não configurado.');
      return;
    }
    await AppLaunchers.whatsapp(
      AppConstants.subscriptionSupportWhatsapp,
      message:
          'Olá, já paguei a assinatura do GestUpSystem Prestador e preciso ativar minha conta.',
    );
  }

  Future<void> _openSupportEmail() async {
    if (AppConstants.subscriptionSupportEmail.isEmpty) {
      _showMessage('E-mail de suporte ainda não configurado.');
      return;
    }
    await AppLaunchers.email(
      AppConstants.subscriptionSupportEmail,
      subject: 'Ativação de assinatura GestUpSystem',
      body:
          'Olá, já paguei a assinatura do GestUpSystem Prestador e preciso ativar minha conta.',
    );
  }

  Future<void> _signOut() async {
    await widget.authService.signOut();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    await widget.repository.saveSettings(
      CompanySettings(
        id: 'default',
        name: _name.text.trim().isEmpty
            ? AppConstants.appName
            : _name.text.trim(),
        document: _document.text.trim(),
        phone: _phone.text.trim(),
        whatsapp: _whatsapp.text.trim(),
        email: _email.text.trim(),
        address: _address.text.trim(),
        zipCode: _zipCode.text.trim(),
        mapLink: _mapLink.text.trim(),
        logoPath: _logoPath,
        legalNotes: _legal.text.trim(),
        osPrefix: _prefix.text.trim().isEmpty ? 'OS-' : _prefix.text.trim(),
        nextOsNumber: AppFormatters.parseInt(
          _nextNumber.text,
        ).clamp(1, 999999).toInt(),
        whatsappMessage: _message.text.trim().isEmpty
            ? AppConstants.defaultWhatsappMessage
            : _message.text.trim(),
        isDarkMode: _darkMode,
        currency: _currency,
        useDefaultSignature: _useDefaultSignature,
        defaultSignaturePath: _signaturePath,
        plan: _plan,
        lastCloudBackupAt: _settings?.lastCloudBackupAt,
      ),
    );
    await widget.onSaved();
    if (!mounted) return;
    _showMessage('Configurações salvas.');
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _SubscriptionSettingsCard extends StatelessWidget {
  const _SubscriptionSettingsCard({
    required this.snapshotFuture,
    required this.accountEmail,
    required this.onOpenPlans,
    required this.onVerify,
    required this.onManage,
    required this.onSupportWhatsapp,
    required this.onSupportEmail,
  });

  final Future<SubscriptionSnapshot> snapshotFuture;
  final String? accountEmail;
  final Future<void> Function() onOpenPlans;
  final Future<void> Function() onVerify;
  final Future<void> Function() onManage;
  final Future<void> Function() onSupportWhatsapp;
  final Future<void> Function() onSupportEmail;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<SubscriptionSnapshot>(
      future: snapshotFuture,
      builder: (context, snapshot) {
        final data = snapshot.data;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.workspace_premium_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Minha assinatura',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _InfoLine(
              label: 'Plano atual',
              value: data == null ? 'Carregando...' : data.plan.label,
            ),
            _InfoLine(
              label: 'Status',
              value: data?.statusLabel ?? 'Carregando...',
            ),
            _InfoLine(
              label: 'Vencimento',
              value: data?.expiresAt == null
                  ? 'Não informado'
                  : AppFormatters.date(data!.expiresAt!.toLocal()),
            ),
            _InfoLine(
              label: 'E-mail da conta',
              value: accountEmail ?? 'Conta não conectada',
            ),
            if (data != null && !data.backendConfigured) ...[
              const SizedBox(height: 8),
              Text(
                'Ativação automática ainda não configurada. Após pagar, toque em "Já paguei" e aguarde a confirmação pelo suporte.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: onOpenPlans,
                  icon: const Icon(Icons.workspace_premium_outlined),
                  label: const Text('Ver planos'),
                ),
                OutlinedButton.icon(
                  onPressed: onVerify,
                  icon: const Icon(Icons.verified_outlined),
                  label: const Text('Já paguei'),
                ),
                OutlinedButton.icon(
                  onPressed: onManage,
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Gerenciar assinatura'),
                ),
                OutlinedButton.icon(
                  onPressed: onSupportWhatsapp,
                  icon: const Icon(Icons.chat_outlined),
                  label: const Text('WhatsApp suporte'),
                ),
                OutlinedButton.icon(
                  onPressed: onSupportEmail,
                  icon: const Icon(Icons.mail_outline),
                  label: const Text('E-mail suporte'),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final res = AppResponsive(context);
    return Padding(
      padding: EdgeInsets.only(bottom: res.spacingSm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            flex: 2,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          SizedBox(width: res.spacingMd),
          Flexible(flex: 3, child: Text(value)),
        ],
      ),
    );
  }
}

class _LogoPicker extends StatelessWidget {
  const _LogoPicker({
    required this.path,
    required this.onPick,
    required this.onRemove,
  });

  final String? path;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final res = AppResponsive(context);
    final hasLogo =
        path != null && path!.isNotEmpty && File(path!).existsSync();
    return Card(
      child: Padding(
        padding: res.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Logo da empresa',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(height: res.spacingLg),
            if (hasLogo)
              ClipRRect(
                borderRadius: BorderRadius.circular(res.scale(8)),
                child: Image.file(
                  File(path!),
                  height: res.scale(92),
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Text('Imagem inválida.'),
                ),
              )
            else
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.image_outlined),
                title: Text('Nenhuma logo cadastrada'),
              ),
            SizedBox(height: res.spacingLg),
            Wrap(
              spacing: res.spacingMd,
              children: [
                FilledButton.icon(
                  onPressed: onPick,
                  icon: const Icon(Icons.image_search_outlined),
                  label: Text(hasLogo ? 'Trocar logo' : 'Selecionar logo'),
                ),
                if (hasLogo)
                  OutlinedButton.icon(
                    onPressed: onRemove,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Remover logo'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
