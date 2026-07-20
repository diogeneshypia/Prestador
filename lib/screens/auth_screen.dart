import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../utils/app_constants.dart';
import '../utils/app_responsive.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.authService, this.onDemoMode});

  final AuthService authService;
  final VoidCallback? onDemoMode;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _passwordConfirmation = TextEditingController();
  final _resetToken = TextEditingController();
  final _newPassword = TextEditingController();
  bool _creatingAccount = false;
  bool _loading = false;
  bool _showPassword = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _passwordConfirmation.dispose();
    _resetToken.dispose();
    _newPassword.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final configured = widget.authService.isConfigured;
    final scheme = Theme.of(context).colorScheme;
    final res = AppResponsive(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: res.isDesktop ? 520 : 460),
            child: ListView(
              padding: EdgeInsets.all(res.scale(24)),
              shrinkWrap: true,
              children: [
                Icon(Icons.business_center, size: res.scale(64), color: scheme.primary),
                SizedBox(height: res.spacingXl),
                Text(
                  AppConstants.appName,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: res.spacingMd),
                Text(
                  _creatingAccount
                      ? 'Crie sua conta usando e-mail e senha.'
                      : 'Entre com seu e-mail e senha para acessar seus dados.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
                SizedBox(height: res.spacingXxl),
                if (!configured)
                  _ServerWarning(error: widget.authService.initializationError),
                if (!configured && widget.onDemoMode != null) ...[
                  SizedBox(height: res.spacingLg),
                  FilledButton.tonalIcon(
                    onPressed: _loading ? null : widget.onDemoMode,
                    icon: const Icon(Icons.visibility_outlined),
                    label: const Text('Entrar em modo demonstração'),
                  ),
                ],
                SizedBox(height: res.spacingLg),
                Form(
                  key: _formKey,
                  child: Column(
                    children: [
                      TextFormField(
                        controller: _email,
                        decoration: const InputDecoration(
                          labelText: 'E-mail',
                          hintText: 'voce@exemplo.com',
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
                      SizedBox(height: res.spacingLg),
                      TextFormField(
                        controller: _password,
                        decoration: InputDecoration(
                          labelText: 'Senha',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            tooltip: _showPassword
                                ? 'Ocultar senha'
                                : 'Mostrar senha',
                            onPressed: () =>
                                setState(() => _showPassword = !_showPassword),
                            icon: Icon(
                              _showPassword
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                            ),
                          ),
                        ),
                        obscureText: !_showPassword,
                        enabled: configured && !_loading,
                        validator: (value) {
                          if ((value ?? '').length < 8) {
                            return 'Use pelo menos 8 caracteres.';
                          }
                          return null;
                        },
                      ),
                      if (_creatingAccount) ...[
                        SizedBox(height: res.spacingLg),
                        TextFormField(
                          controller: _passwordConfirmation,
                          decoration: const InputDecoration(
                            labelText: 'Confirmar senha',
                            prefixIcon: Icon(Icons.lock_reset_outlined),
                          ),
                          obscureText: !_showPassword,
                          enabled: configured && !_loading,
                          validator: (value) => value != _password.text
                              ? 'As senhas não coincidem.'
                              : null,
                        ),
                      ],
                    ],
                  ),
                ),
                SizedBox(height: res.spacingXl),
                FilledButton.icon(
                  onPressed: configured && !_loading ? _submitEmail : null,
                  icon: _loading
                      ? SizedBox.square(
                          dimension: res.scale(18),
                          child: const CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          _creatingAccount ? Icons.person_add_alt : Icons.login,
                        ),
                  label: Text(_creatingAccount ? 'Criar conta' : 'Entrar'),
                ),
                TextButton(
                  onPressed: _loading
                      ? null
                      : () => setState(() {
                          _creatingAccount = !_creatingAccount;
                          _passwordConfirmation.clear();
                        }),
                  child: Text(
                    _creatingAccount
                        ? 'Já tenho conta'
                        : 'Criar conta com e-mail e senha',
                  ),
                ),
                TextButton(
                  onPressed: configured && !_loading ? _forgotPasswordFlow : null,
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

  Future<void> _forgotPasswordFlow() async {
    final email = _email.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      _showMessage('Informe o e-mail para recuperar a senha.');
      return;
    }

    setState(() => _loading = true);
    String serverMessage = 'Se o e-mail estiver cadastrado, enviaremos as instruções.';
    try {
      serverMessage = await widget.authService.sendPasswordReset(email);
    } on AuthFriendlyException catch (error) {
      serverMessage = error.message;
    } catch (_) {
      serverMessage = 'Não foi possível solicitar a recuperação agora.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }

    if (!mounted) return;

    final result = await showModalBottomSheet<_ResetResult>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => const _ResetPasswordSheet(),
    );

    if (result == null || !mounted) {
      _showMessage(serverMessage);
      return;
    }

    await _runAuthAction(() async {
      final msg = await widget.authService.resetPassword(
        result.token,
        result.newPassword,
      );
      _showMessage(msg);
    });
  }

  Future<void> _runAuthAction(Future<void> Function() action) async {
    setState(() => _loading = true);
    try {
      await action();
    } on AuthFriendlyException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('Não foi possível autenticar agora. Tente novamente.');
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

class _ResetResult {
  _ResetResult({required this.token, required this.newPassword});
  final String token;
  final String newPassword;
}

class _ResetPasswordSheet extends StatefulWidget {
  const _ResetPasswordSheet();

  @override
  State<_ResetPasswordSheet> createState() => _ResetPasswordSheetState();
}

class _ResetPasswordSheetState extends State<_ResetPasswordSheet> {
  final _tokenCtrl = TextEditingController();
  final _newPasswordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _showPassword = false;

  @override
  void dispose() {
    _tokenCtrl.dispose();
    _newPasswordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 24, 24, MediaQuery.of(context).viewInsets.bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.lock_reset, color: Colors.orange),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Redefinir senha',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Digite o token recebido por e-mail e a nova senha.',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          TextFormField(
            controller: _tokenCtrl,
            decoration: const InputDecoration(
              labelText: 'Código de recuperação',
              prefixIcon: Icon(Icons.key),
              hintText: 'Código de 6 dígitos do e-mail',
            ),
            validator: (value) => (value ?? '').trim().length < 6
                ? 'Código inválido.'
                : null,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _newPasswordCtrl,
            decoration: InputDecoration(
              labelText: 'Nova senha',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                onPressed: () => setState(() => _showPassword = !_showPassword),
                icon: Icon(_showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              ),
            ),
            obscureText: !_showPassword,
            validator: (value) => (value ?? '').length < 8
                ? 'Use pelo menos 8 caracteres.'
                : null,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _confirmCtrl,
            decoration: const InputDecoration(
              labelText: 'Confirmar nova senha',
              prefixIcon: Icon(Icons.lock_reset_outlined),
            ),
            obscureText: !_showPassword,
            validator: (value) => value != _newPasswordCtrl.text
                ? 'As senhas não coincidem.'
                : null,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _submit,
            icon: const Icon(Icons.check),
            label: const Text('Redefinir senha'),
          ),
        ],
      ),
    );
  }

  void _submit() {
    final token = _tokenCtrl.text.trim();
    final newPassword = _newPasswordCtrl.text;
    if (token.isEmpty || newPassword.length < 8 || newPassword != _confirmCtrl.text) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Preencha todos os campos corretamente.')),
      );
      return;
    }
    Navigator.pop(
      context,
      _ResetResult(token: token, newPassword: newPassword),
    );
  }
}

class _ServerWarning extends StatefulWidget {
  const _ServerWarning({this.error});

  final Object? error;

  @override
  State<_ServerWarning> createState() => _ServerWarningState();
}

class _ServerWarningState extends State<_ServerWarning> {
  bool _expanded = false;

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
                    'Servidor indisponível',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Não foi possível conectar ao servidor GestUpSystem no Fly.io. Verifique sua internet. Enquanto isso, o modo demonstração mantém os dados locais disponíveis.',
            ),
            if (widget.error != null) ...[
              const SizedBox(height: 8),
              Text(
                widget.error.toString(),
                style: Theme.of(context).textTheme.bodySmall,
                maxLines: _expanded ? null : 4,
                overflow: _expanded ? null : TextOverflow.ellipsis,
              ),
              TextButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                child: Text(_expanded ? 'Ver menos' : 'Ver mais'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
