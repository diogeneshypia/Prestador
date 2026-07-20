import 'dart:async';

import 'package:flutter/material.dart';

import '../services/subscription_service.dart';
import '../utils/app_constants.dart';
import '../utils/app_responsive.dart';

class PlansScreen extends StatefulWidget {
  const PlansScreen({super.key, required this.subscriptionService});

  final SubscriptionService subscriptionService;

  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  late Future<_PlansData> _future = _load();
  StreamSubscription<String>? _messages;
  bool _checking = false;
  bool _cancelling = false;
  MercadoPagoPlan? _openingPlan;

  @override
  void initState() {
    super.initState();
    _messages = widget.subscriptionService.purchaseMessages.listen(
      _showMessage,
    );
  }

  @override
  void dispose() {
    _messages?.cancel();
    super.dispose();
  }

  Future<_PlansData> _load() async {
    return _PlansData(snapshot: await widget.subscriptionService.snapshot());
  }

  @override
  Widget build(BuildContext context) {
    final res = AppResponsive(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Assinatura GestUpSystem')),
      body: FutureBuilder<_PlansData>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data!;
          return ListView(
            padding: EdgeInsets.fromLTRB(res.scale(16), res.spacingMd, res.scale(16), res.spacingXxl),
            children: [
              _HeaderCard(onVerify: _checking ? null : _verifySubscription),
              SizedBox(height: res.spacingLg),
              _PlanCard(
                title: 'Free',
                subtitle: 'Para testar e começar organizado',
                price: 'R\$ 0',
                selected: data.currentPlan == PlanTier.free,
                features: const [
                  'Até 5 clientes',
                  'Até 5 ordens de serviço',
                  'Sem backup em nuvem',
                  'Sem relatórios avançados',
                  'Sem anexos avançados',
                ],
                actionLabel: data.currentPlan == PlanTier.free
                    ? 'Plano atual'
                    : 'Continuar no grátis',
                onTap: null,
              ),
              _PlanCard(
                title: 'Pro Mensal',
                subtitle: 'Para operar sem limite no dia a dia',
                price: 'R\$ 29,00/mês',
                selected: data.currentPlan == PlanTier.pro,
                highlighted: true,
                features: const [
                  'Clientes ilimitados',
                  'Ordens ilimitadas',
                  'PDF profissional',
                  'Assinatura na tela',
                  'Agenda',
                  'Financeiro',
                  'Backup',
                  'Logo personalizada',
                  'Calculadora de orçamento',
                ],
                actionLabel: _openingPlan == MercadoPagoPlan.proMonthly
                    ? 'Abrindo Mercado Pago...'
                    : 'Assinar Pro Mensal',
                onTap: _openingPlan == null
                    ? () => _openCheckout(MercadoPagoPlan.proMonthly)
                    : null,
              ),
              _PlanCard(
                title: 'Premium Mensal',
                subtitle: 'Para crescer com recursos avançados',
                price: 'R\$ 49,00/mês',
                selected: data.currentPlan == PlanTier.premium,
                features: const [
                  'Tudo do Pro',
                  'Relatórios avançados',
                  'Anexos',
                  'Exportação PDF/CSV',
                  'Suporte prioritário',
                  'Recursos futuros',
                ],
                actionLabel: _openingPlan == MercadoPagoPlan.premiumMonthly
                    ? 'Abrindo Mercado Pago...'
                    : 'Assinar Premium Mensal',
                onTap: _openingPlan == null
                    ? () => _openCheckout(MercadoPagoPlan.premiumMonthly)
                    : null,
              ),
              _PlanCard(
                title: 'Pro Anual',
                subtitle: 'Economia para operar o ano inteiro',
                price: 'R\$ 299,00/ano',
                selected: data.currentPlan == PlanTier.pro,
                features: const [
                  'Clientes ilimitados',
                  'Ordens ilimitadas',
                  'PDF profissional',
                  'Assinatura na tela',
                  'Agenda e financeiro',
                  'Backup',
                  'Logo personalizada',
                  'Calculadora de orçamento',
                ],
                actionLabel: _openingPlan == MercadoPagoPlan.proAnnual
                    ? 'Abrindo Mercado Pago...'
                    : 'Assinar Pro Anual',
                onTap: _openingPlan == null
                    ? () => _openCheckout(MercadoPagoPlan.proAnnual)
                    : null,
              ),
              _PlanCard(
                title: 'Premium Anual',
                subtitle: 'Plano completo com melhor custo anual',
                price: 'R\$ 499,00/ano',
                selected: data.currentPlan == PlanTier.premium,
                highlighted: true,
                features: const [
                  'Tudo do Pro',
                  'Relatórios avançados',
                  'Anexos',
                  'Exportação PDF/CSV',
                  'Suporte prioritário',
                  'Recursos futuros',
                ],
                actionLabel: _openingPlan == MercadoPagoPlan.premiumAnnual
                    ? 'Abrindo Mercado Pago...'
                    : 'Assinar Premium Anual',
                onTap: _openingPlan == null
                    ? () => _openCheckout(MercadoPagoPlan.premiumAnnual)
                    : null,
              ),
              SizedBox(height: res.spacingLg),
              Card(
                child: Padding(
                  padding: EdgeInsets.all(res.spacingXl),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ativação da assinatura',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      SizedBox(height: res.spacingMd),
                      const Text(
                        'Pague com segurança pelo Mercado Pago. A confirmação é processada automaticamente pelo servidor GestUpSystem.',
                      ),
                      if (data.hasCanceledRenewal) ...[
                        SizedBox(height: res.spacingLg),
                        Container(
                          width: double.infinity,
                          padding: res.cardPadding,
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.event_available_outlined),
                              SizedBox(width: res.spacingMd),
                              Expanded(
                                child: Text(
                                  data.snapshot.expiresAt == null
                                      ? 'Renovação cancelada. Não haverá nova cobrança.'
                                      : 'Renovação cancelada. Seu plano continua ativo até ${MaterialLocalizations.of(context).formatMediumDate(data.snapshot.expiresAt!.toLocal())}.',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      SizedBox(height: res.spacingLg),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _checking ? null : _verifySubscription,
                          icon: _checking
                              ? SizedBox.square(
                                  dimension: res.spacingXl,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.verified_outlined),
                          label: const Text('Já paguei, verificar assinatura'),
                        ),
                      ),
                      if (data.canCancel) ...[
                        SizedBox(height: res.spacingLg),
                        const Divider(),
                        SizedBox(height: res.spacingXs),
                        Text(
                          'Cancelar assinatura',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        SizedBox(height: res.spacingXs),
                        const Text(
                          'Interrompe a renovação automática. O plano continua ativo até o fim do período já pago e seus dados não serão apagados.',
                        ),
                        SizedBox(height: res.spacingLg),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _cancelling
                                ? null
                                : _confirmCancelSubscription,
                            icon: _cancelling
                                ? SizedBox.square(
                                    dimension: res.spacingXl,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.cancel_outlined),
                            label: const Text('Cancelar assinatura'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Theme.of(
                                context,
                              ).colorScheme.error,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openCheckout(MercadoPagoPlan plan) async {
    if (_openingPlan != null) return;
    setState(() => _openingPlan = plan);
    try {
      final result = await widget.subscriptionService.openCheckout(plan);
      _showMessage(result.message);
    } finally {
      if (mounted) setState(() => _openingPlan = null);
    }
  }

  Future<void> _verifySubscription() async {
    setState(() => _checking = true);
    try {
      final result = await widget.subscriptionService.verifySubscription();
      _showMessage(result.message);
      setState(() => _future = _load());
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _confirmCancelSubscription() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancelar assinatura?'),
        content: const Text(
          'A renovação automática será interrompida, mas o plano Pro ou Premium continuará ativo até o fim do mês ou ano já pago. Depois dessa data, a conta voltará para Free. Nenhum dado será apagado.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Voltar'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.cancel_outlined),
            label: const Text('Confirmar cancelamento'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _cancelling = true);
    try {
      final result = await widget.subscriptionService.cancelSubscription();
      _showMessage(result.message);
      setState(() => _future = _load());
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({required this.onVerify});

  final VoidCallback? onVerify;

  @override
  Widget build(BuildContext context) {
    final res = AppResponsive(context);
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.primaryContainer.withValues(alpha: 0.4),
      child: Padding(
        padding: EdgeInsets.all(res.spacingXl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.workspace_premium_outlined, color: scheme.primary),
                SizedBox(width: res.spacingMd),
                Expanded(
                  child: Text(
                    'Assinatura GestUpSystem',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: res.spacingMd),
            const Text('Pague com segurança pelo Mercado Pago.'),
            SizedBox(height: res.spacingLg),
            OutlinedButton.icon(
              onPressed: onVerify,
              icon: const Icon(Icons.fact_check_outlined),
              label: const Text('Já paguei, verificar assinatura'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.title,
    required this.subtitle,
    required this.price,
    required this.features,
    required this.actionLabel,
    required this.selected,
    this.highlighted = false,
    this.onTap,
  });

  final String title;
  final String subtitle;
  final String price;
  final List<String> features;
  final String actionLabel;
  final bool selected;
  final bool highlighted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final res = AppResponsive(context);
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: highlighted
          ? scheme.primaryContainer.withValues(alpha: 0.45)
          : null,
      child: Padding(
        padding: EdgeInsets.all(res.spacingXl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (selected)
                  const Chip(avatar: Icon(Icons.check), label: Text('Atual')),
              ],
            ),
            Text(subtitle),
            SizedBox(height: res.spacingMd),
            Text(
              price,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            SizedBox(height: res.spacingLg),
            ...features.map(
              (feature) => Padding(
                padding: EdgeInsets.only(bottom: res.spacingSm),
                child: Row(
                  children: [
                    Icon(Icons.check_circle, color: scheme.primary, size: res.smallIconSize),
                    SizedBox(width: res.spacingMd),
                    Expanded(child: Text(feature)),
                  ],
                ),
              ),
            ),
            SizedBox(height: res.spacingLg),
            SizedBox(
              width: double.infinity,
              child: highlighted
                  ? FilledButton(onPressed: onTap, child: Text(actionLabel))
                  : OutlinedButton(onPressed: onTap, child: Text(actionLabel)),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlansData {
  _PlansData({required this.snapshot});

  final SubscriptionSnapshot snapshot;

  PlanTier get currentPlan => snapshot.plan;

  bool get canCancel =>
      currentPlan != PlanTier.free ||
      const {
        'active',
        'trial',
        'pending',
        'blocked',
        'past_due',
      }.contains(snapshot.status);

  bool get hasCanceledRenewal => snapshot.status == 'cancel_at_period_end';
}
