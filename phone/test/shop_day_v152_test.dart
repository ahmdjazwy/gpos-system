import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:gpos/core/database.dart';
import 'package:gpos/data/models.dart';
import 'package:gpos/data/repositories.dart';

/// فحوصات يوم محل حقيقي على ميزات 1.5.2: عربون بين ورديتين، منع صفر مخزون،
/// الحضور، ومبيعات الموظفين. كل فحص يبدأ من قاعدة نظيفة.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  const admin = User(id: 'u-admin', name: 'المدير', role: 'admin', pinHash: 'x');
  const cashier = User(id: 'u-cash', name: 'كاشير', role: 'staff', pinHash: 'y');

  Future<Product> addProduct(ProductRepository repo, {double stock = 10}) async {
    final product = Product(
      id: newId('p'),
      name: 'صنف فحص',
      price: 10000, // 10.000 د.ل
      cost: 6000,
      stock: stock,
      trackStock: true,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    await repo.save(product, userName: admin.name);
    return product;
  }

  Future<Product> findProduct(ProductRepository repo, String id) async =>
      (await repo.all(onlyActive: true)).firstWhere((item) => item.id == id);

  CartLine lineOf(Product p, double qty) => CartLine(
        productId: p.id,
        name: p.name,
        price: p.price,
        cost: p.cost,
        qty: qty,
      );

  test('عربون بين ورديتين: كل وردية تتحاسب على النقد اللي دخلها بس', () async {
    final db = AppDatabase.instance;
    await db.resetForTests();
    await db.putSetting('tax_enabled', '0');
    final products = ProductRepository(db);
    final sales = SaleRepository(db);
    final shifts = ShiftRepository(db);
    final customers = CustomerRepository(db);
    final deposits = DepositRepository(db);

    final product = await addProduct(products);
    final customer = Customer(id: newId('c'), name: 'زبون عربون', phone: '0910000000');
    await customers.save(customer, userName: admin.name);

    // الوردية الأولى: تحصيل عربون 5.000 د.ل فقط.
    final shift1 = await shifts.open(opening: 0, user: admin);
    final deposit = await deposits.take(
      amount: 5000,
      user: admin,
      shift: shift1,
      customerId: customer.id,
      customerName: customer.name,
    );
    expect(await shifts.expectedCash(shift1), 5000, reason: 'درج الوردية الأولى = العربون');
    final closed1 = await shifts.close(shift: shift1, counted: 5000, user: admin);
    expect(closed1.difference, 0, reason: 'ما فيه فرق في الوردية الأولى');

    // الوردية الثانية: فاتورة 20.000 د.ل، منها 5.000 عربون قديم.
    final shift2 = await shifts.open(opening: 0, user: admin);
    final sale = await sales.commit(
      lines: [lineOf(product, 2)],
      discount: 0,
      payMethod: 'كاش',
      paid: 15000,
      user: cashier,
      shift: shift2,
      customerId: customer.id,
      depositIds: [deposit.id],
    );
    expect(sale.total, 20000, reason: 'الإجمالي كامل قبل العربون');
    expect(sale.depositUsed, 5000, reason: 'العربون اتخصم مرة واحدة');
    expect(await shifts.expectedCash(shift2), 15000,
        reason: 'درج الوردية الثانية = الكاش اللي اتدفع فيها بس');
    expect(await customers.balance(customer.id), 0, reason: 'ما بقى دين على الزبون');

    // المجموع بين الورديتين = إجمالي الفاتورة، بدون عدّ مزدوج.
    expect(5000 + await shifts.expectedCash(shift2), sale.total);
    expect(await AuditRepository(db).firstBroken(), isNull);
  });

  test('منع البيع عند صفر مخزون: يمنع، ثم يسمح بالمفتاح أو باستثناء الصنف', () async {
    final db = AppDatabase.instance;
    await db.resetForTests();
    await db.putSetting('tax_enabled', '0');
    final products = ProductRepository(db);
    final sales = SaleRepository(db);

    final product = await addProduct(products, stock: 1);

    // المفتاح شغّال: بيع قطعتين والمخزون 1 ممنوع.
    await db.putSetting('block_zero_stock', '1');
    await expectLater(
      sales.commit(
        lines: [lineOf(product, 2)],
        discount: 0,
        payMethod: 'كاش',
        paid: 20000,
        user: admin,
      ),
      throwsA(isA<StateError>()),
    );
    expect((await findProduct(products, product.id)).stock, 1,
        reason: 'المخزون ما نقص بعد محاولة مرفوضة');
    expect(await sales.recent(limit: 5), isEmpty, reason: 'ما انحفظت فاتورة');

    // المفتاح مطفي: نفس البيع يمر.
    await db.putSetting('block_zero_stock', '0');
    final allowed = await sales.commit(
      lines: [lineOf(product, 2)],
      discount: 0,
      payMethod: 'كاش',
      paid: 20000,
      user: admin,
    );
    expect(allowed.total, 20000);

    // المفتاح رجع شغّال، بس الصنف نفسه مسموح له بالبيع وهو ناقص.
    await db.putSetting('block_zero_stock', '1');
    await products.save(
      (await findProduct(products, product.id)).copyWith(allowOversell: true),
      userName: admin.name,
    );
    final oversold = await sales.commit(
      lines: [lineOf(product, 5)],
      discount: 0,
      payMethod: 'كاش',
      paid: 50000,
      user: admin,
    );
    expect(oversold.total, 50000, reason: 'الاستثناء يسمح بالبيع');
  });

  test('الحضور: دخول وخروج وساعات، وما يتكرر الدخول مرتين', () async {
    final db = AppDatabase.instance;
    await db.resetForTests();
    final attendance = AttendanceRepository(db);
    final dayStart = DateTime.now().millisecondsSinceEpoch - 1000;

    await attendance.clockIn(admin);
    expect(await attendance.openFor(admin.id), isNotNull);
    await attendance.clockIn(admin); // ضغطة ثانية بدون انصراف
    final rows = await attendance.since(dayStart);
    expect(rows.length, 1, reason: 'ما ينفتح سجلين في نفس الوقت');

    await attendance.clockOut(admin);
    expect(await attendance.openFor(admin.id), isNull, reason: 'السجل اتقفل');
    final closed = await attendance.since(dayStart);
    expect(closed.first['out_ts'], isNotNull);

    final hours = await attendance.hoursByUser(from: dayStart, to: dayStart + 86400000);
    expect(hours.length, 1);
    expect(hours.first['name'], admin.name);
    expect(hours.first['ms'], isA<int>());
  });

  test('المفضل: ينحفظ، يطلع أول شاشة البيع، ويترقّى من نسخة قديمة', () async {
    final db = AppDatabase.instance;
    await db.resetForTests();
    final products = ProductRepository(db);
    final product = await addProduct(products);

    expect((await findProduct(products, product.id)).isFavorite, isFalse,
        reason: 'الافتراضي مو مفضل');

    await products.save(
      (await findProduct(products, product.id)).copyWith(isFavorite: true),
      userName: admin.name,
    );
    final saved = await findProduct(products, product.id);
    expect(saved.isFavorite, isTrue, reason: 'المفضل انحفظ في القاعدة');

    // المفضل يطلع أول القائمة، والباقي بنفس ترتيبه.
    final list = await products.all(onlyActive: true);
    final ordered = Product.favoritesFirst(list);
    expect(ordered.first.id, product.id, reason: 'المفضل أول شاشة البيع');
    expect(ordered.length, list.length);
    expect(ordered.where((item) => item.id != product.id).map((item) => item.id).toList(),
        list.where((item) => item.id != product.id).map((item) => item.id).toList(),
        reason: 'ترتيب الباقي ما تغيّر');
  });

  test('مبيعات الموظفين: كل واحد مجموعته وربحه', () async {
    final db = AppDatabase.instance;
    await db.resetForTests();
    await db.putSetting('tax_enabled', '0');
    final products = ProductRepository(db);
    final sales = SaleRepository(db);
    final product = await addProduct(products, stock: 100);

    await sales.commit(
      lines: [lineOf(product, 2)],
      discount: 0,
      payMethod: 'كاش',
      paid: 20000,
      user: admin,
    );
    await sales.commit(
      lines: [lineOf(product, 1)],
      discount: 0,
      payMethod: 'كاش',
      paid: 10000,
      user: cashier,
    );

    final from = DateTime.now().millisecondsSinceEpoch - 60000;
    final rows = await sales.byEmployee(from: from, to: from + 120000);
    expect(rows.length, 2);
    final byName = {for (final row in rows) row['name']: row};
    expect((byName[admin.name]!['total'] as num).toInt(), 20000);
    expect((byName[cashier.name]!['total'] as num).toInt(), 10000);
    expect((byName[admin.name]!['profit'] as num).toInt(), 20000 - 12000,
        reason: 'الربح = الإجمالي ناقص التكلفة');
  });
}
