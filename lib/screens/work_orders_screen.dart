import 'package:flutter/material.dart';

import '../models/app_models.dart';
import '../repositories/app_repository.dart';
import '../services/attachment_service.dart';
import '../services/location_service.dart';
import '../services/pdf_service.dart';
import '../services/subscription_service.dart';
import '../utils/app_formatters.dart';
import '../utils/app_launchers.dart';
import '../utils/app_responsive.dart';
import '../widgets/common_widgets.dart';
import 'contacts_screen.dart';
import 'signature_screen.dart';

class WorkOrdersScreen extends StatefulWidget {
  const WorkOrdersScreen({
    super.key,
    required this.repository,
    this.pdfService,
    this.attachmentService,
    this.subscriptionService,
    this.onBlocked,
    this.initialStatus,
  });

  final AppRepository repository;
  final PdfService? pdfService;
  final AttachmentService? attachmentService;
  final SubscriptionService? subscriptionService;
  final Future<void> Function(String message)? onBlocked;
  final String? initialStatus;

  @override
  State<WorkOrdersScreen> createState() => _WorkOrdersScreenState();
}

class _WorkOrdersScreenState extends State<WorkOrdersScreen> {
  final _search = TextEditingController();
  late String _status;

  @override
  void initState() {
    super.initState();
    _status = widget.initialStatus ?? '';
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final res = AppResponsive(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Ordens de serviço')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _guardAndOpenForm,
        icon: const Icon(Icons.assignment_add),
        label: const Text('Nova OS'),
      ),
      body: Column(
        children: [
          SearchBox(
            controller: _search,
            hint: 'Buscar por número, cliente, serviço, endereço, status...',
            onChanged: (_) => setState(() {}),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: res.scale(16)),
            child: Row(
              children: [
                for (final status in [
                  '',
                  'ativas',
                  'orçamentos pendentes',
                  'orçamento',
                  'aguardando aprovação',
                  'aberta',
                  'aguardando cliente',
                  'aguardando material',
                  'aprovado',
                  'recusado',
                  'vencido',
                  'em andamento',
                  'concluído',
                  'pago',
                  'cancelado',
                ])
                  Padding(
                    padding: EdgeInsets.only(right: res.spacingMd),
                    child: ChoiceChip(
                      label: Text(
                        status.isEmpty
                            ? 'Todas'
                            : status == 'ativas'
                            ? 'OS abertas'
                            : status,
                      ),
                      selected: _status == status,
                      onSelected: (_) => setState(() => _status = status),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<WorkOrder>>(
              future: widget.repository.getWorkOrders(
                query: _search.text,
                status: _status.isEmpty ? null : _status,
              ),
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final orders = snapshot.data!;
                if (orders.isEmpty) {
                  return const EmptyState(
                    icon: Icons.assignment_outlined,
                    title: 'Nenhuma OS encontrada',
                    message:
                        'Crie orçamentos e ordens de serviço com serviços, materiais e assinatura.',
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  itemCount: orders.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final order = orders[index];
                    return _WorkOrderCard(
                      order: order,
                      onEdit: () => _openForm(order),
                      onComplete: () => _complete(order),
                      onApprove:
                          order.status == 'orçamento' ||
                              order.status == 'aguardando aprovação'
                          ? () => _approve(order)
                          : null,
                      onDuplicate: () => _duplicate(order),
                      onPdf: widget.pdfService == null
                          ? null
                          : () => _previewPdf(order),
                      onSend: widget.pdfService == null
                          ? null
                          : () => _sharePdf(order),
                      onRemoteSign: widget.pdfService == null
                          ? null
                          : () => _sendRemoteSignature(order),
                      onAttachSigned: widget.attachmentService == null
                          ? null
                          : () => _attachSignedDocument(order),
                      onOpenSigned:
                          widget.attachmentService == null ||
                              (order.signedDocumentPath ?? '').isEmpty
                          ? null
                          : () => widget.attachmentService!.open(
                              order.signedDocumentPath!,
                            ),
                      onRemoveSigned: (order.signedDocumentPath ?? '').isEmpty
                          ? null
                          : () => _removeSignedDocument(order),
                      onAttachments: widget.attachmentService == null
                          ? null
                          : () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => AttachmentsScreen(
                                  repository: widget.repository,
                                  attachmentService: widget.attachmentService!,
                                  parentType: 'work_order',
                                  parentId: order.id,
                                  title: 'Anexos da ${order.displayNumber}',
                                ),
                              ),
                            ),
                      onDelete: () => _delete(order),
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

  Future<void> _guardAndOpenForm() async {
    if (widget.subscriptionService != null) {
      final guard = await widget.subscriptionService!.canCreateWorkOrder();
      if (!guard.allowed) {
        await widget.onBlocked?.call(guard.message!);
        return;
      }
    }
    await _openForm();
  }

  Future<void> _openForm([WorkOrder? order]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WorkOrderFormScreen(
          repository: widget.repository,
          attachmentService: widget.attachmentService,
          order: order,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _complete(WorkOrder order) async {
    final allowInsufficientStock = await _confirmWorkOrderCompletion(
      context,
      widget.repository,
      order,
    );
    if (allowInsufficientStock == null) return;
    await widget.repository.completeWorkOrder(
      order,
      allowInsufficientStock: allowInsufficientStock,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('OS concluída, estoque e financeiro atualizados.'),
      ),
    );
    setState(() {});
  }

  Future<void> _approve(WorkOrder order) async {
    await widget.repository.saveWorkOrder(order.copyWith(status: 'aprovado'));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${order.displayNumber} transformado em OS aprovada.'),
      ),
    );
    setState(() {});
  }

  Future<void> _duplicate(WorkOrder order) async {
    final settings = await widget.repository.getSettings();
    final duplicated = WorkOrder(
      id: widget.repository.newId(),
      number: await widget.repository.getNextWorkOrderNumber(),
      prefix: settings.osPrefix,
      openedAt: DateTime.now(),
      expectedAt: order.expectedAt,
      status: 'orçamento',
      customerId: order.customerId,
      customerName: order.customerName,
      companyRequester: order.companyRequester,
      phone: order.phone,
      whatsapp: order.whatsapp,
      serviceAddress: order.serviceAddress,
      zipCode: order.zipCode,
      mapLink: order.mapLink,
      problemDescription: order.problemDescription,
      services: order.services,
      materials: order.materials,
      laborValue: order.laborValue,
      discount: order.discount,
      surcharge: order.surcharge,
      paymentMethod: order.paymentMethod,
      paymentStatus: 'pendente',
      internalNotes: order.internalNotes,
      customerNotes: order.customerNotes,
      remoteSignatureStatus: 'nao enviada',
      warrantyDays: order.warrantyDays,
      quoteValidityDays: order.quoteValidityDays,
      partialPaid: 0,
      installments: order.installments,
      employeeCommission: order.employeeCommission,
      createdAt: DateTime.now(),
    );
    await widget.repository.saveWorkOrder(duplicated);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('OS duplicada como ${duplicated.displayNumber}.')),
    );
    setState(() {});
  }

  Future<void> _sharePdf(WorkOrder order) async {
    final settings = await widget.repository.getSettings();
    final attachments = await widget.repository.getAttachments(
      'work_order',
      order.id,
    );
    final file = await widget.pdfService!.generateWorkOrderPdf(
      order: order,
      settings: settings,
      attachments: attachments,
    );
    await widget.pdfService!.shareFile(
      file,
      text:
          'Olá, segue a Ordem de Serviço nº ${order.displayNumber} da GestUpSystem Prestador.',
    );
  }

  Future<void> _previewPdf(WorkOrder order) async {
    final settings = await widget.repository.getSettings();
    final attachments = await widget.repository.getAttachments(
      'work_order',
      order.id,
    );
    final file = await widget.pdfService!.generateWorkOrderPdf(
      order: order,
      settings: settings,
      attachments: attachments,
    );
    await widget.pdfService!.printPdf(file);
  }

  Future<void> _sendRemoteSignature(WorkOrder order) async {
    final settings = await widget.repository.getSettings();
    final attachments = await widget.repository.getAttachments(
      'work_order',
      order.id,
    );
    final file = await widget.pdfService!.generateWorkOrderPdf(
      order: order,
      settings: settings,
      attachments: attachments,
    );
    final message = settings.whatsappMessage.replaceAll(
      '{{numero}}',
      order.displayNumber,
    );
    await widget.pdfService!.shareFile(file, text: message);
    await widget.repository.saveWorkOrder(
      order.copyWith(remoteSignatureStatus: 'enviada'),
    );
    if (mounted) setState(() {});
  }

  Future<void> _attachSignedDocument(WorkOrder order) async {
    final path = await widget.attachmentService!.pickStandaloneFile();
    if (path == null) return;
    final copied = await widget.attachmentService!.copyStandaloneFile(
      path,
      'signed_documents',
    );
    await widget.repository.saveWorkOrder(
      order.copyWith(
        signedDocumentPath: copied,
        remoteSignatureStatus: 'assinada/anexada',
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Documento assinado anexado.')),
    );
    setState(() {});
  }

  Future<void> _removeSignedDocument(WorkOrder order) async {
    if (!await confirmDelete(context, 'documento assinado')) return;
    await widget.repository.saveWorkOrder(
      order.copyWith(
        signedDocumentPath: '',
        remoteSignatureStatus: order.remoteSignatureStatus == 'enviada'
            ? 'aguardando assinatura'
            : 'nao enviada',
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _delete(WorkOrder order) async {
    if (!await confirmDelete(context, order.displayNumber)) return;
    await widget.repository.deleteWorkOrder(order.id);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('OS excluída.')));
    setState(() {});
  }
}

class _WorkOrderCard extends StatelessWidget {
  const _WorkOrderCard({
    required this.order,
    required this.onEdit,
    required this.onComplete,
    this.onApprove,
    required this.onDuplicate,
    required this.onDelete,
    this.onPdf,
    this.onSend,
    this.onRemoteSign,
    this.onAttachSigned,
    this.onOpenSigned,
    this.onRemoveSigned,
    this.onAttachments,
  });

  final WorkOrder order;
  final VoidCallback onEdit;
  final VoidCallback onComplete;
  final VoidCallback? onApprove;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;
  final VoidCallback? onPdf;
  final VoidCallback? onSend;
  final VoidCallback? onRemoteSign;
  final VoidCallback? onAttachSigned;
  final VoidCallback? onOpenSigned;
  final VoidCallback? onRemoveSigned;
  final VoidCallback? onAttachments;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final res = AppResponsive(context);
    return Card(
      child: InkWell(
        onTap: onEdit,
        borderRadius: BorderRadius.circular(res.scale(8)),
        child: Padding(
          padding: res.cardPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: res.iconContainerSize / 2,
                    child: FittedBox(
                      child: Text(order.number.toString()),
                    ),
                  ),
                  SizedBox(width: res.spacingLg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${order.displayNumber} \u2022 ${order.customerName}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          '${order.status} \u2022 pagamento ${order.paymentStatus}',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Ações',
                    onPressed: () => _showActions(context),
                    icon: Icon(Icons.more_vert, size: res.iconSize),
                  ),
                ],
              ),
              SizedBox(height: res.spacingMd),
              Text(
                order.problemDescription,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              SizedBox(height: res.spacingMd),
              Wrap(
                spacing: res.spacingMd,
                runSpacing: res.spacingMd,
                children: [
                  Chip(
                    label: Text('Total ${AppFormatters.currency(order.total)}'),
                  ),
                  Chip(
                    label: Text(
                      'Lucro ${AppFormatters.currency(order.profit)}',
                    ),
                  ),
                  Chip(
                    label: Text('Assinatura: ${order.remoteSignatureStatus}'),
                  ),
                  if (order.expectedAt != null)
                    Chip(
                      label: Text(
                        'Prev.: ${AppFormatters.date(order.expectedAt!)}',
                      ),
                    ),
                ],
              ),
              SizedBox(height: res.spacingMd),
              Wrap(
                spacing: res.spacingMd,
                children: [
                  IconButton.filledTonal(
                    tooltip: 'Ligar',
                    onPressed: () => AppLaunchers.phone(order.phone),
                    icon: Icon(Icons.call, size: res.iconSize),
                  ),
                  IconButton.filledTonal(
                    tooltip: 'WhatsApp',
                    onPressed: () => AppLaunchers.whatsapp(order.whatsapp),
                    icon: Icon(Icons.chat, size: res.iconSize),
                  ),
                  IconButton.filledTonal(
                    tooltip: 'Localização',
                    onPressed: () => AppLaunchers.maps(
                      order.mapLink ?? order.serviceAddress,
                    ),
                    icon: Icon(Icons.location_on_outlined, size: res.iconSize),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showActions(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Ações da OS', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
              ListTile(
                leading: const Icon(Icons.edit),
                title: const Text('Editar'),
                onTap: () { Navigator.pop(ctx); onEdit(); },
              ),
              ListTile(
                leading: const Icon(Icons.task_alt),
                title: const Text('Concluir'),
                onTap: () { Navigator.pop(ctx); onComplete(); },
              ),
              if (onApprove != null)
                ListTile(
                  leading: const Icon(Icons.thumb_up_alt_outlined),
                  title: const Text('Aprovar e transformar em OS'),
                  onTap: () { Navigator.pop(ctx); onApprove?.call(); },
                ),
              ListTile(
                leading: const Icon(Icons.copy),
                title: const Text('Duplicar'),
                onTap: () { Navigator.pop(ctx); onDuplicate(); },
              ),
              if (onPdf != null)
                ListTile(
                  leading: const Icon(Icons.picture_as_pdf_outlined),
                  title: const Text('Visualizar PDF'),
                  onTap: () { Navigator.pop(ctx); onPdf?.call(); },
                ),
              if (onSend != null)
                ListTile(
                  leading: const Icon(Icons.ios_share),
                  title: const Text('Enviar OS'),
                  onTap: () { Navigator.pop(ctx); onSend?.call(); },
                ),
              if (onRemoteSign != null)
                ListTile(
                  leading: const Icon(Icons.send_outlined),
                  title: const Text('Enviar para assinar'),
                  onTap: () { Navigator.pop(ctx); onRemoteSign?.call(); },
                ),
              if (onAttachSigned != null)
                ListTile(
                  leading: const Icon(Icons.attach_file),
                  title: const Text('Anexar OS assinada'),
                  onTap: () { Navigator.pop(ctx); onAttachSigned?.call(); },
                ),
              if (onOpenSigned != null)
                ListTile(
                  leading: const Icon(Icons.open_in_new),
                  title: const Text('Abrir OS assinada'),
                  onTap: () { Navigator.pop(ctx); onOpenSigned?.call(); },
                ),
              if (onRemoveSigned != null)
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('Remover OS assinada'),
                  onTap: () { Navigator.pop(ctx); onRemoveSigned?.call(); },
                ),
              if (onAttachments != null)
                ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('Anexos'),
                  onTap: () { Navigator.pop(ctx); onAttachments?.call(); },
                ),
              ListTile(
                leading: const Icon(Icons.delete, color: Colors.red),
                title: const Text('Excluir', style: TextStyle(color: Colors.red)),
                onTap: () { Navigator.pop(ctx); onDelete(); },
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

class WorkOrderFormScreen extends StatefulWidget {
  const WorkOrderFormScreen({
    super.key,
    required this.repository,
    this.attachmentService,
    this.order,
    this.initialStatus,
  });

  final AppRepository repository;
  final AttachmentService? attachmentService;
  final WorkOrder? order;
  final String? initialStatus;

  @override
  State<WorkOrderFormScreen> createState() => _WorkOrderFormScreenState();
}

class _WorkOrderFormScreenState extends State<WorkOrderFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _locationService = LocationService();
  final _customerName = TextEditingController();
  final _company = TextEditingController();
  final _phone = TextEditingController();
  final _whatsapp = TextEditingController();
  final _address = TextEditingController();
  final _zipCode = TextEditingController();
  final _map = TextEditingController();
  final _problem = TextEditingController();
  final _expectedAtText = TextEditingController();
  final _labor = TextEditingController(text: '0');
  final _discount = TextEditingController(text: '0');
  final _surcharge = TextEditingController(text: '0');
  final _paymentMethod = TextEditingController();
  final _internalNotes = TextEditingController();
  final _customerNotes = TextEditingController();
  final _partialPaid = TextEditingController(text: '0');
  final _installments = TextEditingController(text: '1');
  final _commission = TextEditingController(text: '0');
  final _warranty = TextEditingController(text: '90');
  final _quoteValidity = TextEditingController(text: '7');

  late final Future<void> _loadFuture = _load();
  late final String _id = widget.order?.id ?? widget.repository.newId();
  String _prefix = 'OS-';
  int _number = 0;
  DateTime _openedAt = DateTime.now();
  DateTime? _expectedAt;
  DateTime? _completedAt;
  String _status = 'orçamento';
  String _paymentStatus = 'pendente';
  String _remoteSignatureStatus = 'nao enviada';
  String? _customerId;
  String? _signaturePath;
  String? _signedDocumentPath;
  List<Contact> _contacts = [];
  List<ServiceCatalogItem> _catalogServices = [];
  List<MaterialItem> _stockMaterials = [];
  List<WorkOrderService> _services = [];
  List<WorkOrderMaterial> _materials = [];

  @override
  void dispose() {
    for (final controller in [
      _customerName,
      _company,
      _phone,
      _whatsapp,
      _address,
      _zipCode,
      _map,
      _problem,
      _expectedAtText,
      _labor,
      _discount,
      _surcharge,
      _paymentMethod,
      _internalNotes,
      _customerNotes,
      _partialPaid,
      _installments,
      _commission,
      _warranty,
      _quoteValidity,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final settings = await widget.repository.getSettings();
    _contacts = await widget.repository.getContacts(type: 'cliente');
    _catalogServices = await widget.repository.getServices();
    _stockMaterials = await widget.repository.getMaterials();
    final order = widget.order;
    if (order == null) {
      _prefix = settings.osPrefix;
      _number = await widget.repository.getNextWorkOrderNumber();
      _status = widget.initialStatus ?? 'orçamento';
    } else {
      _prefix = order.prefix;
      _number = order.number;
      _openedAt = order.openedAt;
      _expectedAt = order.expectedAt;
      _completedAt = order.completedAt;
      _status = order.status;
      _paymentStatus = order.paymentStatus;
      _remoteSignatureStatus = order.remoteSignatureStatus;
      _customerId = order.customerId;
      _signaturePath = order.signaturePath;
      _signedDocumentPath = order.signedDocumentPath;
      _customerName.text = order.customerName;
      _company.text = order.companyRequester ?? '';
      _phone.text = order.phone ?? '';
      _whatsapp.text = order.whatsapp ?? '';
      _address.text = order.serviceAddress ?? '';
      _zipCode.text = order.zipCode ?? '';
      _map.text = order.mapLink ?? '';
      _problem.text = order.problemDescription;
      _services = [...order.services];
      _materials = [...order.materials];
      _labor.text = order.laborValue.toStringAsFixed(2).replaceAll('.', ',');
      _discount.text = order.discount.toStringAsFixed(2).replaceAll('.', ',');
      _surcharge.text = order.surcharge.toStringAsFixed(2).replaceAll('.', ',');
      _paymentMethod.text = order.paymentMethod ?? '';
      _internalNotes.text = order.internalNotes ?? '';
      _customerNotes.text = order.customerNotes ?? '';
      _partialPaid.text = order.partialPaid
          .toStringAsFixed(2)
          .replaceAll('.', ',');
      _installments.text = order.installments.toString();
      _commission.text = order.employeeCommission
          .toStringAsFixed(2)
          .replaceAll('.', ',');
      _warranty.text = order.warrantyDays.toString();
      _quoteValidity.text = order.quoteValidityDays.toString();
    }
    _expectedAtText.text = _expectedAt == null
        ? ''
        : AppFormatters.date(_expectedAt!);
  }

  double get _laborValue => AppFormatters.parseCurrency(_labor.text);
  double get _discountValue => AppFormatters.parseCurrency(_discount.text);
  double get _surchargeValue => AppFormatters.parseCurrency(_surcharge.text);
  double get _partialPaidValue =>
      AppFormatters.parseCurrency(_partialPaid.text);
  double get _commissionValue => AppFormatters.parseCurrency(_commission.text);
  double get _servicesValue =>
      _services.fold(0, (sum, item) => sum + item.price);
  double get _materialsValue =>
      _materials.fold(0, (sum, item) => sum + item.total);
  double get _total =>
      _servicesValue +
      _laborValue +
      _materialsValue -
      _discountValue +
      _surchargeValue;
  double get _profit => _total - _materialsValue - _commissionValue;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _loadFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return Scaffold(
          appBar: AppBar(
            title: Text(
              widget.order == null
                  ? (_status == 'orçamento' ? 'Novo orçamento' : 'Nova OS')
                  : 'Editar OS',
            ),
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
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
              children: [
                _HeaderCard(
                  number: '$_prefix${_number.toString().padLeft(4, '0')}',
                  openedAt: _openedAt,
                  total: _total,
                  profit: _profit,
                ),
                const SizedBox(height: 12),
                _buildCustomerSection(),
                const SizedBox(height: 16),
                _buildOrderSection(),
                const SizedBox(height: 16),
                _buildServicesSection(),
                const SizedBox(height: 16),
                _buildMaterialsSection(),
                const SizedBox(height: 16),
                _buildFinancialSection(),
                const SizedBox(height: 16),
                _buildSignatureSection(),
                const SizedBox(height: 16),
                _buildNotesSection(),
              ],
            ),
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _status == 'concluído' || _status == 'pago'
                          ? null
                          : () async {
                              final previousStatus = _status;
                              setState(() => _status = 'concluído');
                              final saved = await _save();
                              if (!saved && mounted) {
                                setState(() => _status = previousStatus);
                              }
                            },
                      icon: const Icon(Icons.task_alt),
                      label: const Text('Concluir'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _save,
                      icon: const Icon(Icons.save),
                      label: const Text('Salvar OS'),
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

  Widget _buildCustomerSection() {
    final selectedValue = _contacts.any((contact) => contact.id == _customerId)
        ? _customerId
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: 'Cliente',
          trailing: IconButton.filledTonal(
            tooltip: 'Novo cliente',
            onPressed: _createCustomer,
            icon: const Icon(Icons.person_add_alt),
          ),
        ),
        DropdownButtonFormField<String?>(
          initialValue: selectedValue,
          decoration: const InputDecoration(
            labelText: 'Selecionar cliente existente',
            prefixIcon: Icon(Icons.contacts_outlined),
          ),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('Sem cliente vinculado'),
            ),
            ..._contacts.map(
              (contact) => DropdownMenuItem<String?>(
                value: contact.id,
                child: Text(contact.name),
              ),
            ),
          ],
          onChanged: (value) {
            final contact = _contacts
                .where((item) => item.id == value)
                .firstOrNull;
            setState(() {
              _customerId = value;
              if (contact != null) {
                _customerName.text = contact.name;
                _company.text = contact.company ?? '';
                _phone.text = contact.phone ?? '';
                _whatsapp.text = contact.whatsapp ?? '';
                _address.text = contact.address ?? '';
                _zipCode.text = contact.zipCode ?? '';
                _map.text = contact.mapLink ?? '';
              }
            });
          },
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _customerName,
          decoration: const InputDecoration(
            labelText: 'Cliente/solicitante',
            prefixIcon: Icon(Icons.person_outline),
          ),
          validator: (value) => value == null || value.trim().isEmpty
              ? 'Informe o cliente.'
              : null,
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Contato e local do serviço'),
          subtitle: const Text('Opcional'),
          children: [
            TextFormField(
              controller: _company,
              decoration: const InputDecoration(
                labelText: 'Empresa/solicitante',
                prefixIcon: Icon(Icons.business_outlined),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _phone,
                    decoration: const InputDecoration(labelText: 'Telefone'),
                    keyboardType: TextInputType.phone,
                    inputFormatters: [AppFormatters.phoneMask()],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _whatsapp,
                    decoration: const InputDecoration(labelText: 'WhatsApp'),
                    keyboardType: TextInputType.phone,
                    inputFormatters: [AppFormatters.phoneMask()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _address,
              decoration: const InputDecoration(
                labelText: 'Endereço do serviço',
                prefixIcon: Icon(Icons.home_work_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _zipCode,
              decoration: const InputDecoration(
                labelText: 'CEP',
                prefixIcon: Icon(Icons.markunread_mailbox_outlined),
                hintText: '00000-000',
              ),
              keyboardType: TextInputType.number,
              inputFormatters: [AppFormatters.cepMask()],
              validator: (value) => AppFormatters.isValidCepSize(value ?? '')
                  ? null
                  : 'CEP incompleto.',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _map,
              decoration: const InputDecoration(
                labelText: 'Localização/link',
                prefixIcon: Icon(Icons.location_on_outlined),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => AppLaunchers.maps(
                    _map.text.trim().isNotEmpty ? _map.text : _address.text,
                  ),
                  icon: const Icon(Icons.map_outlined),
                  label: const Text('Abrir no mapa'),
                ),
                OutlinedButton.icon(
                  onPressed: _useCurrentLocation,
                  icon: const Icon(Icons.my_location_outlined),
                  label: const Text('Usar localização atual'),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
        ),
      ],
    );
  }

  Widget _buildOrderSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'Dados da OS'),
        DropdownButtonFormField<String>(
          initialValue: _status,
          decoration: const InputDecoration(
            labelText: 'Status',
            prefixIcon: Icon(Icons.flag_outlined),
          ),
          items:
              const [
                    'orçamento',
                    'aguardando aprovação',
                    'aberta',
                    'aguardando cliente',
                    'aguardando material',
                    'aprovado',
                    'recusado',
                    'vencido',
                    'em andamento',
                    'concluído',
                    'cancelado',
                    'pago',
                  ]
                  .map(
                    (status) =>
                        DropdownMenuItem(value: status, child: Text(status)),
                  )
                  .toList(),
          onChanged: (value) => setState(() => _status = value ?? 'orçamento'),
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _expectedAtText,
          decoration: InputDecoration(
            labelText: 'Data prevista',
            hintText: '00/00/0000',
            prefixIcon: const Icon(Icons.event_available),
            suffixIcon: IconButton(
              tooltip: 'Escolher data',
              onPressed: _pickExpectedDate,
              icon: const Icon(Icons.edit_calendar),
            ),
          ),
          keyboardType: TextInputType.datetime,
          inputFormatters: [AppFormatters.dateMask()],
          validator: (value) =>
              AppFormatters.isValidDate(value ?? '') ? null : 'Data inválida.',
          onChanged: (value) => setState(() {
            _expectedAt = AppFormatters.parseDate(value);
          }),
        ),
        TextFormField(
          controller: _problem,
          decoration: const InputDecoration(
            labelText: 'Descrição do problema/solicitação',
            prefixIcon: Icon(Icons.description_outlined),
          ),
          minLines: 4,
          maxLines: 7,
        ),
      ],
    );
  }

  Widget _buildServicesSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: 'Serviços',
          subtitle: 'Total: ${AppFormatters.currency(_servicesValue)}',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton.filledTonal(
                tooltip: 'Selecionar serviço',
                onPressed: _selectCatalogService,
                icon: const Icon(Icons.playlist_add),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Serviço manual',
                onPressed: _addManualService,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
        if (_services.isEmpty)
          const Card(
            child: ListTile(
              leading: Icon(Icons.handyman_outlined),
              title: Text('Nenhum serviço adicionado'),
            ),
          )
        else
          ..._services.map(
            (service) => Card(
              child: ListTile(
                title: Text(service.name),
                subtitle: Text(service.description),
                trailing: Wrap(
                  spacing: 4,
                  children: [
                    Text(AppFormatters.currency(service.price)),
                    IconButton(
                      tooltip: 'Remover',
                      onPressed: () =>
                          setState(() => _services.remove(service)),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMaterialsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: 'Materiais usados',
          subtitle: 'Custo: ${AppFormatters.currency(_materialsValue)}',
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
              title: Text('Nenhum material adicionado'),
            ),
          )
        else
          ..._materials.map(
            (material) => Card(
              child: ListTile(
                title: Text(material.materialName),
                subtitle: Text(
                  'Qtd.: ${material.quantity} • Unit.: ${AppFormatters.currency(material.unitCost)}',
                ),
                trailing: Wrap(
                  spacing: 4,
                  children: [
                    Text(AppFormatters.currency(material.total)),
                    IconButton(
                      tooltip: 'Remover',
                      onPressed: () =>
                          setState(() => _materials.remove(material)),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildFinancialSection() {
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      initiallyExpanded: true,
      title: const Text('Valores e pagamento'),
      subtitle: Text('Total: ${AppFormatters.currency(_total)}'),
      children: [
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _labor,
                decoration: const InputDecoration(labelText: 'Mão de obra'),
                keyboardType: TextInputType.number,
                inputFormatters: AppFormatters.currencyInput,
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _commission,
                decoration: const InputDecoration(labelText: 'Comissão'),
                keyboardType: TextInputType.number,
                inputFormatters: AppFormatters.currencyInput,
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _discount,
                decoration: const InputDecoration(labelText: 'Desconto'),
                keyboardType: TextInputType.number,
                inputFormatters: AppFormatters.currencyInput,
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _surcharge,
                decoration: const InputDecoration(labelText: 'Acréscimo'),
                keyboardType: TextInputType.number,
                inputFormatters: AppFormatters.currencyInput,
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _paymentStatus,
          decoration: const InputDecoration(
            labelText: 'Status do pagamento',
            prefixIcon: Icon(Icons.payments_outlined),
          ),
          items: const ['pendente', 'parcial', 'pago']
              .map(
                (status) =>
                    DropdownMenuItem(value: status, child: Text(status)),
              )
              .toList(),
          onChanged: (value) =>
              setState(() => _paymentStatus = value ?? 'pendente'),
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _paymentMethod,
          decoration: const InputDecoration(
            labelText: 'Forma de pagamento',
            prefixIcon: Icon(Icons.credit_card),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _partialPaid,
                decoration: const InputDecoration(labelText: 'Entrada/parcial'),
                keyboardType: TextInputType.number,
                inputFormatters: AppFormatters.currencyInput,
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _installments,
                decoration: const InputDecoration(labelText: 'Parcelas'),
                keyboardType: TextInputType.number,
                inputFormatters: AppFormatters.integerInput,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _warranty,
                decoration: const InputDecoration(labelText: 'Garantia (dias)'),
                keyboardType: TextInputType.number,
                inputFormatters: AppFormatters.integerInput,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _quoteValidity,
                decoration: const InputDecoration(
                  labelText: 'Validade orçamento (dias)',
                ),
                keyboardType: TextInputType.number,
                inputFormatters: AppFormatters.integerInput,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              ListTile(
                title: const Text('Total da OS'),
                trailing: Text(AppFormatters.currency(_total)),
              ),
              const Divider(height: 1),
              ListTile(
                title: const Text('Lucro previsto'),
                trailing: Text(AppFormatters.currency(_profit)),
              ),
              const Divider(height: 1),
              ListTile(
                title: const Text('Saldo restante'),
                trailing: Text(
                  AppFormatters.currency(
                    (_total - _partialPaidValue).clamp(0, double.infinity),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSignatureSection() {
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: const Text('Assinatura e anexos'),
      subtitle: Text('Status remoto: $_remoteSignatureStatus'),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _captureSignature,
              icon: const Icon(Icons.draw_outlined),
              label: Text(
                _signaturePath == null
                    ? 'Assinar na tela'
                    : 'Refazer assinatura',
              ),
            ),
            OutlinedButton.icon(
              onPressed: () =>
                  setState(() => _remoteSignatureStatus = 'enviada'),
              icon: const Icon(Icons.send_outlined),
              label: const Text('Marcar enviada'),
            ),
            if (widget.attachmentService != null)
              OutlinedButton.icon(
                onPressed: _attachSignedDocument,
                icon: const Icon(Icons.attach_file),
                label: const Text('Anexar OS assinada'),
              ),
            if (widget.attachmentService != null &&
                (_signedDocumentPath ?? '').isNotEmpty)
              OutlinedButton.icon(
                onPressed: () =>
                    widget.attachmentService!.open(_signedDocumentPath!),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Abrir assinado'),
              ),
            if ((_signedDocumentPath ?? '').isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => setState(() {
                  _signedDocumentPath = '';
                  _remoteSignatureStatus = 'nao enviada';
                }),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Remover assinado'),
              ),
            if (widget.attachmentService != null)
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AttachmentsScreen(
                      repository: widget.repository,
                      attachmentService: widget.attachmentService!,
                      parentType: 'work_order',
                      parentId: _id,
                      title: 'Anexos da OS',
                    ),
                  ),
                ),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Anexos'),
              ),
          ],
        ),
        if (_signaturePath != null)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Chip(
              avatar: Icon(Icons.check),
              label: Text('Assinatura presencial salva'),
            ),
          ),
      ],
    );
  }

  Widget _buildNotesSection() {
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: const Text('Observações'),
      subtitle: const Text('Informações para o cliente e uso interno'),
      children: [
        TextFormField(
          controller: _customerNotes,
          decoration: const InputDecoration(
            labelText: 'Observações para o cliente',
            prefixIcon: Icon(Icons.comment_outlined),
          ),
          minLines: 3,
          maxLines: 5,
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _internalNotes,
          decoration: const InputDecoration(
            labelText: 'Observações internas',
            prefixIcon: Icon(Icons.lock_outline),
          ),
          minLines: 3,
          maxLines: 5,
        ),
      ],
    );
  }

  Future<void> _createCustomer() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ContactFormScreen(repository: widget.repository),
      ),
    );
    _contacts = await widget.repository.getContacts(type: 'cliente');
    if (mounted) setState(() {});
  }

  Future<void> _pickDate(
    void Function(DateTime?) setter,
    DateTime? initial,
  ) async {
    final selected = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      initialDate: initial ?? DateTime.now(),
    );
    if (selected == null) return;
    setState(() => setter(selected));
  }

  Future<void> _pickExpectedDate() async {
    await _pickDate((value) {
      _expectedAt = value;
      _expectedAtText.text = value == null ? '' : AppFormatters.date(value);
    }, _expectedAt);
  }

  Future<void> _selectCatalogService() async {
    if (_catalogServices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cadastre serviços antes de selecionar.')),
      );
      return;
    }
    final selected = await showModalBottomSheet<ServiceCatalogItem>(
      context: context,
      showDragHandle: true,
      builder: (context) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Selecionar serviço',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          ..._catalogServices.map(
            (service) => Card(
              child: ListTile(
                title: Text(service.name),
                subtitle: Text(
                  '${service.category} • ${AppFormatters.currency(service.price)}',
                ),
                onTap: () => Navigator.pop(context, service),
              ),
            ),
          ),
        ],
      ),
    );
    if (selected == null) return;
    setState(() {
      _services.add(
        WorkOrderService(
          id: widget.repository.newId(),
          serviceId: selected.id,
          name: selected.name,
          description: selected.description,
          price: selected.price,
          costEstimate: selected.estimatedCost,
        ),
      );
      for (final preset in selected.materials) {
        final existingIndex = _materials.indexWhere(
          (item) => item.materialId == preset.materialId,
        );
        if (existingIndex >= 0) {
          final existing = _materials[existingIndex];
          _materials[existingIndex] = WorkOrderMaterial(
            materialId: existing.materialId,
            materialName: existing.materialName,
            quantity: existing.quantity + preset.quantity,
            unitCost: existing.unitCost,
          );
        } else {
          _materials.add(
            WorkOrderMaterial(
              materialId: preset.materialId,
              materialName: preset.materialName,
              quantity: preset.quantity,
              unitCost: preset.unitCost,
            ),
          );
        }
      }
    });
  }

  Future<void> _addManualService() async {
    final name = TextEditingController();
    final description = TextEditingController();
    final price = TextEditingController(text: '0');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Serviço manual'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Nome'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: description,
                decoration: const InputDecoration(labelText: 'Descrição'),
                minLines: 2,
                maxLines: 4,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: price,
                decoration: const InputDecoration(labelText: 'Valor'),
                keyboardType: TextInputType.number,
                inputFormatters: AppFormatters.currencyInput,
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
    if (confirmed != true || name.text.trim().isEmpty) return;
    setState(() {
      _services.add(
        WorkOrderService(
          id: widget.repository.newId(),
          name: name.text.trim(),
          description: description.text.trim(),
          price: AppFormatters.parseCurrency(price.text),
          costEstimate: 0,
        ),
      );
    });
  }

  Future<void> _addMaterial() async {
    if (_stockMaterials.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cadastre insumos antes de adicionar materiais.'),
        ),
      );
      return;
    }
    String selectedId = _stockMaterials.first.id;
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
                items: _stockMaterials
                    .map(
                      (material) => DropdownMenuItem(
                        value: material.id,
                        child: Text(material.name),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setDialogState(
                  () => selectedId = value ?? _stockMaterials.first.id,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: quantity,
                decoration: const InputDecoration(labelText: 'Quantidade'),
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
    final material = _stockMaterials.firstWhere(
      (item) => item.id == selectedId,
    );
    setState(() {
      _materials.add(
        WorkOrderMaterial(
          materialId: material.id,
          materialName: material.name,
          quantity: AppFormatters.parseCurrency(quantity.text),
          unitCost: material.unitCost,
        ),
      );
    });
  }

  Future<void> _captureSignature() async {
    final path = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => SignatureScreen(filePrefix: 'os_${_prefix}_$_number'),
      ),
    );
    if (path == null) return;
    setState(() {
      _signaturePath = path;
      _remoteSignatureStatus = 'assinada';
    });
  }

  Future<void> _attachSignedDocument() async {
    if (widget.attachmentService == null) return;
    final path = await widget.attachmentService!.pickStandaloneFile();
    if (path == null) return;
    final copied = await widget.attachmentService!.copyStandaloneFile(
      path,
      'signed_documents',
    );
    setState(() {
      _signedDocumentPath = copied;
      _remoteSignatureStatus = 'assinada/anexada';
    });
  }

  Future<void> _useCurrentLocation() async {
    final result = await _locationService.currentLocationLink();
    if (!mounted) return;
    if (result.isSuccess) {
      setState(() => _map.text = result.link!);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Localização atual adicionada.')),
      );
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(result.error!)));
    }
  }

  WorkOrder _buildOrder() {
    final status = _status == 'pago' ? 'pago' : _status;
    final paymentStatus = status == 'pago' ? 'pago' : _paymentStatus;
    return WorkOrder(
      id: _id,
      number: _number,
      prefix: _prefix,
      openedAt: _openedAt,
      expectedAt: _expectedAt,
      completedAt: _completedAt,
      status: status,
      customerId: _customerId,
      customerName: _customerName.text.trim(),
      companyRequester: _company.text.trim(),
      phone: _phone.text.trim(),
      whatsapp: _whatsapp.text.trim(),
      serviceAddress: _address.text.trim(),
      zipCode: _zipCode.text.trim(),
      mapLink: _map.text.trim(),
      problemDescription: _problem.text.trim().isNotEmpty
          ? _problem.text.trim()
          : _services.firstOrNull?.description ??
                _services.firstOrNull?.name ??
                '',
      services: _services,
      materials: _materials,
      laborValue: _laborValue,
      discount: _discountValue,
      surcharge: _surchargeValue,
      paymentMethod: _paymentMethod.text.trim(),
      paymentStatus: paymentStatus,
      internalNotes: _internalNotes.text.trim(),
      customerNotes: _customerNotes.text.trim(),
      signaturePath: _signaturePath,
      remoteSignatureStatus: _remoteSignatureStatus,
      signedDocumentPath: _signedDocumentPath,
      warrantyDays: AppFormatters.parseInt(_warranty.text),
      quoteValidityDays: AppFormatters.parseInt(_quoteValidity.text),
      partialPaid: _partialPaidValue,
      installments: AppFormatters.parseInt(
        _installments.text,
      ).clamp(1, 999).toInt(),
      employeeCommission: _commissionValue,
      createdAt: widget.order?.createdAt ?? DateTime.now(),
    );
  }

  Future<bool> _save() async {
    if (!_formKey.currentState!.validate()) return false;
    if (widget.order == null && _services.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Adicione pelo menos um serviço.')),
      );
      return false;
    }
    if ((_status == 'orçamento' || _status == 'aguardando aprovação') &&
        _total <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Informe um valor válido para o orçamento.'),
        ),
      );
      return false;
    }
    final order = _buildOrder();
    if (order.status == 'concluído' || order.status == 'pago') {
      final allowInsufficientStock = await _confirmWorkOrderCompletion(
        context,
        widget.repository,
        order,
      );
      if (allowInsufficientStock == null) return false;
      await widget.repository.completeWorkOrder(
        order,
        allowInsufficientStock: allowInsufficientStock,
      );
    } else {
      await widget.repository.saveWorkOrder(order);
    }
    if (!mounted) return true;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Ordem de serviço salva.')));
    Navigator.pop(context);
    return true;
  }
}

Future<bool?> _confirmWorkOrderCompletion(
  BuildContext context,
  AppRepository repository,
  WorkOrder order,
) async {
  final shortages = await repository.getStockShortages(order);
  if (!context.mounted) return null;
  final hasShortage = shortages.isNotEmpty;
  return showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Concluir ${order.displayNumber}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Ao concluir, os materiais serão baixados do estoque e a receita será registrada no financeiro.',
            ),
            if (hasShortage) ...[
              const SizedBox(height: 16),
              Text(
                'Estoque insuficiente',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
              const SizedBox(height: 6),
              for (final shortage in shortages)
                Text(
                  '• ${shortage.material.name}: disponível '
                  '${shortage.material.quantity}, necessário '
                  '${shortage.requestedQuantity}',
                ),
              const SizedBox(height: 8),
              const Text('Se continuar, o saldo desses materiais será zerado.'),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.pop(context, hasShortage),
          icon: const Icon(Icons.task_alt),
          label: Text(hasShortage ? 'Concluir mesmo assim' : 'Concluir'),
        ),
      ],
    ),
  );
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({
    required this.number,
    required this.openedAt,
    required this.total,
    required this.profit,
  });

  final String number;
  final DateTime openedAt;
  final double total;
  final double profit;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    number,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  Text('Abertura: ${AppFormatters.date(openedAt)}'),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  AppFormatters.currency(total),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text('Lucro: ${AppFormatters.currency(profit)}'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
