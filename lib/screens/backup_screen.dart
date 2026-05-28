import 'package:flutter/material.dart';

import '../services/cloud_backup_service.dart';
import '../services/subscription_service.dart';
import '../utils/app_formatters.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({
    super.key,
    required this.cloudBackupService,
    required this.subscriptionService,
  });

  final CloudBackupService cloudBackupService;
  final SubscriptionService subscriptionService;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _loading = false;
  DateTime? _lastBackupAt;

  @override
  void initState() {
    super.initState();
    _loadLastBackup();
  }

  Future<void> _loadLastBackup() async {
    try {
      final backupAt = await widget.cloudBackupService.lastBackupAt();
      if (mounted) setState(() => _lastBackupAt = backupAt);
    } catch (_) {
      // Firebase pode ainda não estar configurado. A tela mostra isso nas ações.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Backup e restauração')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Backup na nuvem',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _lastBackupAt == null
                        ? 'Nenhum backup encontrado para esta conta.'
                        : 'Último backup: ${AppFormatters.dateTime(_lastBackupAt!)}',
                  ),
                  const SizedBox(height: 12),
                  if (_loading) const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _loading ? null : _backupNow,
                    icon: const Icon(Icons.cloud_upload_outlined),
                    label: const Text('Fazer backup agora'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _loading ? null : _restore,
                    icon: const Icon(Icons.cloud_download_outlined),
                    label: const Text('Restaurar backup'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Card(
            child: ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('Arquivos incluídos'),
              subtitle: Text(
                'O backup inclui dados locais e tenta incluir logos, assinaturas e anexos de até 5MB. Arquivos maiores ficam como TODO para uma rotina de upload dedicada.',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _backupNow() async {
    final guard = await widget.subscriptionService.canUseCloudBackup();
    if (!guard.allowed) {
      _showMessage(guard.message!);
      return;
    }
    await _run(() async {
      final backupAt = await widget.cloudBackupService.backupNow();
      setState(() => _lastBackupAt = backupAt);
      _showMessage('Backup salvo na nuvem com sucesso.');
    });
  }

  Future<void> _restore() async {
    final guard = await widget.subscriptionService.canUseCloudBackup();
    if (!guard.allowed) {
      _showMessage(guard.message!);
      return;
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restaurar backup'),
        content: const Text(
          'A restauração pode substituir os dados atuais deste aparelho.',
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
    await _run(() async {
      await widget.cloudBackupService.restoreLatest();
      await _loadLastBackup();
      _showMessage('Backup restaurado com sucesso.');
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _loading = true);
    try {
      await action();
    } on CloudBackupException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('Não foi possível concluir a operação de backup.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}
