import '../models/app_models.dart';
import '../repositories/app_repository.dart';
import '../utils/app_constants.dart';

class SeedService {
  SeedService(this.repository);

  final AppRepository repository;

  Future<void> seedIfNeeded() async {
    final contacts = await repository.getContacts();
    if (contacts.isNotEmpty) return;

    final settings = await repository.getSettings();
    await repository.saveSettings(
      settings.copyWith(
        name: AppConstants.appName,
        phone: '(11) 4002-8922',
        whatsapp: '(11) 94002-8922',
        email: 'contato@gestupsystem.local',
        address: 'Rua das Oficinas, 120 - Centro',
      ),
    );

    final now = DateTime.now();
    final cliente = Contact(
      id: repository.newId(),
      name: 'Mariana Costa',
      document: '123.456.789-00',
      phone: '(11) 3333-2211',
      whatsapp: '(11) 98888-1122',
      email: 'mariana@email.com',
      address: 'Av. Paulista, 1000 - São Paulo/SP',
      mapLink: 'https://maps.google.com/?q=Av.+Paulista+1000',
      notes: 'Cliente residencial, prefere atendimento pela manhã.',
      type: 'cliente',
      company: 'Residencial Costa',
      createdAt: now,
    );
    final fornecedor = Contact(
      id: repository.newId(),
      name: 'Elétrica Alfa Distribuidora',
      document: '12.345.678/0001-90',
      phone: '(11) 2222-1100',
      whatsapp: '(11) 97777-1100',
      email: 'vendas@eletricaalfa.local',
      address: 'Rua dos Cabos, 45 - São Paulo/SP',
      mapLink: 'https://maps.google.com/?q=Rua+dos+Cabos+45',
      notes: 'Entrega materiais elétricos em até 24h.',
      type: 'fornecedor',
      company: 'Elétrica Alfa',
      createdAt: now,
    );
    await repository.saveContact(cliente);
    await repository.saveContact(fornecedor);

    final cabo = MaterialItem(
      id: repository.newId(),
      name: 'Cabo PP 2x2,5mm',
      category: 'Elétrica',
      unit: 'metro',
      quantity: 60,
      minimumQuantity: 20,
      unitCost: 4.8,
      supplierId: fornecedor.id,
      purchaseLink: 'https://exemplo.local/cabo-pp',
      notes: 'Usado em instalações e manutenções rápidas.',
      lastPurchaseAt: now.subtract(const Duration(days: 12)),
    );
    final conector = MaterialItem(
      id: repository.newId(),
      name: 'Conector rápido',
      category: 'Elétrica',
      unit: 'unidade',
      quantity: 8,
      minimumQuantity: 10,
      unitCost: 2.5,
      supplierId: fornecedor.id,
      purchaseLink: 'https://exemplo.local/conector',
      notes: 'Abaixo do mínimo para demonstrar alerta.',
      lastPurchaseAt: now.subtract(const Duration(days: 20)),
    );
    await repository.saveMaterial(cabo);
    await repository.saveMaterial(conector);

    final service = ServiceCatalogItem(
      id: repository.newId(),
      name: 'Instalação de tomada 220V',
      description:
          'Instalação de ponto 220V com teste de funcionamento e organização do acabamento.',
      price: 280,
      durationMinutes: 120,
      category: 'Instalação elétrica',
      materials: [
        ServiceMaterialPreset(
          materialId: cabo.id,
          materialName: cabo.name,
          quantity: 8,
          unitCost: cabo.unitCost,
        ),
        ServiceMaterialPreset(
          materialId: conector.id,
          materialName: conector.name,
          quantity: 2,
          unitCost: conector.unitCost,
        ),
      ],
      notes: 'Valor pode variar conforme distância do quadro.',
    );
    await repository.saveService(service);

    final order = WorkOrder(
      id: repository.newId(),
      number: await repository.getNextWorkOrderNumber(),
      prefix: settings.osPrefix,
      openedAt: now.subtract(const Duration(days: 3)),
      completedAt: now.subtract(const Duration(days: 2)),
      status: 'pago',
      customerId: cliente.id,
      customerName: cliente.name,
      companyRequester: cliente.company,
      phone: cliente.phone,
      whatsapp: cliente.whatsapp,
      serviceAddress: cliente.address,
      mapLink: cliente.mapLink,
      problemDescription: 'Instalar tomada 220V para ar-condicionado.',
      services: [
        WorkOrderService(
          id: repository.newId(),
          serviceId: service.id,
          name: service.name,
          description: service.description,
          price: service.price,
          costEstimate: service.estimatedCost,
        ),
      ],
      materials: service.materials
          .map(
            (item) => WorkOrderMaterial(
              materialId: item.materialId,
              materialName: item.materialName,
              quantity: item.quantity,
              unitCost: item.unitCost,
            ),
          )
          .toList(),
      laborValue: 120,
      discount: 20,
      surcharge: 0,
      paymentMethod: 'Pix',
      paymentStatus: 'pago',
      internalNotes: 'Serviço concluído sem pendências.',
      customerNotes: 'Garantia de 90 dias para instalação.',
      remoteSignatureStatus: 'assinada',
      warrantyDays: 90,
      quoteValidityDays: 7,
      partialPaid: 0,
      installments: 1,
      employeeCommission: 30,
      createdAt: now.subtract(const Duration(days: 3)),
    );
    await repository.saveWorkOrder(order);

    await repository.saveVisit(
      ScheduledVisit(
        id: repository.newId(),
        scheduledAt: DateTime(now.year, now.month, now.day, 15),
        clientName: 'Paulo Ramos',
        phone: '(11) 3333-7788',
        whatsapp: '(11) 96666-7788',
        address: 'Rua Afonso Pena, 50 - São Paulo/SP',
        mapLink: 'https://maps.google.com/?q=Rua+Afonso+Pena+50',
        serviceType: 'Orçamento de manutenção',
        description: 'Avaliar queda de disjuntor ao ligar chuveiro.',
        status: 'agendada',
        notes: 'Levar multímetro.',
        attachmentPaths: const [],
      ),
    );

    await repository.saveTransaction(
      FinancialTransaction(
        id: repository.newId(),
        type: 'despesa',
        description: 'Internet da oficina',
        category: 'internet',
        amount: 119.9,
        date: now,
        dueDate: now.add(const Duration(days: 4)),
        status: 'pendente',
        recurring: true,
        frequency: 'mensal',
        notes: 'Despesa fixa mensal.',
        isFixed: true,
      ),
    );
  }
}
