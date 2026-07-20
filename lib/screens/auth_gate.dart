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
import '../utils/app_constants.dart';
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
    authService: widget.authService,
  );
  late final _cloudBackupService = CloudBackupService(
    repository: widget.repository,
    authService: widget.authService,
  );
  bool _demoMode = false;

  @override
  void dispose() {
    _subscriptionService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.authService.isConfigured) {
      if (!_demoMode) {
        return AuthScreen(
          authService: widget.authService,
          onDemoMode: () => setState(() => _demoMode = true),
        );
      }
      return _buildAppFlow();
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
        return _buildAppFlow();
      },
    );
  }

  Future<bool> _hasActivePaidPlan() async {
    try {
      await _subscriptionService.verifySubscription();
      final plan = await _subscriptionService.currentPlan();
      return plan != PlanTier.free;
    } catch (_) {
      try {
        final plan = await _subscriptionService.currentPlan();
        return plan != PlanTier.free;
      } catch (_) {
        return false;
      }
    }
  }

  Widget _buildAppFlow() {
    return FutureBuilder<bool>(
      future: Future.wait([
        widget.preferences.hasSeenOnboarding(),
        _hasActivePaidPlan(),
      ])      .then((results) {
        final hasSeen = results[0];
        final hasPaidPlan = results[1];
        if (hasPaidPlan) {
          widget.preferences.setOnboardingSeen(true);
          widget.preferences.markPromoShownToday();
          return true;
        }
        return hasSeen;
      }),
      builder: (context, onboardingSnapshot) {
        if (!onboardingSnapshot.hasData) return const _StartupLoading();
        if (!onboardingSnapshot.data!) {
          return OnboardingScreen(
            onFinish: () async {
              await widget.preferences.setOnboardingSeen(true);
              if (mounted) setState(() {});
            },
          );
        }
        return FutureBuilder<bool>(
          future: widget.preferences.shouldShowPromoToday(),
          builder: (context, promoSnapshot) {
            if (!promoSnapshot.hasData) return const _StartupLoading();
            if (promoSnapshot.data!) {
              return FutureBuilder<PlanTier>(
                future: _subscriptionService.currentPlan(),
                builder: (context, planSnapshot) {
                  final isFree = planSnapshot.data == PlanTier.free;
                  if (!isFree) {
                    return _buildHome();
                  }
                  return PremiumPromoScreen(
                    onContinueFree: () async {
                      await widget.preferences.markPromoShownToday();
                      if (mounted) setState(() {});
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
                      if (mounted) setState(() {});
                    },
                    onSubscribeNow: () async {
                      await widget.preferences.markPromoShownToday();
                      final result = await _subscriptionService.openCheckout(
                        MercadoPagoPlan.proMonthly,
                      );
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(result.message)));
                    },
                    onVerifyPaid: () async {
                      final result = await _subscriptionService
                          .verifySubscription();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(result.message)));
                    },
                  );
                },
              );
            }
            return _buildHome();
          },
        );
      },
    );
  }

  Widget _buildHome() {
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
