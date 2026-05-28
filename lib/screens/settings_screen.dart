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
import 'backup_screen.dart';
import 'onboarding_screen.dart';
import 'plans_screen.dart';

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
      _name,
      _document,
      _phone,
      _whatsapp,
      _email,
      _address,
      _zipCode,
      _mapLink,
      _legal,
      _prefix,
      _nextNumber,
      _message,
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
            _SectionTitle('Dados da empresa/prestador'),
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
                prefixIcon: Icon(Icons.mail_outline),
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
            const SizedBox(height: 16),
            _LogoPicker(
              path: _logoPath,
              onPick: () => _pickStandalone('logo'),
              onRemove: () => setState(() => _logoPath = null),
            ),
            const SizedBox(height: 16),
            _SectionTitle('Numeração da OS'),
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
                    decoration: const InputDecoration(
                      labelText: 'Próximo número',
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: AppFormatters.integerInput,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _SectionTitle('Mensagens e aceite'),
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
            SwitchListTile(
              value: _useDefaultSignature,
              onChanged: (value) =>
                  setState(() => _useDefaultSignature = value),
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
            const SizedBox(height: 16),
            _SectionTitle('Preferências e plano'),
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
              value: _darkMode,
              onChanged: (value) => setState(() => _darkMode = value),
              title: const Text('Tema escuro'),
              secondary: const Icon(Icons.dark_mode_outlined),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.workspace_premium_outlined),
                title: Text('Plano atual: ${_plan.toUpperCase()}'),
                subtitle: const Text(
                  'Gerenciar assinatura e restaurar compras',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PlansScreen(
                      subscriptionService: widget.subscriptionService,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            _SectionTitle('Backup e conta'),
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
              ],
            ),
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(widget.authService.currentUser?.email ?? 'Conta'),
                subtitle: const Text(
                  'Login obrigatório por Firebase Authentication',
                ),
                trailing: TextButton.icon(
                  onPressed: _signOut,
                  icon: const Icon(Icons.logout),
                  label: const Text('Sair'),
                ),
              ),
            ),
            const SizedBox(height: 16),
            _SectionTitle('Publicação futura'),
            const Card(
              child: ListTile(
                leading: Icon(Icons.policy_outlined),
                title: Text('Política de privacidade'),
                subtitle: Text(AppConstants.privacyPolicyTodo),
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('Versão do app'),
                subtitle: Text(
                  _packageInfo == null
                      ? '1.0.0'
                      : '${_packageInfo!.version}+${_packageInfo!.buildNumber}',
                ),
              ),
            ),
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

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(text, style: Theme.of(context).textTheme.titleLarge),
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
    final hasLogo =
        path != null && path!.isNotEmpty && File(path!).existsSync();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Logo da empresa',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            if (hasLogo)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(
                  File(path!),
                  height: 92,
                  width: 160,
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
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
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
