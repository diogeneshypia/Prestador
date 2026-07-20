enum QuoteComplexity { low, medium, high, veryHigh }

enum QuoteRisk { low, medium, high, veryHigh }

enum QuoteDeadline { normal, urgent, emergency }

extension QuoteComplexityInfo on QuoteComplexity {
  String get label => switch (this) {
    QuoteComplexity.low => 'Baixa',
    QuoteComplexity.medium => 'Média',
    QuoteComplexity.high => 'Alta',
    QuoteComplexity.veryHigh => 'Muito alta',
  };

  double get rate => switch (this) {
    QuoteComplexity.low => 0,
    QuoteComplexity.medium => 0.10,
    QuoteComplexity.high => 0.20,
    QuoteComplexity.veryHigh => 0.35,
  };
}

extension QuoteRiskInfo on QuoteRisk {
  String get label => switch (this) {
    QuoteRisk.low => 'Baixo',
    QuoteRisk.medium => 'Médio',
    QuoteRisk.high => 'Alto',
    QuoteRisk.veryHigh => 'Muito alto',
  };

  double get rate => switch (this) {
    QuoteRisk.low => 0,
    QuoteRisk.medium => 0.08,
    QuoteRisk.high => 0.15,
    QuoteRisk.veryHigh => 0.25,
  };
}

extension QuoteDeadlineInfo on QuoteDeadline {
  String get label => switch (this) {
    QuoteDeadline.normal => 'Normal',
    QuoteDeadline.urgent => 'Urgente',
    QuoteDeadline.emergency => 'Emergencial',
  };

  double get rate => switch (this) {
    QuoteDeadline.normal => 0,
    QuoteDeadline.urgent => 0.15,
    QuoteDeadline.emergency => 0.30,
  };
}

class QuoteMaterialInput {
  QuoteMaterialInput({
    required this.id,
    required this.name,
    required this.quantity,
    required this.unitCost,
    required this.fromStock,
  });

  final String id;
  final String name;
  final double quantity;
  final double unitCost;
  final bool fromStock;

  double get total => _nonNegative(quantity) * _nonNegative(unitCost);
}

class QuoteCalculationInput {
  QuoteCalculationInput({
    required this.materials,
    required this.labor,
    required this.travel,
    required this.complexity,
    required this.risk,
    required this.deadline,
    required this.profitMarginPercent,
    required this.discount,
  });

  final List<QuoteMaterialInput> materials;
  final double labor;
  final double travel;
  final QuoteComplexity complexity;
  final QuoteRisk risk;
  final QuoteDeadline deadline;
  final double profitMarginPercent;
  final double discount;
}

class QuoteCalculationResult {
  QuoteCalculationResult({
    required this.materialsValue,
    required this.subtotal,
    required this.complexityAmount,
    required this.riskAmount,
    required this.deadlineAmount,
    required this.profitMarginAmount,
    required this.discount,
    required this.finalValue,
    required this.estimatedProfit,
  });

  final double materialsValue;
  final double subtotal;
  final double complexityAmount;
  final double riskAmount;
  final double deadlineAmount;
  final double profitMarginAmount;
  final double discount;
  final double finalValue;
  final double estimatedProfit;

  double get adjustments =>
      complexityAmount + riskAmount + deadlineAmount + profitMarginAmount;
}

class QuoteCalculatorService {
  const QuoteCalculatorService();

  QuoteCalculationResult calculate(QuoteCalculationInput input) {
    final materialsValue = input.materials.fold<double>(
      0,
      (total, item) => total + item.total,
    );
    final labor = _nonNegative(input.labor);
    final travel = _nonNegative(input.travel);
    final subtotal = materialsValue + labor + travel;
    final complexityAmount = subtotal * input.complexity.rate;
    final riskAmount = subtotal * input.risk.rate;
    final deadlineAmount = subtotal * input.deadline.rate;
    final valueWithAdjustments =
        subtotal + complexityAmount + riskAmount + deadlineAmount;
    final marginPercent = _nonNegative(
      input.profitMarginPercent,
    ).clamp(0, 1000).toDouble();
    final profitMarginAmount = valueWithAdjustments * marginPercent / 100;
    final discount = _nonNegative(input.discount);
    final finalValue = (valueWithAdjustments + profitMarginAmount - discount)
        .clamp(0, double.infinity)
        .toDouble();

    return QuoteCalculationResult(
      materialsValue: materialsValue,
      subtotal: subtotal,
      complexityAmount: complexityAmount,
      riskAmount: riskAmount,
      deadlineAmount: deadlineAmount,
      profitMarginAmount: profitMarginAmount,
      discount: discount,
      finalValue: finalValue,
      estimatedProfit: finalValue - materialsValue - travel,
    );
  }
}

double calculateServiceLaborBase(double standardPrice, double materialCost) {
  return (_nonNegative(standardPrice) - _nonNegative(materialCost))
      .clamp(0, double.infinity)
      .toDouble();
}

double _nonNegative(double value) {
  if (!value.isFinite || value <= 0) return 0;
  return value;
}
