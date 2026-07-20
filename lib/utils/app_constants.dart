class AppConstants {
  static const appName = 'GestUpSystem Prestador';
  static const apiAppId = 'gestupsystem-prestador';
  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://gestupsystemapi.fly.dev',
  );
  static const legacyAppName = 'ServiçoPro OS';
  static const generatedBy = 'Gerado por GestUpSystem Prestador';
  static const defaultWhatsappMessage =
      'Olá, segue a Ordem de Serviço nº {{numero}} da GestUpSystem Prestador.';
  static const defaultLegalNotes =
      'Declaro ciência e aceite dos serviços descritos nesta ordem de serviço.';
  static const privacyPolicyTodo =
      'TODO: configurar URL da política de privacidade antes da publicação.';

  static const subscriptionBackendBaseUrl = apiBaseUrl;
  static const subscriptionSupportWhatsapp = '';
  static const subscriptionSupportEmail = '';
  static const githubRepoOwner = 'diogeneshypia';
  static const githubRepoName = 'Prestador';
}

class MercadoPagoSubscriptionUrls {
  static const proMonthly =
      'https://www.mercadopago.com.br/subscriptions/checkout?preapproval_plan_id=f912230570a34a1ca4df25811390dfc9';
  static const premiumMonthly =
      'https://www.mercadopago.com.br/subscriptions/checkout?preapproval_plan_id=b871fed25d06450b80835327bf828465';
  static const proAnnual =
      'https://www.mercadopago.com.br/subscriptions/checkout?preapproval_plan_id=9f7e4551a2df484f99fc60142d8a2cb4';
  static const premiumAnnual =
      'https://www.mercadopago.com.br/subscriptions/checkout?preapproval_plan_id=987716394e064c4497575fb7030c9480';
}

enum MercadoPagoPlan { proMonthly, premiumMonthly, proAnnual, premiumAnnual }

extension MercadoPagoPlanInfo on MercadoPagoPlan {
  String get id => switch (this) {
    MercadoPagoPlan.proMonthly => 'pro_monthly',
    MercadoPagoPlan.premiumMonthly => 'premium_monthly',
    MercadoPagoPlan.proAnnual => 'pro_annual',
    MercadoPagoPlan.premiumAnnual => 'premium_annual',
  };

  String get checkoutUrl => switch (this) {
    MercadoPagoPlan.proMonthly => MercadoPagoSubscriptionUrls.proMonthly,
    MercadoPagoPlan.premiumMonthly =>
      MercadoPagoSubscriptionUrls.premiumMonthly,
    MercadoPagoPlan.proAnnual => MercadoPagoSubscriptionUrls.proAnnual,
    MercadoPagoPlan.premiumAnnual => MercadoPagoSubscriptionUrls.premiumAnnual,
  };

  String get label => switch (this) {
    MercadoPagoPlan.proMonthly => 'Pro Mensal',
    MercadoPagoPlan.premiumMonthly => 'Premium Mensal',
    MercadoPagoPlan.proAnnual => 'Pro Anual',
    MercadoPagoPlan.premiumAnnual => 'Premium Anual',
  };
}
