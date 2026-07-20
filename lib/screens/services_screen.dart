import 'package:flutter/material.dart';

import '../models/app_models.dart';
import '../repositories/app_repository.dart';
import '../utils/app_formatters.dart';
import '../utils/app_responsive.dart';
import '../widgets/common_widgets.dart';

class ServicesScreen extends StatefulWidget {
  const ServicesScreen({super.key, required this.repository});

  final AppRepository repository;

  @override
  State<ServicesScreen> createState() => _ServicesScreenState();
}

class _ServicesScreenState extends State<ServicesScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final res = AppResponsive(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Serviços pré-cadastrados')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: const Text('Novo serviço'),
      ),
      body: Column(
        children: [
          SearchBox(
            controller: _search,
            hint: 'Buscar por nome, categoria ou descrição',
            onChanged: (_) => setState(() {}),
          ),
          Expanded(
            child: FutureBuilder<List<ServiceCatalogItem>>(
              future: widget.repository.getServices(query: _search.text),
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final services = snapshot.data!;
                if (services.isEmpty) {
                  return const EmptyState(
                    icon: Icons.handyman_outlined,
                    title: 'Nenhum serviço cadastrado',
                    message:
                        'Cadastre serviços prontos para preencher OS automaticamente.',
                  );
                }
                return ListView.separated(
                  padding: res.screenPadding,
                  itemCount: services.length,
                  separatorBuilder: (_, _) => SizedBox(height: res.spacingSm),
                  itemBuilder: (context, index) {
                    final service = services[index];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.handyman_outlined),
                        title: Text(service.name),
                        subtitle: Text(
                          '${service.category} • ${service.durationMinutes} min\n'
                          'Custo: ${AppFormatters.currency(service.estimatedCost)} • '
                          'Lucro: ${AppFormatters.currency(service.estimatedProfit)}',
                        ),
                        trailing: PopupMenuButton<String>(
                          onSelected: (value) {
                            if (value == 'edit') _openForm(service);
                            if (value == 'delete') _delete(service);
                          },
                          itemBuilder: (context) => const [
                            PopupMenuItem(
                              value: 'edit',
                              child: ListTile(
                                leading: Icon(Icons.edit),
                                title: Text('Editar'),
                              ),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: ListTile(
                                leading: Icon(Icons.delete),
                                title: Text('Excluir'),
                              ),
                            ),
                          ],
                        ),
                        onTap: () => _openForm(service),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openForm([ServiceCatalogItem? service]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            ServiceFormScreen(repository: widget.repository, service: service),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _delete(ServiceCatalogItem service) async {
    if (!await confirmDelete(context, service.name)) return;
    await widget.repository.deleteService(service.id);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Serviço excluído.')));
    setState(() {});
  }
}

class ServiceFormScreen extends StatefulWidget {
  const ServiceFormScreen({super.key, required this.repository, this.service});

  final AppRepository repository;
  final ServiceCatalogItem? service;

  @override
  State<ServiceFormScreen> createState() => _ServiceFormScreenState();
}

class _ServiceFormScreenState extends State<ServiceFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.service?.name ?? '');
  late final _description = TextEditingController(
    text: widget.service?.description ?? '',
  );
  late final _price = TextEditingController(
    text: widget.service?.price.toStringAsFixed(2).replaceAll('.', ',') ?? '0',
  );
  late final _duration = TextEditingController(
    text: widget.service?.durationMinutes.toString() ?? '60',
  );
  late final _category = TextEditingController(
    text: widget.service?.category ?? '',
  );
  late final _notes = TextEditingController(text: widget.service?.notes ?? '');
  late final String _id = widget.service?.id ?? widget.repository.newId();
  late final List<ServiceMaterialPreset> _materials = [
    ...?widget.service?.materials,
  ];

  @override
  void dispose() {
    for (final controller in [
      _name,
      _description,
      _price,
      _duration,
      _category,
      _notes,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  double get _cost => _materials.fold(0, (sum, item) => sum + item.cost);

  @override
  Widget build(BuildContext context) {
    final price = AppFormatters.parseCurrency(_price.text);
    final profit = price - _cost;
    final res = AppResponsive(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.service == null ? 'Novo serviço' : 'Editar serviço'),
        actions: [
          IconButton(
            tooltip: 'Salvar',
            onPressed: _save,
            icon: const Icon(Icons.save),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: res.screenPadding,
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'Nome do serviço',
                prefixIcon: Icon(Icons.handyman_outlined),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Informe o serviço.'
                  : null,
            ),
            SizedBox(height: res.spacingLg),
            TextFormField(
              controller: _description,
              decoration: const InputDecoration(
                labelText: 'Descrição padrão',
                prefixIcon: Icon(Icons.description_outlined),
              ),
              minLines: 3,
              maxLines: 5,
            ),
            SizedBox(height: res.spacingLg),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _price,
                    decoration: const InputDecoration(
                      labelText: 'Valor padrão de venda',
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: AppFormatters.currencyInput,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                SizedBox(width: res.spacingLg),
                Expanded(
                  child: TextFormField(
                    controller: _duration,
                    decoration: const InputDecoration(
                      labelText: 'Tempo médio (min)',
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: AppFormatters.integerInput,
                  ),
                ),
              ],
            ),
            SizedBox(height: res.spacingLg),
            TextFormField(
              controller: _category,
              decoration: const InputDecoration(
                labelText: 'Categoria',
                prefixIcon: Icon(Icons.category_outlined),
              ),
            ),
            SizedBox(height: res.spacingXl),
            SectionHeader(
              title: 'Materiais padrão',
              subtitle:
                  'Custo estimado: ${AppFormatters.currency(_cost)} • '
                  'Margem: ${price == 0 ? '0%' : '${((profit / price) * 100).toStringAsFixed(1)}%'}',
              trailing: IconButton.filledTonal(
                tooltip: 'Adicionar material',
                onPressed: _addMaterial,
                icon: const Icon(Icons.add),
              ),
            ),
            if (_materials.isEmpty)
              const Card(
                child: ListTile(
                  leading: Icon(Icons.inventory_2_outlined),
                  title: Text('Nenhum material padrão'),
                ),
              )
            else
              ..._materials.map(
                (item) => Card(
                  child: ListTile(
                    title: Text(item.materialName),
                    subtitle: Text(
                      'Qtd.: ${item.quantity} • Unit.: ${AppFormatters.currency(item.unitCost)}',
                    ),
                    trailing: IconButton(
                      tooltip: 'Remover',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => setState(() => _materials.remove(item)),
                    ),
                  ),
                ),
              ),
            SizedBox(height: res.spacingLg),
            TextFormField(
              controller: _notes,
              decoration: const InputDecoration(
                labelText: 'Observações',
                prefixIcon: Icon(Icons.notes_outlined),
              ),
              minLines: 3,
              maxLines: 5,
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(res.spacingXl),
          child: FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save),
            label: const Text('Salvar serviço'),
          ),
        ),
      ),
    );
  }

  Future<void> _addMaterial() async {
    final materials = await widget.repository.getMaterials();
    if (!mounted) return;
    if (materials.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cadastre insumos antes de vincular materiais.'),
        ),
      );
      return;
    }
    String selectedId = materials.first.id;
    final quantity = TextEditingController(text: '1');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Adicionar material'),
        content: StatefulBuilder(
          builder: (context, setDialogState) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: selectedId,
                decoration: const InputDecoration(labelText: 'Material'),
                items: materials
                    .map(
                      (material) => DropdownMenuItem(
                        value: material.id,
                        child: Text(material.name),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setDialogState(
                  () => selectedId = value ?? materials.first.id,
                ),
              ),
              SizedBox(height: AppResponsive(context).spacingLg),
              TextField(
                controller: quantity,
                decoration: const InputDecoration(
                  labelText: 'Quantidade padrão',
                ),
                keyboardType: TextInputType.number,
                inputFormatters: AppFormatters.decimalInput,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.add),
            label: const Text('Adicionar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final material = materials.firstWhere((item) => item.id == selectedId);
    setState(() {
      _materials.add(
        ServiceMaterialPreset(
          materialId: material.id,
          materialName: material.name,
          quantity: AppFormatters.parseCurrency(quantity.text),
          unitCost: material.unitCost,
        ),
      );
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    await widget.repository.saveService(
      ServiceCatalogItem(
        id: _id,
        name: _name.text.trim(),
        description: _description.text.trim(),
        price: AppFormatters.parseCurrency(_price.text),
        durationMinutes: AppFormatters.parseInt(_duration.text),
        category: _category.text.trim().isEmpty
            ? 'Geral'
            : _category.text.trim(),
        materials: _materials,
        notes: _notes.text.trim(),
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Serviço salvo.')));
    Navigator.pop(context);
  }
}
