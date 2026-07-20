import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/app_models.dart';
import '../repositories/app_repository.dart';
import '../services/quote_calculator_service.dart';
import '../services/subscription_service.dart';
import '../utils/app_formatters.dart';
import '../widgets/common_widgets.dart';
import 'services_screen.dart';
import 'work_orders_screen.dart';

class QuoteCalculatorScreen extends StatefulWidget {
  const QuoteCalculatorScreen({
    super.key,
    required this.repository,
    this.subscriptionService,
    this.onBlocked,
  });

  final AppRepository repository;
  final SubscriptionService? subscriptionService;
  final Future<void> Function(String message)? onBlocked;

  @override
  State<QuoteCalculatorScreen> createState() => _QuoteCalculatorScreenState();
}

class _QuoteCalculatorScreenState extends State<QuoteCalculatorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _calculator = const QuoteCalculatorService();
  final _customerName = TextEditingController();
  final _serviceName = TextEditingController();
  final _description = TextEditingController();
  final _labor = TextEditingController(text: 'R\$ 0,00');
  final _travel = TextEditingController(text: 'R\$ 0,00');
  final _margin = TextEditingController(text: '20');
  final _discount = TextEditingController(text: 'R\$ 0,00');

  late Future<void> _loadFuture;
  List<Contact> _contacts = [];
  List<MaterialItem> _stock = [];
  List<ServiceCatalogItem> _services = [];
  final List<QuoteMaterialInput> _materials = [];
  final Set<String> _serviceMaterialIds = {};
  String? _customerId;
  String? _selectedServiceId;
  ServiceCatalogItem? _selectedService;
  QuoteComplexity _complexity = QuoteComplexity.low;
  QuoteRisk _risk = QuoteRisk.low;
  QuoteDeadline _deadline = QuoteDeadline.normal;
  bool _saving = false;
  FeatureGuardResult? _calculatorAccess;

  @override
  void initState() {
    super.initState();
    _loadFuture = _load();
  }

  Future<void> _load() async {
    if (widget.subscriptionService != null) {
      _calculatorAccess = await widget.subscriptionService!
          .canUseQuoteCalculator();
      if (!_calculatorAccess!.allowed) return;
    }
    final results = await Future.wait([
      widget.repository.getContacts(type: 'cliente'),
      widget.repository.getMaterials(),
      widget.repository.getServices(),
    ]);
    _contacts = results[0] as List<Contact>;
    _stock = results[1] as List<MaterialItem>;
    _services = results[2] as List<ServiceCatalogItem>;
  }

  @override
  void dispose() {
    for (final controller in [
      _customerName,
      _serviceName,
      _description,
      _labor,
      _travel,
      _margin,
      _discount,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  QuoteCalculationResult get _result => _calculator.calculate(
    QuoteCalculationInput(
      materials: _materials,
      labor: AppFormatters.parseCurrency(_labor.text),
      travel: AppFormatters.parseCurrency(_travel.text),
      complexity: _complexity,
      risk: _risk,
      deadline: _deadline,
      profitMarginPercent:
          double.tryParse(_margin.text.replaceAll(',', '.')) ?? 0,
      discount: AppFormatters.parseCurrency(_discount.text),
    ),
  );

  @override
  Widget build(BuildContext context) {
    // res removed
    return FutureBuilder<void>(
      future: _loadFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (_calculatorAccess?.allowed == false) {
          return Scaffold(
            appBar: AppBar(title: const Text('Calculadora de orçamento')),
            body: Column(
              children: [
                Expanded(
                  child: EmptyState(
                    icon: Icons.lock_outline,
                    title: 'Recurso Pro e Premium',
                    message: _calculatorAccess!.message!,
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: widget.onBlocked == null
                            ? null
                            : () => widget.onBlocked!(
                                _calculatorAccess!.message!,
                              ),
                        icon: const Icon(Icons.workspace_premium_outlined),
                        label: const Text('Ver planos'),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        if (_services.isEmpty) {
          return Scaffold(
            appBar: AppBar(title: const Text('Calculadora de orçamento')),
            body: Column(
              children: [
                const Expanded(
                  child: EmptyState(
                    icon: Icons.design_services_outlined,
                    title: 'Cadastre um serviço primeiro',
                    message:
                        'A calculadora usa os serviços, preços e materiais cadastrados pelo prestador.',
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _openServices,
                        icon: const Icon(Icons.add),
                        label: const Text('Cadastrar serviço'),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        return Scaffold(
          appBar: AppBar(title: const Text('Calculadora de orçamento')),
          body: Form(
            key: _formKey,
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 140),
              children: [
                _ResultPanel(result: _result),
                SizedBox(height: 12),
                _buildServiceSection(),
                SizedBox(height: 12),
                _buildCustomerSection(),
                SizedBox(height: 12),
                _buildMaterialSection(),
                SizedBox(height: 12),
                _buildAdjustmentSection(),
                SizedBox(height: 12),
                _buildBreakdown(),
              ],
            ),
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _saving ? null : () => _create('orçamento'),
                      icon: const Icon(Icons.request_quote_outlined),
                      label: const Text('Criar orçamento'),
                    ),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _saving ? null : () => _create('aberta'),
                      icon: _saving
                          ? SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.assignment_add),
                      label: const Text('Gerar OS'),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  },
);
  }

  Widget _buildServiceSection() {
    // res removed
    final selectedId = _services.any((item) => item.id == _selectedServiceId)
        ? _selectedServiceId
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(
          title: 'Serviço',
          subtitle:
              'Selecione um serviço cadastrado para carregar preço, descrição e materiais.',
        ),
        DropdownButtonFormField<String>(
          initialValue: selectedId,
          decoration: const InputDecoration(
            labelText: 'Serviço cadastrado',
            prefixIcon: Icon(Icons.design_services_outlined),
          ),
          items: _services
              .map(
                (item) =>
                    DropdownMenuItem(value: item.id, child: Text(item.name)),
              )
              .toList(),
          onChanged: (value) {
            final service = _services
                .where((item) => item.id == value)
                .firstOrNull;
            if (service != null) _applyService(service);
          },
          validator: (value) =>
              value == null ? 'Selecione um serviço cadastrado.' : null,
        ),
        if (_selectedService != null)
          Padding(
            padding: EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Chip(
                  avatar: Icon(Icons.sell_outlined, size: 18),
                  label: Text(
                    'Valor padrão: ${AppFormatters.currency(_selectedService!.price)}',
                  ),
                ),
                Chip(
                  avatar: Icon(Icons.schedule_outlined, size: 18),
                  label: Text(
                    'Tempo médio: ${_formatDuration(_selectedService!.durationMinutes)}',
                  ),
                ),
                if (_selectedService!.category.trim().isNotEmpty)
                  Chip(label: Text(_selectedService!.category)),
              ],
            ),
          ),
        SizedBox(height: 12),
        TextFormField(
          controller: _serviceName,
          decoration: const InputDecoration(
            labelText: 'Serviço',
            prefixIcon: Icon(Icons.design_services_outlined),
          ),
          validator: (value) => value == null || value.trim().isEmpty
              ? 'Informe o serviço.'
              : null,
        ),
        SizedBox(height: 12),
        TextFormField(
          controller: _description,
          decoration: const InputDecoration(
            labelText: 'Descrição do que será feito',
            alignLabelWithHint: true,
          ),
          minLines: 3,
          maxLines: 5,
        ),
        SizedBox(height: 12),
        TextFormField(
          controller: _labor,
          decoration: const InputDecoration(
            labelText: 'Mão de obra',
            prefixIcon: Icon(Icons.engineering_outlined),
          ),
          keyboardType: TextInputType.number,
          inputFormatters: AppFormatters.currencyInput,
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }

  Widget _buildCustomerSection() {
    // res removed
    final selected = _contacts.any((item) => item.id == _customerId)
        ? _customerId
        : null;
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      initiallyExpanded: true,
      title: const Text('Cliente'),
      subtitle: const Text('Selecione um cadastro ou informe apenas o nome.'),
      children: [
        DropdownButtonFormField<String?>(
          initialValue: selected,
          decoration: const InputDecoration(
            labelText: 'Cliente cadastrado',
            prefixIcon: Icon(Icons.contacts_outlined),
          ),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('Informar manualmente'),
            ),
            ..._contacts.map(
              (item) => DropdownMenuItem<String?>(
                value: item.id,
                child: Text(item.name),
              ),
            ),
          ],
          onChanged: (value) {
            final contact = _contacts
                .where((item) => item.id == value)
                .firstOrNull;
            setState(() {
              _customerId = value;
              if (contact != null) _customerName.text = contact.name;
            });
          },
        ),
        SizedBox(height: 12),
        TextFormField(
          controller: _customerName,
          decoration: const InputDecoration(
            labelText: 'Nome do cliente',
            prefixIcon: Icon(Icons.person_outline),
          ),
          validator: (value) => value == null || value.trim().isEmpty
              ? 'Informe o cliente.'
              : null,
        ),
        SizedBox(height: 8),
      ],
    );
  }

  Widget _buildMaterialSection() {
    // res removed
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: 'Materiais',
          subtitle: AppFormatters.currency(_result.materialsValue),
          trailing: PopupMenuButton<String>(
            tooltip: 'Adicionar material',
            icon: const Icon(Icons.add_circle_outline),
            onSelected: (value) {
              if (value == 'stock') _addStockMaterial();
              if (value == 'manual') _addManualMaterial();
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'stock',
                child: ListTile(
                  leading: Icon(Icons.inventory_2_outlined),
                  title: Text('Do estoque'),
                ),
              ),
              PopupMenuItem(
                value: 'manual',
                child: ListTile(
                  leading: Icon(Icons.edit_outlined),
                  title: Text('Material avulso'),
                ),
              ),
            ],
          ),
        ),
        if (_materials.isEmpty)
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.inventory_2_outlined),
            title: Text('Nenhum material adicionado'),
            subtitle: Text('Você pode calcular apenas a mão de obra.'),
          )
        else
          ..._materials.map(
            (item) => ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                item.fromStock
                    ? Icons.inventory_outlined
                    : Icons.shopping_bag_outlined,
              ),
              title: Text(item.name),
              subtitle: Text(
                '${_decimal(item.quantity)} x ${AppFormatters.currency(item.unitCost)}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(AppFormatters.currency(item.total)),
                  IconButton(
                    tooltip: 'Remover',
                    onPressed: () => setState(() {
                      _serviceMaterialIds.remove(item.id);
                      _materials.remove(item);
                    }),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildAdjustmentSection() {
    // res removed
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: const Text('Ajustes comerciais'),
      subtitle: const Text('Deslocamento, complexidade, risco e margem.'),
      children: [
        TextFormField(
          controller: _travel,
          decoration: const InputDecoration(
            labelText: 'Deslocamento',
            prefixIcon: Icon(Icons.route_outlined),
          ),
          keyboardType: TextInputType.number,
          inputFormatters: AppFormatters.currencyInput,
          onChanged: (_) => setState(() {}),
        ),
        SizedBox(height: 12),
        DropdownButtonFormField<QuoteComplexity>(
          initialValue: _complexity,
          decoration: const InputDecoration(labelText: 'Complexidade'),
          items: QuoteComplexity.values
              .map(
                (item) => DropdownMenuItem(
                  value: item,
                  child: Text(
                    '${item.label} (${(item.rate * 100).toStringAsFixed(0)}%)',
                  ),
                ),
              )
              .toList(),
          onChanged: (value) => setState(() {
            _complexity = value ?? QuoteComplexity.low;
          }),
        ),
        SizedBox(height: 12),
        DropdownButtonFormField<QuoteRisk>(
          initialValue: _risk,
          decoration: const InputDecoration(labelText: 'Risco técnico'),
          items: QuoteRisk.values
              .map(
                (item) => DropdownMenuItem(
                  value: item,
                  child: Text(
                    '${item.label} (${(item.rate * 100).toStringAsFixed(0)}%)',
                  ),
                ),
              )
              .toList(),
          onChanged: (value) => setState(() {
            _risk = value ?? QuoteRisk.low;
          }),
        ),
        SizedBox(height: 12),
        DropdownButtonFormField<QuoteDeadline>(
          initialValue: _deadline,
          decoration: const InputDecoration(labelText: 'Urgência'),
          items: QuoteDeadline.values
              .map(
                (item) => DropdownMenuItem(
                  value: item,
                  child: Text(
                    '${item.label} (${(item.rate * 100).toStringAsFixed(0)}%)',
                  ),
                ),
              )
              .toList(),
          onChanged: (value) => setState(() {
            _deadline = value ?? QuoteDeadline.normal;
          }),
        ),
        SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _margin,
                decoration: const InputDecoration(
                  labelText: 'Margem de lucro',
                  suffixText: '%',
                  helperText: 'Aplicada após os acréscimos',
                ),
                keyboardType: TextInputType.number,
                inputFormatters: AppFormatters.decimalInput,
                onChanged: (_) => setState(() {}),
              ),
            ),
            SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _discount,
                decoration: const InputDecoration(labelText: 'Desconto'),
                keyboardType: TextInputType.number,
                inputFormatters: AppFormatters.currencyInput,
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        SizedBox(height: 8),
      ],
    );
  }

  Widget _buildBreakdown() {
    // res removed
    final result = _result;
    final rows = <(String, double)>[
      ('Materiais', result.materialsValue),
      ('Mão de obra', AppFormatters.parseCurrency(_labor.text)),
      ('Deslocamento', AppFormatters.parseCurrency(_travel.text)),
      ('Complexidade', result.complexityAmount),
      ('Risco', result.riskAmount),
      ('Urgência', result.deadlineAmount),
      ('Margem de lucro', result.profitMarginAmount),
      ('Desconto', -result.discount),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'Composição do preço'),
        for (final row in rows)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Expanded(child: Text(row.$1)),
                Text(
                  AppFormatters.currency(row.$2),
                  style: TextStyle(
                    color: row.$2 < 0
                        ? Theme.of(context).colorScheme.error
                        : null,
                  ),
                ),
              ],
            ),
          ),
        const Divider(),
        Row(
          children: [
            Expanded(
              child: Text(
                'Preço sugerido ao cliente',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Text(
              AppFormatters.currency(result.finalValue),
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ],
    );
  }

  void _applyService(ServiceCatalogItem service) {
    final additions = <QuoteMaterialInput>[];
    for (final preset in service.materials) {
      final match = _stock
          .where((item) => item.id == preset.materialId)
          .firstOrNull;
      final fromStock = match?.isStockControlled ?? false;
      additions.add(
        QuoteMaterialInput(
          id: fromStock
              ? preset.materialId
              : 'manual_service_${service.id}_${preset.materialId}',
          name: match?.name ?? preset.materialName,
          quantity: preset.quantity,
          unitCost: match?.unitCost ?? preset.unitCost,
          fromStock: fromStock,
        ),
      );
    }
    final materialCost = additions.fold<double>(
      0,
      (total, item) => total + item.total,
    );
    setState(() {
      _materials.removeWhere((item) => _serviceMaterialIds.contains(item.id));
      _serviceMaterialIds.clear();
      _selectedServiceId = service.id;
      _selectedService = service;
      _serviceName.text = service.name;
      _description.text = service.description;
      _labor.text = AppFormatters.currency(
        calculateServiceLaborBase(service.price, materialCost),
      );
      _margin.text = '0';
      _complexity = QuoteComplexity.low;
      _risk = QuoteRisk.low;
      _deadline = QuoteDeadline.normal;
      for (final addition in additions) {
        _materials.removeWhere((item) => item.id == addition.id);
        _materials.add(addition);
        _serviceMaterialIds.add(addition.id);
      }
    });
    if (materialCost > service.price) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'O custo atual dos materiais supera o valor padrão deste serviço.',
          ),
        ),
      );
    }
  }

  Future<void> _addStockMaterial() async {
    if (_stock.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cadastre um insumo primeiro.')),
      );
      return;
    }
    MaterialItem selected = _stock.first;
    final quantity = TextEditingController(text: '1');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        // res removed
        return StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Material do estoque'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<MaterialItem>(
                initialValue: selected,
                decoration: const InputDecoration(labelText: 'Material'),
                items: _stock
                    .map(
                      (item) =>
                          DropdownMenuItem(value: item, child: Text(item.name)),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    setDialogState(() => selected = value);
                  }
                },
              ),
              SizedBox(height: 12),
              TextFormField(
                controller: quantity,
                decoration: InputDecoration(
                  labelText: 'Quantidade',
                  helperText: selected.isStockControlled
                      ? 'Disponível: ${_decimal(selected.quantity)} ${selected.unit}'
                      : 'Material usado apenas para cálculo',
                ),
                keyboardType: TextInputType.number,
                inputFormatters: AppFormatters.decimalInput,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Adicionar'),
            ),
          ],
        ),
      );
    },
  );
    if (confirmed != true) {
      quantity.dispose();
      return;
    }
    final amount = AppFormatters.parseCurrency(quantity.text);
    quantity.dispose();
    if (amount <= 0) return;
    setState(() {
      final materialId = selected.isStockControlled
          ? selected.id
          : 'manual_catalog_${selected.id}';
      _serviceMaterialIds.remove(materialId);
      _materials.removeWhere((item) => item.id == materialId);
      _materials.add(
        QuoteMaterialInput(
          id: materialId,
          name: selected.name,
          quantity: amount,
          unitCost: selected.unitCost,
          fromStock: selected.isStockControlled,
        ),
      );
    });
    if (selected.isStockControlled && amount > selected.quantity && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'A quantidade supera o saldo atual. A confirmação será solicitada ao concluir a OS.',
          ),
        ),
      );
    }
  }

  Future<void> _addManualMaterial() async {
    final formKey = GlobalKey<FormState>();
    final name = TextEditingController();
    final quantity = TextEditingController(text: '1');
    final cost = TextEditingController(text: 'R\$ 0,00');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        // res removed
        return AlertDialog(
        title: const Text('Material avulso'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Nome'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Informe o material.'
                    : null,
              ),
              SizedBox(height: 12),
              TextFormField(
                controller: quantity,
                decoration: const InputDecoration(labelText: 'Quantidade'),
                keyboardType: TextInputType.number,
                inputFormatters: AppFormatters.decimalInput,
                validator: (value) =>
                    AppFormatters.parseCurrency(value ?? '') <= 0
                    ? 'Informe uma quantidade maior que zero.'
                    : null,
              ),
              SizedBox(height: 12),
              TextFormField(
                controller: cost,
                decoration: const InputDecoration(labelText: 'Custo unitário'),
                keyboardType: TextInputType.number,
                inputFormatters: AppFormatters.currencyInput,
                validator: (value) =>
                    AppFormatters.parseCurrency(value ?? '') <= 0
                    ? 'Informe um custo maior que zero.'
                    : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(context, true);
              }
            },
            child: const Text('Adicionar'),
          ),
        ],
      );
    },
    );
    if (confirmed != true) {
      name.dispose();
      quantity.dispose();
      cost.dispose();
      return;
    }
    setState(() {
      _materials.add(
        QuoteMaterialInput(
          id: 'manual_${widget.repository.newId()}',
          name: name.text.trim(),
          quantity: math.max(0, AppFormatters.parseCurrency(quantity.text)),
          unitCost: AppFormatters.parseCurrency(cost.text),
          fromStock: false,
        ),
      );
    });
    name.dispose();
    quantity.dispose();
    cost.dispose();
  }

  Future<void> _create(String status) async {
    if (widget.subscriptionService != null) {
      final calculatorGuard = await widget.subscriptionService!
          .canUseQuoteCalculator();
      if (!calculatorGuard.allowed) {
        await widget.onBlocked?.call(calculatorGuard.message!);
        return;
      }
      if (!mounted) return;
    }
    if (!_formKey.currentState!.validate()) return;
    final result = _result;
    if (!result.finalValue.isFinite || result.finalValue <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Informe mão de obra ou materiais para gerar um valor válido.',
          ),
        ),
      );
      return;
    }
    if (widget.subscriptionService != null) {
      final guard = await widget.subscriptionService!.canCreateWorkOrder();
      if (!guard.allowed) {
        await widget.onBlocked?.call(guard.message!);
        return;
      }
    }
    setState(() => _saving = true);
    try {
      final settings = await widget.repository.getSettings();
      final contact = _contacts
          .where((item) => item.id == _customerId)
          .firstOrNull;
      final adjustments =
          result.complexityAmount +
          result.riskAmount +
          result.deadlineAmount +
          result.profitMarginAmount +
          AppFormatters.parseCurrency(_travel.text);
      final order = WorkOrder(
        id: widget.repository.newId(),
        number: await widget.repository.getNextWorkOrderNumber(),
        prefix: settings.osPrefix,
        openedAt: DateTime.now(),
        status: status,
        customerId: contact?.id,
        customerName: _customerName.text.trim(),
        companyRequester: contact?.company,
        phone: contact?.phone,
        whatsapp: contact?.whatsapp,
        serviceAddress: contact?.address,
        zipCode: contact?.zipCode,
        mapLink: contact?.mapLink,
        problemDescription: _description.text.trim().isEmpty
            ? _serviceName.text.trim()
            : _description.text.trim(),
        services: [
          WorkOrderService(
            id: widget.repository.newId(),
            name: _serviceName.text.trim(),
            description: _description.text.trim().isEmpty
                ? _serviceName.text.trim()
                : _description.text.trim(),
            price: 0,
            costEstimate: result.materialsValue,
          ),
        ],
        materials: _materials
            .map(
              (item) => WorkOrderMaterial(
                materialId: item.id,
                materialName: item.name,
                quantity: item.quantity,
                unitCost: item.unitCost,
              ),
            )
            .toList(),
        laborValue: AppFormatters.parseCurrency(_labor.text),
        discount: result.discount,
        surcharge: adjustments,
        paymentStatus: 'pendente',
        internalNotes: [
          'Criado pela calculadora de orçamento.',
          if (_selectedService != null)
            'Serviço cadastrado: ${_selectedService!.name}.',
          if (_selectedService != null &&
              _selectedService!.category.trim().isNotEmpty)
            'Categoria: ${_selectedService!.category}.',
          if (_selectedService != null)
            'Tempo médio: ${_formatDuration(_selectedService!.durationMinutes)}.',
          'Complexidade: ${_complexity.label}.',
          'Risco: ${_risk.label}.',
          'Prazo: ${_deadline.label}.',
          'Margem aplicada: ${_margin.text.trim()}%.',
          'Deslocamento: ${AppFormatters.currency(AppFormatters.parseCurrency(_travel.text))}.',
        ].join('\n'),
        remoteSignatureStatus: 'nao enviada',
        warrantyDays: 90,
        quoteValidityDays: 7,
        partialPaid: 0,
        installments: 1,
        employeeCommission: 0,
        createdAt: DateTime.now(),
      );
      await widget.repository.saveWorkOrder(order);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              WorkOrderFormScreen(repository: widget.repository, order: order),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Não foi possível criar: $error')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openServices() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ServicesScreen(repository: widget.repository),
      ),
    );
    if (!mounted) return;
    setState(() => _loadFuture = _load());
  }

  String _decimal(double value) {
    if (value == value.roundToDouble()) return value.toInt().toString();
    return value.toStringAsFixed(2).replaceAll('.', ',');
  }

  String _formatDuration(int minutes) {
    if (minutes < 60) return '$minutes min';
    final hours = minutes ~/ 60;
    final remainder = minutes % 60;
    return remainder == 0 ? '${hours}h' : '${hours}h ${remainder}min';
  }
}

class _ResultPanel extends StatelessWidget {
  const _ResultPanel({required this.result});

  final QuoteCalculationResult result;

  @override
  Widget build(BuildContext context) {
    // res removed
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.primaryContainer,
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.calculate_outlined, color: scheme.onPrimaryContainer),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Preço sugerido para cobrar',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  Text(
                    AppFormatters.currency(result.finalValue),
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'Lucro estimado ${AppFormatters.currency(result.estimatedProfit)}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: result.estimatedProfit < 0
                          ? scheme.error
                          : scheme.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
