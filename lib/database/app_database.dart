import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class AppDatabase {
  AppDatabase._();

  static final AppDatabase instance = AppDatabase._();

  static const _databaseName = 'servicopro_os.db';
  static const _databaseVersion = 3;

  Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    final dbPath = await getDatabasesPath();
    final path = p.join(dbPath, _databaseName);
    _database = await openDatabase(
      path,
      version: _databaseVersion,
      onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: _createDatabase,
      onUpgrade: _upgradeDatabase,
      onOpen: _ensureSchema,
    );
    return _database!;
  }

  Future<void> _createDatabase(Database db, int version) async {
    await db.execute('''
      CREATE TABLE contacts (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        document TEXT,
        phone TEXT,
        whatsapp TEXT,
        email TEXT,
        address TEXT,
        zip_code TEXT,
        map_link TEXT,
        notes TEXT,
        type TEXT NOT NULL,
        company TEXT,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE materials (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        category TEXT NOT NULL,
        unit TEXT NOT NULL,
        quantity REAL NOT NULL,
        minimum_quantity REAL NOT NULL,
        unit_cost REAL NOT NULL,
        supplier_id TEXT,
        purchase_link TEXT,
        notes TEXT,
        last_purchase_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE stock_movements (
        id TEXT PRIMARY KEY,
        material_id TEXT NOT NULL,
        type TEXT NOT NULL,
        quantity REAL NOT NULL,
        unit_cost REAL NOT NULL,
        note TEXT NOT NULL,
        created_at TEXT NOT NULL,
        work_order_id TEXT,
        transaction_id TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE services (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        description TEXT NOT NULL,
        price REAL NOT NULL,
        duration_minutes INTEGER NOT NULL,
        category TEXT NOT NULL,
        materials_json TEXT NOT NULL,
        notes TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE work_orders (
        id TEXT PRIMARY KEY,
        number INTEGER NOT NULL,
        prefix TEXT NOT NULL,
        opened_at TEXT NOT NULL,
        expected_at TEXT,
        completed_at TEXT,
        status TEXT NOT NULL,
        customer_id TEXT,
        customer_name TEXT NOT NULL,
        company_requester TEXT,
        phone TEXT,
        whatsapp TEXT,
        service_address TEXT,
        zip_code TEXT,
        map_link TEXT,
        problem_description TEXT NOT NULL,
        services_json TEXT NOT NULL,
        materials_json TEXT NOT NULL,
        labor_value REAL NOT NULL,
        discount REAL NOT NULL,
        surcharge REAL NOT NULL,
        payment_method TEXT,
        payment_status TEXT NOT NULL,
        internal_notes TEXT,
        customer_notes TEXT,
        signature_path TEXT,
        remote_signature_status TEXT NOT NULL,
        signed_document_path TEXT,
        warranty_days INTEGER NOT NULL,
        quote_validity_days INTEGER NOT NULL,
        partial_paid REAL NOT NULL,
        installments INTEGER NOT NULL,
        employee_commission REAL NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE scheduled_visits (
        id TEXT PRIMARY KEY,
        scheduled_at TEXT NOT NULL,
        client_name TEXT NOT NULL,
        phone TEXT,
        whatsapp TEXT,
        address TEXT,
        zip_code TEXT,
        map_link TEXT,
        service_type TEXT NOT NULL,
        description TEXT NOT NULL,
        status TEXT NOT NULL,
        notes TEXT,
        attachments_json TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE financial_transactions (
        id TEXT PRIMARY KEY,
        type TEXT NOT NULL,
        description TEXT NOT NULL,
        category TEXT NOT NULL,
        amount REAL NOT NULL,
        date TEXT NOT NULL,
        due_date TEXT,
        status TEXT NOT NULL,
        recurring INTEGER NOT NULL,
        frequency TEXT NOT NULL,
        notes TEXT,
        attachment_path TEXT,
        work_order_id TEXT,
        material_id TEXT,
        is_fixed INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE attachments (
        id TEXT PRIMARY KEY,
        parent_type TEXT NOT NULL,
        parent_id TEXT NOT NULL,
        file_name TEXT NOT NULL,
        path TEXT NOT NULL,
        mime_type TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE company_settings (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        document TEXT,
        phone TEXT,
        whatsapp TEXT,
        email TEXT,
        address TEXT,
        zip_code TEXT,
        map_link TEXT,
        logo_path TEXT,
        legal_notes TEXT,
        os_prefix TEXT NOT NULL,
        next_os_number INTEGER NOT NULL,
        whatsapp_message TEXT NOT NULL,
        is_dark_mode INTEGER NOT NULL,
        currency TEXT NOT NULL,
        use_default_signature INTEGER NOT NULL,
        default_signature_path TEXT,
        plan TEXT NOT NULL DEFAULT 'free',
        last_cloud_backup_at TEXT
      )
    ''');

    await db.execute(
      'CREATE INDEX idx_contacts_search ON contacts(name, phone, whatsapp, document, company)',
    );
    await db.execute(
      'CREATE INDEX idx_work_orders_number ON work_orders(number, customer_name, status)',
    );
    await db.execute(
      'CREATE INDEX idx_financial_date ON financial_transactions(date, status)',
    );
  }

  Future<void> _upgradeDatabase(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await _ensureSchema(db);
    }
    if (oldVersion < 3) {
      await _ensureSchema(db);
    }
  }

  Future<void> _ensureSchema(Database db) async {
    await _addColumnIfMissing(db, 'contacts', 'zip_code', 'TEXT');
    await _addColumnIfMissing(db, 'work_orders', 'zip_code', 'TEXT');
    await _addColumnIfMissing(db, 'scheduled_visits', 'zip_code', 'TEXT');
    await _addColumnIfMissing(db, 'company_settings', 'zip_code', 'TEXT');
    await _addColumnIfMissing(db, 'company_settings', 'map_link', 'TEXT');
    await _addColumnIfMissing(
      db,
      'company_settings',
      'plan',
      "TEXT NOT NULL DEFAULT 'free'",
    );
    await _addColumnIfMissing(
      db,
      'company_settings',
      'last_cloud_backup_at',
      'TEXT',
    );
  }

  Future<void> _addColumnIfMissing(
    Database db,
    String table,
    String column,
    String definition,
  ) async {
    final rows = await db.rawQuery('PRAGMA table_info($table)');
    final exists = rows.any((row) => row['name'] == column);
    if (!exists) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
    }
  }

  List<String> get exportTables => const [
    'contacts',
    'materials',
    'stock_movements',
    'services',
    'work_orders',
    'scheduled_visits',
    'financial_transactions',
    'attachments',
    'company_settings',
  ];
}
