import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/app_models.dart';
import '../repositories/app_repository.dart';
import '../services/pdf_service.dart';
import '../services/subscription_service.dart';
import '../utils/app_formatters.dart';
import '../utils/app_responsive.dart';
import '../widgets/common_widgets.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({
    super.key,
    required this.repository,
    required this.pdfService,
    this.subscriptionService,
  });

  final AppRepository repository;
  final PdfService pdfService;
  final SubscriptionService? subscriptionService;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  late DateTime _start = DateTime(DateTime.now().year, DateTime.now().month);
  late DateTime _end = DateTime(
    DateTime.now().year,
    DateTime.now().month + 1,
    0,
  );

  @override
  Widget build(BuildContext context) {
    final res = AppResponsive(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Relatórios'),
        actions: [
          IconButton(
            tooltip: 'Exportar PDF',
            onPressed: _exportPdf,
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
          IconButton(
            tooltip: 'Exportar CSV',
            onPressed: _exportCsv,
            icon: const Icon(Icons.table_chart_outlined),
          ),
        ],
      ),
      body: FutureBuilder<_ReportData>(
        future: _load(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data!;
          return ListView(
            padding: res.screenPadding,
            children: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickDate(true),
                      icon: const Icon(Icons.date_range),
                      label: Text(AppFormatters.date(_start)),
                    ),
                  ),
                  SizedBox(width: res.spacingMd),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickDate(false),
                      icon: const Icon(Icons.event),
                      label: Text(AppFormatters.date(_end)),
                    ),
                  ),
                ],
              ),
              SizedBox(height: res.spacingLg),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth > 700 ? 4 : 2;
                  return GridView.count(
                    crossAxisCount: columns,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: columns == 2 ? 1.05 : 1.5,
                    children: [
                      SummaryCard(
                        title: 'Lucro no período',
                        value: AppFormatters.currency(
                          data.revenue - data.expenses,
                        ),
                        icon: Icons.savings_outlined,
                        color: Colors.teal,
                      ),
                      SummaryCard(
                        title: 'Faturamento',
                        value: AppFormatters.currency(data.revenue),
                        icon: Icons.trending_up,
                        color: Colors.green,
                      ),
                      SummaryCard(
                        title: 'Despesas',
                        value: AppFormatters.currency(data.expenses),
                        icon: Icons.trending_down,
                        color: Colors.redAccent,
                      ),
                      SummaryCard(
                        title: 'Margem',
                        value: data.revenue == 0
                            ? '0%'
                            : '${(((data.revenue - data.expenses) / data.revenue) * 100).toStringAsFixed(1)}%',
                        icon: Icons.percent,
                        color: Colors.indigo,
                      ),
                    ],
                  );
                },
              ),
              SectionHeader(title: 'Ordens por status'),
              _MetricList(values: data.ordersByStatus),
              SectionHeader(title: 'Serviços mais vendidos'),
              _MetricList(values: data.serviceRevenue, currency: true),
              SectionHeader(title: 'Materiais mais usados'),
              _MetricList(values: data.materialsUsage),
              SectionHeader(title: 'Materiais com estoque baixo'),
              if (data.lowStock.isEmpty)
                const Card(
                  child: ListTile(
                    title: Text('Nenhum material abaixo do mínimo.'),
                  ),
                )
              else
                ...data.lowStock.map(
                  (item) => Card(
                    child: ListTile(
                      leading: const Icon(Icons.warning_amber),
                      title: Text(item.name),
                      subtitle: Text(
                        'Atual: ${item.quantity} • mínimo: ${item.minimumQuantity}',
                      ),
                    ),
                  ),
                ),
              SectionHeader(title: 'Clientes que mais compraram'),
              _MetricList(values: data.revenueByCustomer, currency: true),
              SectionHeader(title: 'Despesas por categoria'),
              _MetricList(values: data.expensesByCategory, currency: true),
              SectionHeader(title: 'Pendências'),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.draw_outlined),
                      title: const Text('OS pendentes de assinatura'),
                      trailing: Text(data.pendingSignature.toString()),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.payments_outlined),
                      title: const Text('OS pendentes de pagamento'),
                      trailing: Text(data.pendingPayment.toString()),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<_ReportData> _load() async {
    final transactions = await widget.repository.getTransactions(
      start: _start,
      end: _end,
    );
    final stats = await widget.repository.getDashboardStats(DateTime.now());
    final materials = await widget.repository.getMaterials();
    final orders = await widget.repository.getWorkOrders();
    return _ReportData(
      transactions: transactions,
      stats: stats,
      revenue: transactions
          .where((item) => item.type == 'receita')
          .fold(0.0, (sum, item) => sum + item.amount),
      expenses: transactions
          .where((item) => item.type == 'despesa')
          .fold(0.0, (sum, item) => sum + item.amount),
      ordersByStatus: await widget.repository.countOrdersByStatus(),
      serviceRevenue: await widget.repository.serviceRevenue(),
      materialsUsage: await widget.repository.materialsUsage(),
      revenueByCustomer: await widget.repository.revenueByCustomer(),
      expensesByCategory: await widget.repository.expensesByCategory(
        start: _start,
        end: _end,
      ),
      lowStock: materials.where((item) => item.isLowStock).toList(),
      pendingSignature: orders
          .where(
            (order) =>
                (order.signaturePath ?? '').isEmpty &&
                (order.signedDocumentPath ?? '').isEmpty,
          )
          .length,
      pendingPayment: orders
          .where((order) => order.paymentStatus != 'pago')
          .length,
    );
  }

  Future<void> _pickDate(bool start) async {
    final selected = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      initialDate: start ? _start : _end,
    );
    if (selected == null) return;
    setState(() {
      if (start) {
        _start = selected;
      } else {
        _end = selected;
      }
    });
  }

  Future<void> _exportPdf() async {
    if (!await _canExport()) return;
    final data = await _load();
    final file = await widget.pdfService.generateFinancialReport(
      start: _start,
      end: _end,
      transactions: data.transactions,
      stats: data.stats,
    );
    await widget.pdfService.shareFile(
      file,
      text: 'Relatório financeiro GestUpSystem Prestador',
    );
  }

  Future<void> _exportCsv() async {
    if (!await _canExport()) return;
    final transactions = await widget.repository.getTransactions(
      start: _start,
      end: _end,
    );
    final buffer = StringBuffer('data,tipo,categoria,descricao,valor,status\n');
    for (final item in transactions) {
      buffer.writeln(
        [
          AppFormatters.date(item.date),
          item.type,
          item.category,
          item.description.replaceAll(',', ' '),
          item.amount.toStringAsFixed(2),
          item.status,
        ].join(','),
      );
    }
    final directory = await getApplicationDocumentsDirectory();
    final file = File(
      p.join(
        directory.path,
        'relatorio_financeiro_${DateTime.now().millisecondsSinceEpoch}.csv',
      ),
    );
    await file.writeAsString(buffer.toString());
    await Share.shareXFiles([
      XFile(file.path),
    ], text: 'CSV financeiro GestUpSystem Prestador');
  }

  Future<bool> _canExport() async {
    final service = widget.subscriptionService;
    if (service == null) return true;
    final guard = await service.canExportAdvancedReports();
    if (guard.allowed) return true;
    if (!mounted) return false;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(guard.message!)));
    return false;
  }
}

class _MetricList extends StatelessWidget {
  const _MetricList({required this.values, this.currency = false});

  final Map<String, num> values;
  final bool currency;

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) {
      return const Card(child: ListTile(title: Text('Sem dados para exibir.')));
    }
    final maxValue = values.values.fold<num>(
      0,
      (max, item) => item > max ? item : max,
    );
    final sorted = values.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Card(
      child: Column(
        children: sorted.take(8).map((entry) {
          final percent = maxValue == 0 ? 0.0 : entry.value / maxValue;
          return ListTile(
            title: Text(entry.key),
            subtitle: LinearProgressIndicator(value: percent.toDouble()),
            trailing: Text(
              currency
                  ? AppFormatters.currency(entry.value)
                  : entry.value.toStringAsFixed(entry.value % 1 == 0 ? 0 : 2),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _ReportData {
  _ReportData({
    required this.transactions,
    required this.stats,
    required this.revenue,
    required this.expenses,
    required this.ordersByStatus,
    required this.serviceRevenue,
    required this.materialsUsage,
    required this.revenueByCustomer,
    required this.expensesByCategory,
    required this.lowStock,
    required this.pendingSignature,
    required this.pendingPayment,
  });

  final List<FinancialTransaction> transactions;
  final DashboardStats stats;
  final double revenue;
  final double expenses;
  final Map<String, int> ordersByStatus;
  final Map<String, double> serviceRevenue;
  final Map<String, double> materialsUsage;
  final Map<String, double> revenueByCustomer;
  final Map<String, double> expensesByCategory;
  final List<MaterialItem> lowStock;
  final int pendingSignature;
  final int pendingPayment;
}
