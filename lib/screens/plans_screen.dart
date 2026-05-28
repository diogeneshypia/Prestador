import 'package:flutter/material.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../services/subscription_service.dart';

class PlansScreen extends StatefulWidget {
  const PlansScreen({super.key, required this.subscriptionService});

  final SubscriptionService subscriptionService;

  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  late Future<_PlansData> _future = _load();

  @override
  void initState() {
    super.initState();
    widget.subscriptionService.purchaseMessages.listen(_showMessage);
  }

  Future<_PlansData> _load() async {
    await widget.subscriptionService.initializePurchases();
    return _PlansData(
      currentPlan: await widget.subscriptionService.currentPlan(),
      products: await widget.subscriptionService.loadProducts(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Planos'),
        actions: [
          TextButton.icon(
            onPressed: _restore,
            icon: const Icon(Icons.restore),
            label: const Text('Restaurar compras'),
          ),
        ],
      ),
      body: FutureBuilder<_PlansData>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data!;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              _PlanCard(
                title: 'Free',
                subtitle: 'Para testar e começar organizado',
                price: 'R\$ 0',
                selected: data.currentPlan == PlanTier.free,
                features: const [
                  'Até 5 clientes',
                  'Até 5 ordens de serviço',
                  'PDF com marca GestUpSystem',
                  'Sem backup em nuvem',
                  'Sem relatórios avançados',
                ],
                actionLabel: 'Plano atual',
                onTap: data.currentPlan == PlanTier.free
                    ? null
                    : () => widget.subscriptionService.setPlan(PlanTier.free),
              ),
              _PlanCard(
                title: 'Pro',
                subtitle: 'Para operar sem limite no dia a dia',
                price:
                    _priceFor(data.products, 'pro') ??
                    'Configurar no Play Console',
                selected: data.currentPlan == PlanTier.pro,
                highlighted: true,
                features: const [
                  'Clientes e OS ilimitados',
                  'PDF profissional',
                  'Assinatura na tela',
                  'Agenda e financeiro',
                  'Backup na nuvem',
                  'Logo personalizada nas OS',
                ],
                actionLabel: 'Experimentar Pro',
                onTap: () => _buyOrExplain(data.products, 'pro'),
              ),
              _PlanCard(
                title: 'Premium',
                subtitle: 'Para crescer com relatórios e recursos avançados',
                price:
                    _priceFor(data.products, 'premium') ??
                    'Configurar no Play Console',
                selected: data.currentPlan == PlanTier.premium,
                features: const [
                  'Tudo do Pro',
                  'Relatórios avançados',
                  'Anexos avançados',
                  'Exportação PDF/CSV',
                  'Recursos futuros',
                  'Suporte prioritário',
                ],
                actionLabel: 'Assinar Premium',
                onTap: () => _buyOrExplain(data.products, 'premium'),
              ),
              const SizedBox(height: 12),
              const Card(
                child: ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('Configuração externa necessária'),
                  subtitle: Text(
                    'Crie os produtos no Google Play Console com os IDs documentados no código e publique uma versão de teste para validar compras reais.',
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  String? _priceFor(List<ProductDetails> products, String tier) {
    final matches = products.where((item) => item.id.contains(tier)).toList();
    if (matches.isEmpty) return null;
    return matches.first.price;
  }

  Future<void> _buyOrExplain(List<ProductDetails> products, String tier) async {
    final matches = products.where((item) => item.id.contains(tier)).toList();
    if (matches.isEmpty) {
      _showMessage(
        'Produto não encontrado. Configure os IDs no Play Console e teste em uma versão publicada.',
      );
      return;
    }
    await widget.subscriptionService.buy(matches.first);
  }

  Future<void> _restore() async {
    try {
      await widget.subscriptionService.restorePurchases();
      _showMessage('Restauração de compras solicitada.');
      setState(() => _future = _load());
    } catch (_) {
      _showMessage('Não foi possível restaurar compras agora.');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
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
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: highlighted
          ? scheme.primaryContainer.withValues(alpha: 0.45)
          : null,
      child: Padding(
        padding: const EdgeInsets.all(16),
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
            const SizedBox(height: 8),
            Text(
              price,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            ...features.map(
              (feature) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Icon(Icons.check_circle, color: scheme.primary, size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: Text(feature)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: highlighted
                  ? FilledButton(
                      onPressed: selected ? null : onTap,
                      child: Text(actionLabel),
                    )
                  : OutlinedButton(
                      onPressed: selected ? null : onTap,
                      child: Text(actionLabel),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlansData {
  _PlansData({required this.currentPlan, required this.products});

  final PlanTier currentPlan;
  final List<ProductDetails> products;
}
