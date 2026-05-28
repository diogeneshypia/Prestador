import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../models/app_models.dart';
import '../repositories/app_repository.dart';
import '../services/pdf_service.dart';
import '../services/subscription_service.dart';
import '../utils/app_formatters.dart';
import '../widgets/common_widgets.dart';
import 'contacts_screen.dart';
import 'materials_screen.dart';
import 'reports_screen.dart';
import 'work_orders_screen.dart';
import 'agenda_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.repository,
    required this.pdfService,
    this.subscriptionService,
    this.onBlocked,
    required this.onOpenTab,
    required this.onOpenFinance,
    required this.onOpenMaterials,
  });

  final AppRepository repository;
  final PdfService pdfService;
  final SubscriptionService? subscriptionService;
  final Future<void> Function(String message)? onBlocked;
  final ValueChanged<int> onOpenTab;
  final VoidCallback onOpenFinance;
  final VoidCallback onOpenMaterials;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late Future<DashboardStats> _future = widget.repository.getDashboardStats(
    DateTime.now(),
  );

  void _reload() {
    setState(() {
      _future = widget.repository.getDashboardStats(DateTime.now());
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('GestUpSystem Prestador'),
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<DashboardStats>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final stats = snapshot.data!;
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 1000
                    ? 4
                    : constraints.maxWidth >= 640
                    ? 3
                    : 2;
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  children: [
                    Text(
                      'Resumo do mês',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 12),
                    GridView.count(
                      crossAxisCount: columns,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      childAspectRatio: columns == 2 ? 1.05 : 1.45,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      children: [
                        SummaryCard(
                          title: 'Faturamento bruto',
                          value: AppFormatters.currency(stats.revenue),
                          icon: Icons.trending_up,
                          color: Colors.green,
                          onTap: widget.onOpenFinance,
                        ),
                        SummaryCard(
                          title: 'Lucro estimado',
                          value: AppFormatters.currency(stats.estimatedProfit),
                          icon: Icons.savings_outlined,
                          color: Colors.teal,
                          onTap: widget.onOpenFinance,
                        ),
                        SummaryCard(
                          title: 'Custos com materiais',
                          value: AppFormatters.currency(stats.materialCost),
                          icon: Icons.inventory_2_outlined,
                          color: Colors.orange,
                          onTap: widget.onOpenMaterials,
                        ),
                        SummaryCard(
                          title: 'Despesas fixas',
                          value: AppFormatters.currency(stats.fixedExpenses),
                          icon: Icons.receipt_long_outlined,
                          color: Colors.redAccent,
                          onTap: widget.onOpenFinance,
                        ),
                        SummaryCard(
                          title: 'OS abertas',
                          value: stats.openOrders.toString(),
                          icon: Icons.assignment_late_outlined,
                          onTap: () => widget.onOpenTab(2),
                        ),
                        SummaryCard(
                          title: 'OS concluídas',
                          value: stats.completedOrders.toString(),
                          icon: Icons.task_alt,
                          color: Colors.indigo,
                          onTap: () => widget.onOpenTab(2),
                        ),
                        SummaryCard(
                          title: 'Visitas de hoje',
                          value: stats.todayVisits.toString(),
                          icon: Icons.event_available,
                          color: Colors.cyan,
                          onTap: () => widget.onOpenTab(3),
                        ),
                        SummaryCard(
                          title: 'Contas próximas',
                          value: stats.upcomingBills.toString(),
                          icon: Icons.notifications_active_outlined,
                          color: Colors.deepOrange,
                          onTap: widget.onOpenFinance,
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _Alerts(stats: stats),
                    const SizedBox(height: 18),
                    Text(
                      'Receitas x despesas',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    SizedBox(height: 240, child: _RevenueChart(stats: stats)),
                    const SizedBox(height: 18),
                    Text(
                      'Atalhos rápidos',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _QuickAction(
                          icon: Icons.assignment_add,
                          label: 'Nova OS',
                          onTap: _newWorkOrder,
                        ),
                        _QuickAction(
                          icon: Icons.person_add_alt,
                          label: 'Novo cliente',
                          onTap: _newContact,
                        ),
                        _QuickAction(
                          icon: Icons.event,
                          label: 'Nova visita',
                          onTap: () => _push(
                            VisitFormScreen(repository: widget.repository),
                          ),
                        ),
                        _QuickAction(
                          icon: Icons.add_box_outlined,
                          label: 'Novo insumo',
                          onTap: () => _push(
                            MaterialFormScreen(repository: widget.repository),
                          ),
                        ),
                        _QuickAction(
                          icon: Icons.bar_chart,
                          label: 'Relatório',
                          onTap: () => _push(
                            ReportsScreen(
                              repository: widget.repository,
                              pdfService: widget.pdfService,
                              subscriptionService: widget.subscriptionService,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }

  Future<void> _push(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    _reload();
  }

  Future<void> _newContact() async {
    if (widget.subscriptionService != null) {
      final guard = await widget.subscriptionService!.canCreateContact();
      if (!guard.allowed) {
        await widget.onBlocked?.call(guard.message!);
        return;
      }
    }
    await _push(ContactFormScreen(repository: widget.repository));
  }

  Future<void> _newWorkOrder() async {
    if (widget.subscriptionService != null) {
      final guard = await widget.subscriptionService!.canCreateWorkOrder();
      if (!guard.allowed) {
        await widget.onBlocked?.call(guard.message!);
        return;
      }
    }
    await _push(WorkOrderFormScreen(repository: widget.repository));
  }
}

class _Alerts extends StatelessWidget {
  const _Alerts({required this.stats});

  final DashboardStats stats;

  @override
  Widget build(BuildContext context) {
    final alerts = <Widget>[];
    if (stats.lowStockCount > 0) {
      alerts.add(
        _AlertChip(
          icon: Icons.warning_amber,
          text: '${stats.lowStockCount} insumo(s) com estoque baixo',
        ),
      );
    }
    if (stats.pendingPayments > 0) {
      alerts.add(
        _AlertChip(
          icon: Icons.payments_outlined,
          text: '${stats.pendingPayments} OS aguardando pagamento',
        ),
      );
    }
    if (stats.pendingSignatures > 0) {
      alerts.add(
        _AlertChip(
          icon: Icons.draw_outlined,
          text: '${stats.pendingSignatures} OS pendente(s) de assinatura',
        ),
      );
    }
    if (alerts.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 8, runSpacing: 8, children: alerts);
  }
}

class _AlertChip extends StatelessWidget {
  const _AlertChip({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Chip(
      avatar: Icon(icon, size: 18, color: scheme.error),
      label: Text(text),
      backgroundColor: scheme.errorContainer.withValues(alpha: 0.45),
      side: BorderSide(color: scheme.error.withValues(alpha: 0.2)),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onTap,
      icon: Icon(icon),
      label: Text(label),
    );
  }
}

class _RevenueChart extends StatelessWidget {
  const _RevenueChart({required this.stats});

  final DashboardStats stats;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maxValue = max(
      100,
      [
        ...stats.monthlyRevenue.values,
        ...stats.monthlyExpenses.values,
      ].fold<double>(0, max),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 18, 12, 8),
        child: BarChart(
          BarChartData(
            maxY: maxValue * 1.2,
            borderData: FlBorderData(show: false),
            gridData: FlGridData(
              show: true,
              drawVerticalLine: false,
              getDrawingHorizontalLine: (value) =>
                  FlLine(color: scheme.outlineVariant, strokeWidth: 1),
            ),
            titlesData: FlTitlesData(
              leftTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              topTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              rightTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 28,
                  interval: 1,
                  getTitlesWidget: (value, meta) {
                    final month = value.toInt();
                    if (month < 1 || month > 12 || month.isEven) {
                      return const SizedBox.shrink();
                    }
                    return Text(
                      AppFormatters.monthName(month),
                      style: Theme.of(context).textTheme.labelSmall,
                    );
                  },
                ),
              ),
            ),
            barGroups: List.generate(12, (index) {
              final month = index + 1;
              return BarChartGroupData(
                x: month,
                barsSpace: 4,
                barRods: [
                  BarChartRodData(
                    toY: stats.monthlyRevenue[month] ?? 0,
                    color: Colors.green,
                    width: 7,
                    borderRadius: BorderRadius.circular(2),
                  ),
                  BarChartRodData(
                    toY: stats.monthlyExpenses[month] ?? 0,
                    color: Colors.redAccent,
                    width: 7,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }
}
