import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class UpdateService {
  UpdateService({required this.repoOwner, required this.repoName});

  final String repoOwner;
  final String repoName;

  String get _releasesUrl =>
      'https://api.github.com/repos/$repoOwner/$repoName/releases/latest';

  Future<UpdateCheckResult> checkForUpdate() async {
    try {
      final response = await http
          .get(Uri.parse(_releasesUrl), headers: {'Accept': 'application/vnd.github.v3+json'})
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        return UpdateCheckResult.noUpdate();
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final tagName = (data['tag_name'] as String?)?.replaceAll(RegExp(r'^v'), '') ?? '0.0.0';
      final releaseNotes = (data['body'] as String?) ?? '';
      final assets = (data['assets'] as List<dynamic>?) ?? [];
      String? downloadUrl;
      String? fileName;
      int? fileSize;
      for (final asset in assets) {
        final name = (asset['name'] as String?) ?? '';
        if (name.endsWith('.apk')) {
          downloadUrl = asset['browser_download_url'] as String?;
          fileName = name;
          fileSize = asset['size'] as int?;
          break;
        }
      }
      final packageInfo = await PackageInfo.fromPlatform();
      final currentVersion = packageInfo.version;
      final updateAvailable = _isNewer(tagName, currentVersion);
      return UpdateCheckResult(
        updateAvailable: updateAvailable,
        currentVersion: currentVersion,
        latestVersion: tagName,
        releaseNotes: releaseNotes,
        downloadUrl: downloadUrl,
        fileName: fileName,
        fileSize: fileSize,
      );
    } catch (e) {
      debugPrint('[UpdateService] Erro ao verificar atualização: $e');
      return UpdateCheckResult.noUpdate();
    }
  }

  Future<String?> downloadApk(String url, String fileName, {void Function(double progress)? onProgress}) async {
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$fileName');
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
      try {
        final request = await client.getUrl(Uri.parse(url));
        final response = await request.close().timeout(const Duration(minutes: 10));
        final totalBytes = response.contentLength;
        var downloadedBytes = 0;
        final sink = file.openWrite();
        await for (final chunk in response) {
          sink.add(chunk);
          downloadedBytes += chunk.length;
          if (totalBytes != null && totalBytes > 0) {
            onProgress?.call(downloadedBytes / totalBytes);
          }
        }
        await sink.close();
        return file.path;
      } finally {
        client.close(force: true);
      }
    } catch (e) {
      debugPrint('[UpdateService] Erro ao baixar APK: $e');
      return null;
    }
  }

  Future<bool> installApk(String path) async {
    try {
      final result = await OpenFilex.open(path, type: 'application/vnd.android.package-archive');
      return result.type == ResultType.done;
    } catch (_) {
      return false;
    }
  }

  bool _isNewer(String latest, String current) {
    try {
      final latestParts = latest.split('.').map((e) => int.tryParse(e) ?? 0).toList();
      final currentParts = current.split('.').map((e) => int.tryParse(e) ?? 0).toList();
      while (latestParts.length < 3) latestParts.add(0);
      while (currentParts.length < 3) currentParts.add(0);
      for (var i = 0; i < 3; i++) {
        if (latestParts[i] > currentParts[i]) return true;
        if (latestParts[i] < currentParts[i]) return false;
      }
      return false;
    } catch (_) {
      return false;
    }
  }
}

class UpdateCheckResult {
  UpdateCheckResult({
    this.updateAvailable = false,
    this.currentVersion = '',
    this.latestVersion = '',
    this.releaseNotes = '',
    this.downloadUrl,
    this.fileName,
    this.fileSize,
  });

  factory UpdateCheckResult.noUpdate() => UpdateCheckResult();

  final bool updateAvailable;
  final String currentVersion;
  final String latestVersion;
  final String releaseNotes;
  final String? downloadUrl;
  final String? fileName;
  final int? fileSize;
}
