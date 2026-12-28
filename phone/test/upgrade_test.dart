// ترقية قاعدة بيانات قديمة (v12) إلى v16: الأعمدة والجداول تُضاف والبيانات تبقى.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:gpos/core/database.dart';
import 'package:gpos/data/models.dart';
import 'package:gpos/data/repositories.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('قاعدة v12 تُرقّى بدون فقدان بيانات', () async {
    final db = AppDatabase.instance;
    await db.resetForTests();
    final products = ProductRepository(db);
    await products.save(
      const Product(
        id: 'p1',
        name: 'صنف قديم',
        price: 12000,
        cost: 5000,
        stock: 7,
        category: 'قديم',
      ),
      userName: 'مدير',
    );

    // نرجّع القاعدة لحالة v12: نشيل الجداول والأعمدة اللي انضافت بعدها
    final raw = await db.db;
    await raw.execute('DROP TABLE IF EXISTS attendance');
    await raw.execute('DROP TABLE IF EXISTS deposits');
    await raw.execute('DROP TABLE IF EXISTS sync_conflicts');
    await raw.execute('DROP TRIGGER IF EXISTS products_touch_insert');
    await raw.execute('DROP TRIGGER IF EXISTS products_touch_update');
    for (final column in [
      'oversell',
      'updated_at',
      'device_id',
      'expiry_date',
      'is_fav',
    ]) {
      await raw.execute('ALTER TABLE products DROP COLUMN $column');
    }
    await raw.execute('ALTER TABLE shifts DROP COLUMN count_json');
    await raw.execute('ALTER TABLE purchases DROP COLUMN invoice_photo');
    await raw.execute('ALTER TABLE customers DROP COLUMN wa_user');
    await raw.execute('ALTER TABLE sales DROP COLUMN deposit_used');
    await raw.execute('ALTER TABLE sales DROP COLUMN delivery_address');
    await raw.execute('PRAGMA user_version = 12');
    await db.closeForTests();

    // إعادة الفتح = ترقية
    final upgraded = await AppDatabase.instance.db;
    final version = await upgraded.getVersion();
    expect(version, AppDatabase.schemaVersion);

    final productCols = (await upgraded.rawQuery('PRAGMA table_info(products)'))
        .map((row) => row['name'])
        .toList();
    for (final column in ['oversell', 'updated_at', 'device_id', 'expiry_date', 'is_fav']) {
      expect(productCols, contains(column));
    }
    final customerCols = (await upgraded.rawQuery('PRAGMA table_info(customers)'))
        .map((row) => row['name'])
        .toList();
    expect(customerCols, contains('wa_user'));
    final tables = (await upgraded.rawQuery(
            "SELECT name FROM sqlite_master WHERE type = 'table'"))
        .map((row) => row['name'])
        .toList();
    expect(tables, containsAll(['attendance', 'deposits', 'sync_conflicts']));

    // البيانات القديمة باقية
    final rows = await upgraded.rawQuery("SELECT name, price, stock FROM products WHERE id = 'p1'");
    expect(rows.length, 1);
    expect(rows.first['name'], 'صنف قديم');
    expect(rows.first['price'], 12000);
  });
}
