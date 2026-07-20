import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'backend_auth_service.dart';

class AuthService {
  AuthService(this._backend);

  final BackendAuthService _backend;
  final _authState = StreamController<AppAuthUser?>.broadcast();
  AppAuthUser? _currentUser;
  bool _initialized = false;
  Object? _initializationError;

  bool get isConfigured => _initialized && _initializationError == null;
  Object? get initializationError => _initializationError;
  AppAuthUser? get currentUser => _currentUser;
  String? get currentUserId => _currentUser?.id;
  String? get backendConnectionWarning => null;

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      final session = await _backend.restoreSession();
      _currentUser = session?.user;
      _initialized = true;
      debugPrint('[AuthService] Servidor GestUpSystem inicializado.');
    } catch (error, stackTrace) {
      _initializationError = error;
      _initialized = true;
      debugPrint('[AuthService] Falha ao conectar ao Fly.io: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Stream<AppAuthUser?> authStateChanges() async* {
    yield _currentUser;
    yield* _authState.stream;
  }

  Future<void> signInWithEmail(String email, String password) async {
    try {
      final session = await _backend.login(email: email, password: password);
      _setUser(session.user);
    } on BackendAuthException catch (error) {
      throw AuthFriendlyException(error.message);
    }
  }

  Future<void> createUserWithEmail(String email, String password) async {
    try {
      final session = await _backend.register(email: email, password: password);
      _setUser(session.user);
    } on BackendAuthException catch (error) {
      throw AuthFriendlyException(error.message);
    }
  }

  Future<String> sendPasswordReset(String email) async {
    try {
      return await _backend.requestPasswordReset(email);
    } on BackendAuthException catch (error) {
      throw AuthFriendlyException(error.message);
    }
  }

  Future<String> resetPassword(String token, String newPassword) async {
    try {
      return await _backend.resetPassword(token, newPassword);
    } on BackendAuthException catch (error) {
      throw AuthFriendlyException(error.message);
    }
  }

  Future<void> signOut() async {
    await _backend.logout();
    _setUser(null);
  }

  Future<DateTime?> backendConnectedAt() => _backend.connectedAt();

  Future<BackendResponse> authorizedJson(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) {
    return _backend.authorizedJson(method, path, body: body);
  }

  Future<HttpClientResponse> authorizedFileRequest(
    String method,
    String path, {
    void Function(HttpClientRequest request)? configure,
  }) {
    return _backend.authorizedFileRequest(method, path, configure: configure);
  }

  void _setUser(AppAuthUser? user) {
    _currentUser = user;
    _authState.add(user);
  }

  Future<void> dispose() => _authState.close();
}

class AuthFriendlyException implements Exception {
  AuthFriendlyException(this.message);

  final String message;

  @override
  String toString() => message;
}
