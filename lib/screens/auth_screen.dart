import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../utils/app_constants.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.authService});

  final AuthService authService;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _creatingAccount = false;
  bool _loading = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final configured = widget.authService.isConfigured;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: ListView(
              padding: const EdgeInsets.all(24),
              shrinkWrap: true,
              children: [
                Icon(Icons.business_center, size: 64, color: scheme.primary),
                const SizedBox(height: 16),
                Text(
                  AppConstants.appName,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Entre para sincronizar backup, planos e seus dados com segurança.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 24),
                if (!configured)
                  _FirebaseWarning(
                    error: widget.authService.initializationError,
                  ),
                const SizedBox(height: 12),
                Form(
                  key: _formKey,
                  child: Column(
                    children: [
                      TextFormField(
                        controller: _email,
                        decoration: const InputDecoration(
                          labelText: 'E-mail',
                          prefixIcon: Icon(Icons.mail_outline),
                        ),
                        keyboardType: TextInputType.emailAddress,
                        enabled: configured && !_loading,
                        validator: (value) {
                          final email = value?.trim() ?? '';
                          if (email.isEmpty || !email.contains('@')) {
                            return 'Informe um e-mail válido.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _password,
                        decoration: const InputDecoration(
                          labelText: 'Senha',
                          prefixIcon: Icon(Icons.lock_outline),
                        ),
                        obscureText: true,
                        enabled: configured && !_loading,
                        validator: (value) {
                          if ((value ?? '').length < 6) {
                            return 'Use pelo menos 6 caracteres.';
                          }
                          return null;
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: configured && !_loading ? _submitEmail : null,
                  icon: _loading
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          _creatingAccount ? Icons.person_add_alt : Icons.login,
                        ),
                  label: Text(_creatingAccount ? 'Criar conta' : 'Entrar'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: configured && !_loading ? _signInWithGoogle : null,
                  icon: const Icon(Icons.g_mobiledata),
                  label: const Text('Entrar com Google'),
                ),
                TextButton(
                  onPressed: _loading
                      ? null
                      : () => setState(
                          () => _creatingAccount = !_creatingAccount,
                        ),
                  child: Text(
                    _creatingAccount
                        ? 'Já tenho conta'
                        : 'Criar conta com e-mail e senha',
                  ),
                ),
                TextButton(
                  onPressed: configured && !_loading ? _resetPassword : null,
                  child: const Text('Esqueci minha senha'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _submitEmail() async {
    if (!_formKey.currentState!.validate()) return;
    await _runAuthAction(() async {
      if (_creatingAccount) {
        await widget.authService.createUserWithEmail(
          _email.text,
          _password.text,
        );
      } else {
        await widget.authService.signInWithEmail(_email.text, _password.text);
      }
    });
  }

  Future<void> _signInWithGoogle() async {
    await _runAuthAction(widget.authService.signInWithGoogle);
  }

  Future<void> _resetPassword() async {
    final email = _email.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      _showMessage('Informe o e-mail para recuperar a senha.');
      return;
    }
    await _runAuthAction(() => widget.authService.sendPasswordReset(email));
    _showMessage(
      'Enviamos as instruções de recuperação para o e-mail informado.',
    );
  }

  Future<void> _runAuthAction(Future<void> Function() action) async {
    setState(() => _loading = true);
    try {
      await action();
    } on AuthFriendlyException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('Não foi possível autenticar agora.');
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

class _FirebaseWarning extends StatelessWidget {
  const _FirebaseWarning({this.error});

  final Object? error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.errorContainer.withValues(alpha: 0.4),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.warning_amber, color: scheme.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Firebase não configurado',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Adicione o google-services.json em android/app e configure Firebase Authentication, Google Sign-In e Storage. O app compila, mas o login fica bloqueado até essa configuração.',
            ),
            if (error != null) ...[
              const SizedBox(height: 8),
              Text(
                error.toString(),
                style: Theme.of(context).textTheme.bodySmall,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
