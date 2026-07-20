import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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
    final response = await authService.authorizedJson(
      'GET',
      '/api/v1/prestador/backup/list',
    );
    if (!response.isSuccessful) return null;
    final backups = response.body['backups'];
    if (backups is! List || backups.isEmpty) return null;
    final first = backups.first;
    if (first is! Map) return null;
    return DateTime.tryParse(first['created_at']?.toString() ?? '');
  }

  Future<DateTime> backupNow() async {
    _requireUser();
    final data = await repository.exportData();
    final files = await _collectFiles(data);
    final payload = {
      'app': 'GestUpSystem Prestador',
      'version': 3,
      'userId': authService.currentUserId,
      'createdAt': DateTime.now().toIso8601String(),
      'data': data,
      'files': files,
      'todos': [
        'Arquivos acima de 5MB são ignorados para manter o backup leve.',
      ],
    };
    final compressed = Uint8List.fromList(
      gzip.encode(utf8.encode(jsonEncode(payload))),
    );
    final boundary =
        'gestup-${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}';
    final prefix = utf8.encode(
      '--$boundary\r\n'
      'Content-Disposition: form-data; name="file"; '
      'filename="gestupsystem_prestador.json.gz"\r\n'
      'Content-Type: application/gzip\r\n\r\n',
    );
    final suffix = utf8.encode('\r\n--$boundary--\r\n');
    final body = Uint8List(prefix.length + compressed.length + suffix.length)
      ..setRange(0, prefix.length, prefix)
      ..setRange(prefix.length, prefix.length + compressed.length, compressed)
      ..setRange(
        prefix.length + compressed.length,
        prefix.length + compressed.length + suffix.length,
        suffix,
      );

    final response = await authService.authorizedFileRequest(
      'POST',
      '/api/v1/prestador/backup/upload',
      configure: (request) {
        request.headers.set(
          HttpHeaders.contentTypeHeader,
          'multipart/form-data; boundary=$boundary',
        );
        request.contentLength = body.length;
        request.add(body);
      },
    );
    final responseText = await response.transform(utf8.decoder).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw CloudBackupException(_serverMessage(responseText));
    }
    final now = DateTime.now();
    final settings = await repository.getSettings();
    await repository.saveSettings(settings.copyWith(lastCloudBackupAt: now));
    return now;
  }

  Future<void> restoreLatest() async {
    _requireUser();
    final listResponse = await authService.authorizedJson(
      'GET',
      '/api/v1/prestador/backup/list',
    );
    final backups = listResponse.body['backups'];
    if (!listResponse.isSuccessful || backups is! List || backups.isEmpty) {
      throw CloudBackupException('Nenhum backup encontrado no servidor.');
    }
    final latest = backups.first;
    if (latest is! Map || latest['id'] == null) {
      throw CloudBackupException('Backup inválido no servidor.');
    }

    final response = await authService.authorizedFileRequest(
      'GET',
      '/api/v1/prestador/backup/download/${latest['id']}',
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw CloudBackupException('Não foi possível baixar o backup.');
    }
    final bytes = await response.fold<List<int>>(<int>[], (all, chunk) {
      all.addAll(chunk);
      return all;
    });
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

  void _requireUser() {
    if (authService.currentUser == null) {
      throw CloudBackupException('Entre na sua conta antes de fazer backup.');
    }
  }

  String _serverMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['message'] is String) {
        return decoded['message'] as String;
      }
    } catch (_) {}
    return 'Não foi possível salvar o backup no servidor.';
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
      if (await file.length() > _maxFileBytes) continue;
      result[path] = {
        'fileName': p.basename(path),
        'bytesBase64': base64Encode(await file.readAsBytes()),
      };
    }
    return result;
  }

  void _addPath(Set<String> paths, Object? value) {
    if (value is String && value.trim().isNotEmpty) paths.add(value);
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
