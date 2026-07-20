import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../models/app_models.dart';
import '../utils/app_constants.dart';

class AppRepository {
  AppRepository(this._database);

  final AppDatabase _database;
  final _uuid = const Uuid();

  Future<Database> get db => _database.database;

  Future<void> initialize() async {
    await _database.database;
    await getSettings();
  }

  String newId() => _uuid.v4();

  Future<CompanySettings> getSettings() async {
    final database = await db;
    final rows = await database.query(
      'company_settings',
      where: 'id = ?',
      whereArgs: ['default'],
      limit: 1,
    );
    if (rows.isNotEmpty) {
      final settings = CompanySettings.fromMap(rows.first);
      if (settings.name == AppConstants.legacyAppName) {
        final updated = settings.copyWith(
          name: AppConstants.appName,
          whatsappMessage: AppConstants.defaultWhatsappMessage,
        );
        await saveSettings(updated);
        return updated;
      }
      return settings;
    }
    final settings = CompanySettings(
      id: 'default',
      name: AppConstants.appName,
      document: '',
      phone: '',
      whatsapp: '',
      email: '',
      address: '',
      legalNotes: AppConstants.defaultLegalNotes,
      osPrefix: 'OS-',
      nextOsNumber: 1,
      whatsappMessage: AppConstants.defaultWhatsappMessage,
      isDarkMode: false,
      currency: 'BRL',
      useDefaultSignature: false,
      plan: 'free',
    );
    await saveSettings(settings);
    return settings;
  }

  Future<void> saveSettings(CompanySettings settings) async {
    final database = await db;
    await database.insert(
      'company_settings',
      settings.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> getNextWorkOrderNumber() async {
    final settings = await getSettings();
    return settings.nextOsNumber;
  }

  Future<List<Contact>> getContacts({String? query, String? type}) async {
    final database = await db;
    final filters = <String>[];
    final args = <Object?>[];
    if (query != null && query.trim().isNotEmpty) {
      final like = '%${query.trim()}%';
      filters.add(
        '(name LIKE ? OR phone LIKE ? OR whatsapp LIKE ? OR document LIKE ? OR company LIKE ?)',
      );
      args.addAll([like, like, like, like, like]);
    }
    if (type != null && type.isNotEmpty) {
      filters.add('(type = ? OR type = ?)');
      args.addAll([type, 'ambos']);
    }
    final rows = await database.query(
      'contacts',
      where: filters.isEmpty ? null : filters.join(' AND '),
      whereArgs: args,
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map(Contact.fromMap).toList();
  }

  Future<Contact?> getContact(String id) async {
    final database = await db;
    final rows = await database.query(
      'contacts',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : Contact.fromMap(rows.first);
  }

  Future<void> saveContact(Contact contact) async {
    final database = await db;
    await database.insert(
      'contacts',
      contact.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteContact(String id) async {
    final database = await db;
    await database.delete('contacts', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<MaterialItem>> getMaterials({String? query}) async {
    final database = await db;
    String? where;
    List<Object?>? args;
    if (query != null && query.trim().isNotEmpty) {
      final like = '%${query.trim()}%';
      where =
          '(name LIKE ? OR category LIKE ? OR purchase_link LIKE ? OR supplier_id IN (SELECT id FROM contacts WHERE name LIKE ?))';
      args = [like, like, like, like];
    }
    final rows = await database.query(
      'materials',
      where: where,
      whereArgs: args,
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map(MaterialItem.fromMap).toList();
  }

  Future<MaterialItem?> getMaterial(String id) async {
    final database = await db;
    final rows = await database.query(
      'materials',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : MaterialItem.fromMap(rows.first);
  }

  Future<void> saveMaterial(MaterialItem material) async {
    final database = await db;
    await database.insert(
      'materials',
      material.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteMaterial(String id) async {
    final database = await db;
    await database.delete('materials', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> restockMaterial({
    required MaterialItem material,
    required double quantity,
    required double unitCost,
    required String note,
  }) async {
    final database = await db;
    await database.transaction((txn) async {
      final updated = material.copyWith(
        quantity: material.quantity + quantity,
        unitCost: unitCost > 0 ? unitCost : material.unitCost,
        lastPurchaseAt: DateTime.now(),
      );
      await txn.insert(
        'materials',
        updated.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      final transactionId = _uuid.v4();
      await txn.insert(
        'financial_transactions',
        FinancialTransaction(
          id: transactionId,
          type: 'despesa',
          description: 'Reposição de ${material.name}',
          category: 'Compra de materiais',
          amount: quantity * (unitCost > 0 ? unitCost : material.unitCost),
          date: DateTime.now(),
          status: 'paga',
          recurring: false,
          frequency: 'única',
          notes: note,
          materialId: material.id,
          isFixed: false,
        ).toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      await txn.insert(
        'stock_movements',
        StockMovement(
          id: _uuid.v4(),
          materialId: material.id,
          type: 'entrada',
          quantity: quantity,
          unitCost: unitCost > 0 ? unitCost : material.unitCost,
          note: note.isEmpty ? 'Reposição de estoque' : note,
          createdAt: DateTime.now(),
          transactionId: transactionId,
        ).toMap(),
      );
    });
  }

  Future<List<StockMovement>> getStockMovements(String materialId) async {
    final database = await db;
    final rows = await database.query(
      'stock_movements',
      where: 'material_id = ?',
      whereArgs: [materialId],
      orderBy: 'created_at DESC',
    );
    return rows.map(StockMovement.fromMap).toList();
  }

  Future<List<ServiceCatalogItem>> getServices({String? query}) async {
    final database = await db;
    String? where;
    List<Object?>? args;
    if (query != null && query.trim().isNotEmpty) {
      final like = '%${query.trim()}%';
      where = '(name LIKE ? OR category LIKE ? OR description LIKE ?)';
      args = [like, like, like];
    }
    final rows = await database.query(
      'services',
      where: where,
      whereArgs: args,
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map(ServiceCatalogItem.fromMap).toList();
  }

  Future<ServiceCatalogItem?> getService(String id) async {
    final database = await db;
    final rows = await database.query(
      'services',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : ServiceCatalogItem.fromMap(rows.first);
  }

  Future<void> saveService(ServiceCatalogItem service) async {
    final database = await db;
    await database.insert(
      'services',
      service.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteService(String id) async {
    final database = await db;
    await database.delete('services', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<WorkOrder>> getWorkOrders({String? query, String? status}) async {
    final database = await db;
    final filters = <String>[];
    final args = <Object?>[];
    if (query != null && query.trim().isNotEmpty) {
      final like = '%${query.trim()}%';
      final number = int.tryParse(query.trim());
      filters.add(
        '(customer_name LIKE ? OR company_requester LIKE ? OR phone LIKE ? OR whatsapp LIKE ? OR service_address LIKE ? OR problem_description LIKE ? OR services_json LIKE ? OR materials_json LIKE ? OR payment_method LIKE ? OR number = ?)',
      );
      args.addAll([
        like,
        like,
        like,
        like,
        like,
        like,
        like,
        like,
        like,
        number ?? -1,
      ]);
    }
    if (status != null && status.isNotEmpty) {
      if (status == 'ativas') {
        filters.add(
          "status NOT IN ('orçamento', 'aguardando aprovação', 'recusado', 'vencido', 'concluído', 'pago', 'cancelado')",
        );
      } else if (status == 'orçamentos pendentes') {
        filters.add("status IN ('orçamento', 'aguardando aprovação')");
      } else {
        filters.add('status = ?');
        args.add(status);
      }
    }
    final rows = await database.query(
      'work_orders',
      where: filters.isEmpty ? null : filters.join(' AND '),
      whereArgs: args,
      orderBy: 'number DESC',
    );
    return rows.map(WorkOrder.fromMap).toList();
  }

  Future<WorkOrder?> getWorkOrder(String id) async {
    final database = await db;
    final rows = await database.query(
      'work_orders',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : WorkOrder.fromMap(rows.first);
  }

  Future<void> saveWorkOrder(WorkOrder order) async {
    final database = await db;
    await database.transaction((txn) async {
      await txn.insert(
        'work_orders',
        order.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      final settingsRow = await txn.query(
        'company_settings',
        where: 'id = ?',
        whereArgs: ['default'],
        limit: 1,
      );
      if (settingsRow.isNotEmpty) {
        final settings = CompanySettings.fromMap(settingsRow.first);
        if (order.number >= settings.nextOsNumber) {
          await txn.insert(
            'company_settings',
            settings.copyWith(nextOsNumber: order.number + 1).toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
      await _upsertOrderRevenue(txn, order);
    });
  }

  Future<List<StockShortage>> getStockShortages(WorkOrder order) async {
    final shortages = <StockShortage>[];
    for (final item in order.materials) {
      final material = await getMaterial(item.materialId);
      if (material == null || !material.isStockControlled) continue;
      if (item.quantity > material.quantity) {
        shortages.add(
          StockShortage(material: material, requestedQuantity: item.quantity),
        );
      }
    }
    return shortages;
  }

  Future<void> completeWorkOrder(
    WorkOrder order, {
    bool allowInsufficientStock = false,
  }) async {
    if (!allowInsufficientStock) {
      final shortages = await getStockShortages(order);
      if (shortages.isNotEmpty) {
        throw StateError('Estoque insuficiente para concluir a OS.');
      }
    }
    final database = await db;
    await database.transaction((txn) async {
      final existingMovements =
          Sqflite.firstIntValue(
            await txn.rawQuery(
              'SELECT COUNT(*) FROM stock_movements WHERE work_order_id = ? AND type = ?',
              [order.id, 'saída'],
            ),
          ) ??
          0;

      if (existingMovements == 0) {
        for (final item in order.materials) {
          final rows = await txn.query(
            'materials',
            where: 'id = ?',
            whereArgs: [item.materialId],
            limit: 1,
          );
          if (rows.isEmpty) continue;
          final material = MaterialItem.fromMap(rows.first);
          await txn.update(
            'materials',
            material
                .copyWith(
                  quantity: (material.quantity - item.quantity)
                      .clamp(0, double.infinity)
                      .toDouble(),
                )
                .toMap(),
            where: 'id = ?',
            whereArgs: [material.id],
          );
          await txn.insert(
            'stock_movements',
            StockMovement(
              id: _uuid.v4(),
              materialId: item.materialId,
              type: 'saída',
              quantity: item.quantity,
              unitCost: item.unitCost,
              note: 'Baixa automática da ${order.displayNumber}',
              createdAt: DateTime.now(),
              workOrderId: order.id,
            ).toMap(),
          );
        }
      }

      final completedOrder = order.copyWith(
        status: order.paymentStatus == 'pago' ? 'pago' : 'concluído',
        completedAt: order.completedAt ?? DateTime.now(),
      );
      await txn.insert(
        'work_orders',
        completedOrder.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await _upsertOrderRevenue(txn, completedOrder, force: true);
    });
  }

  Future<void> deleteWorkOrder(String id) async {
    final database = await db;
    await database.delete('work_orders', where: 'id = ?', whereArgs: [id]);
    await database.delete(
      'financial_transactions',
      where: 'work_order_id = ?',
      whereArgs: [id],
    );
  }

  Future<void> _upsertOrderRevenue(
    Transaction txn,
    WorkOrder order, {
    bool force = false,
  }) async {
    final shouldRegister =
        force ||
        order.status == 'concluído' ||
        order.status == 'pago' ||
        order.paymentStatus == 'pago' ||
        order.paymentStatus == 'parcial';
    if (!shouldRegister || order.status == 'cancelado') return;

    final amount = order.paymentStatus == 'parcial' && order.partialPaid > 0
        ? order.partialPaid
        : order.total;
    await txn.insert(
      'financial_transactions',
      FinancialTransaction(
        id: 'receita_${order.id}',
        type: 'receita',
        description:
            'Receita da ${order.displayNumber} - ${order.customerName}',
        category: order.paymentStatus == 'parcial'
            ? 'Pagamento parcial'
            : 'Ordem de serviço',
        amount: amount,
        date: order.completedAt ?? DateTime.now(),
        status: order.paymentStatus == 'pago' ? 'paga' : order.paymentStatus,
        recurring: false,
        frequency: 'única',
        notes: order.paymentStatus == 'parcial'
            ? 'Saldo: ${order.balanceDue}'
            : '',
        workOrderId: order.id,
        isFixed: false,
      ).toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<ScheduledVisit>> getVisits({DateTime? day, String? query}) async {
    final database = await db;
    final rows = await database.query(
      'scheduled_visits',
      orderBy: 'scheduled_at ASC',
    );
    var visits = rows.map(ScheduledVisit.fromMap).toList();
    if (day != null) {
      visits = visits
          .where(
            (visit) =>
                visit.scheduledAt.year == day.year &&
                visit.scheduledAt.month == day.month &&
                visit.scheduledAt.day == day.day,
          )
          .toList();
    }
    if (query != null && query.trim().isNotEmpty) {
      final text = query.toLowerCase();
      visits = visits
          .where(
            (visit) =>
                visit.clientName.toLowerCase().contains(text) ||
                visit.address?.toLowerCase().contains(text) == true ||
                visit.serviceType.toLowerCase().contains(text) ||
                visit.status.toLowerCase().contains(text),
          )
          .toList();
    }
    return visits;
  }

  Future<void> saveVisit(ScheduledVisit visit) async {
    final database = await db;
    await database.insert(
      'scheduled_visits',
      visit.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteVisit(String id) async {
    final database = await db;
    await database.delete('scheduled_visits', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<FinancialTransaction>> getTransactions({
    DateTime? start,
    DateTime? end,
    String? type,
  }) async {
    final database = await db;
    final rows = await database.query(
      'financial_transactions',
      orderBy: 'date DESC',
    );
    var transactions = rows.map(FinancialTransaction.fromMap).toList();
    if (start != null) {
      transactions = transactions
          .where((item) => !item.date.isBefore(_onlyDate(start)))
          .toList();
    }
    if (end != null) {
      final limit = DateTime(end.year, end.month, end.day, 23, 59, 59);
      transactions = transactions
          .where((item) => !item.date.isAfter(limit))
          .toList();
    }
    if (type != null && type.isNotEmpty) {
      transactions = transactions.where((item) => item.type == type).toList();
    }
    return transactions;
  }

  Future<void> saveTransaction(FinancialTransaction transaction) async {
    final database = await db;
    await database.insert(
      'financial_transactions',
      transaction.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteTransaction(String id) async {
    final database = await db;
    await database.delete(
      'financial_transactions',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<Attachment>> getAttachments(
    String parentType,
    String parentId,
  ) async {
    final database = await db;
    final rows = await database.query(
      'attachments',
      where: 'parent_type = ? AND parent_id = ?',
      whereArgs: [parentType, parentId],
      orderBy: 'created_at DESC',
    );
    return rows.map(Attachment.fromMap).toList();
  }

  Future<void> saveAttachment(Attachment attachment) async {
    final database = await db;
    await database.insert(
      'attachments',
      attachment.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteAttachment(String id) async {
    final database = await db;
    await database.delete('attachments', where: 'id = ?', whereArgs: [id]);
  }

  Future<DashboardStats> getDashboardStats(DateTime reference) async {
    final start = DateTime(reference.year, reference.month);
    final end = DateTime(reference.year, reference.month + 1, 0, 23, 59, 59);
    final today = _onlyDate(reference);
    final inSevenDays = today.add(const Duration(days: 7));
    final orders = await getWorkOrders();
    final visits = await getVisits();
    final materials = await getMaterials();
    final transactions = await getTransactions(start: start, end: end);
    final allTransactions = await getTransactions();

    final revenue = transactions
        .where((item) => item.type == 'receita')
        .fold(0.0, (sum, item) => sum + item.amount);
    final materialCost = transactions
        .where(
          (item) =>
              item.type == 'despesa' &&
              item.category.toLowerCase().contains('material'),
        )
        .fold(0.0, (sum, item) => sum + item.amount);
    final fixedExpenses = transactions
        .where((item) => item.type == 'despesa' && item.isFixed)
        .fold(0.0, (sum, item) => sum + item.amount);
    final variableExpenses = transactions
        .where((item) => item.type == 'despesa' && !item.isFixed)
        .fold(0.0, (sum, item) => sum + item.amount);

    final monthlyRevenue = <int, double>{};
    final monthlyExpenses = <int, double>{};
    for (var month = 1; month <= 12; month++) {
      monthlyRevenue[month] = 0;
      monthlyExpenses[month] = 0;
    }
    for (final item in allTransactions.where(
      (entry) => entry.date.year == reference.year,
    )) {
      final target = item.type == 'receita' ? monthlyRevenue : monthlyExpenses;
      target[item.date.month] = (target[item.date.month] ?? 0) + item.amount;
    }

    const quoteStatuses = {'orçamento', 'aguardando aprovação'};
    const closedStatuses = {
      'recusado',
      'vencido',
      'concluído',
      'cancelado',
      'pago',
    };
    final pendingQuotes = orders
        .where((order) => quoteStatuses.contains(order.status))
        .length;
    final openOrders = orders
        .where(
          (order) =>
              !quoteStatuses.contains(order.status) &&
              !closedStatuses.contains(order.status),
        )
        .length;
    final completedOrders = orders
        .where(
          (order) =>
              _between(order.completedAt ?? order.openedAt, start, end) &&
              (order.status == 'concluído' || order.status == 'pago'),
        )
        .length;
    final todayVisits = visits
        .where((visit) => _onlyDate(visit.scheduledAt) == today)
        .length;
    final upcomingBills = allTransactions
        .where(
          (item) =>
              item.type == 'despesa' &&
              item.status != 'paga' &&
              item.dueDate != null &&
              !item.dueDate!.isBefore(today) &&
              !item.dueDate!.isAfter(inSevenDays),
        )
        .length;
    final pendingPayments = orders
        .where(
          (order) =>
              order.paymentStatus != 'pago' &&
              !quoteStatuses.contains(order.status) &&
              !closedStatuses.contains(order.status),
        )
        .length;
    final pendingSignatures = orders
        .where(
          (order) =>
              !{'cancelado', 'recusado', 'vencido'}.contains(order.status) &&
              (order.signaturePath ?? '').isEmpty &&
              (order.signedDocumentPath ?? '').isEmpty,
        )
        .length;

    final otherVariableExpenses = (variableExpenses - materialCost)
        .clamp(0, double.infinity)
        .toDouble();

    return DashboardStats(
      revenue: revenue,
      materialCost: materialCost,
      fixedExpenses: fixedExpenses,
      variableExpenses: variableExpenses,
      estimatedProfit:
          revenue - materialCost - fixedExpenses - otherVariableExpenses,
      openOrders: openOrders,
      pendingQuotes: pendingQuotes,
      completedOrders: completedOrders,
      todayVisits: todayVisits,
      upcomingBills: upcomingBills,
      lowStockCount: materials.where((item) => item.isLowStock).length,
      pendingPayments: pendingPayments,
      pendingSignatures: pendingSignatures,
      monthlyRevenue: monthlyRevenue,
      monthlyExpenses: monthlyExpenses,
    );
  }

  Future<Map<String, int>> countOrdersByStatus() async {
    final orders = await getWorkOrders();
    final result = <String, int>{};
    for (final order in orders) {
      result[order.status] = (result[order.status] ?? 0) + 1;
    }
    return result;
  }

  Future<Map<String, double>> expensesByCategory({
    DateTime? start,
    DateTime? end,
  }) async {
    final transactions = await getTransactions(
      start: start,
      end: end,
      type: 'despesa',
    );
    final result = <String, double>{};
    for (final item in transactions) {
      result[item.category] = (result[item.category] ?? 0) + item.amount;
    }
    return result;
  }

  Future<Map<String, double>> revenueByCustomer() async {
    final orders = await getWorkOrders();
    final result = <String, double>{};
    for (final order in orders.where(
      (item) => item.status == 'concluído' || item.status == 'pago',
    )) {
      result[order.customerName] =
          (result[order.customerName] ?? 0) + order.total;
    }
    return result;
  }

  Future<Map<String, double>> materialsUsage() async {
    final orders = await getWorkOrders();
    final result = <String, double>{};
    for (final order in orders) {
      for (final material in order.materials) {
        result[material.materialName] =
            (result[material.materialName] ?? 0) + material.quantity;
      }
    }
    return result;
  }

  Future<Map<String, double>> serviceRevenue() async {
    final orders = await getWorkOrders();
    final result = <String, double>{};
    for (final order in orders) {
      for (final service in order.services) {
        result[service.name] = (result[service.name] ?? 0) + service.price;
      }
    }
    return result;
  }

  Future<Map<String, List<Map<String, Object?>>>> exportData() async {
    final database = await db;
    final data = <String, List<Map<String, Object?>>>{};
    for (final table in AppDatabase.instance.exportTables) {
      data[table] = await database.query(table);
    }
    return data;
  }

  Future<void> importData(Map<String, dynamic> data) async {
    final database = await db;
    await database.transaction((txn) async {
      for (final table in AppDatabase.instance.exportTables) {
        await txn.delete(table);
      }
      for (final table in AppDatabase.instance.exportTables) {
        final rows = data[table];
        if (rows is! List) continue;
        for (final row in rows) {
          if (row is Map) {
            await txn.insert(
              table,
              Map<String, Object?>.from(row),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }
      }
    });
  }

  DateTime _onlyDate(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  bool _between(DateTime value, DateTime start, DateTime end) =>
      !value.isBefore(start) && !value.isAfter(end);
}
