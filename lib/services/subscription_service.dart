import 'dart:async';

import 'package:in_app_purchase/in_app_purchase.dart';

import '../repositories/app_repository.dart';
import '../utils/app_constants.dart';
import 'app_preferences.dart';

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
}

class SubscriptionService {
  SubscriptionService({required this.repository, required this.preferences});

  final AppRepository repository;
  final AppPreferences preferences;
  final InAppPurchase _iap = InAppPurchase.instance;

  StreamSubscription<List<PurchaseDetails>>? _subscription;
  final _purchaseController = StreamController<String>.broadcast();

  Stream<String> get purchaseMessages => _purchaseController.stream;

  Future<PlanTier> currentPlan() async {
    final settings = await repository.getSettings();
    final cached = await preferences.cachedPlan();
    return _parsePlan(settings.plan == 'free' ? cached : settings.plan);
  }

  Future<void> setPlan(PlanTier plan) async {
    final settings = await repository.getSettings();
    await repository.saveSettings(settings.copyWith(plan: plan.id));
    await preferences.setCachedPlan(plan.id);
  }

  Future<void> initializePurchases() async {
    await _subscription?.cancel();
    _subscription = _iap.purchaseStream.listen(
      _handlePurchases,
      onError: (_) => _purchaseController.add(
        'Não foi possível validar a compra agora. Tente novamente em instantes.',
      ),
    );
  }

  Future<List<ProductDetails>> loadProducts() async {
    final available = await _iap.isAvailable();
    if (!available) return [];
    final response = await _iap.queryProductDetails(BillingProductIds.all);
    if (response.error != null) {
      _purchaseController.add(
        'Play Billing retornou erro. Verifique produtos e Play Console.',
      );
    }
    return response.productDetails;
  }

  Future<void> buy(ProductDetails product) async {
    final params = PurchaseParam(productDetails: product);
    await _iap.buyNonConsumable(purchaseParam: params);
  }

  Future<void> restorePurchases() async {
    await _iap.restorePurchases();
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

  Future<FeatureGuardResult> canExportAdvancedReports() async {
    final plan = await currentPlan();
    return plan.hasAdvancedReports
        ? FeatureGuardResult.allowed(plan)
        : FeatureGuardResult.blocked(
            plan,
            'Relatórios avançados e exportações fazem parte do plano Premium.',
          );
  }

  Future<void> _handlePurchases(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      if (purchase.status == PurchaseStatus.purchased ||
          purchase.status == PurchaseStatus.restored) {
        await setPlan(_planForProduct(purchase.productID));
        _purchaseController.add('Assinatura atualizada com sucesso.');
      }
      if (purchase.status == PurchaseStatus.error) {
        _purchaseController.add(
          purchase.error?.message ?? 'Não foi possível concluir a compra.',
        );
      }
      if (purchase.pendingCompletePurchase) {
        await _iap.completePurchase(purchase);
      }
    }
  }

  PlanTier _planForProduct(String productId) {
    if (productId.contains('premium')) return PlanTier.premium;
    if (productId.contains('pro')) return PlanTier.pro;
    return PlanTier.free;
  }

  PlanTier _parsePlan(String value) {
    return switch (value) {
      'premium' => PlanTier.premium,
      'pro' => PlanTier.pro,
      _ => PlanTier.free,
    };
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    await _purchaseController.close();
  }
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
