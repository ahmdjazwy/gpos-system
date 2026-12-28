import 'dart:async';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'audit.dart';
import 'build_config.dart';
import 'pin.dart';

/// قاعدة البيانات المحلية الوحيدة في التطبيق (SQLite).
///
/// كل التغييرات المالية تمر عبر [write]، وهي معاملة واحدة (transaction) تكتب
/// التغيير وسطر سجل التدقيق معاً: إما أن ينجح الاثنان أو يفشل الاثنان.
class AppDatabase {
  AppDatabase._() : _fileName = 'gpos.db';

  /// نسخة ثانية بقاعدة بيانات منفصلة (للاختبار أو لجهاز ثاني على نفس التليفون).
  AppDatabase.named(String fileName) : _fileName = fileName;

  static final AppDatabase instance = AppDatabase._();

  static const int schemaVersion = 19;

  /// اسم ملف قاعدة البيانات لهذه النسخة.
  final String _fileName;

  /// معرّف هذا الجهاز (يُزرع أول مرة ويُستخدم في المزامنة).
  String deviceId = '';

  Database? _db;

  /// آخر صف في سجل التدقيق (يُحمَّل مرة واحدة ويُحدَّث مع كل كتابة).
  int _headSeq = 0;
  String _headHash = '';

  Future<Database> get db async {
    if (_db != null) return _db!;
    final path = p.join(await getDatabasesPath(), _fileName);
    _db = await openDatabase(
      path,
      version: schemaVersion,
      onCreate: _createSchema,
      onUpgrade: _upgradeSchema,
      onConfigure: (database) => database.execute('PRAGMA foreign_keys = ON'),
    );
    await _loadAuditHead();
    await _seedIfEmpty();
    await _ensureDeviceId();
    return _db!;
  }

  /// رقم سطر سجل التدقيق الأخير (للعرض والفحص).
  int get auditHeadSeq => _headSeq;

  // ---------------------------------------------------------------- المخطط

  Future<void> _createSchema(Database database, int version) async {
    final batch = database.batch();

    batch.execute('''
      CREATE TABLE settings(
        k TEXT PRIMARY KEY,
        v TEXT NOT NULL
      )''');

    batch.execute('''
      CREATE TABLE users(
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        role TEXT NOT NULL,
        pin TEXT NOT NULL,
        active INTEGER NOT NULL DEFAULT 1
      )''');

    batch.execute('''
      CREATE TABLE products(
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        price INTEGER NOT NULL,
        cost INTEGER NOT NULL DEFAULT 0,
        stock REAL NOT NULL DEFAULT 0,
        min_stock REAL NOT NULL DEFAULT 0,
        cat TEXT NOT NULL DEFAULT 'عام',
        track INTEGER NOT NULL DEFAULT 0,
        active INTEGER NOT NULL DEFAULT 1,
        barcode TEXT,
        image TEXT,
        off INTEGER NOT NULL DEFAULT 0,
        unit TEXT NOT NULL DEFAULT 'قطعة',
        by_weight INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL DEFAULT 0,
        expiry_date INTEGER,
        updated_at INTEGER NOT NULL DEFAULT 0,
        device_id TEXT,
        oversell INTEGER NOT NULL DEFAULT 0,
        is_fav INTEGER NOT NULL DEFAULT 0
      )''');

    // كل تعديل على صنف يختم وقت التعديل ومعرّف الجهاز (للمزامنة بين جهازين).
    batch.execute('''
      CREATE TRIGGER IF NOT EXISTS products_touch_insert AFTER INSERT ON products
      WHEN NEW.updated_at = 0
      BEGIN
        UPDATE products SET
          updated_at = CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER),
          device_id = COALESCE((SELECT v FROM settings WHERE k = 'device_id'), '')
        WHERE id = NEW.id;
      END''');

    batch.execute('''
      CREATE TRIGGER IF NOT EXISTS products_touch_update AFTER UPDATE ON products
      WHEN NEW.updated_at = OLD.updated_at
      BEGIN
        UPDATE products SET
          updated_at = CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER),
          device_id = COALESCE((SELECT v FROM settings WHERE k = 'device_id'), '')
        WHERE id = NEW.id;
      END''');

    // حضور وانصراف الموظفين.
    batch.execute('''
      CREATE TABLE attendance(
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        user_name TEXT NOT NULL,
        in_ts INTEGER NOT NULL,
        out_ts INTEGER,
        note TEXT
      )''');

    // تعارضات المزامنة: صنف اتعدّل في الجهازين قبل ما يتزامنوا.
    batch.execute('''
      CREATE TABLE sync_conflicts(
        id TEXT PRIMARY KEY,
        ts INTEGER NOT NULL,
        product_id TEXT NOT NULL,
        name TEXT,
        local_qty REAL,
        remote_qty REAL,
        local_at INTEGER,
        remote_at INTEGER,
        winner TEXT,
        peer TEXT,
        seen INTEGER NOT NULL DEFAULT 0
      )''');

    batch.execute('''
      CREATE TABLE sales(
        id TEXT PRIMARY KEY,
        no INTEGER NOT NULL,
        ts INTEGER NOT NULL,
        subtotal INTEGER NOT NULL,
        discount INTEGER NOT NULL,
        total INTEGER NOT NULL,
        pay TEXT NOT NULL,
        paid INTEGER NOT NULL DEFAULT 0,
        change INTEGER NOT NULL DEFAULT 0,
        customer_id TEXT,
        user_name TEXT NOT NULL,
        shift_id TEXT,
        status TEXT NOT NULL DEFAULT 'done',
        note TEXT,
        gift_card_id TEXT,
        points_earned REAL NOT NULL DEFAULT 0,
        points_redeemed REAL NOT NULL DEFAULT 0,
        customer_tier TEXT NOT NULL DEFAULT '',
        fulfillment TEXT NOT NULL DEFAULT 'none',
        fulfillment_status TEXT NOT NULL DEFAULT 'pending',
        delivery_fee INTEGER NOT NULL DEFAULT 0,
        tax INTEGER NOT NULL DEFAULT 0,
        deposit_used INTEGER NOT NULL DEFAULT 0,
        delivery_address TEXT
      )''');

    batch.execute('''
      CREATE TABLE deposits(
        id TEXT PRIMARY KEY,
        ts INTEGER NOT NULL,
        customer_id TEXT,
        customer_name TEXT,
        amount INTEGER NOT NULL,
        note TEXT,
        shift_id TEXT,
        user TEXT,
        sale_id TEXT,
        held_id TEXT
      )''');

    batch.execute('''
      CREATE TABLE sale_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_id TEXT NOT NULL REFERENCES sales(id) ON DELETE CASCADE,
        line_no INTEGER NOT NULL,
        product_id TEXT,
        name TEXT NOT NULL,
        price INTEGER NOT NULL,
        cost INTEGER NOT NULL DEFAULT 0,
        qty REAL NOT NULL,
        net INTEGER NOT NULL,
        note TEXT
      )''');

    batch.execute('''
      CREATE TABLE stock_moves(
        id TEXT PRIMARY KEY,
        ts INTEGER NOT NULL,
        product_id TEXT NOT NULL,
        qty REAL NOT NULL,
        kind TEXT NOT NULL,
        ref TEXT,
        note TEXT
      )''');

    batch.execute('''
      CREATE TABLE shifts(
        id TEXT PRIMARY KEY,
        user_name TEXT NOT NULL,
        opened_at INTEGER NOT NULL,
        closed_at INTEGER,
        opening INTEGER NOT NULL,
        expected INTEGER,
        counted INTEGER,
        diff INTEGER,
        note TEXT,
        count_json TEXT
      )''');

    batch.execute('''
      CREATE TABLE customers(
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        phone TEXT,
        wa_user TEXT,
        note TEXT,
        credit_limit INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL DEFAULT 0,
        tier TEXT NOT NULL DEFAULT '',
        loyalty_points REAL NOT NULL DEFAULT 0
      )''');

    batch.execute('''
      CREATE TABLE suppliers(
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        phone TEXT,
        note TEXT,
        created_at INTEGER NOT NULL DEFAULT 0
      )''');

    batch.execute('''
      CREATE TABLE purchases(
        id TEXT PRIMARY KEY,
        no INTEGER,
        ts INTEGER NOT NULL,
        supplier_id TEXT,
        total INTEGER NOT NULL DEFAULT 0,
        paid INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'received',
        user_name TEXT,
        note TEXT,
        invoice_photo TEXT
      )''');

    batch.execute('''
      CREATE TABLE purchase_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        purchase_id TEXT NOT NULL,
        product_id TEXT,
        name TEXT,
        qty REAL NOT NULL DEFAULT 0,
        cost INTEGER NOT NULL DEFAULT 0
      )''');

    batch.execute('''
      CREATE TABLE expenses(
        id TEXT PRIMARY KEY,
        ts INTEGER NOT NULL,
        cat TEXT,
        amount INTEGER NOT NULL,
        pay TEXT,
        note TEXT,
        user_name TEXT
      )''');

    batch.execute('''
      CREATE TABLE refunds(
        id TEXT PRIMARY KEY,
        sale_id TEXT NOT NULL,
        ts INTEGER NOT NULL,
        amount INTEGER NOT NULL,
        cogs INTEGER NOT NULL DEFAULT 0,
        reason TEXT,
        method TEXT,
        user_name TEXT
      )''');

    batch.execute('''
      CREATE TABLE audit_entries(
        seq INTEGER PRIMARY KEY,
        ts INTEGER NOT NULL,
        user TEXT NOT NULL,
        action TEXT NOT NULL,
        detail TEXT,
        prev TEXT NOT NULL,
        hash TEXT NOT NULL
      )''');

    batch.execute('''
      CREATE TABLE debt_payments(
        id TEXT PRIMARY KEY,
        customer_id TEXT NOT NULL,
        ts INTEGER NOT NULL,
        amount INTEGER NOT NULL,
        method TEXT,
        note TEXT,
        user_name TEXT
      )''');

    batch.execute('''
      CREATE TABLE refund_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        refund_id TEXT NOT NULL,
        sale_id TEXT NOT NULL,
        line_no INTEGER NOT NULL,
        product_id TEXT,
        name TEXT,
        qty REAL NOT NULL,
        amount INTEGER NOT NULL,
        cogs INTEGER NOT NULL DEFAULT 0
      )''');

    batch.execute('''
      CREATE TABLE gift_cards(
        id TEXT PRIMARY KEY,
        code TEXT NOT NULL,
        balance INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'active',
        created_ts INTEGER NOT NULL,
        note TEXT
      )''');

    batch.execute('''
      CREATE TABLE price_list_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id TEXT NOT NULL,
        tier TEXT NOT NULL,
        price INTEGER NOT NULL,
        UNIQUE(product_id, tier)
      )''');

    batch.execute('''
      CREATE TABLE promotions(
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        product_id TEXT,
        category TEXT,
        min_qty REAL NOT NULL DEFAULT 0,
        percent_off REAL NOT NULL DEFAULT 0,
        active INTEGER NOT NULL DEFAULT 1,
        created_ts INTEGER NOT NULL DEFAULT 0,
        starts_ts INTEGER,
        ends_ts INTEGER
      )''');

    batch.execute('''
      CREATE TABLE purchase_orders(
        id TEXT PRIMARY KEY,
        no INTEGER NOT NULL DEFAULT 0,
        ts INTEGER NOT NULL,
        supplier_id TEXT,
        status TEXT NOT NULL DEFAULT 'ordered',
        note TEXT,
        user_name TEXT
      )''');

    batch.execute('''
      CREATE TABLE purchase_order_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        name TEXT,
        qty REAL NOT NULL DEFAULT 0,
        received_qty REAL NOT NULL DEFAULT 0,
        cost INTEGER NOT NULL DEFAULT 0
      )''');

    batch.execute('''
      CREATE TABLE batches(
        id TEXT PRIMARY KEY,
        product_id TEXT NOT NULL,
        qty REAL NOT NULL DEFAULT 0,
        cost INTEGER NOT NULL DEFAULT 0,
        expiry_ts INTEGER,
        purchase_id TEXT,
        created_ts INTEGER NOT NULL DEFAULT 0
      )''');

    batch.execute('''
      CREATE TABLE stock_counts(
        id TEXT PRIMARY KEY,
        ts INTEGER NOT NULL,
        status TEXT NOT NULL DEFAULT 'open',
        note TEXT,
        user_name TEXT
      )''');

    batch.execute('''
      CREATE TABLE stock_count_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        count_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        name TEXT,
        expected REAL NOT NULL DEFAULT 0,
        counted REAL NOT NULL DEFAULT 0
      )''');

    batch.execute('CREATE INDEX idx_sales_ts ON sales(ts)');
    batch.execute('CREATE INDEX idx_sale_items_sale ON sale_items(sale_id)');
    batch.execute('CREATE INDEX idx_moves_product ON stock_moves(product_id)');
    batch.execute('CREATE INDEX idx_audit_ts ON audit_entries(ts)');

    await batch.commit(noResult: true);
  }

  /// ترقية قاعدة بيانات قديمة: كل خطوة تضيف ما ينقص فقط.
  /// يتأكد إن هذا الجهاز له معرّف ثابت (يُستخدم في المزامنة).
  Future<String> _ensureDeviceId() async {
    if (deviceId.isNotEmpty) return deviceId;
    final database = _db!;
    final rows = await database.query('settings',
        columns: ['v'], where: 'k = ?', whereArgs: ['device_id'], limit: 1);
    if (rows.isNotEmpty && (rows.first['v'] as String).isNotEmpty) {
      deviceId = rows.first['v'] as String;
      return deviceId;
    }
    final random = Random();
    final generated = 'dev-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}-'
        '${random.nextInt(9999).toString().padLeft(4, '0')}';
    await database.insert('settings', {'k': 'device_id', 'v': generated},
        conflictAlgorithm: ConflictAlgorithm.replace);
    deviceId = generated;
    return deviceId;
  }

  /// معرّف الجهاز (ينشئه أول مرة لو ما موجود).
  Future<String> ensureDeviceId() async {
    await db;
    return _ensureDeviceId();
  }

  Future<void> _upgradeSchema(Database database, int from, int to) async {
    if (from < 13) {
      await database.execute('''
        CREATE TABLE IF NOT EXISTS deposits(
          id TEXT PRIMARY KEY,
          ts INTEGER NOT NULL,
          customer_id TEXT,
          customer_name TEXT,
          amount INTEGER NOT NULL,
          note TEXT,
          shift_id TEXT,
          user TEXT,
          sale_id TEXT,
          held_id TEXT
        )''');
      final syncProductCols = await database.rawQuery('PRAGMA table_info(products)');
      final syncNames = syncProductCols.map((row) => row['name']).toList();
      if (!syncNames.contains('updated_at')) {
        await database.execute(
            'ALTER TABLE products ADD COLUMN updated_at INTEGER NOT NULL DEFAULT 0');
        await database.execute(
            'UPDATE products SET updated_at = CASE WHEN created_at > 0 THEN created_at ELSE 0 END');
      }
      if (!syncNames.contains('device_id')) {
        await database.execute('ALTER TABLE products ADD COLUMN device_id TEXT');
      }
      if (!syncNames.contains('oversell')) {
        await database.execute(
            'ALTER TABLE products ADD COLUMN oversell INTEGER NOT NULL DEFAULT 0');
      }
      await database.execute('''
        CREATE TRIGGER IF NOT EXISTS products_touch_insert AFTER INSERT ON products
        WHEN NEW.updated_at = 0
        BEGIN
          UPDATE products SET
            updated_at = CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER),
            device_id = COALESCE((SELECT v FROM settings WHERE k = 'device_id'), '')
          WHERE id = NEW.id;
        END''');
      await database.execute('''
        CREATE TRIGGER IF NOT EXISTS products_touch_update AFTER UPDATE ON products
        WHEN NEW.updated_at = OLD.updated_at
        BEGIN
          UPDATE products SET
            updated_at = CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER),
            device_id = COALESCE((SELECT v FROM settings WHERE k = 'device_id'), '')
          WHERE id = NEW.id;
        END''');
      await database.execute('''
        CREATE TABLE IF NOT EXISTS sync_conflicts(
          id TEXT PRIMARY KEY,
          ts INTEGER NOT NULL,
          product_id TEXT NOT NULL,
          name TEXT,
          local_qty REAL,
          remote_qty REAL,
          local_at INTEGER,
          remote_at INTEGER,
          winner TEXT,
          peer TEXT,
          seen INTEGER NOT NULL DEFAULT 0
        )''');
      await database.execute('''
        CREATE TABLE IF NOT EXISTS attendance(
          id TEXT PRIMARY KEY,
          user_id TEXT NOT NULL,
          user_name TEXT NOT NULL,
          in_ts INTEGER NOT NULL,
          out_ts INTEGER,
          note TEXT
        )''');
      final shiftCols = await database.rawQuery('PRAGMA table_info(shifts)');
      if (!shiftCols.map((row) => row['name']).contains('count_json')) {
        await database.execute('ALTER TABLE shifts ADD COLUMN count_json TEXT');
      }
      final productExpiryCols = await database.rawQuery('PRAGMA table_info(products)');
      if (!productExpiryCols.map((row) => row['name']).contains('expiry_date')) {
        await database.execute('ALTER TABLE products ADD COLUMN expiry_date INTEGER');
      }
      final purchaseCols = await database.rawQuery('PRAGMA table_info(purchases)');
      if (!purchaseCols.map((row) => row['name']).contains('invoice_photo')) {
        await database.execute('ALTER TABLE purchases ADD COLUMN invoice_photo TEXT');
      }
      final saleCols = await database.rawQuery('PRAGMA table_info(sales)');
      if (!saleCols.map((row) => row['name']).contains('deposit_used')) {
        await database.execute(
            'ALTER TABLE sales ADD COLUMN deposit_used INTEGER NOT NULL DEFAULT 0');
      }
      if (!saleCols.map((row) => row['name']).contains('delivery_address')) {
        await database.execute('ALTER TABLE sales ADD COLUMN delivery_address TEXT');
      }
    }
    if (from < 19) {
      // حساب واتساب للزبون (اختياري): يوزر/اسم حساب بدل الرقم.
      await database.execute('ALTER TABLE customers ADD COLUMN wa_user TEXT');
    }
    if (from < 18) {
      // أصناف الأمثلة القديمة اتزرعت بسعر ×1000 بالغلط (3.500 صارت 3,500.000).
      // نصلّحها بس لو الاسم والسعر يطابقون القيمة القديمة بالضبط، وما نلمس أي صنف غيره.
      const demoFixes = {
        'ماء 500 مل': 500000,
        'عصير برتقال': 1500000,
        'شاي ليبتون': 2500000,
        'قهوة تركية': 4000000,
        'بسكويت شاي': 1000000,
        'شوكولاتة': 3500000,
        'خبز عربي': 750000,
        'جبن مثلثات': 5500000,
      };
      for (final entry in demoFixes.entries) {
        await database.execute(
            'UPDATE products SET price = price / 1000, cost = cost / 1000 '
            'WHERE name = ? AND price = ?',
            [entry.key, entry.value]);
      }
    }
    if (from < 17) {
      final favCols = await database.rawQuery('PRAGMA table_info(products)');
      if (!favCols.map((row) => row['name']).contains('is_fav')) {
        await database.execute(
            'ALTER TABLE products ADD COLUMN is_fav INTEGER NOT NULL DEFAULT 0');
      }
    }
    if (from < 12) {
      final productCols = await database.rawQuery('PRAGMA table_info(products)');
      if (!productCols.map((row) => row['name']).contains('by_weight')) {
        await database.execute(
            'ALTER TABLE products ADD COLUMN by_weight INTEGER NOT NULL DEFAULT 0');
      }
    }
    if (from < 11) {
      await database.execute('''
        CREATE TABLE IF NOT EXISTS supplier_payments(
          id TEXT PRIMARY KEY,
          supplier_id TEXT NOT NULL,
          ts INTEGER NOT NULL,
          amount INTEGER NOT NULL DEFAULT 0,
          pay TEXT,
          note TEXT,
          user_name TEXT
        )''');
    }
    if (from < 10) {
      final shiftCols = await database.rawQuery('PRAGMA table_info(shifts)');
      if (!shiftCols.map((row) => row['name']).contains('count_json')) {
        await database.execute('ALTER TABLE shifts ADD COLUMN count_json TEXT');
      }
    }
    if (from < 9) {
      await database.execute('''
        CREATE TABLE IF NOT EXISTS sale_payments(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          sale_id TEXT NOT NULL,
          method TEXT NOT NULL,
          amount INTEGER NOT NULL DEFAULT 0
        )''');
    }
    if (from < 8) {
      final taxCols = await database.rawQuery('PRAGMA table_info(sales)');
      if (!taxCols.map((row) => row['name']).contains('tax')) {
        await database.execute(
            'ALTER TABLE sales ADD COLUMN tax INTEGER NOT NULL DEFAULT 0');
      }
    }
    if (from < 7) {
      final saleCols = await database.rawQuery('PRAGMA table_info(sales)');
      final saleNames = saleCols.map((row) => row['name']).toSet();
      if (!saleNames.contains('fulfillment')) {
        await database.execute(
            "ALTER TABLE sales ADD COLUMN fulfillment TEXT NOT NULL DEFAULT 'none'");
      }
      if (!saleNames.contains('fulfillment_status')) {
        await database.execute(
            "ALTER TABLE sales ADD COLUMN fulfillment_status TEXT NOT NULL DEFAULT 'pending'");
      }
      if (!saleNames.contains('delivery_fee')) {
        await database.execute(
            'ALTER TABLE sales ADD COLUMN delivery_fee INTEGER NOT NULL DEFAULT 0');
      }
    }
    if (from < 6) {
      await database.execute('''
        CREATE TABLE IF NOT EXISTS purchase_orders(
          id TEXT PRIMARY KEY,
          no INTEGER NOT NULL DEFAULT 0,
          ts INTEGER NOT NULL,
          supplier_id TEXT,
          status TEXT NOT NULL DEFAULT 'ordered',
          note TEXT,
          user_name TEXT
        )''');
      await database.execute('''
        CREATE TABLE IF NOT EXISTS purchase_order_items(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          order_id TEXT NOT NULL,
          product_id TEXT NOT NULL,
          name TEXT,
          qty REAL NOT NULL DEFAULT 0,
          received_qty REAL NOT NULL DEFAULT 0,
          cost INTEGER NOT NULL DEFAULT 0
        )''');
      await database.execute('''
        CREATE TABLE IF NOT EXISTS batches(
          id TEXT PRIMARY KEY,
          product_id TEXT NOT NULL,
          qty REAL NOT NULL DEFAULT 0,
          cost INTEGER NOT NULL DEFAULT 0,
          expiry_ts INTEGER,
          purchase_id TEXT,
          created_ts INTEGER NOT NULL DEFAULT 0
        )''');
      await database.execute('''
        CREATE TABLE IF NOT EXISTS stock_counts(
          id TEXT PRIMARY KEY,
          ts INTEGER NOT NULL,
          status TEXT NOT NULL DEFAULT 'open',
          note TEXT,
          user_name TEXT
        )''');
      await database.execute('''
        CREATE TABLE IF NOT EXISTS stock_count_items(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          count_id TEXT NOT NULL,
          product_id TEXT NOT NULL,
          name TEXT,
          expected REAL NOT NULL DEFAULT 0,
          counted REAL NOT NULL DEFAULT 0
        )''');
    }
    if (from < 5) {
      await database.execute("ALTER TABLE customers ADD COLUMN tier TEXT NOT NULL DEFAULT ''");
      await database.execute('ALTER TABLE customers ADD COLUMN loyalty_points REAL NOT NULL DEFAULT 0');
      await database.execute('ALTER TABLE sales ADD COLUMN points_earned REAL NOT NULL DEFAULT 0');
      await database.execute('ALTER TABLE sales ADD COLUMN points_redeemed REAL NOT NULL DEFAULT 0');
      await database.execute("ALTER TABLE sales ADD COLUMN customer_tier TEXT NOT NULL DEFAULT ''");
      await database.execute('''
        CREATE TABLE IF NOT EXISTS price_list_items(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          product_id TEXT NOT NULL,
          tier TEXT NOT NULL,
          price INTEGER NOT NULL,
          UNIQUE(product_id, tier)
        )''');
      await database.execute('''
        CREATE TABLE IF NOT EXISTS promotions(
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          product_id TEXT,
          category TEXT,
          min_qty REAL NOT NULL DEFAULT 0,
          percent_off REAL NOT NULL DEFAULT 0,
          active INTEGER NOT NULL DEFAULT 1,
          created_ts INTEGER NOT NULL DEFAULT 0,
          starts_ts INTEGER,
          ends_ts INTEGER
        )''');
      final promoCols = await database.rawQuery('PRAGMA table_info(promotions)');
      final names = promoCols.map((row) => row['name']).toSet();
      if (!names.contains('starts_ts')) {
        await database.execute('ALTER TABLE promotions ADD COLUMN starts_ts INTEGER');
      }
      if (!names.contains('ends_ts')) {
        await database.execute('ALTER TABLE promotions ADD COLUMN ends_ts INTEGER');
      }
    }
    if (from < 4) {
      await database.execute('''
        CREATE TABLE IF NOT EXISTS gift_cards(
          id TEXT PRIMARY KEY,
          code TEXT NOT NULL,
          balance INTEGER NOT NULL DEFAULT 0,
          status TEXT NOT NULL DEFAULT 'active',
          created_ts INTEGER NOT NULL,
          note TEXT
        )''');
      await database.execute('ALTER TABLE sales ADD COLUMN gift_card_id TEXT');
    }
    if (from < 3) {
      await database.execute('ALTER TABLE customers ADD COLUMN credit_limit INTEGER NOT NULL DEFAULT 0');
      await database.execute('''
        CREATE TABLE IF NOT EXISTS refund_items(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          refund_id TEXT NOT NULL,
          sale_id TEXT NOT NULL,
          line_no INTEGER NOT NULL,
          product_id TEXT,
          name TEXT,
          qty REAL NOT NULL,
          amount INTEGER NOT NULL,
          cogs INTEGER NOT NULL DEFAULT 0
        )''');
    }
    if (from < 2) {
      await database.execute('''
        CREATE TABLE IF NOT EXISTS debt_payments(
          id TEXT PRIMARY KEY,
          customer_id TEXT NOT NULL,
          ts INTEGER NOT NULL,
          amount INTEGER NOT NULL,
          method TEXT,
          note TEXT,
          user_name TEXT
        )''');
    }
  }

  // ------------------------------------------------------- الكتابة والتدقيق

  /// ينفّذ [body] في معاملة واحدة، ثم يضيف سطر تدقيق في نفس المعاملة.
  /// للاختبارات فقط: يقفل القاعدة ويمسح الملف ويبدأ من جديد.
  /// يغلق الاتصال بدون حذف الملف — لاختبار ترقية قاعدة قديمة.
  Future<void> closeForTests() async {
    await _db?.close();
    _db = null;
    _headSeq = 0;
    _headHash = '';
  }

  Future<void> resetForTests() async {
    await _db?.close();
    _db = null;
    _headSeq = 0;
    _headHash = '';
    final path = p.join(await getDatabasesPath(), _fileName);
    await deleteDatabase(path);
  }

  Future<T> write<T>(
    Future<T> Function(Transaction txn) body, {
    required String action,
    required String detail,
    required String user,
  }) async {
    final database = await db;
    final seqBefore = _headSeq;
    final hashBefore = _headHash;
    try {
      return await database.transaction((txn) async {
        final result = await body(txn);
        await _appendAudit(txn, action: action, detail: detail, user: user);
        return result;
      });
    } catch (_) {
      // فشلت المعاملة: نعيد حالة السلسلة كما كانت.
      _headSeq = seqBefore;
      _headHash = hashBefore;
      rethrow;
    }
  }

  /// معاملة بدون سطر تدقيق (تُستخدم داخلياً فقط للبيانات غير المالية).
  Future<T> rawTransaction<T>(Future<T> Function(Transaction txn) body) async {
    final database = await db;
    return database.transaction(body);
  }

  Future<void> _appendAudit(
    Transaction txn, {
    required String action,
    required String detail,
    required String user,
  }) async {
    final seq = _headSeq + 1;
    final ts = DateTime.now().millisecondsSinceEpoch;
    final hash = AuditHasher.hash(
      seq: seq,
      ts: ts,
      user: user,
      action: action,
      detail: detail,
      prev: _headHash,
    );
    await txn.insert('audit_entries', {
      'seq': seq,
      'ts': ts,
      'user': user,
      'action': action,
      'detail': detail,
      'prev': _headHash,
      'hash': hash,
    });
    // رأس السلسلة محفوظ في الإعدادات: لو حُذف آخر صف يظهر الفرق.
    await txn.insert('settings', {'k': 'audit_head_seq', 'v': '$seq'},
        conflictAlgorithm: ConflictAlgorithm.replace);
    await txn.insert('settings', {'k': 'audit_head_hash', 'v': hash},
        conflictAlgorithm: ConflictAlgorithm.replace);
    _headSeq = seq;
    _headHash = hash;
  }

  Future<void> _loadAuditHead() async {
    final rows = await _db!.query('audit_entries', orderBy: 'seq DESC', limit: 1);
    if (rows.isEmpty) {
      _headSeq = 0;
      _headHash = '';
    } else {
      _headSeq = rows.first['seq'] as int;
      _headHash = rows.first['hash'] as String;
    }
  }

  // ------------------------------------------------------------- الإعدادات

  Future<String?> getSetting(String key) async {
    final database = await db;
    final rows = await database.query('settings', where: 'k = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return null;
    return rows.first['v'] as String;
  }

  Future<void> putSetting(String key, String value) async {
    final database = await db;
    await database.insert('settings', {'k': key, 'v': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Map<String, String>> allSettings() async {
    final database = await db;
    final rows = await database.query('settings');
    return {for (final row in rows) row['k'] as String: row['v'] as String};
  }

  // ------------------------------------------------------------ أول تشغيل

  Future<void> _seedIfEmpty() async {
    final seeded = await getSetting('seeded');
    if (seeded == '1') return;

    final now = DateTime.now().millisecondsSinceEpoch;
    await write((txn) async {
      await txn.insert('settings', {'k': 'seeded', 'v': '1'});
      await txn.insert('settings', {'k': 'store_name', 'v': 'متجري'});
      await txn.insert('settings', {'k': 'shop_phone', 'v': ''});
      await txn.insert('settings', {'k': 'shop_address', 'v': ''});
      await txn.insert('settings', {'k': 'owner_phone', 'v': ''});
      await txn.insert('settings', {'k': 'driver_phone', 'v': ''});
      await txn.insert('settings', {'k': 'daily_summary_enabled', 'v': '1'});
      await txn.insert('settings', {'k': 'block_zero_stock', 'v': '1'});
      await txn.insert('settings', {'k': 'receipt_footer', 'v': 'شكراً لزيارتكم'});
      await txn.insert('settings', {'k': 'sale_counter', 'v': '0'});
      await txn.insert('settings', {'k': 'day_start_hour', 'v': '0'});
      await txn.insert('settings', {'k': 'wallets', 'v': 'موبي كاش|يسر|حوالة بنكية'});
      await txn.insert('settings', {'k': 'theme', 'v': 'palm'});
      await txn.insert('settings', {'k': 'installed_at', 'v': '$now'});

      if (BuildConfig.defaultPins) {
        await txn.insert('users', {
          'id': 'u-admin',
          'name': 'المدير',
          'role': 'admin',
          'pin': Pin.hash('1234'),
          'active': 1,
        });
        await txn.insert('users', {
          'id': 'u-cashier',
          'name': 'كاشير',
          'role': 'staff',
          'pin': Pin.hash('0000'),
          'active': 1,
        });
      }

      if (BuildConfig.demoData) {
        for (final item in _demoProducts) {
          await txn.insert('products', item.toMap()..['created_at'] = now);
        }
      }
    }, action: 'تهيئة التطبيق', detail: 'أول تشغيل: إعداد الإعدادات الأساسية', user: 'النظام');
  }

  /// أصناف أمثلة لنسخة التجربة فقط (تُبنى نسخة الإصدار بدونها).
  static const List<_DemoProduct> _demoProducts = [
    _DemoProduct('ماء 500 مل', 500, 'مشروبات', 24, 250),
    _DemoProduct('عصير برتقال', 1500, 'مشروبات', 12, 900),
    _DemoProduct('شاي ليبتون', 2500, 'مشروبات', 20, 1800),
    _DemoProduct('قهوة تركية', 4000, 'مشروبات', 10, 2500),
    _DemoProduct('بسكويت شاي', 1000, 'حلويات', 30, 600),
    _DemoProduct('شوكولاتة', 3500, 'حلويات', 15, 2400),
    _DemoProduct('خبز عربي', 750, 'مخبوزات', 40, 400),
    _DemoProduct('جبن مثلثات', 5500, 'ألبان', 8, 4200),
  ];
}

/// صنف أمثلة لنسخة التجربة.
class _DemoProduct {
  const _DemoProduct(this.name, this.milliPrice, this.category, this.stock, this.milliCost);

  final String name;
  final int milliPrice; // بالملّيم: 3500 = 3.500 د.ل
  final String category;
  final double stock;
  final int milliCost;

  Map<String, Object?> toMap() => {
        'id': _newId(),
        'name': name,
        'price': milliPrice,
        'cost': milliCost,
        'stock': stock,
        'min_stock': 5.0,
        'cat': category,
        'track': 1,
        'active': 1,
        'off': 0,
        'unit': 'قطعة',
      };

  static String _newId() {
    final random = Random();
    return 'p${DateTime.now().microsecondsSinceEpoch}${random.nextInt(999)}';
  }
}
