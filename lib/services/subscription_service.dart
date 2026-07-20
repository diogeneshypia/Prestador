import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import '../repositories/app_repository.dart';
import '../utils/app_constants.dart';
import 'app_preferences.dart';
import 'auth_service.dart';

enum PlanTier { free, pro, premium }

extension PlanTierLabel on PlanTier {
  String get id => switch (this) {
    PlanTier.free => 'free',
    PlanTier.pro => 'pro',
    PlanTier.premium => 'premium',
  };

  String get label => switch (this) {
    PlanTier.free => 'Free',
    PlanTier.pro => 'Pro',
    PlanTier.premium => 'Premium',
  };

  bool get hasUnlimitedUsage => this != PlanTier.free;
  bool get hasCloudBackup => this != PlanTier.free;
  bool get hasAdvancedReports => this == PlanTier.premium;
  bool get hasAdvancedAttachments => this == PlanTier.premium;
  bool get hasProfessionalPdf => this != PlanTier.free;
  bool get hasQuoteCalculator => this != PlanTier.free;
}

class SubscriptionService {
  SubscriptionService({
    required this.repository,
    required this.preferences,
    required this.authService,
  });

  final AppRepository repository;
  final AppPreferences preferences;
  final AuthService authService;
  final _messageController = StreamController<String>.broadcast();

  Stream<String> get purchaseMessages => _messageController.stream;

  Future<PlanTier> currentPlan() async {
    final settings = await repository.getSettings();
    final cached = await preferences.cachedPlan();
    final localPlan = _parsePlan(
      settings.plan == 'free' ? cached : settings.plan,
    );
    final status = await preferences.subscriptionStatus();
    final expiresAt = await preferences.subscriptionExpiresAt();
    if (kDebugMode && status == 'debug') return localPlan;

    final notExpired =
        expiresAt == null || expiresAt.isAfter(DateTime.now().toUtc());
    final active =
        ((status == 'active' || status == 'trial') && notExpired) ||
        (status == 'cancel_at_period_end' &&
            expiresAt != null &&
            expiresAt.isAfter(DateTime.now().toUtc()));
    return active ? _parsePlan(cached) : PlanTier.free;
  }

  Future<SubscriptionSnapshot> snapshot() async {
    final plan = await currentPlan();
    final status = await preferences.subscriptionStatus();
    final expiresAt = await preferences.subscriptionExpiresAt();
    final manageUrl = await preferences.subscriptionManageUrl();
    final verifiedAt = await preferences.subscriptionVerifiedAt();
    return SubscriptionSnapshot(
      plan: plan,
      status: status,
      statusLabel: _statusLabel(status, plan),
      expiresAt: expiresAt,
      manageUrl: manageUrl,
      verifiedAt: verifiedAt,
      backendConfigured: AppConstants.subscriptionBackendBaseUrl.isNotEmpty,
    );
  }

  Future<void> setPlanForDebug(PlanTier plan) async {
    if (!kDebugMode) return;
    await _saveLocalPlan(plan);
    await preferences.setSubscriptionCache(plan: plan.id, status: 'debug');
    _messageController.add('Plano simulado em debug: ${plan.label}.');
  }

  Future<SubscriptionActionResult> openCheckout(MercadoPagoPlan plan) async {
    try {
      final response = await authService.authorizedJson(
        'POST',
        '/api/v1/subscription/checkout',
        body: {'plan': plan.id},
      );
      if (!response.isSuccessful) {
        return SubscriptionActionResult(
          success: false,
          message:
              (response.body['message'] as String?) ??
              'Não foi possível iniciar a assinatura.',
        );
      }
      final url = (response.body['checkout_url'] as String?)?.trim() ?? '';
      final serverMessage = (response.body['message'] as String?)?.trim();
      if (url.isEmpty) {
        return SubscriptionActionResult(
          success: false,
          message: 'O servidor não retornou o link de pagamento.',
        );
      }
      final uri = Uri.tryParse(url);
      if (uri == null || !uri.hasScheme) {
        return SubscriptionActionResult(
          success: false,
          message: 'Link de pagamento inválido.',
        );
      }
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      return SubscriptionActionResult(
        success: opened,
        message: opened
            ? serverMessage?.isNotEmpty == true
                  ? serverMessage!
                  : 'Abrimos o Mercado Pago para assinar o plano ${plan.label}.'
            : 'Não foi possível abrir o Mercado Pago agora.',
      );
    } catch (_) {
      return SubscriptionActionResult(
        success: false,
        message: 'Não foi possível conectar ao servidor de assinaturas.',
      );
    }
  }

  Future<SubscriptionActionResult> verifySubscription() async {
    final baseUrl = AppConstants.subscriptionBackendBaseUrl.trim();
    if (baseUrl.isEmpty) {
      return SubscriptionActionResult(
        success: false,
        message:
            'Sua assinatura será ativada após confirmação do pagamento pelo suporte. Em breve a ativação será automática.',
      );
    }

    try {
      final response = await authService.authorizedJson(
        'GET',
        '/api/v1/subscription/me',
      );
      if (!response.isSuccessful) {
        return SubscriptionActionResult(
          success: false,
          message:
              (response.body['message'] as String?) ??
              'Não foi possível validar a assinatura agora.',
        );
      }
      final decoded = response.body;
      final subscription = decoded['subscription'];
      if (subscription is! Map) {
        return SubscriptionActionResult(
          success: false,
          message: 'Resposta de assinatura inválida.',
        );
      }
      final data = Map<String, dynamic>.from(subscription);
      final status = (data['status'] as String?) ?? 'inactive';
      final plan = _parsePlan((data['plan'] as String?) ?? 'free');
      final expiresAt = DateTime.tryParse(
        (data['expires_at'] as String?) ?? '',
      );
      final manageUrl = data['manage_url'] as String?;
      await _saveVerifiedSubscription(
        plan: plan,
        status: status,
        expiresAt: expiresAt,
        manageUrl: manageUrl,
      );
      if (status == 'cancel_at_period_end' && plan != PlanTier.free) {
        return SubscriptionActionResult(
          success: true,
          message:
              'Renovação cancelada. O plano ${plan.label} continua ativo até o vencimento.',
        );
      }
      if ((status == 'active' || status == 'trial') && plan != PlanTier.free) {
        return SubscriptionActionResult(
          success: true,
          message: 'Assinatura ${plan.label} ativada com sucesso.',
        );
      }
      if (status == 'canceled' || status == 'cancelled') {
        return SubscriptionActionResult(
          success: true,
          message:
              'Assinatura cancelada. Seus dados continuam salvos no plano Free.',
        );
      }
      return SubscriptionActionResult(
        success: false,
        message: 'Pagamento ainda não confirmado para esta conta.',
      );
    } catch (_) {
      return SubscriptionActionResult(
        success: false,
        message: 'Não foi possível verificar a assinatura agora.',
      );
    }
  }

  Future<SubscriptionActionResult> cancelSubscription() async {
    try {
      final response = await authService.authorizedJson(
        'POST',
        '/api/v1/subscription/cancel',
      );
      if (!response.isSuccessful) {
        return SubscriptionActionResult(
          success: false,
          message:
              (response.body['message'] as String?) ??
              'N\u00e3o foi poss\u00edvel cancelar a assinatura agora.',
        );
      }

      final subscription = response.body['subscription'];
      final data = subscription is Map
          ? Map<String, dynamic>.from(subscription)
          : <String, dynamic>{};
      final status = (data['status'] as String?) ?? 'canceled';
      final plan = _parsePlan((data['plan'] as String?) ?? 'free');
      final expiresAt = DateTime.tryParse(
        (data['expires_at'] as String?) ?? '',
      );
      final manageUrl = data['manage_url'] as String?;
      await _saveVerifiedSubscription(
        plan: plan,
        status: status,
        expiresAt: expiresAt,
        manageUrl: manageUrl,
      );
      return SubscriptionActionResult(
        success: true,
        message:
            (response.body['message'] as String?) ??
            'Renovação cancelada. Seu plano continua ativo até o fim do período pago.',
      );
    } catch (_) {
      return SubscriptionActionResult(
        success: false,
        message:
            'N\u00e3o foi poss\u00edvel conectar ao servidor para cancelar a assinatura.',
      );
    }
  }

  Future<FeatureGuardResult> canCreateContact() async {
    final plan = await currentPlan();
    if (plan.hasUnlimitedUsage) return FeatureGuardResult.allowed(plan);
    final count = (await repository.getContacts()).length;
    return count < 5
        ? FeatureGuardResult.allowed(plan)
        : FeatureGuardResult.blocked(
            plan,
            'O plano Free permite até 5 clientes. Faça upgrade para cadastrar clientes ilimitados.',
          );
  }

  Future<FeatureGuardResult> canCreateWorkOrder() async {
    final plan = await currentPlan();
    if (plan.hasUnlimitedUsage) return FeatureGuardResult.allowed(plan);
    final count = (await repository.getWorkOrders()).length;
    return count < 5
        ? FeatureGuardResult.allowed(plan)
        : FeatureGuardResult.blocked(
            plan,
            'O plano Free permite até 5 ordens de serviço. Faça upgrade para OS ilimitadas.',
          );
  }

  Future<FeatureGuardResult> canUseCloudBackup() async {
    final plan = await currentPlan();
    return plan.hasCloudBackup
        ? FeatureGuardResult.allowed(plan)
        : FeatureGuardResult.blocked(
            plan,
            'Backup em nuvem está disponível nos planos Pro e Premium.',
          );
  }

  Future<FeatureGuardResult> canUseQuoteCalculator() async {
    final plan = await currentPlan();
    return plan.hasQuoteCalculator
        ? FeatureGuardResult.allowed(plan)
        : FeatureGuardResult.blocked(
            plan,
            'A calculadora de orçamento está disponível nos planos Pro e Premium. Ela considera materiais, mão de obra, deslocamento, complexidade, risco, urgência e margem para sugerir quanto cobrar do cliente.',
          );
  }

  Future<FeatureGuardResult> canExportAdvancedReports() async {
    final plan = await currentPlan();
    return plan.hasAdvancedReports
        ? FeatureGuardResult.allowed(plan)
        : FeatureGuardResult.blocked(
            plan,
            'Relatórios avançados e exportações fazem parte do plano Premium.',
          );
  }

  Future<void> _saveLocalPlan(PlanTier plan) async {
    final settings = await repository.getSettings();
    await repository.saveSettings(settings.copyWith(plan: plan.id));
    await preferences.setCachedPlan(plan.id);
  }

  Future<void> _saveVerifiedSubscription({
    required PlanTier plan,
    required String status,
    DateTime? expiresAt,
    String? manageUrl,
  }) async {
    final settings = await repository.getSettings();
    await repository.saveSettings(settings.copyWith(plan: plan.id));
    await preferences.setSubscriptionCache(
      plan: plan.id,
      status: status,
      expiresAt: expiresAt,
      manageUrl: manageUrl,
    );
  }

  PlanTier _parsePlan(String value) {
    return switch (value) {
      'premium' => PlanTier.premium,
      'pro' => PlanTier.pro,
      _ => PlanTier.free,
    };
  }

  String _statusLabel(String status, PlanTier plan) {
    if (kDebugMode && status == 'debug') return 'Simulado em debug';
    return switch (status) {
      'active' => 'Ativa',
      'trial' => 'Per\u00edodo de teste',
      'pending' => 'Aguardando pagamento',
      'blocked' => 'Bloqueada',
      'cancel_at_period_end' => 'Renovação cancelada',
      'past_due' => 'Pagamento pendente',
      'canceled' => 'Cancelada',
      'cancelled' => 'Cancelada',
      _ =>
        AppConstants.subscriptionBackendBaseUrl.isEmpty
            ? 'Confirmação manual pelo suporte'
            : 'Não verificada',
    };
  }

  Future<void> dispose() async {
    await _messageController.close();
  }
}

class SubscriptionSnapshot {
  SubscriptionSnapshot({
    required this.plan,
    required this.status,
    required this.statusLabel,
    required this.expiresAt,
    required this.manageUrl,
    required this.verifiedAt,
    required this.backendConfigured,
  });

  final PlanTier plan;
  final String status;
  final String statusLabel;
  final DateTime? expiresAt;
  final String? manageUrl;
  final DateTime? verifiedAt;
  final bool backendConfigured;
}

class SubscriptionActionResult {
  SubscriptionActionResult({required this.success, required this.message});

  final bool success;
  final String message;
}

class FeatureGuardResult {
  FeatureGuardResult._(this.allowed, this.plan, this.message);

  final bool allowed;
  final PlanTier plan;
  final String? message;

  factory FeatureGuardResult.allowed(PlanTier plan) =>
      FeatureGuardResult._(true, plan, null);

  factory FeatureGuardResult.blocked(PlanTier plan, String message) =>
      FeatureGuardResult._(false, plan, message);
}
