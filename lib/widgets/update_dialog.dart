import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../services/update_service.dart';
import '../utils/app_constants.dart';

class UpdateDialog extends StatefulWidget {
  const UpdateDialog({super.key, required this.updateService});

  final UpdateService updateService;

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  bool _checking = true;
  bool _downloading = false;
  double _progress = 0;
  UpdateCheckResult? _result;
  String? _error;
  String? _downloadedPath;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    try {
      final result = await widget.updateService.checkForUpdate();
      if (!mounted) return;
      setState(() {
        _result = result;
        _checking = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Erro ao verificar atualização.';
        _checking = false;
      });
    }
  }

  Future<void> _download() async {
    if (_result?.downloadUrl == null) return;
    setState(() {
      _downloading = true;
      _progress = 0;
    });
    final path = await widget.updateService.downloadApk(
      _result!.downloadUrl!,
      _result!.fileName ?? 'gestupsystem-prestador.apk',
      onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      },
    );
    if (!mounted) return;
    if (path == null) {
      setState(() {
        _error = 'Erro ao baixar o APK.';
        _downloading = false;
      });
      return;
    }
    setState(() {
      _downloadedPath = path;
      _downloading = false;
    });
    await widget.updateService.installApk(path);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.system_update, color: Colors.teal),
          SizedBox(width: 8),
          Text('Atualização'),
        ],
      ),
      content: _buildContent(),
      actions: _buildActions(),
    );
  }

  Widget _buildContent() {
    if (_checking) {
      return const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Verificando atualizações...'),
        ],
      );
    }
    if (_error != null) {
      return Text(_error!, style: const TextStyle(color: Colors.red));
    }
    final result = _result!;
    if (_downloading) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LinearProgressIndicator(value: _progress),
          const SizedBox(height: 12),
          Text('Baixando... ${(_progress * 100).toInt()}%'),
        ],
      );
    }
    if (_downloadedPath != null) {
      return const Text('Download concluído! O instalador foi aberto.');
    }
    if (result.updateAvailable) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Versão atual: ${result.currentVersion}'),
          Text(
            'Nova versão: ${result.latestVersion}',
            style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.teal),
          ),
          const SizedBox(height: 8),
          if (result.fileSize != null)
            Text(
              'Tamanho: ${(result.fileSize! / 1024 / 1024).toStringAsFixed(1)} MB',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          if (result.releaseNotes.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('Novidades:', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Container(
              constraints: const BoxConstraints(maxHeight: 120),
              child: SingleChildScrollView(
                child: Text(
                  result.releaseNotes,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ),
          ],
        ],
      );
    }
    return Text('Você já está na versão mais recente (${result.currentVersion}).');
  }

  List<Widget> _buildActions() {
    if (_checking) return [];
    return [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Fechar'),
      ),
      if (_result?.updateAvailable == true && _result?.downloadUrl != null && !_downloading)
        FilledButton.icon(
          onPressed: _download,
          icon: const Icon(Icons.download),
          label: const Text('Baixar'),
        ),
    ];
  }
}

Future<void> showUpdateDialog(BuildContext context) async {
  final service = UpdateService(
    repoOwner: AppConstants.githubRepoOwner,
    repoName: AppConstants.githubRepoName,
  );
  await showDialog(context: context, builder: (_) => UpdateDialog(updateService: service));
}
