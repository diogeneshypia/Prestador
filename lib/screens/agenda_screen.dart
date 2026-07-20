import 'package:flutter/material.dart';
import 'package:table_calendar/table_calendar.dart';

import '../models/app_models.dart';
import '../repositories/app_repository.dart';
import '../services/attachment_service.dart';
import '../services/location_service.dart';
import '../utils/app_formatters.dart';
import '../utils/app_launchers.dart';
import '../utils/app_responsive.dart';
import '../widgets/common_widgets.dart';
import 'contacts_screen.dart';
import 'work_orders_screen.dart';

class AgendaScreen extends StatefulWidget {
  const AgendaScreen({
    super.key,
    required this.repository,
    this.attachmentService,
  });

  final AppRepository repository;
  final AttachmentService? attachmentService;

  @override
  State<AgendaScreen> createState() => _AgendaScreenState();
}

class _AgendaScreenState extends State<AgendaScreen> {
  DateTime _focusedDay = DateTime.now();
  DateTime _selectedDay = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final res = AppResponsive(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Agenda')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.event_available),
        label: const Text('Nova visita'),
      ),
      body: FutureBuilder<List<ScheduledVisit>>(
        future: widget.repository.getVisits(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final visits = snapshot.data!;
          final selectedVisits = visits
              .where((visit) => isSameDay(visit.scheduledAt, _selectedDay))
              .toList();
          return ListView(
            padding: res.screenPadding,
            children: [
              Card(
                child: TableCalendar<ScheduledVisit>(
                  locale: 'pt_BR',
                  firstDay: DateTime.utc(2020),
                  lastDay: DateTime.utc(2035),
                  focusedDay: _focusedDay,
                  selectedDayPredicate: (day) => isSameDay(day, _selectedDay),
                  eventLoader: (day) => visits
                      .where((visit) => isSameDay(visit.scheduledAt, day))
                      .toList(),
                  calendarFormat: CalendarFormat.month,
                  availableCalendarFormats: const {
                    CalendarFormat.month: 'Mês',
                    CalendarFormat.twoWeeks: '2 semanas',
                    CalendarFormat.week: 'Semana',
                  },
                  onDaySelected: (selectedDay, focusedDay) {
                    setState(() {
                      _selectedDay = selectedDay;
                      _focusedDay = focusedDay;
                    });
                  },
                  onPageChanged: (focusedDay) => _focusedDay = focusedDay,
                ),
              ),
              SectionHeader(
                title: 'Visitas de ${AppFormatters.date(_selectedDay)}',
                subtitle: '${selectedVisits.length} compromisso(s)',
              ),
              if (selectedVisits.isEmpty)
                const Card(
                  child: ListTile(
                    leading: Icon(Icons.event_busy_outlined),
                    title: Text('Nenhuma visita para esta data'),
                  ),
                )
              else
                ...selectedVisits.map(
                  (visit) => Padding(
                    padding: EdgeInsets.only(bottom: res.spacingSm),
                    child: _VisitCard(
                      visit: visit,
                      onEdit: () => _openForm(visit),
                      onDelete: () => _delete(visit),
                      onCreateContact: () => _createContact(visit),
                      onCreateOrder: () => _createOrder(visit),
                      onAttachments: widget.attachmentService == null
                          ? null
                          : () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => AttachmentsScreen(
                                  repository: widget.repository,
                                  attachmentService: widget.attachmentService!,
                                  parentType: 'visit',
                                  parentId: visit.id,
                                  title: 'Anexos da visita',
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
    );
  }

  Future<void> _openForm([ScheduledVisit? visit]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => VisitFormScreen(
          repository: widget.repository,
          attachmentService: widget.attachmentService,
          visit: visit,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _delete(ScheduledVisit visit) async {
    if (!await confirmDelete(context, visit.clientName)) return;
    await widget.repository.deleteVisit(visit.id);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Visita excluída.')));
    setState(() {});
  }

  Future<void> _createContact(ScheduledVisit visit) async {
    await widget.repository.saveContact(
      Contact(
        id: widget.repository.newId(),
        name: visit.clientName,
        phone: visit.phone,
        whatsapp: visit.whatsapp,
        address: visit.address,
        zipCode: visit.zipCode,
        mapLink: visit.mapLink,
        notes: visit.description,
        type: 'cliente',
        createdAt: DateTime.now(),
      ),
    );
    await widget.repository.saveVisit(visit.copyWith(status: 'realizada'));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Cliente criado a partir da visita.')),
    );
    setState(() {});
  }

  Future<void> _createOrder(ScheduledVisit visit) async {
    final settings = await widget.repository.getSettings();
    final order = WorkOrder(
      id: widget.repository.newId(),
      number: await widget.repository.getNextWorkOrderNumber(),
      prefix: settings.osPrefix,
      openedAt: DateTime.now(),
      expectedAt: visit.scheduledAt,
      status: 'orçamento',
      customerName: visit.clientName,
      phone: visit.phone,
      whatsapp: visit.whatsapp,
      serviceAddress: visit.address,
      zipCode: visit.zipCode,
      mapLink: visit.mapLink,
      problemDescription: visit.description,
      services: [
        WorkOrderService(
          id: widget.repository.newId(),
          name: visit.serviceType,
          description: visit.description,
          price: 0,
          costEstimate: 0,
        ),
      ],
      materials: const [],
      laborValue: 0,
      discount: 0,
      surcharge: 0,
      paymentStatus: 'pendente',
      remoteSignatureStatus: 'nao enviada',
      warrantyDays: 90,
      quoteValidityDays: 7,
      partialPaid: 0,
      installments: 1,
      employeeCommission: 0,
      createdAt: DateTime.now(),
    );
    await widget.repository.saveWorkOrder(order);
    await widget.repository.saveVisit(visit.copyWith(status: 'virou OS'));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('OS ${order.displayNumber} criada.')),
    );
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            WorkOrderFormScreen(repository: widget.repository, order: order),
      ),
    );
    if (mounted) setState(() {});
  }
}

class _VisitCard extends StatelessWidget {
  const _VisitCard({
    required this.visit,
    required this.onEdit,
    required this.onDelete,
    required this.onCreateContact,
    required this.onCreateOrder,
    this.onAttachments,
  });

  final ScheduledVisit visit;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onCreateContact;
  final VoidCallback onCreateOrder;
  final VoidCallback? onAttachments;

  @override
  Widget build(BuildContext context) {
    final res = AppResponsive(context);
    return Card(
      child: Padding(
        padding: res.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.event_note_outlined),
                SizedBox(width: res.spacingSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        visit.clientName,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        '${AppFormatters.dateTime(visit.scheduledAt)} • ${visit.status}',
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (value) {
                    if (value == 'edit') onEdit();
                    if (value == 'delete') onDelete();
                    if (value == 'contact') onCreateContact();
                    if (value == 'order') onCreateOrder();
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
                      value: 'contact',
                      child: ListTile(
                        leading: Icon(Icons.person_add_alt),
                        title: Text('Criar cliente'),
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'order',
                      child: ListTile(
                        leading: Icon(Icons.assignment_add),
                        title: Text('Virar OS'),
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
            Text(visit.serviceType),
            if (visit.description.isNotEmpty) Text(visit.description),
            SizedBox(height: res.spacingMd),
            Wrap(
              spacing: res.spacingMd,
              children: [
                IconButton.filledTonal(
                  tooltip: 'Ligar',
                  onPressed: () => AppLaunchers.phone(visit.phone),
                  icon: const Icon(Icons.call),
                ),
                IconButton.filledTonal(
                  tooltip: 'WhatsApp',
                  onPressed: () => AppLaunchers.whatsapp(visit.whatsapp),
                  icon: const Icon(Icons.chat),
                ),
                IconButton.filledTonal(
                  tooltip: 'Abrir rota',
                  onPressed: () =>
                      AppLaunchers.maps(visit.mapLink ?? visit.address),
                  icon: const Icon(Icons.route_outlined),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class VisitFormScreen extends StatefulWidget {
  const VisitFormScreen({
    super.key,
    required this.repository,
    this.attachmentService,
    this.visit,
  });

  final AppRepository repository;
  final AttachmentService? attachmentService;
  final ScheduledVisit? visit;

  @override
  State<VisitFormScreen> createState() => _VisitFormScreenState();
}

class _VisitFormScreenState extends State<VisitFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _locationService = LocationService();
  late final _client = TextEditingController(
    text: widget.visit?.clientName ?? '',
  );
  late final _phone = TextEditingController(text: widget.visit?.phone ?? '');
  late final _whatsapp = TextEditingController(
    text: widget.visit?.whatsapp ?? '',
  );
  late final _address = TextEditingController(
    text: widget.visit?.address ?? '',
  );
  late final _zipCode = TextEditingController(
    text: widget.visit?.zipCode ?? '',
  );
  late final _map = TextEditingController(text: widget.visit?.mapLink ?? '');
  late final _serviceType = TextEditingController(
    text: widget.visit?.serviceType ?? '',
  );
  late final _description = TextEditingController(
    text: widget.visit?.description ?? '',
  );
  late final _notes = TextEditingController(text: widget.visit?.notes ?? '');
  late final String _id = widget.visit?.id ?? widget.repository.newId();
  late DateTime _scheduledAt = widget.visit?.scheduledAt ?? DateTime.now();
  late String _status = widget.visit?.status ?? 'agendada';

  @override
  void dispose() {
    for (final controller in [
      _client,
      _phone,
      _whatsapp,
      _address,
      _zipCode,
      _map,
      _serviceType,
      _description,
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
        title: Text(widget.visit == null ? 'Nova visita' : 'Editar visita'),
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
            ListTile(
              leading: const Icon(Icons.schedule),
              title: const Text('Data e hora'),
              subtitle: Text(AppFormatters.dateTime(_scheduledAt)),
              trailing: const Icon(Icons.edit_calendar),
              onTap: _pickDateTime,
            ),
            SizedBox(height: res.spacingMd),
            TextFormField(
              controller: _client,
              decoration: const InputDecoration(
                labelText: 'Possível cliente',
                prefixIcon: Icon(Icons.person_outline),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Informe o cliente.'
                  : null,
            ),
            SizedBox(height: res.spacingLg),
            TextFormField(
              controller: _phone,
              decoration: const InputDecoration(
                labelText: 'Telefone',
                prefixIcon: Icon(Icons.call_outlined),
              ),
              keyboardType: TextInputType.phone,
              inputFormatters: [AppFormatters.phoneMask()],
              validator: (value) => AppFormatters.isValidPhoneSize(value ?? '')
                  ? null
                  : 'Telefone deve ter DDD.',
            ),
            SizedBox(height: res.spacingLg),
            TextFormField(
              controller: _whatsapp,
              decoration: const InputDecoration(
                labelText: 'WhatsApp',
                prefixIcon: Icon(Icons.chat_outlined),
              ),
              keyboardType: TextInputType.phone,
              inputFormatters: [AppFormatters.phoneMask()],
              validator: (value) => AppFormatters.isValidPhoneSize(value ?? '')
                  ? null
                  : 'WhatsApp deve ter DDD.',
            ),
            SizedBox(height: res.spacingLg),
            TextFormField(
              controller: _address,
              decoration: const InputDecoration(
                labelText: 'Endereço digitado',
                prefixIcon: Icon(Icons.home_outlined),
              ),
            ),
            SizedBox(height: res.spacingLg),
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
            SizedBox(height: res.spacingLg),
            TextFormField(
              controller: _map,
              decoration: const InputDecoration(
                labelText: 'Link/localização',
                prefixIcon: Icon(Icons.location_on_outlined),
              ),
            ),
            SizedBox(height: res.spacingMd),
            Wrap(
              spacing: res.spacingMd,
              runSpacing: res.spacingMd,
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
            SizedBox(height: res.spacingLg),
            TextFormField(
              controller: _serviceType,
              decoration: const InputDecoration(
                labelText: 'Tipo de serviço pretendido',
                prefixIcon: Icon(Icons.handyman_outlined),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Informe o serviço.'
                  : null,
            ),
            SizedBox(height: res.spacingLg),
            DropdownButtonFormField<String>(
              initialValue: _status,
              decoration: const InputDecoration(
                labelText: 'Status',
                prefixIcon: Icon(Icons.flag_outlined),
              ),
              items:
                  const [
                        'agendada',
                        'realizada',
                        'reagendada',
                        'cancelada',
                        'virou orçamento',
                        'virou OS',
                      ]
                      .map(
                        (status) => DropdownMenuItem(
                          value: status,
                          child: Text(status),
                        ),
                      )
                      .toList(),
              onChanged: (value) =>
                  setState(() => _status = value ?? 'agendada'),
            ),
            SizedBox(height: res.spacingLg),
            TextFormField(
              controller: _description,
              decoration: const InputDecoration(
                labelText: 'Descrição',
                prefixIcon: Icon(Icons.description_outlined),
              ),
              minLines: 3,
              maxLines: 5,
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
            if (widget.attachmentService != null) ...[
              SizedBox(height: res.spacingXl),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AttachmentsScreen(
                      repository: widget.repository,
                      attachmentService: widget.attachmentService!,
                      parentType: 'visit',
                      parentId: _id,
                      title: 'Anexos da visita',
                    ),
                  ),
                ),
                icon: const Icon(Icons.attach_file),
                label: const Text('Anexos e fotos'),
              ),
            ],
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(res.spacingXl),
          child: FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save),
            label: const Text('Salvar visita'),
          ),
        ),
      ),
    );
  }

  Future<void> _pickDateTime() async {
    final date = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      initialDate: _scheduledAt,
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_scheduledAt),
    );
    if (time == null) return;
    setState(() {
      _scheduledAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    await widget.repository.saveVisit(
      ScheduledVisit(
        id: _id,
        scheduledAt: _scheduledAt,
        clientName: _client.text.trim(),
        phone: _phone.text.trim(),
        whatsapp: _whatsapp.text.trim(),
        address: _address.text.trim(),
        zipCode: _zipCode.text.trim(),
        mapLink: _map.text.trim(),
        serviceType: _serviceType.text.trim(),
        description: _description.text.trim(),
        status: _status,
        notes: _notes.text.trim(),
        attachmentPaths: widget.visit?.attachmentPaths ?? const [],
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Visita salva.')));
    Navigator.pop(context);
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
}
