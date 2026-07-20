import 'package:flutter_test/flutter_test.dart';
import 'package:servicopro_os/services/quote_calculator_service.dart';

void main() {
  group('QuoteCalculatorService', () {
    const service = QuoteCalculatorService();

    test('calcula materiais, ajustes, margem e desconto', () {
      final result = service.calculate(
        QuoteCalculationInput(
          materials: [
            QuoteMaterialInput(
              id: 'material-1',
              name: 'Material',
              quantity: 2,
              unitCost: 50,
              fromStock: true,
            ),
          ],
          labor: 200,
          travel: 50,
          complexity: QuoteComplexity.medium,
          risk: QuoteRisk.medium,
          deadline: QuoteDeadline.urgent,
          profitMarginPercent: 20,
          discount: 10,
        ),
      );

      expect(result.materialsValue, 100);
      expect(result.subtotal, 350);
      expect(result.complexityAmount, 35);
      expect(result.riskAmount, 28);
      expect(result.deadlineAmount, 52.5);
      expect(result.profitMarginAmount, closeTo(93.1, 0.001));
      expect(result.finalValue, closeTo(548.6, 0.001));
      expect(result.estimatedProfit, closeTo(398.6, 0.001));
    });

    test('calcula orçamento simples sem material', () {
      final result = service.calculate(_input(labor: 200));

      expect(result.materialsValue, 0);
      expect(result.subtotal, 200);
      expect(result.finalValue, 200);
      expect(result.estimatedProfit, 200);
    });

    test('soma vários materiais corretamente', () {
      final result = service.calculate(
        _input(
          materials: [
            _material(quantity: 2, unitCost: 50),
            _material(id: 'material-2', quantity: 3, unitCost: 20),
          ],
        ),
      );

      expect(result.materialsValue, 160);
      expect(result.finalValue, 160);
    });

    test('material avulso participa do cálculo', () {
      final result = service.calculate(
        _input(
          materials: [
            _material(
              id: 'manual-1',
              quantity: 2,
              unitCost: 35,
              fromStock: false,
            ),
          ],
          labor: 100,
        ),
      );

      expect(result.materialsValue, 70);
      expect(result.finalValue, 170);
    });

    test('aplica complexidade alta', () {
      final result = service.calculate(
        _input(labor: 100, complexity: QuoteComplexity.high),
      );

      expect(result.complexityAmount, 20);
      expect(result.finalValue, 120);
    });

    test('aplica risco alto', () {
      final result = service.calculate(
        _input(labor: 100, risk: QuoteRisk.high),
      );

      expect(result.riskAmount, 15);
      expect(result.finalValue, 115);
    });

    test('aplica urgência', () {
      final result = service.calculate(
        _input(labor: 100, deadline: QuoteDeadline.urgent),
      );

      expect(result.deadlineAmount, 15);
      expect(result.finalValue, 115);
    });

    test('abate desconto no final', () {
      final result = service.calculate(_input(labor: 200, discount: 50));

      expect(result.discount, 50);
      expect(result.finalValue, 150);
    });

    test('aplica margem após os acréscimos', () {
      final result = service.calculate(
        _input(
          labor: 100,
          complexity: QuoteComplexity.medium,
          profitMarginPercent: 20,
        ),
      );

      expect(result.complexityAmount, 10);
      expect(result.profitMarginAmount, 22);
      expect(result.finalValue, 132);
    });

    test('campos zerados produzem orçamento zerado', () {
      final result = service.calculate(_input());

      expect(result.subtotal, 0);
      expect(result.finalValue, 0);
      expect(result.estimatedProfit, 0);
    });

    test('ignora valores negativos e não finitos', () {
      final result = service.calculate(
        _input(
          materials: [
            _material(quantity: -2, unitCost: 50),
            _material(id: 'material-2', quantity: 1, unitCost: double.nan),
          ],
          labor: -10,
          travel: double.infinity,
          discount: -30,
          profitMarginPercent: double.nan,
        ),
      );

      expect(result.materialsValue, 0);
      expect(result.finalValue, 0);
    });

    test('lucro estimado mostra prejuízo quando houver', () {
      final result = service.calculate(
        _input(
          materials: [_material(quantity: 1, unitCost: 100)],
          discount: 200,
        ),
      );

      expect(result.finalValue, 0);
      expect(result.estimatedProfit, -100);
    });

    test('nunca retorna valor final negativo', () {
      final result = service.calculate(
        QuoteCalculationInput(
          materials: const [],
          labor: 100,
          travel: 0,
          complexity: QuoteComplexity.low,
          risk: QuoteRisk.low,
          deadline: QuoteDeadline.normal,
          profitMarginPercent: 0,
          discount: 500,
        ),
      );

      expect(result.finalValue, 0);
      expect(result.estimatedProfit, 0);
    });
  });

  test('separa materiais da mão de obra sem duplicar o preço padrão', () {
    expect(calculateServiceLaborBase(300, 100), 200);
  });

  test('não gera mão de obra negativa quando materiais superam o preço', () {
    expect(calculateServiceLaborBase(80, 100), 0);
  });
}

QuoteCalculationInput _input({
  List<QuoteMaterialInput> materials = const [],
  double labor = 0,
  double travel = 0,
  QuoteComplexity complexity = QuoteComplexity.low,
  QuoteRisk risk = QuoteRisk.low,
  QuoteDeadline deadline = QuoteDeadline.normal,
  double profitMarginPercent = 0,
  double discount = 0,
}) {
  return QuoteCalculationInput(
    materials: materials,
    labor: labor,
    travel: travel,
    complexity: complexity,
    risk: risk,
    deadline: deadline,
    profitMarginPercent: profitMarginPercent,
    discount: discount,
  );
}

QuoteMaterialInput _material({
  String id = 'material-1',
  double quantity = 1,
  double unitCost = 0,
  bool fromStock = true,
}) {
  return QuoteMaterialInput(
    id: id,
    name: 'Material',
    quantity: quantity,
    unitCost: unitCost,
    fromStock: fromStock,
  );
}
