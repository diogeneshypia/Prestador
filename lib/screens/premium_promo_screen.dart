import 'package:flutter/material.dart';

import '../utils/app_responsive.dart';

class PremiumPromoScreen extends StatelessWidget {
  const PremiumPromoScreen({
    super.key,
    required this.onContinueFree,
    required this.openPlans,
    required this.onSubscribeNow,
    required this.onVerifyPaid,
  });

  final Future<void> Function() onContinueFree;
  final Future<void> Function() openPlans;
  final Future<void> Function() onSubscribeNow;
  final Future<void> Function() onVerifyPaid;

  @override
  Widget build(BuildContext context) {
    final res = AppResponsive(context);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Assinatura GestUpSystem'),
        actions: [
          IconButton(
            tooltip: 'Fechar',
            onPressed: onContinueFree,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(res.scale(16), res.spacingMd, res.scale(16), res.spacingXxl),
        children: [
          Text(
            'Assinatura GestUpSystem',
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900),
          ),
          SizedBox(height: res.spacingMd),
          Text(
            'Pague com segurança pelo Mercado Pago e desbloqueie recursos comerciais para vender, executar e receber com mais controle.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          SizedBox(height: res.spacingXxl),
          Wrap(
            spacing: res.spacingMd,
            runSpacing: res.spacingMd,
            children: const [
              _BenefitCard(icon: Icons.all_inclusive, text: 'OS ilimitadas'),
              _BenefitCard(
                icon: Icons.picture_as_pdf,
                text: 'PDF profissional',
              ),
              _BenefitCard(icon: Icons.cloud_upload, text: 'Backup na nuvem'),
              _BenefitCard(
                icon: Icons.query_stats,
                text: 'Relatórios avançados',
              ),
              _BenefitCard(icon: Icons.draw, text: 'Assinatura digital'),
              _BenefitCard(
                icon: Icons.calculate_outlined,
                text: 'Calculadora de orçamento',
              ),
              _BenefitCard(icon: Icons.payments, text: 'Financeiro completo'),
              _BenefitCard(icon: Icons.image, text: 'Logo nas OS'),
            ],
          ),
          SizedBox(height: res.spacingXxl),
          const _PlanComparison(),
          SizedBox(height: res.spacingXxl),
          FilledButton.icon(
            onPressed: onSubscribeNow,
            icon: const Icon(Icons.rocket_launch),
            label: const Text('Assinar agora'),
          ),
          SizedBox(height: res.spacingMd),
          OutlinedButton.icon(
            onPressed: openPlans,
            icon: const Icon(Icons.workspace_premium_outlined),
            label: const Text('Ver planos'),
          ),
          SizedBox(height: res.spacingMd),
          OutlinedButton.icon(
            onPressed: onVerifyPaid,
            icon: const Icon(Icons.verified_outlined),
            label: const Text('Já paguei, verificar assinatura'),
          ),
          TextButton(
            onPressed: onContinueFree,
            child: const Text('Continuar no grátis'),
          ),
        ],
      ),
    );
  }
}

class _BenefitCard extends StatelessWidget {
  const _BenefitCard({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final res = AppResponsive(context);
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 156,
      child: Card(
        color: scheme.primaryContainer.withValues(alpha: 0.55),
        child: Padding(
          padding: res.cardPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: scheme.primary),
              SizedBox(height: res.spacingMd),
              Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlanComparison extends StatelessWidget {
  const _PlanComparison();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: const [
          _CompareRow(
            feature: 'Clientes e OS',
            free: '5',
            pro: 'Ilimitado',
            premium: 'Ilimitado',
          ),
          Divider(height: 1),
          _CompareRow(
            feature: 'PDF profissional',
            free: 'Marca simples',
            pro: 'Sim',
            premium: 'Sim',
          ),
          Divider(height: 1),
          _CompareRow(
            feature: 'Backup na nuvem',
            free: 'Não',
            pro: 'Sim',
            premium: 'Sim',
          ),
          Divider(height: 1),
          _CompareRow(
            feature: 'Calculadora',
            free: 'Não',
            pro: 'Sim',
            premium: 'Sim',
          ),
          Divider(height: 1),
          _CompareRow(
            feature: 'Relatórios avançados',
            free: 'Não',
            pro: 'Básico',
            premium: 'Sim',
          ),
        ],
      ),
    );
  }
}

class _CompareRow extends StatelessWidget {
  const _CompareRow({
    required this.feature,
    required this.free,
    required this.pro,
    required this.premium,
  });

  final String feature;
  final String free;
  final String pro;
  final String premium;

  @override
  Widget build(BuildContext context) {
    final res = AppResponsive(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: res.scale(12), vertical: res.scale(10)),
      child: Row(
        children: [
          Expanded(flex: 2, child: Text(feature)),
          Expanded(child: Text(free, textAlign: TextAlign.center)),
          Expanded(child: Text(pro, textAlign: TextAlign.center)),
          Expanded(child: Text(premium, textAlign: TextAlign.center)),
        ],
      ),
    );
  }
}
