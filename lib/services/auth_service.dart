import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:google_sign_in/google_sign_in.dart';

class AuthService {
  bool _initialized = false;
  Object? _initializationError;
  bool _googleInitialized = false;

  bool get isConfigured => _initialized && _initializationError == null;
  Object? get initializationError => _initializationError;
  User? get currentUser =>
      isConfigured ? FirebaseAuth.instance.currentUser : null;
  String? get currentUserId => currentUser?.uid;

  Future<void> initialize() async {
    if (_initialized || _initializationError != null) return;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      _initialized = true;
    } catch (error) {
      _initializationError = error;
    }
  }

  Stream<User?> authStateChanges() {
    if (!isConfigured) return Stream<User?>.value(null);
    return FirebaseAuth.instance.authStateChanges();
  }

  Future<UserCredential> signInWithEmail(String email, String password) async {
    _ensureConfigured();
    try {
      return await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    } on FirebaseAuthException catch (error) {
      throw AuthFriendlyException(_mapFirebaseError(error));
    }
  }

  Future<UserCredential> createUserWithEmail(
    String email,
    String password,
  ) async {
    _ensureConfigured();
    try {
      return await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    } on FirebaseAuthException catch (error) {
      throw AuthFriendlyException(_mapFirebaseError(error));
    }
  }

  Future<void> sendPasswordReset(String email) async {
    _ensureConfigured();
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (error) {
      throw AuthFriendlyException(_mapFirebaseError(error));
    }
  }

  Future<UserCredential> signInWithGoogle() async {
    _ensureConfigured();
    try {
      if (!_googleInitialized) {
        await GoogleSignIn.instance.initialize();
        _googleInitialized = true;
      }
      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        throw AuthFriendlyException(
          'Login Google indisponível nesta plataforma.',
        );
      }
      final account = await GoogleSignIn.instance.authenticate();
      final authentication = account.authentication;
      final credential = GoogleAuthProvider.credential(
        idToken: authentication.idToken,
      );
      return await FirebaseAuth.instance.signInWithCredential(credential);
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        throw AuthFriendlyException('Login Google cancelado.');
      }
      throw AuthFriendlyException(
        'Não foi possível entrar com Google. Verifique a configuração do Firebase/Google Sign-In.',
      );
    } on FirebaseAuthException catch (error) {
      throw AuthFriendlyException(_mapFirebaseError(error));
    }
  }

  Future<void> signOut() async {
    if (!isConfigured) return;
    await FirebaseAuth.instance.signOut();
    if (_googleInitialized) {
      await GoogleSignIn.instance.signOut();
    }
  }

  void _ensureConfigured() {
    if (!isConfigured) {
      throw AuthFriendlyException(
        'Firebase ainda não está configurado. Adicione o google-services.json e configure o projeto antes de usar login.',
      );
    }
  }

  String _mapFirebaseError(FirebaseAuthException error) {
    switch (error.code) {
      case 'invalid-email':
        return 'E-mail inválido.';
      case 'weak-password':
        return 'Senha fraca. Use pelo menos 6 caracteres.';
      case 'user-not-found':
        return 'Usuário não encontrado.';
      case 'wrong-password':
      case 'invalid-credential':
        return 'E-mail ou senha incorretos.';
      case 'email-already-in-use':
        return 'Já existe uma conta com este e-mail.';
      case 'network-request-failed':
        return 'Erro de rede. Verifique sua conexão.';
      case 'too-many-requests':
        return 'Muitas tentativas. Aguarde um pouco e tente novamente.';
      default:
        return error.message ?? 'Não foi possível autenticar.';
    }
  }
}

class AuthFriendlyException implements Exception {
  AuthFriendlyException(this.message);

  final String message;

  @override
  String toString() => message;
}
