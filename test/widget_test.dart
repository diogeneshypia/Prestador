import 'package:flutter_test/flutter_test.dart';
import 'package:servicopro_os/services/subscription_service.dart';
import 'package:servicopro_os/utils/app_formatters.dart';

void main() {
  test('formata moeda brasileira', () {
    expect(AppFormatters.currency(123.45), contains('123,45'));
  });

  test('calculadora de orçamento está disponível somente no Pro e Premium', () {
    expect(PlanTier.free.hasQuoteCalculator, isFalse);
    expect(PlanTier.pro.hasQuoteCalculator, isTrue);
    expect(PlanTier.premium.hasQuoteCalculator, isTrue);
  });
}
