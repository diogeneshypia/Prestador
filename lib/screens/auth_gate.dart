import 'package:flutter/material.dart';

import '../models/app_models.dart';
import '../repositories/app_repository.dart';
import '../services/app_preferences.dart';
import '../services/attachment_service.dart';
import '../services/auth_service.dart';
import '../services/backup_service.dart';
import '../services/cloud_backup_service.dart';
import '../services/pdf_service.dart';
import '../services/subscription_service.dart';
import 'auth_screen.dart';
import 'home_shell.dart';
import 'onboarding_screen.dart';
import 'plans_screen.dart';
import 'premium_promo_screen.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({
    super.key,
    required this.repository,
    required this.initialSettings,
    required this.authService,
    required this.preferences,
    required this.onThemeChanged,
  });

  final AppRepository repository;
  final CompanySettings initialSettings;
  final AuthService authService;
  final AppPreferences preferences;
  final ValueChanged<bool> onThemeChanged;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late final _pdfService = PdfService();
  late final _attachmentService = AttachmentService(widget.repository);
  late final _backupService = BackupService(widget.repository);
  late final _subscriptionService = SubscriptionService(
    repository: widget.repository,
    preferences: widget.preferences,
  );
  late final _cloudBackupService = CloudBackupService(
    repository: widget.repository,
    authService: widget.authService,
  );
  bool _showingPromo = false;

  @override
  void dispose() {
    _subscriptionService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.authService.isConfigured) {
      return AuthScreen(authService: widget.authService);
    }
    return StreamBuilder(
      stream: widget.authService.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const _StartupLoading();
        }
        if (!snapshot.hasData) {
          return AuthScreen(authService: widget.authService);
        }
        return FutureBuilder<bool>(
          future: widget.preferences.hasSeenOnboarding(),
          builder: (context, onboardingSnapshot) {
            if (!onboardingSnapshot.hasData) return const _StartupLoading();
            if (!onboardingSnapshot.data!) {
              return OnboardingScreen(
                onFinish: () async {
                  await widget.preferences.setOnboardingSeen(true);
                  if (mounted) setState(() => _showingPromo = true);
                },
              );
            }
            return FutureBuilder<bool>(
              future: _showingPromo
                  ? Future.value(true)
                  : widget.preferences.shouldShowPromoToday(),
              builder: (context, promoSnapshot) {
                if (!promoSnapshot.hasData) return const _StartupLoading();
                if (promoSnapshot.data!) {
                  return PremiumPromoScreen(
                    onContinueFree: () async {
                      await widget.preferences.markPromoShownToday();
                      if (mounted) setState(() => _showingPromo = false);
                    },
                    openPlans: () async {
                      await widget.preferences.markPromoShownToday();
                      if (!context.mounted) return;
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => PlansScreen(
                            subscriptionService: _subscriptionService,
                          ),
                        ),
                      );
                      if (mounted) setState(() => _showingPromo = false);
                    },
                  );
                }
                return HomeShell(
                  repository: widget.repository,
                  initialSettings: widget.initialSettings,
                  authService: widget.authService,
                  pdfService: _pdfService,
                  attachmentService: _attachmentService,
                  backupService: _backupService,
                  cloudBackupService: _cloudBackupService,
                  subscriptionService: _subscriptionService,
                  preferences: widget.preferences,
                  onThemeChanged: widget.onThemeChanged,
                );
              },
            );
          },
        );
      },
    );
  }
}

class _StartupLoading extends StatelessWidget {
  const _StartupLoading();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Carregando sua conta...'),
          ],
        ),
      ),
    );
  }
}
