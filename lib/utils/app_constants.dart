class AppConstants {
  static const appName = 'GestUpSystem Prestador';
  static const legacyAppName = 'ServiçoPro OS';
  static const generatedBy = 'Gerado por GestUpSystem Prestador';
  static const defaultWhatsappMessage =
      'Olá, segue a Ordem de Serviço nº {{numero}} da GestUpSystem Prestador.';
  static const defaultLegalNotes =
      'Declaro ciência e aceite dos serviços descritos nesta ordem de serviço.';
  static const privacyPolicyTodo =
      'TODO: configurar URL da política de privacidade antes da publicação.';
}

class BillingProductIds {
  static const proMonthly = 'gestupsystem_prestador_pro_mensal';
  static const premiumMonthly = 'gestupsystem_prestador_premium_mensal';
  static const proAnnual = 'gestupsystem_prestador_pro_anual';
  static const premiumAnnual = 'gestupsystem_prestador_premium_anual';

  static const all = {proMonthly, premiumMonthly, proAnnual, premiumAnnual};
}
