import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../repositories/app_repository.dart';
import 'auth_service.dart';

class CloudBackupService {
  CloudBackupService({required this.repository, required this.authService});

  final AppRepository repository;
  final AuthService authService;

  static const _maxFileBytes = 5 * 1024 * 1024;

  Future<DateTime?> lastBackupAt() async {
    final uid = _requireUser();
    try {
      final metadata = await _backupRef(uid).getMetadata();
      return metadata.updated;
    } on FirebaseException {
      return null;
    }
  }

  Future<DateTime> backupNow() async {
    final uid = _requireUser();
    final data = await repository.exportData();
    final files = await _collectFiles(data);
    final payload = {
      'app': 'GestUpSystem Prestador',
      'version': 2,
      'uid': uid,
      'createdAt': DateTime.now().toIso8601String(),
      'data': data,
      'files': files,
      'todos': [
        'Arquivos acima de 5MB são ignorados no backup inicial para manter o JSON leve.',
        'Backup automático futuro deve chamar este serviço em background quando houver energia e Wi-Fi.',
      ],
    };
    final encoded = utf8.encode(jsonEncode(payload));
    final compressed = gzip.encode(encoded);
    await _backupRef(uid).putData(
      Uint8List.fromList(compressed),
      SettableMetadata(
        contentType: 'application/gzip',
        customMetadata: {'createdAt': payload['createdAt'].toString()},
      ),
    );
    final now = DateTime.now();
    final settings = await repository.getSettings();
    await repository.saveSettings(settings.copyWith(lastCloudBackupAt: now));
    return now;
  }

  Future<void> restoreLatest() async {
    final uid = _requireUser();
    final bytes = await _backupRef(uid).getData(50 * 1024 * 1024);
    if (bytes == null) {
      throw CloudBackupException('Nenhum backup encontrado na nuvem.');
    }
    final decoded = jsonDecode(utf8.decode(gzip.decode(bytes)));
    if (decoded is! Map || decoded['data'] is! Map) {
      throw CloudBackupException('Backup inválido ou corrompido.');
    }
    final data = Map<String, dynamic>.from(decoded['data'] as Map);
    final files = decoded['files'];
    if (files is Map) {
      await _restoreFiles(data, Map<String, dynamic>.from(files));
    }
    await repository.importData(data);
    final settings = await repository.getSettings();
    await repository.saveSettings(
      settings.copyWith(lastCloudBackupAt: DateTime.now()),
    );
  }

  Reference _backupRef(String uid) => FirebaseStorage.instance
      .ref()
      .child('user_backups')
      .child(uid)
      .child('latest_backup.json.gz');

  String _requireUser() {
    if (!authService.isConfigured) {
      throw CloudBackupException(
        'Firebase não configurado. Configure o Firebase antes de usar backup em nuvem.',
      );
    }
    final uid = authService.currentUserId;
    if (uid == null) {
      throw CloudBackupException('Entre na sua conta antes de fazer backup.');
    }
    return uid;
  }

  Future<Map<String, dynamic>> _collectFiles(
    Map<String, List<Map<String, Object?>>> data,
  ) async {
    final paths = <String>{};
    for (final row in data['company_settings'] ?? const []) {
      _addPath(paths, row['logo_path']);
      _addPath(paths, row['default_signature_path']);
    }
    for (final row in data['work_orders'] ?? const []) {
      _addPath(paths, row['signature_path']);
      _addPath(paths, row['signed_document_path']);
    }
    for (final row in data['attachments'] ?? const []) {
      _addPath(paths, row['path']);
    }
    for (final row in data['financial_transactions'] ?? const []) {
      _addPath(paths, row['attachment_path']);
    }

    final result = <String, dynamic>{};
    for (final path in paths) {
      final file = File(path);
      if (!await file.exists()) continue;
      final length = await file.length();
      if (length > _maxFileBytes) continue;
      result[path] = {
        'fileName': p.basename(path),
        'bytesBase64': base64Encode(await file.readAsBytes()),
      };
    }
    return result;
  }

  void _addPath(Set<String> paths, Object? value) {
    if (value is String && value.trim().isNotEmpty) {
      paths.add(value);
    }
  }

  Future<void> _restoreFiles(
    Map<String, dynamic> data,
    Map<String, dynamic> files,
  ) async {
    final directory = await getApplicationDocumentsDirectory();
    final restoreDir = Directory(
      p.join(
        directory.path,
        'cloud_restore',
        DateTime.now().millisecondsSinceEpoch.toString(),
      ),
    );
    await restoreDir.create(recursive: true);
    final replacements = <String, String>{};
    for (final entry in files.entries) {
      final payload = entry.value;
      if (payload is! Map) continue;
      final fileName =
          (payload['fileName'] as String?) ?? p.basename(entry.key);
      final bytesBase64 = payload['bytesBase64'] as String?;
      if (bytesBase64 == null) continue;
      final target = File(p.join(restoreDir.path, fileName));
      await target.writeAsBytes(base64Decode(bytesBase64));
      replacements[entry.key] = target.path;
    }
    if (replacements.isEmpty) return;
    for (final table in data.values) {
      if (table is! List) continue;
      for (final row in table) {
        if (row is! Map) continue;
        for (final key in row.keys.toList()) {
          final value = row[key];
          if (value is String && replacements.containsKey(value)) {
            row[key] = replacements[value];
          }
        }
      }
    }
  }
}

class CloudBackupException implements Exception {
  CloudBackupException(this.message);

  final String message;

  @override
  String toString() => message;
}
