import 'dart:convert';

import '../utils/app_constants.dart';

double _toDouble(dynamic value) {
  if (value == null) return 0;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString().replaceAll(',', '.')) ?? 0;
}

int _toInt(dynamic value) {
  if (value == null) return 0;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString()) ?? 0;
}

DateTime? _toDate(dynamic value) {
  if (value == null || value.toString().isEmpty) return null;
  return DateTime.tryParse(value.toString());
}

bool _toBool(dynamic value) => value == true || value == 1 || value == '1';

String? _dateToString(DateTime? value) => value?.toIso8601String();

List<Map<String, dynamic>> _decodeList(String? raw) {
  if (raw == null || raw.isEmpty) return [];
  final decoded = jsonDecode(raw);
  if (decoded is List) {
    return decoded
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }
  return [];
}

String _encodeList(List<dynamic> value) =>
    jsonEncode(value.map((item) => item.toJson()).toList());

class Contact {
  Contact({
    required this.id,
    required this.name,
    this.document,
    this.phone,
    this.whatsapp,
    this.email,
    this.address,
    this.zipCode,
    this.mapLink,
    this.notes,
    required this.type,
    this.company,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String? document;
  final String? phone;
  final String? whatsapp;
  final String? email;
  final String? address;
  final String? zipCode;
  final String? mapLink;
  final String? notes;
  final String type;
  final String? company;
  final DateTime createdAt;

  Contact copyWith({
    String? id,
    String? name,
    String? document,
    String? phone,
    String? whatsapp,
    String? email,
    String? address,
    String? zipCode,
    String? mapLink,
    String? notes,
    String? type,
    String? company,
    DateTime? createdAt,
  }) {
    return Contact(
      id: id ?? this.id,
      name: name ?? this.name,
      document: document ?? this.document,
      phone: phone ?? this.phone,
      whatsapp: whatsapp ?? this.whatsapp,
      email: email ?? this.email,
      address: address ?? this.address,
      zipCode: zipCode ?? this.zipCode,
      mapLink: mapLink ?? this.mapLink,
      notes: notes ?? this.notes,
      type: type ?? this.type,
      company: company ?? this.company,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'document': document,
    'phone': phone,
    'whatsapp': whatsapp,
    'email': email,
    'address': address,
    'zip_code': zipCode,
    'map_link': mapLink,
    'notes': notes,
    'type': type,
    'company': company,
    'created_at': _dateToString(createdAt),
  };

  factory Contact.fromMap(Map<String, dynamic> map) => Contact(
    id: map['id'] as String,
    name: map['name'] as String,
    document: map['document'] as String?,
    phone: map['phone'] as String?,
    whatsapp: map['whatsapp'] as String?,
    email: map['email'] as String?,
    address: map['address'] as String?,
    zipCode: map['zip_code'] as String?,
    mapLink: map['map_link'] as String?,
    notes: map['notes'] as String?,
    type: (map['type'] as String?) ?? 'cliente',
    company: map['company'] as String?,
    createdAt: _toDate(map['created_at']) ?? DateTime.now(),
  );
}

class MaterialItem {
  MaterialItem({
    required this.id,
    required this.name,
    required this.category,
    required this.unit,
    required this.quantity,
    required this.minimumQuantity,
    required this.unitCost,
    this.supplierId,
    this.purchaseLink,
    this.notes,
    this.lastPurchaseAt,
  });

  final String id;
  final String name;
  final String category;
  final String unit;
  final double quantity;
  final double minimumQuantity;
  final double unitCost;
  final String? supplierId;
  final String? purchaseLink;
  final String? notes;
  final DateTime? lastPurchaseAt;

  bool get isStockControlled => quantity > 0 || minimumQuantity > 0;
  bool get isLowStock =>
      isStockControlled && minimumQuantity > 0 && quantity <= minimumQuantity;
  double get totalCost => quantity * unitCost;

  MaterialItem copyWith({
    String? id,
    String? name,
    String? category,
    String? unit,
    double? quantity,
    double? minimumQuantity,
    double? unitCost,
    String? supplierId,
    String? purchaseLink,
    String? notes,
    DateTime? lastPurchaseAt,
  }) {
    return MaterialItem(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      unit: unit ?? this.unit,
      quantity: quantity ?? this.quantity,
      minimumQuantity: minimumQuantity ?? this.minimumQuantity,
      unitCost: unitCost ?? this.unitCost,
      supplierId: supplierId ?? this.supplierId,
      purchaseLink: purchaseLink ?? this.purchaseLink,
      notes: notes ?? this.notes,
      lastPurchaseAt: lastPurchaseAt ?? this.lastPurchaseAt,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'category': category,
    'unit': unit,
    'quantity': quantity,
    'minimum_quantity': minimumQuantity,
    'unit_cost': unitCost,
    'supplier_id': supplierId,
    'purchase_link': purchaseLink,
    'notes': notes,
    'last_purchase_at': _dateToString(lastPurchaseAt),
  };

  factory MaterialItem.fromMap(Map<String, dynamic> map) => MaterialItem(
    id: map['id'] as String,
    name: map['name'] as String,
    category: (map['category'] as String?) ?? 'Geral',
    unit: (map['unit'] as String?) ?? 'unidade',
    quantity: _toDouble(map['quantity']),
    minimumQuantity: _toDouble(map['minimum_quantity']),
    unitCost: _toDouble(map['unit_cost']),
    supplierId: map['supplier_id'] as String?,
    purchaseLink: map['purchase_link'] as String?,
    notes: map['notes'] as String?,
    lastPurchaseAt: _toDate(map['last_purchase_at']),
  );
}

class StockMovement {
  StockMovement({
    required this.id,
    required this.materialId,
    required this.type,
    required this.quantity,
    required this.unitCost,
    required this.note,
    required this.createdAt,
    this.workOrderId,
    this.transactionId,
  });

  final String id;
  final String materialId;
  final String type;
  final double quantity;
  final double unitCost;
  final String note;
  final DateTime createdAt;
  final String? workOrderId;
  final String? transactionId;

  Map<String, dynamic> toMap() => {
    'id': id,
    'material_id': materialId,
    'type': type,
    'quantity': quantity,
    'unit_cost': unitCost,
    'note': note,
    'created_at': _dateToString(createdAt),
    'work_order_id': workOrderId,
    'transaction_id': transactionId,
  };

  factory StockMovement.fromMap(Map<String, dynamic> map) => StockMovement(
    id: map['id'] as String,
    materialId: map['material_id'] as String,
    type: (map['type'] as String?) ?? 'entrada',
    quantity: _toDouble(map['quantity']),
    unitCost: _toDouble(map['unit_cost']),
    note: (map['note'] as String?) ?? '',
    createdAt: _toDate(map['created_at']) ?? DateTime.now(),
    workOrderId: map['work_order_id'] as String?,
    transactionId: map['transaction_id'] as String?,
  );
}

class StockShortage {
  StockShortage({required this.material, required this.requestedQuantity});

  final MaterialItem material;
  final double requestedQuantity;

  double get missingQuantity =>
      (requestedQuantity - material.quantity).clamp(0, double.infinity);
}

class ServiceMaterialPreset {
  ServiceMaterialPreset({
    required this.materialId,
    required this.materialName,
    required this.quantity,
    required this.unitCost,
  });

  final String materialId;
  final String materialName;
  final double quantity;
  final double unitCost;

  double get cost => quantity * unitCost;

  Map<String, dynamic> toJson() => {
    'materialId': materialId,
    'materialName': materialName,
    'quantity': quantity,
    'unitCost': unitCost,
  };

  factory ServiceMaterialPreset.fromJson(Map<String, dynamic> json) =>
      ServiceMaterialPreset(
        materialId: json['materialId'] as String,
        materialName: (json['materialName'] as String?) ?? 'Material',
        quantity: _toDouble(json['quantity']),
        unitCost: _toDouble(json['unitCost']),
      );
}

class ServiceCatalogItem {
  ServiceCatalogItem({
    required this.id,
    required this.name,
    required this.description,
    required this.price,
    required this.durationMinutes,
    required this.category,
    required this.materials,
    this.notes,
  });

  final String id;
  final String name;
  final String description;
  final double price;
  final int durationMinutes;
  final String category;
  final List<ServiceMaterialPreset> materials;
  final String? notes;

  double get estimatedCost =>
      materials.fold(0, (total, item) => total + item.cost);
  double get estimatedProfit => price - estimatedCost;
  double get estimatedMargin => price == 0 ? 0 : estimatedProfit / price;

  ServiceCatalogItem copyWith({
    String? id,
    String? name,
    String? description,
    double? price,
    int? durationMinutes,
    String? category,
    List<ServiceMaterialPreset>? materials,
    String? notes,
  }) {
    return ServiceCatalogItem(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      price: price ?? this.price,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      category: category ?? this.category,
      materials: materials ?? this.materials,
      notes: notes ?? this.notes,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'description': description,
    'price': price,
    'duration_minutes': durationMinutes,
    'category': category,
    'materials_json': _encodeList(materials),
    'notes': notes,
  };

  factory ServiceCatalogItem.fromMap(Map<String, dynamic> map) =>
      ServiceCatalogItem(
        id: map['id'] as String,
        name: map['name'] as String,
        description: (map['description'] as String?) ?? '',
        price: _toDouble(map['price']),
        durationMinutes: _toInt(map['duration_minutes']),
        category: (map['category'] as String?) ?? 'Geral',
        materials: _decodeList(
          map['materials_json'] as String?,
        ).map(ServiceMaterialPreset.fromJson).toList(),
        notes: map['notes'] as String?,
      );
}

class WorkOrderService {
  WorkOrderService({
    required this.id,
    this.serviceId,
    required this.name,
    required this.description,
    required this.price,
    required this.costEstimate,
  });

  final String id;
  final String? serviceId;
  final String name;
  final String description;
  final double price;
  final double costEstimate;

  Map<String, dynamic> toJson() => {
    'id': id,
    'serviceId': serviceId,
    'name': name,
    'description': description,
    'price': price,
    'costEstimate': costEstimate,
  };

  factory WorkOrderService.fromJson(Map<String, dynamic> json) =>
      WorkOrderService(
        id: json['id'] as String,
        serviceId: json['serviceId'] as String?,
        name: (json['name'] as String?) ?? 'Serviço',
        description: (json['description'] as String?) ?? '',
        price: _toDouble(json['price']),
        costEstimate: _toDouble(json['costEstimate']),
      );
}

class WorkOrderMaterial {
  WorkOrderMaterial({
    required this.materialId,
    required this.materialName,
    required this.quantity,
    required this.unitCost,
  });

  final String materialId;
  final String materialName;
  final double quantity;
  final double unitCost;

  double get total => quantity * unitCost;

  Map<String, dynamic> toJson() => {
    'materialId': materialId,
    'materialName': materialName,
    'quantity': quantity,
    'unitCost': unitCost,
  };

  factory WorkOrderMaterial.fromJson(Map<String, dynamic> json) =>
      WorkOrderMaterial(
        materialId: json['materialId'] as String,
        materialName: (json['materialName'] as String?) ?? 'Material',
        quantity: _toDouble(json['quantity']),
        unitCost: _toDouble(json['unitCost']),
      );
}

class WorkOrder {
  WorkOrder({
    required this.id,
    required this.number,
    required this.prefix,
    required this.openedAt,
    this.expectedAt,
    this.completedAt,
    required this.status,
    this.customerId,
    required this.customerName,
    this.companyRequester,
    this.phone,
    this.whatsapp,
    this.serviceAddress,
    this.zipCode,
    this.mapLink,
    required this.problemDescription,
    required this.services,
    required this.materials,
    required this.laborValue,
    required this.discount,
    required this.surcharge,
    this.paymentMethod,
    required this.paymentStatus,
    this.internalNotes,
    this.customerNotes,
    this.signaturePath,
    required this.remoteSignatureStatus,
    this.signedDocumentPath,
    required this.warrantyDays,
    required this.quoteValidityDays,
    required this.partialPaid,
    required this.installments,
    required this.employeeCommission,
    required this.createdAt,
  });

  final String id;
  final int number;
  final String prefix;
  final DateTime openedAt;
  final DateTime? expectedAt;
  final DateTime? completedAt;
  final String status;
  final String? customerId;
  final String customerName;
  final String? companyRequester;
  final String? phone;
  final String? whatsapp;
  final String? serviceAddress;
  final String? zipCode;
  final String? mapLink;
  final String problemDescription;
  final List<WorkOrderService> services;
  final List<WorkOrderMaterial> materials;
  final double laborValue;
  final double discount;
  final double surcharge;
  final String? paymentMethod;
  final String paymentStatus;
  final String? internalNotes;
  final String? customerNotes;
  final String? signaturePath;
  final String remoteSignatureStatus;
  final String? signedDocumentPath;
  final int warrantyDays;
  final int quoteValidityDays;
  final double partialPaid;
  final int installments;
  final double employeeCommission;
  final DateTime createdAt;

  String get displayNumber => '$prefix${number.toString().padLeft(4, '0')}';
  double get servicesValue =>
      services.fold(0, (total, item) => total + item.price);
  double get materialsValue =>
      materials.fold(0, (total, item) => total + item.total);
  double get total =>
      servicesValue + laborValue + materialsValue - discount + surcharge;
  double get totalCost => materialsValue + employeeCommission;
  double get profit => total - totalCost;
  double get balanceDue => (total - partialPaid).clamp(0, double.infinity);
  bool get needsSignature =>
      remoteSignatureStatus == 'enviada' ||
      remoteSignatureStatus == 'nao enviada';

  WorkOrder copyWith({
    String? id,
    int? number,
    String? prefix,
    DateTime? openedAt,
    DateTime? expectedAt,
    DateTime? completedAt,
    String? status,
    String? customerId,
    String? customerName,
    String? companyRequester,
    String? phone,
    String? whatsapp,
    String? serviceAddress,
    String? zipCode,
    String? mapLink,
    String? problemDescription,
    List<WorkOrderService>? services,
    List<WorkOrderMaterial>? materials,
    double? laborValue,
    double? discount,
    double? surcharge,
    String? paymentMethod,
    String? paymentStatus,
    String? internalNotes,
    String? customerNotes,
    String? signaturePath,
    String? remoteSignatureStatus,
    String? signedDocumentPath,
    int? warrantyDays,
    int? quoteValidityDays,
    double? partialPaid,
    int? installments,
    double? employeeCommission,
    DateTime? createdAt,
  }) {
    return WorkOrder(
      id: id ?? this.id,
      number: number ?? this.number,
      prefix: prefix ?? this.prefix,
      openedAt: openedAt ?? this.openedAt,
      expectedAt: expectedAt ?? this.expectedAt,
      completedAt: completedAt ?? this.completedAt,
      status: status ?? this.status,
      customerId: customerId ?? this.customerId,
      customerName: customerName ?? this.customerName,
      companyRequester: companyRequester ?? this.companyRequester,
      phone: phone ?? this.phone,
      whatsapp: whatsapp ?? this.whatsapp,
      serviceAddress: serviceAddress ?? this.serviceAddress,
      zipCode: zipCode ?? this.zipCode,
      mapLink: mapLink ?? this.mapLink,
      problemDescription: problemDescription ?? this.problemDescription,
      services: services ?? this.services,
      materials: materials ?? this.materials,
      laborValue: laborValue ?? this.laborValue,
      discount: discount ?? this.discount,
      surcharge: surcharge ?? this.surcharge,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      internalNotes: internalNotes ?? this.internalNotes,
      customerNotes: customerNotes ?? this.customerNotes,
      signaturePath: signaturePath ?? this.signaturePath,
      remoteSignatureStatus:
          remoteSignatureStatus ?? this.remoteSignatureStatus,
      signedDocumentPath: signedDocumentPath ?? this.signedDocumentPath,
      warrantyDays: warrantyDays ?? this.warrantyDays,
      quoteValidityDays: quoteValidityDays ?? this.quoteValidityDays,
      partialPaid: partialPaid ?? this.partialPaid,
      installments: installments ?? this.installments,
      employeeCommission: employeeCommission ?? this.employeeCommission,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'number': number,
    'prefix': prefix,
    'opened_at': _dateToString(openedAt),
    'expected_at': _dateToString(expectedAt),
    'completed_at': _dateToString(completedAt),
    'status': status,
    'customer_id': customerId,
    'customer_name': customerName,
    'company_requester': companyRequester,
    'phone': phone,
    'whatsapp': whatsapp,
    'service_address': serviceAddress,
    'zip_code': zipCode,
    'map_link': mapLink,
    'problem_description': problemDescription,
    'services_json': _encodeList(services),
    'materials_json': _encodeList(materials),
    'labor_value': laborValue,
    'discount': discount,
    'surcharge': surcharge,
    'payment_method': paymentMethod,
    'payment_status': paymentStatus,
    'internal_notes': internalNotes,
    'customer_notes': customerNotes,
    'signature_path': signaturePath,
    'remote_signature_status': remoteSignatureStatus,
    'signed_document_path': signedDocumentPath,
    'warranty_days': warrantyDays,
    'quote_validity_days': quoteValidityDays,
    'partial_paid': partialPaid,
    'installments': installments,
    'employee_commission': employeeCommission,
    'created_at': _dateToString(createdAt),
  };

  factory WorkOrder.fromMap(Map<String, dynamic> map) => WorkOrder(
    id: map['id'] as String,
    number: _toInt(map['number']),
    prefix: (map['prefix'] as String?) ?? 'OS-',
    openedAt: _toDate(map['opened_at']) ?? DateTime.now(),
    expectedAt: _toDate(map['expected_at']),
    completedAt: _toDate(map['completed_at']),
    status: (map['status'] as String?) ?? 'orçamento',
    customerId: map['customer_id'] as String?,
    customerName: (map['customer_name'] as String?) ?? '',
    companyRequester: map['company_requester'] as String?,
    phone: map['phone'] as String?,
    whatsapp: map['whatsapp'] as String?,
    serviceAddress: map['service_address'] as String?,
    zipCode: map['zip_code'] as String?,
    mapLink: map['map_link'] as String?,
    problemDescription: (map['problem_description'] as String?) ?? '',
    services: _decodeList(
      map['services_json'] as String?,
    ).map(WorkOrderService.fromJson).toList(),
    materials: _decodeList(
      map['materials_json'] as String?,
    ).map(WorkOrderMaterial.fromJson).toList(),
    laborValue: _toDouble(map['labor_value']),
    discount: _toDouble(map['discount']),
    surcharge: _toDouble(map['surcharge']),
    paymentMethod: map['payment_method'] as String?,
    paymentStatus: (map['payment_status'] as String?) ?? 'pendente',
    internalNotes: map['internal_notes'] as String?,
    customerNotes: map['customer_notes'] as String?,
    signaturePath: map['signature_path'] as String?,
    remoteSignatureStatus:
        (map['remote_signature_status'] as String?) ?? 'nao enviada',
    signedDocumentPath: map['signed_document_path'] as String?,
    warrantyDays: _toInt(map['warranty_days']),
    quoteValidityDays: _toInt(map['quote_validity_days']),
    partialPaid: _toDouble(map['partial_paid']),
    installments: _toInt(map['installments']),
    employeeCommission: _toDouble(map['employee_commission']),
    createdAt: _toDate(map['created_at']) ?? DateTime.now(),
  );
}

class ScheduledVisit {
  ScheduledVisit({
    required this.id,
    required this.scheduledAt,
    required this.clientName,
    this.phone,
    this.whatsapp,
    this.address,
    this.zipCode,
    this.mapLink,
    required this.serviceType,
    required this.description,
    required this.status,
    this.notes,
    required this.attachmentPaths,
  });

  final String id;
  final DateTime scheduledAt;
  final String clientName;
  final String? phone;
  final String? whatsapp;
  final String? address;
  final String? zipCode;
  final String? mapLink;
  final String serviceType;
  final String description;
  final String status;
  final String? notes;
  final List<String> attachmentPaths;

  ScheduledVisit copyWith({
    String? id,
    DateTime? scheduledAt,
    String? clientName,
    String? phone,
    String? whatsapp,
    String? address,
    String? zipCode,
    String? mapLink,
    String? serviceType,
    String? description,
    String? status,
    String? notes,
    List<String>? attachmentPaths,
  }) {
    return ScheduledVisit(
      id: id ?? this.id,
      scheduledAt: scheduledAt ?? this.scheduledAt,
      clientName: clientName ?? this.clientName,
      phone: phone ?? this.phone,
      whatsapp: whatsapp ?? this.whatsapp,
      address: address ?? this.address,
      zipCode: zipCode ?? this.zipCode,
      mapLink: mapLink ?? this.mapLink,
      serviceType: serviceType ?? this.serviceType,
      description: description ?? this.description,
      status: status ?? this.status,
      notes: notes ?? this.notes,
      attachmentPaths: attachmentPaths ?? this.attachmentPaths,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'scheduled_at': _dateToString(scheduledAt),
    'client_name': clientName,
    'phone': phone,
    'whatsapp': whatsapp,
    'address': address,
    'zip_code': zipCode,
    'map_link': mapLink,
    'service_type': serviceType,
    'description': description,
    'status': status,
    'notes': notes,
    'attachments_json': jsonEncode(attachmentPaths),
  };

  factory ScheduledVisit.fromMap(Map<String, dynamic> map) => ScheduledVisit(
    id: map['id'] as String,
    scheduledAt: _toDate(map['scheduled_at']) ?? DateTime.now(),
    clientName: (map['client_name'] as String?) ?? '',
    phone: map['phone'] as String?,
    whatsapp: map['whatsapp'] as String?,
    address: map['address'] as String?,
    zipCode: map['zip_code'] as String?,
    mapLink: map['map_link'] as String?,
    serviceType: (map['service_type'] as String?) ?? '',
    description: (map['description'] as String?) ?? '',
    status: (map['status'] as String?) ?? 'agendada',
    notes: map['notes'] as String?,
    attachmentPaths:
        ((jsonDecode((map['attachments_json'] as String?) ?? '[]') as List?) ??
                [])
            .map((item) => item.toString())
            .toList(),
  );
}

class FinancialTransaction {
  FinancialTransaction({
    required this.id,
    required this.type,
    required this.description,
    required this.category,
    required this.amount,
    required this.date,
    this.dueDate,
    required this.status,
    required this.recurring,
    required this.frequency,
    this.notes,
    this.attachmentPath,
    this.workOrderId,
    this.materialId,
    required this.isFixed,
  });

  final String id;
  final String type;
  final String description;
  final String category;
  final double amount;
  final DateTime date;
  final DateTime? dueDate;
  final String status;
  final bool recurring;
  final String frequency;
  final String? notes;
  final String? attachmentPath;
  final String? workOrderId;
  final String? materialId;
  final bool isFixed;

  FinancialTransaction copyWith({
    String? id,
    String? type,
    String? description,
    String? category,
    double? amount,
    DateTime? date,
    DateTime? dueDate,
    String? status,
    bool? recurring,
    String? frequency,
    String? notes,
    String? attachmentPath,
    String? workOrderId,
    String? materialId,
    bool? isFixed,
  }) {
    return FinancialTransaction(
      id: id ?? this.id,
      type: type ?? this.type,
      description: description ?? this.description,
      category: category ?? this.category,
      amount: amount ?? this.amount,
      date: date ?? this.date,
      dueDate: dueDate ?? this.dueDate,
      status: status ?? this.status,
      recurring: recurring ?? this.recurring,
      frequency: frequency ?? this.frequency,
      notes: notes ?? this.notes,
      attachmentPath: attachmentPath ?? this.attachmentPath,
      workOrderId: workOrderId ?? this.workOrderId,
      materialId: materialId ?? this.materialId,
      isFixed: isFixed ?? this.isFixed,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'type': type,
    'description': description,
    'category': category,
    'amount': amount,
    'date': _dateToString(date),
    'due_date': _dateToString(dueDate),
    'status': status,
    'recurring': recurring ? 1 : 0,
    'frequency': frequency,
    'notes': notes,
    'attachment_path': attachmentPath,
    'work_order_id': workOrderId,
    'material_id': materialId,
    'is_fixed': isFixed ? 1 : 0,
  };

  factory FinancialTransaction.fromMap(Map<String, dynamic> map) =>
      FinancialTransaction(
        id: map['id'] as String,
        type: (map['type'] as String?) ?? 'despesa',
        description: (map['description'] as String?) ?? '',
        category: (map['category'] as String?) ?? 'Outros',
        amount: _toDouble(map['amount']),
        date: _toDate(map['date']) ?? DateTime.now(),
        dueDate: _toDate(map['due_date']),
        status: (map['status'] as String?) ?? 'pendente',
        recurring: _toBool(map['recurring']),
        frequency: (map['frequency'] as String?) ?? 'única',
        notes: map['notes'] as String?,
        attachmentPath: map['attachment_path'] as String?,
        workOrderId: map['work_order_id'] as String?,
        materialId: map['material_id'] as String?,
        isFixed: _toBool(map['is_fixed']),
      );
}

class Attachment {
  Attachment({
    required this.id,
    required this.parentType,
    required this.parentId,
    required this.fileName,
    required this.path,
    required this.mimeType,
    required this.createdAt,
  });

  final String id;
  final String parentType;
  final String parentId;
  final String fileName;
  final String path;
  final String mimeType;
  final DateTime createdAt;

  Map<String, dynamic> toMap() => {
    'id': id,
    'parent_type': parentType,
    'parent_id': parentId,
    'file_name': fileName,
    'path': path,
    'mime_type': mimeType,
    'created_at': _dateToString(createdAt),
  };

  factory Attachment.fromMap(Map<String, dynamic> map) => Attachment(
    id: map['id'] as String,
    parentType: map['parent_type'] as String,
    parentId: map['parent_id'] as String,
    fileName: (map['file_name'] as String?) ?? '',
    path: (map['path'] as String?) ?? '',
    mimeType: (map['mime_type'] as String?) ?? 'application/octet-stream',
    createdAt: _toDate(map['created_at']) ?? DateTime.now(),
  );
}

class CompanySettings {
  CompanySettings({
    required this.id,
    required this.name,
    this.document,
    this.phone,
    this.whatsapp,
    this.email,
    this.address,
    this.zipCode,
    this.mapLink,
    this.logoPath,
    this.legalNotes,
    required this.osPrefix,
    required this.nextOsNumber,
    required this.whatsappMessage,
    required this.isDarkMode,
    required this.currency,
    required this.useDefaultSignature,
    this.defaultSignaturePath,
    required this.plan,
    this.lastCloudBackupAt,
  });

  final String id;
  final String name;
  final String? document;
  final String? phone;
  final String? whatsapp;
  final String? email;
  final String? address;
  final String? zipCode;
  final String? mapLink;
  final String? logoPath;
  final String? legalNotes;
  final String osPrefix;
  final int nextOsNumber;
  final String whatsappMessage;
  final bool isDarkMode;
  final String currency;
  final bool useDefaultSignature;
  final String? defaultSignaturePath;
  final String plan;
  final DateTime? lastCloudBackupAt;

  CompanySettings copyWith({
    String? id,
    String? name,
    String? document,
    String? phone,
    String? whatsapp,
    String? email,
    String? address,
    String? zipCode,
    String? mapLink,
    String? logoPath,
    String? legalNotes,
    String? osPrefix,
    int? nextOsNumber,
    String? whatsappMessage,
    bool? isDarkMode,
    String? currency,
    bool? useDefaultSignature,
    String? defaultSignaturePath,
    String? plan,
    DateTime? lastCloudBackupAt,
  }) {
    return CompanySettings(
      id: id ?? this.id,
      name: name ?? this.name,
      document: document ?? this.document,
      phone: phone ?? this.phone,
      whatsapp: whatsapp ?? this.whatsapp,
      email: email ?? this.email,
      address: address ?? this.address,
      zipCode: zipCode ?? this.zipCode,
      mapLink: mapLink ?? this.mapLink,
      logoPath: logoPath ?? this.logoPath,
      legalNotes: legalNotes ?? this.legalNotes,
      osPrefix: osPrefix ?? this.osPrefix,
      nextOsNumber: nextOsNumber ?? this.nextOsNumber,
      whatsappMessage: whatsappMessage ?? this.whatsappMessage,
      isDarkMode: isDarkMode ?? this.isDarkMode,
      currency: currency ?? this.currency,
      useDefaultSignature: useDefaultSignature ?? this.useDefaultSignature,
      defaultSignaturePath: defaultSignaturePath ?? this.defaultSignaturePath,
      plan: plan ?? this.plan,
      lastCloudBackupAt: lastCloudBackupAt ?? this.lastCloudBackupAt,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'document': document,
    'phone': phone,
    'whatsapp': whatsapp,
    'email': email,
    'address': address,
    'zip_code': zipCode,
    'map_link': mapLink,
    'logo_path': logoPath,
    'legal_notes': legalNotes,
    'os_prefix': osPrefix,
    'next_os_number': nextOsNumber,
    'whatsapp_message': whatsappMessage,
    'is_dark_mode': isDarkMode ? 1 : 0,
    'currency': currency,
    'use_default_signature': useDefaultSignature ? 1 : 0,
    'default_signature_path': defaultSignaturePath,
    'plan': plan,
    'last_cloud_backup_at': _dateToString(lastCloudBackupAt),
  };

  factory CompanySettings.fromMap(Map<String, dynamic> map) => CompanySettings(
    id: (map['id'] as String?) ?? 'default',
    name: (map['name'] as String?) ?? AppConstants.appName,
    document: map['document'] as String?,
    phone: map['phone'] as String?,
    whatsapp: map['whatsapp'] as String?,
    email: map['email'] as String?,
    address: map['address'] as String?,
    zipCode: map['zip_code'] as String?,
    mapLink: map['map_link'] as String?,
    logoPath: map['logo_path'] as String?,
    legalNotes: map['legal_notes'] as String?,
    osPrefix: (map['os_prefix'] as String?) ?? 'OS-',
    nextOsNumber: _toInt(map['next_os_number']) == 0
        ? 1
        : _toInt(map['next_os_number']),
    whatsappMessage:
        (map['whatsapp_message'] as String?) ??
        AppConstants.defaultWhatsappMessage,
    isDarkMode: _toBool(map['is_dark_mode']),
    currency: (map['currency'] as String?) ?? 'BRL',
    useDefaultSignature: _toBool(map['use_default_signature']),
    defaultSignaturePath: map['default_signature_path'] as String?,
    plan: (map['plan'] as String?) ?? 'free',
    lastCloudBackupAt: _toDate(map['last_cloud_backup_at']),
  );
}

class DashboardStats {
  DashboardStats({
    required this.revenue,
    required this.materialCost,
    required this.fixedExpenses,
    required this.variableExpenses,
    required this.estimatedProfit,
    required this.openOrders,
    required this.pendingQuotes,
    required this.completedOrders,
    required this.todayVisits,
    required this.upcomingBills,
    required this.lowStockCount,
    required this.pendingPayments,
    required this.pendingSignatures,
    required this.monthlyRevenue,
    required this.monthlyExpenses,
  });

  final double revenue;
  final double materialCost;
  final double fixedExpenses;
  final double variableExpenses;
  final double estimatedProfit;
  final int openOrders;
  final int pendingQuotes;
  final int completedOrders;
  final int todayVisits;
  final int upcomingBills;
  final int lowStockCount;
  final int pendingPayments;
  final int pendingSignatures;
  final Map<int, double> monthlyRevenue;
  final Map<int, double> monthlyExpenses;
}
