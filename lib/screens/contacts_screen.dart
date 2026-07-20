import 'package:flutter/material.dart';

import '../models/app_models.dart';
import '../repositories/app_repository.dart';
import '../services/attachment_service.dart';
import '../services/location_service.dart';
import '../services/subscription_service.dart';
import '../utils/app_formatters.dart';
import '../utils/app_launchers.dart';
import '../utils/app_responsive.dart';
import '../widgets/common_widgets.dart';

class ContactsScreen extends StatefulWidget {
  const ContactsScreen({
    super.key,
    required this.repository,
    this.attachmentService,
    this.subscriptionService,
    this.onBlocked,
  });

  final AppRepository repository;
  final AttachmentService? attachmentService;
  final SubscriptionService? subscriptionService;
  final Future<void> Function(String message)? onBlocked;

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  final _searchController = TextEditingController();
  String _type = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Clientes e fornecedores')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _guardAndOpenForm,
        icon: const Icon(Icons.person_add_alt),
        label: const Text('Novo'),
      ),
      body: Column(
        children: [
          SearchBox(
            controller: _searchController,
            hint: 'Buscar por nome, telefone, empresa ou CPF/CNPJ',
            onChanged: (_) => setState(() {}),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('Todos'),
                  selected: _type.isEmpty,
                  onSelected: (_) => setState(() => _type = ''),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Clientes'),
                  selected: _type == 'cliente',
                  onSelected: (_) => setState(() => _type = 'cliente'),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Fornecedores'),
                  selected: _type == 'fornecedor',
                  onSelected: (_) => setState(() => _type = 'fornecedor'),
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Contact>>(
              future: widget.repository.getContacts(
                query: _searchController.text,
                type: _type.isEmpty ? null : _type,
              ),
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final contacts = snapshot.data!;
                if (contacts.isEmpty) {
                  return const EmptyState(
                    icon: Icons.contacts_outlined,
                    title: 'Nenhum contato encontrado',
                    message:
                        'Cadastre clientes e fornecedores para usar nas OS e compras.',
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  itemCount: contacts.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final contact = contacts[index];
                    return _ContactCard(
                      contact: contact,
                      onEdit: () => _openForm(contact),
                      onDelete: () => _delete(contact),
                      onAttachments: widget.attachmentService == null
                          ? null
                          : () => _openAttachments(contact),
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
      final guard = await widget.subscriptionService!.canCreateContact();
      if (!guard.allowed) {
        await widget.onBlocked?.call(guard.message!);
        return;
      }
    }
    await _openForm();
  }

  Future<void> _openForm([Contact? contact]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ContactFormScreen(
          repository: widget.repository,
          attachmentService: widget.attachmentService,
          contact: contact,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _delete(Contact contact) async {
    if (!await confirmDelete(context, contact.name)) return;
    await widget.repository.deleteContact(contact.id);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Contato excluído.')));
    setState(() {});
  }

  Future<void> _openAttachments(Contact contact) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AttachmentsScreen(
          repository: widget.repository,
          attachmentService: widget.attachmentService!,
          parentType: 'contact',
          parentId: contact.id,
          title: 'Anexos de ${contact.name}',
        ),
      ),
    );
  }
}

class _ContactCard extends StatelessWidget {
  const _ContactCard({
    required this.contact,
    required this.onEdit,
    required this.onDelete,
    this.onAttachments,
  });

  final Contact contact;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback? onAttachments;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final res = AppResponsive(context);
    final name = contact.name;
    final avatarChar = name.isNotEmpty ? name[0].toUpperCase() : '?';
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
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: res.iconContainerSize / 2,
                    child: Text(avatarChar),
                  ),
                  SizedBox(width: res.spacingLg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          contact.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          '${contact.type} \u2022 ${contact.company?.isNotEmpty == true ? contact.company : 'sem empresa'}',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                        if (contact.document?.isNotEmpty == true)
                          Text(contact.document!),
                        Text(
                          'Cadastro: ${AppFormatters.date(contact.createdAt)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'edit') onEdit();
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
                children: [
                  IconButton.filledTonal(
                    tooltip: 'Ligar',
                    onPressed: () => AppLaunchers.phone(contact.phone),
                    icon: Icon(Icons.call, size: res.iconSize),
                  ),
                  IconButton.filledTonal(
                    tooltip: 'WhatsApp',
                    onPressed: () => AppLaunchers.whatsapp(contact.whatsapp),
                    icon: Icon(Icons.chat, size: res.iconSize),
                  ),
                  IconButton.filledTonal(
                    tooltip: 'Localização',
                    onPressed: () =>
                        AppLaunchers.maps(contact.mapLink ?? contact.address),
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
}

class ContactFormScreen extends StatefulWidget {
  const ContactFormScreen({
    super.key,
    required this.repository,
    this.attachmentService,
    this.contact,
  });

  final AppRepository repository;
  final AttachmentService? attachmentService;
  final Contact? contact;

  @override
  State<ContactFormScreen> createState() => _ContactFormScreenState();
}

class _ContactFormScreenState extends State<ContactFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _locationService = LocationService();
  late final _name = TextEditingController(text: widget.contact?.name ?? '');
  late final _document = TextEditingController(
    text: widget.contact?.document ?? '',
  );
  late final _phone = TextEditingController(text: widget.contact?.phone ?? '');
  late final _whatsapp = TextEditingController(
    text: widget.contact?.whatsapp ?? '',
  );
  late final _email = TextEditingController(text: widget.contact?.email ?? '');
  late final _address = TextEditingController(
    text: widget.contact?.address ?? '',
  );
  late final _zipCode = TextEditingController(
    text: widget.contact?.zipCode ?? '',
  );
  late final _map = TextEditingController(text: widget.contact?.mapLink ?? '');
  late final _company = TextEditingController(
    text: widget.contact?.company ?? '',
  );
  late final _notes = TextEditingController(text: widget.contact?.notes ?? '');
  late String _type = widget.contact?.type ?? 'cliente';
  late final String _id = widget.contact?.id ?? widget.repository.newId();

  @override
  void dispose() {
    for (final controller in [
      _name,
      _document,
      _phone,
      _whatsapp,
      _email,
      _address,
      _zipCode,
      _map,
      _company,
      _notes,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.contact == null ? 'Novo contato' : 'Editar contato'),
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
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'Nome ou razão social',
                prefixIcon: Icon(Icons.person_outline),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Informe o nome.'
                  : null,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _type,
              decoration: const InputDecoration(
                labelText: 'Tipo',
                prefixIcon: Icon(Icons.badge_outlined),
              ),
              items: const [
                DropdownMenuItem(value: 'cliente', child: Text('Cliente')),
                DropdownMenuItem(
                  value: 'fornecedor',
                  child: Text('Fornecedor'),
                ),
                DropdownMenuItem(
                  value: 'ambos',
                  child: Text('Cliente e fornecedor'),
                ),
              ],
              onChanged: (value) => setState(() => _type = value ?? 'cliente'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              decoration: const InputDecoration(
                labelText: 'Telefone',
                prefixIcon: Icon(Icons.call_outlined),
              ),
              keyboardType: TextInputType.phone,
              inputFormatters: [AppFormatters.phoneMask()],
              validator: (value) {
                final phone = value ?? '';
                if (phone.isNotEmpty && !AppFormatters.isValidPhoneSize(phone)) {
                  return 'Telefone deve ter DDD.';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _whatsapp,
              decoration: const InputDecoration(
                labelText: 'WhatsApp',
                prefixIcon: Icon(Icons.chat_outlined),
              ),
              keyboardType: TextInputType.phone,
              inputFormatters: [AppFormatters.phoneMask()],
              validator: (value) {
                final wa = value ?? '';
                if (wa.isNotEmpty && !AppFormatters.isValidPhoneSize(wa)) {
                  return 'WhatsApp deve ter DDD.';
                }
                return null;
              },
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _whatsapp.text = _phone.text),
                icon: const Icon(Icons.content_copy, size: 18),
                label: const Text('Usar o mesmo número no WhatsApp'),
              ),
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Dados opcionais'),
              subtitle: const Text(
                'Documento, e-mail, empresa, endereço e observações',
              ),
              children: [
                TextFormField(
                  controller: _document,
                  decoration: const InputDecoration(
                    labelText: 'CPF/CNPJ',
                    prefixIcon: Icon(Icons.article_outlined),
                  ),
                  inputFormatters: [AppFormatters.cpfCnpjMask()],
                  validator: (value) =>
                      AppFormatters.isValidCpfCnpjSize(value ?? '')
                      ? null
                      : 'CPF/CNPJ incompleto.',
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _email,
                  decoration: const InputDecoration(
                    labelText: 'E-mail',
                    prefixIcon: Icon(Icons.mail_outline),
                  ),
                  keyboardType: TextInputType.emailAddress,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _company,
                  decoration: const InputDecoration(
                    labelText: 'Empresa vinculada',
                    prefixIcon: Icon(Icons.business_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _address,
                  decoration: const InputDecoration(
                    labelText: 'Endereço',
                    prefixIcon: Icon(Icons.home_outlined),
                  ),
                  minLines: 1,
                  maxLines: 2,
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
                  validator: (value) =>
                      AppFormatters.isValidCepSize(value ?? '')
                      ? null
                      : 'CEP incompleto.',
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _map,
                  decoration: const InputDecoration(
                    labelText: 'Link/localização do Google Maps',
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
                const SizedBox(height: 12),
                TextFormField(
                  controller: _notes,
                  decoration: const InputDecoration(
                    labelText: 'Observações',
                    prefixIcon: Icon(Icons.notes_outlined),
                  ),
                  minLines: 3,
                  maxLines: 5,
                ),
                const SizedBox(height: 8),
              ],
            ),
            if (widget.attachmentService != null) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AttachmentsScreen(
                      repository: widget.repository,
                      attachmentService: widget.attachmentService!,
                      parentType: 'contact',
                      parentId: _id,
                      title: 'Anexos do contato',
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
          padding: const EdgeInsets.all(16),
          child: FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save),
            label: const Text('Salvar contato'),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    await widget.repository.saveContact(
      Contact(
        id: _id,
        name: _name.text.trim(),
        document: _document.text.trim(),
        phone: _phone.text.trim(),
        whatsapp: _whatsapp.text.trim(),
        email: _email.text.trim(),
        address: _address.text.trim(),
        zipCode: _zipCode.text.trim(),
        mapLink: _map.text.trim(),
        notes: _notes.text.trim(),
        type: _type,
        company: _company.text.trim(),
        createdAt: widget.contact?.createdAt ?? DateTime.now(),
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Contato salvo.')));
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

class AttachmentsScreen extends StatefulWidget {
  const AttachmentsScreen({
    super.key,
    required this.repository,
    required this.attachmentService,
    required this.parentType,
    required this.parentId,
    required this.title,
  });

  final AppRepository repository;
  final AttachmentService attachmentService;
  final String parentType;
  final String parentId;
  final String title;

  @override
  State<AttachmentsScreen> createState() => _AttachmentsScreenState();
}

class _AttachmentsScreenState extends State<AttachmentsScreen> {
  late Future<List<Attachment>> _future = widget.repository.getAttachments(
    widget.parentType,
    widget.parentId,
  );

  void _reload() {
    setState(() {
      _future = widget.repository.getAttachments(
        widget.parentType,
        widget.parentId,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: FutureBuilder<List<Attachment>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final attachments = snapshot.data!;
          if (attachments.isEmpty) {
            return const EmptyState(
              icon: Icons.attach_file,
              title: 'Nenhum anexo',
              message: 'Adicione fotos, PDFs ou documentos relacionados.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            itemCount: attachments.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (context, index) {
              final item = attachments[index];
              return Card(
                child: ListTile(
                  leading: Icon(
                    item.mimeType.contains('pdf')
                        ? Icons.picture_as_pdf_outlined
                        : Icons.image_outlined,
                  ),
                  title: Text(item.fileName),
                  subtitle: Text(AppFormatters.dateTime(item.createdAt)),
                  onTap: () => widget.attachmentService.open(item.path),
                  trailing: IconButton(
                    tooltip: 'Remover',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (!await confirmDelete(context, item.fileName)) return;
                      await widget.repository.deleteAttachment(item.id);
                      _reload();
                    },
                  ),
                ),
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddOptions,
        icon: const Icon(Icons.add_a_photo_outlined),
        label: const Text('Adicionar'),
      ),
    );
  }

  Future<void> _showAddOptions() async {
    final option = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Tirar foto'),
              onTap: () => Navigator.pop(context, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Selecionar imagem'),
              onTap: () => Navigator.pop(context, 'gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.attach_file),
              title: const Text('Anexar PDF/imagem'),
              onTap: () => Navigator.pop(context, 'file'),
            ),
          ],
        ),
      ),
    );
    if (option == null) return;
    if (option == 'file') {
      await widget.attachmentService.pickFile(
        parentType: widget.parentType,
        parentId: widget.parentId,
      );
    } else {
      await widget.attachmentService.pickImage(
        parentType: widget.parentType,
        parentId: widget.parentId,
        fromCamera: option == 'camera',
      );
    }
    _reload();
  }
}
