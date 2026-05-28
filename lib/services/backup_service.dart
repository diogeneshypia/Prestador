import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../repositories/app_repository.dart';
import '../utils/app_constants.dart';

class BackupService {
  BackupService(this.repository);

  final AppRepository repository;

  Future<File> exportBackup() async {
    final data = await repository.exportData();
    final directory = await getApplicationDocumentsDirectory();
    final backupDirectory = Directory(p.join(directory.path, 'backups'));
    await backupDirectory.create(recursive: true);
    final file = File(
      p.join(
        backupDirectory.path,
        'gestupsystem_prestador_backup_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.json',
      ),
    );
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'app': AppConstants.appName,
        'version': 2,
        'createdAt': DateTime.now().toIso8601String(),
        'data': data,
      }),
    );
    return file;
  }

  Future<void> shareBackup(File file) async {
    await Share.shareXFiles([
      XFile(file.path),
    ], text: 'Backup local do ${AppConstants.appName}');
  }

  Future<void> importBackupFromPicker() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    final path = result?.files.single.path;
    if (path == null) return;
    final raw = await File(path).readAsString();
    final decoded = jsonDecode(raw);
    if (decoded is! Map || decoded['data'] is! Map) {
      throw const FormatException('Arquivo de backup inválido.');
    }
    await repository.importData(Map<String, dynamic>.from(decoded['data']));
  }
}
