import 'package:flutter/material.dart';

import '../models/app_models.dart';
import '../repositories/app_repository.dart';
import '../services/attachment_service.dart';
import '../utils/app_formatters.dart';
import '../utils/app_launchers.dart';
import '../utils/app_responsive.dart';
import '../widgets/common_widgets.dart';
import 'contacts_screen.dart';

class MaterialsScreen extends StatefulWidget {
  const MaterialsScreen({
    super.key,
    required this.repository,
    this.attachmentService,
  });

  final AppRepository repository;
  final AttachmentService? attachmentService;

  @override
  State<MaterialsScreen> createState() => _MaterialsScreenState();
}

class _MaterialsScreenState extends State<MaterialsScreen> {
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
      appBar: AppBar(title: const Text('Insumos e estoque')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add_box_outlined),
        label: const Text('Novo insumo'),
      ),
      body: Column(
        children: [
          SearchBox(
            controller: _search,
            hint: 'Buscar por nome, categoria, fornecedor ou link',
            onChanged: (_) => setState(() {}),
          ),
          Expanded(
            child: FutureBuilder<List<MaterialItem>>(
              future: widget.repository.getMaterials(query: _search.text),
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final materials = snapshot.data!;
                if (materials.isEmpty) {
                  return const EmptyState(
                    icon: Icons.inventory_2_outlined,
                    title: 'Nenhum insumo cadastrado',
                    message:
                        'Cadastre materiais para calcular custos e baixar estoque pela OS.',
                  );
                }
                final stockValue = materials.fold(
                  0.0,
                  (sum, item) => sum + item.totalCost,
                );
                return ListView(
                  padding: res.screenPadding,
                  children: [
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.warehouse_outlined),
                        title: const Text('Custo total em estoque'),
                        subtitle: Text(AppFormatters.currency(stockValue)),
                      ),
                    ),
                    SizedBox(height: res.spacingMd),
                    ...materials.map(
                      (material) => Padding(
                        padding: EdgeInsets.only(bottom: res.spacingSm),
                        child: _MaterialCard(
                          material: material,
                          onEdit: () => _openForm(material),
                          onRestock: () => _restock(material),
                          onMovements: () => _showMovements(material),
                          onDelete: () => _delete(material),
                          onAttachments: widget.attachmentService == null
                              ? null
                              : () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => AttachmentsScreen(
                                      repository: widget.repository,
                                      attachmentService:
                                          widget.attachmentService!,
                                      parentType: 'material',
                                      parentId: material.id,
                                      title: 'Anexos de ${material.name}',
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openForm([MaterialItem? material]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MaterialFormScreen(
          repository: widget.repository,
          attachmentService: widget.attachmentService,
          material: material,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _delete(MaterialItem material) async {
    if (!await confirmDelete(context, material.name)) return;
    await widget.repository.deleteMaterial(material.id);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Insumo excluído.')));
    setState(() {});
  }

  Future<void> _restock(MaterialItem material) async {
    final quantity = TextEditingController();
    final unitCost = TextEditingController(
      text: material.unitCost.toStringAsFixed(2).replaceAll('.', ','),
    );
    final note = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
          builder: (context) => AlertDialog(
        title: Text('Repor ${material.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: quantity,
              decoration: InputDecoration(
                labelText: 'Quantidade (${material.unit})',
              ),
              keyboardType: TextInputType.number,
              inputFormatters: AppFormatters.decimalInput,
            ),
            SizedBox(height: AppResponsive(context).spacingMd),
            TextField(
              controller: unitCost,
              decoration: const InputDecoration(
                labelText: 'Valor unitário de compra',
              ),
              keyboardType: TextInputType.number,
              inputFormatters: AppFormatters.currencyInput,
            ),
            SizedBox(height: AppResponsive(context).spacingMd),
            TextField(
              controller: note,
              decoration: const InputDecoration(labelText: 'Observação'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.add),
            label: const Text('Repor'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.repository.restockMaterial(
      material: material,
      quantity: AppFormatters.parseCurrency(quantity.text),
      unitCost: AppFormatters.parseCurrency(unitCost.text),
      note: note.text,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Estoque atualizado e despesa registrada.')),
    );
    setState(() {});
  }

  Future<void> _showMovements(MaterialItem material) async {
    final movements = await widget.repository.getStockMovements(material.id);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => ListView(
        padding: EdgeInsets.all(AppResponsive(context).spacingXl),
        children: [
          Text(
            'Movimentações de ${material.name}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          SizedBox(height: AppResponsive(context).spacingMd),
          if (movements.isEmpty)
            const ListTile(title: Text('Nenhuma movimentação registrada.')),
          ...movements.map(
            (movement) => ListTile(
              leading: Icon(
                movement.type == 'entrada'
                    ? Icons.arrow_downward
                    : Icons.arrow_upward,
              ),
              title: Text(
                '${movement.type} • ${movement.quantity} ${material.unit}',
              ),
              subtitle: Text(
                '${AppFormatters.dateTime(movement.createdAt)}\n${movement.note}',
              ),
              trailing: Text(
                AppFormatters.currency(movement.quantity * movement.unitCost),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MaterialCard extends StatelessWidget {
  const _MaterialCard({
    required this.material,
    required this.onEdit,
    required this.onRestock,
    required this.onMovements,
    required this.onDelete,
    this.onAttachments,
  });

  final MaterialItem material;
  final VoidCallback onEdit;
  final VoidCallback onRestock;
  final VoidCallback onMovements;
  final VoidCallback onDelete;
  final VoidCallback? onAttachments;

  @override
  Widget build(BuildContext context) {
    final res = AppResponsive(context);
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: material.isLowStock
          ? scheme.errorContainer.withValues(alpha: 0.35)
          : null,
      child: InkWell(
        onTap: onEdit,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: res.cardPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    material.isLowStock
                        ? Icons.warning_amber
                        : Icons.inventory_2_outlined,
                    color: material.isLowStock ? scheme.error : scheme.primary,
                  ),
                  SizedBox(width: res.spacingSm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          material.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text('${material.category} • ${material.unit}'),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'edit') onEdit();
                      if (value == 'restock') onRestock();
                      if (value == 'movements') onMovements();
                      if (value == 'delete') onDelete();
                      if (value == 'attachments') onAttachments?.call();
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'edit',
                        child: ListTile(
                          leading: Icon(Icons.edit),
                          title: Text('Editar'),
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'restock',
                        child: ListTile(
                          leading: Icon(Icons.add_shopping_cart),
                          title: Text('Repor material'),
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'movements',
                        child: ListTile(
                          leading: Icon(Icons.history),
                          title: Text('Histórico'),
                        ),
                      ),
                      if (onAttachments != null)
                        const PopupMenuItem(
                          value: 'attachments',
                          child: ListTile(
                            leading: Icon(Icons.attach_file),
                            title: Text('Anexos'),
                          ),
                        ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: ListTile(
                          leading: Icon(Icons.delete),
                          title: Text('Excluir'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              SizedBox(height: res.spacingMd),
              Wrap(
                spacing: res.spacingMd,
                runSpacing: res.spacingMd,
                children: [
                  Chip(
                    label: Text(
                      'Atual: ${material.quantity.toStringAsFixed(2)} ${material.unit}',
                    ),
                  ),
                  Chip(label: Text('Mínimo: ${material.minimumQuantity}')),
                  Chip(label: Text(AppFormatters.currency(material.unitCost))),
                  Chip(
                    label: Text(
                      'Total: ${AppFormatters.currency(material.totalCost)}',
                    ),
                  ),
                ],
              ),
              if (material.purchaseLink?.isNotEmpty == true)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => AppLaunchers.web(material.purchaseLink),
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Abrir site de compra'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class MaterialFormScreen extends StatefulWidget {
  const MaterialFormScreen({
    super.key,
    required this.repository,
    this.attachmentService,
    this.material,
  });

  final AppRepository repository;
  final AttachmentService? attachmentService;
  final MaterialItem? material;

  @override
  State<MaterialFormScreen> createState() => _MaterialFormScreenState();
}

class _MaterialFormScreenState extends State<MaterialFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.material?.name ?? '');
  late final _category = TextEditingController(
    text: widget.material?.category ?? '',
  );
  late final _unit = TextEditingController(
    text: widget.material?.unit ?? 'unidade',
  );
  late final _quantity = TextEditingController(
    text: widget.material?.quantity.toString().replaceAll('.', ',') ?? '0',
  );
  late final _minimum = TextEditingController(
    text:
        widget.material?.minimumQuantity.toString().replaceAll('.', ',') ?? '0',
  );
  late final _unitCost = TextEditingController(
    text:
        widget.material?.unitCost.toStringAsFixed(2).replaceAll('.', ',') ??
        '0',
  );
  late final _purchaseLink = TextEditingController(
    text: widget.material?.purchaseLink ?? '',
  );
  late final _notes = TextEditingController(text: widget.material?.notes ?? '');
  late final String _id = widget.material?.id ?? widget.repository.newId();
  String? _supplierId;
  late bool _controlStock;

  @override
  void initState() {
    super.initState();
    _supplierId = widget.material?.supplierId;
    _controlStock =
        widget.material == null ||
        widget.material!.quantity > 0 ||
        widget.material!.minimumQuantity > 0;
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _category,
      _unit,
      _quantity,
      _minimum,
      _unitCost,
      _purchaseLink,
      _notes,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final res = AppResponsive(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.material == null ? 'Novo insumo' : 'Editar insumo'),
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
        child: FutureBuilder<List<Contact>>(
          future: widget.repository.getContacts(type: 'fornecedor'),
          builder: (context, snapshot) {
            final suppliers = snapshot.data ?? const <Contact>[];
            return ListView(
              padding: res.screenPadding,
              children: [
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(
                    labelText: 'Nome do material',
                    prefixIcon: Icon(Icons.inventory_2_outlined),
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Informe o material.'
                      : null,
                ),
                SizedBox(height: res.spacingLg),
                TextFormField(
                  controller: _unit,
                  decoration: const InputDecoration(
                    labelText: 'Unidade de medida',
                    prefixIcon: Icon(Icons.straighten),
                  ),
                ),
                SizedBox(height: res.spacingLg),
                TextFormField(
                  controller: _unitCost,
                  decoration: const InputDecoration(
                    labelText: 'Valor de compra unitário',
                    prefixIcon: Icon(Icons.sell_outlined),
                  ),
                  keyboardType: TextInputType.number,
                  inputFormatters: AppFormatters.currencyInput,
                  validator: (value) =>
                      AppFormatters.parseCurrency(value ?? '') <= 0
                      ? 'Informe um valor maior que zero.'
                      : null,
                ),
                SizedBox(height: res.spacingLg),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _controlStock,
                  onChanged: (value) => setState(() => _controlStock = value),
                  title: const Text('Controlar estoque deste material'),
                  subtitle: const Text(
                    'Ative para receber alerta e baixar o saldo nas OS.',
                  ),
                  secondary: const Icon(Icons.inventory_outlined),
                ),
                if (_controlStock) ...[
                  SizedBox(height: res.spacingXs),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _quantity,
                          decoration: const InputDecoration(
                            labelText: 'Quantidade atual',
                          ),
                          keyboardType: TextInputType.number,
                          inputFormatters: AppFormatters.decimalInput,
                        ),
                      ),
                      SizedBox(width: res.spacingLg),
                      Expanded(
                        child: TextFormField(
                          controller: _minimum,
                          decoration: const InputDecoration(
                            labelText: 'Alerta em',
                            helperText: 'Mínimo desejado',
                          ),
                          keyboardType: TextInputType.number,
                          inputFormatters: AppFormatters.decimalInput,
                        ),
                      ),
                    ],
                  ),
                ],
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Detalhes opcionais'),
                  subtitle: const Text(
                    'Categoria, fornecedor, compra e observações',
                  ),
                  children: [
                    TextFormField(
                      controller: _category,
                      decoration: const InputDecoration(
                        labelText: 'Categoria',
                        prefixIcon: Icon(Icons.category_outlined),
                      ),
                    ),
                    SizedBox(height: res.spacingLg),
                    DropdownButtonFormField<String?>(
                      initialValue: _supplierId,
                      decoration: const InputDecoration(
                        labelText: 'Fornecedor vinculado',
                        prefixIcon: Icon(Icons.local_shipping_outlined),
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Sem fornecedor'),
                        ),
                        ...suppliers.map(
                          (supplier) => DropdownMenuItem<String?>(
                            value: supplier.id,
                            child: Text(supplier.name),
                          ),
                        ),
                      ],
                      onChanged: (value) => setState(() => _supplierId = value),
                    ),
                    SizedBox(height: res.spacingLg),
                    TextFormField(
                      controller: _purchaseLink,
                      decoration: const InputDecoration(
                        labelText: 'Link do site onde compra',
                        prefixIcon: Icon(Icons.link),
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
                    SizedBox(height: res.spacingMd),
                  ],
                ),
                if (widget.attachmentService != null) ...[
                  SizedBox(height: res.spacingXl),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => AttachmentsScreen(
                          repository: widget.repository,
                          attachmentService: widget.attachmentService!,
                          parentType: 'material',
                          parentId: _id,
                          title: 'Anexos do insumo',
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.attach_file),
                    label: const Text('Anexos e fotos'),
                  ),
                ],
              ],
            );
          },
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(res.spacingXl),
          child: FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save),
            label: const Text('Salvar insumo'),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    await widget.repository.saveMaterial(
      MaterialItem(
        id: _id,
        name: _name.text.trim(),
        category: _category.text.trim().isEmpty
            ? 'Geral'
            : _category.text.trim(),
        unit: _unit.text.trim().isEmpty ? 'unidade' : _unit.text.trim(),
        quantity: _controlStock
            ? AppFormatters.parseCurrency(_quantity.text)
            : 0,
        minimumQuantity: _controlStock
            ? AppFormatters.parseCurrency(_minimum.text)
            : 0,
        unitCost: AppFormatters.parseCurrency(_unitCost.text),
        supplierId: _supplierId,
        purchaseLink: _purchaseLink.text.trim(),
        notes: _notes.text.trim(),
        lastPurchaseAt: widget.material?.lastPurchaseAt,
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Insumo salvo.')));
    Navigator.pop(context);
  }
}
