import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../utils/app_constants.dart';
import 'app_preferences.dart';

class BackendAuthService {
  BackendAuthService({required this.preferences});

  final AppPreferences preferences;

  Future<BackendSession?> restoreSession() async {
    final accessToken = await preferences.backendAccessToken();
    if (accessToken == null || accessToken.isEmpty) return null;

    var response = await authorizedJson(
      'GET',
      '/api/v1/subscription/me',
      retryWithRefresh: false,
    );
    if (response.statusCode == HttpStatus.unauthorized) {
      final refreshed = await refreshSession();
      if (!refreshed) return null;
      response = await authorizedJson(
        'GET',
        '/api/v1/subscription/me',
        retryWithRefresh: false,
      );
    }
    if (!response.isSuccessful) return null;

    final user = _userFrom(response.body['user']);
    if (user == null) return null;
    await _persistCurrentUser(user);
    return BackendSession(user: user);
  }

  Future<BackendSession> login({
    required String email,
    required String password,
  }) async {
    final response = await _jsonRequest(
      'POST',
      '/api/v1/auth/login',
      body: {
        'app_id': AppConstants.apiAppId,
        'email': email.trim(),
        'password': password,
      },
    );
    return _sessionFromResponse(response);
  }

  Future<BackendSession> register({
    required String email,
    required String password,
    String? name,
  }) async {
    final response = await _jsonRequest(
      'POST',
      '/api/v1/auth/register',
      body: {
        'app_id': AppConstants.apiAppId,
        'name': _accountName(name, email),
        'email': email.trim(),
        'password': password,
      },
    );
    return _sessionFromResponse(response);
  }

  Future<String> requestPasswordReset(String email) async {
    final response = await _jsonRequest(
      'POST',
      '/api/v1/auth/forgot-password',
      body: {'email': email.trim()},
    );
    if (!response.isSuccessful) {
      throw BackendAuthException(_messageFrom(response.body));
    }
    return (response.body['message'] as String?) ??
        'Se o e-mail estiver cadastrado, enviaremos as instruções.';
  }

  Future<String> resetPassword(String token, String newPassword) async {
    final response = await _jsonRequest(
      'POST',
      '/api/v1/auth/reset-password',
      body: {'token': token.trim(), 'new_password': newPassword},
    );
    if (!response.isSuccessful || response.body['ok'] != true) {
      throw BackendAuthException(
        (response.body['message'] as String?) ?? 'Não foi possível redefinir a senha.',
      );
    }
    return (response.body['message'] as String?) ?? 'Senha redefinida com sucesso.';
  }

  Future<void> logout() async {
    final refreshToken = await preferences.backendRefreshToken();
    if (refreshToken != null && refreshToken.isNotEmpty) {
      try {
        await _jsonRequest(
          'POST',
          '/api/v1/auth/logout',
          body: {'refresh_token': refreshToken},
        );
      } catch (_) {
        // A sessão local deve ser encerrada mesmo sem conexão.
      }
    }
    await preferences.clearBackendSession();
  }

  Future<bool> refreshSession() async {
    final refreshToken = await preferences.backendRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) return false;
    try {
      final response = await _jsonRequest(
        'POST',
        '/api/v1/auth/refresh',
        body: {'refresh_token': refreshToken},
      );
      if (!response.isSuccessful) {
        await preferences.clearBackendSession();
        return false;
      }
      final accessToken = response.body['access_token'] as String?;
      final newRefreshToken = response.body['refresh_token'] as String?;
      if (accessToken == null || accessToken.isEmpty) return false;
      await preferences.setBackendSession(
        accessToken: accessToken,
        refreshToken: newRefreshToken,
        connectedAt: DateTime.now(),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<BackendResponse> authorizedJson(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool retryWithRefresh = true,
  }) async {
    final token = await preferences.backendAccessToken();
    if (token == null || token.isEmpty) {
      return const BackendResponse(
        statusCode: HttpStatus.unauthorized,
        body: {'message': 'Entre na sua conta para continuar.'},
      );
    }
    var response = await _jsonRequest(
      method,
      path,
      body: body,
      accessToken: token,
    );
    if (response.statusCode == HttpStatus.unauthorized && retryWithRefresh) {
      if (await refreshSession()) {
        final renewedToken = await preferences.backendAccessToken();
        response = await _jsonRequest(
          method,
          path,
          body: body,
          accessToken: renewedToken,
        );
      }
    }
    return response;
  }

  Future<HttpClientResponse> authorizedFileRequest(
    String method,
    String path, {
    void Function(HttpClientRequest request)? configure,
  }) async {
    var token = await preferences.backendAccessToken();
    if (token == null || token.isEmpty) {
      throw BackendAuthException('Entre na sua conta para continuar.');
    }
    var response = await _fileRequest(
      method,
      path,
      token: token,
      configure: configure,
    );
    if (response.statusCode == HttpStatus.unauthorized) {
      await response.drain<void>();
      if (!await refreshSession()) {
        throw BackendAuthException('Sua sessão expirou. Entre novamente.');
      }
      token = await preferences.backendAccessToken();
      response = await _fileRequest(
        method,
        path,
        token: token!,
        configure: configure,
      );
    }
    return response;
  }

  Future<DateTime?> connectedAt() => preferences.backendConnectedAt();

  Future<BackendSession> _sessionFromResponse(BackendResponse response) async {
    if (!response.isSuccessful) {
      throw BackendAuthException(_messageFrom(response.body));
    }
    final accessToken = response.body['access_token'] as String?;
    final refreshToken = response.body['refresh_token'] as String?;
    final user = _userFrom(response.body['user']);
    if (accessToken == null || accessToken.isEmpty || user == null) {
      throw BackendAuthException('O servidor não retornou uma sessão válida.');
    }
    await preferences.setBackendSession(
      accessToken: accessToken,
      refreshToken: refreshToken,
      connectedAt: DateTime.now(),
      user: user.toJson(),
    );
    return BackendSession(user: user);
  }

  Future<void> _persistCurrentUser(AppAuthUser user) async {
    final accessToken = await preferences.backendAccessToken();
    if (accessToken == null) return;
    await preferences.setBackendSession(
      accessToken: accessToken,
      connectedAt: DateTime.now(),
      user: user.toJson(),
    );
  }

  Future<BackendResponse> _jsonRequest(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? accessToken,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.openUrl(
        method,
        Uri.parse(AppConstants.apiBaseUrl).resolve(path),
      );
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set('X-App-Id', AppConstants.apiAppId);
      if (accessToken != null && accessToken.isNotEmpty) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer $accessToken',
        );
      }
      if (body != null) request.write(jsonEncode(body));
      final response = await request.close().timeout(
        const Duration(seconds: 25),
      );
      final text = await response.transform(utf8.decoder).join();
      final decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
      return BackendResponse(
        statusCode: response.statusCode,
        body: decoded is Map<String, dynamic> ? decoded : <String, dynamic>{},
      );
    } on SocketException {
      throw BackendAuthException(
        'Sem conexão com o servidor GestUpSystem. Verifique sua internet.',
      );
    } on TimeoutException {
      throw BackendAuthException(
        'O servidor GestUpSystem demorou para responder.',
      );
    } on FormatException {
      throw BackendAuthException('Resposta inválida do servidor GestUpSystem.');
    } catch (e) {
      throw BackendAuthException(
        'Erro de conexão com o servidor: ${e.toString().split('\n').first}',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<HttpClientResponse> _fileRequest(
    String method,
    String path, {
    required String token,
    void Function(HttpClientRequest request)? configure,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    final request = await client.openUrl(
      method,
      Uri.parse(AppConstants.apiBaseUrl).resolve(path),
    );
    request.headers.set('X-App-Id', AppConstants.apiAppId);
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    configure?.call(request);
    return request.close().timeout(const Duration(minutes: 2));
  }

  AppAuthUser? _userFrom(Object? value) {
    if (value is! Map) return null;
    final data = Map<String, dynamic>.from(value);
    final id = data['id'];
    final email = data['email'] as String?;
    if (id == null || email == null) return null;
    return AppAuthUser(
      id: id.toString(),
      email: email,
      name: data['name'] as String?,
      phone: data['phone'] as String?,
    );
  }

  String _accountName(String? name, String email) {
    final normalized = name?.trim() ?? '';
    if (normalized.isNotEmpty) return normalized;
    final localPart = email.split('@').first.trim();
    return localPart.isEmpty ? 'Cliente GestUpSystem' : localPart;
  }

  String _messageFrom(Map<String, dynamic> body) {
    return (body['message'] as String?) ??
        'Não foi possível concluir a operação no servidor GestUpSystem.';
  }
}

class AppAuthUser {
  const AppAuthUser({
    required this.id,
    required this.email,
    this.name,
    this.phone,
  });

  final String id;
  final String email;
  final String? name;
  final String? phone;

  Map<String, dynamic> toJson() => {
    'id': id,
    'email': email,
    'name': name,
    'phone': phone,
  };
}

class BackendSession {
  const BackendSession({required this.user});

  final AppAuthUser user;
}

class BackendResponse {
  const BackendResponse({required this.statusCode, required this.body});

  final int statusCode;
  final Map<String, dynamic> body;

  bool get isSuccessful => statusCode >= 200 && statusCode < 300;
}

class BackendAuthException implements Exception {
  BackendAuthException(this.message);

  final String message;

  @override
  String toString() => message;
}
