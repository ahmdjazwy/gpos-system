import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:gpos/core/database.dart';
import 'package:gpos/core/money.dart';
import 'package:gpos/core/whatsapp.dart';
import 'package:gpos/data/models.dart';
import 'package:gpos/data/repositories.dart';

/// اختبارات المسارات الجديدة: فاتورة معلّقة مع عربون، نص واتساب، وترتيب الصلاحية.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  const admin = User(id: 'u1', name: 'مدير', role: 'admin', pinHash: 'x');

  test('فاتورة معلّقة مع عربون: العربون يتخصم مرة واحدة ويدخل درج الوردية صح', () async {
    final db = AppDatabase.instance;
    await db.resetForTests();
    await db.putSetting('tax_enabled', '0');
    final products = ProductRepository(db);
    final sales = SaleRepository(db);
    final shifts = ShiftRepository(db);
    final customers = CustomerRepository(db);
    final deposits = DepositRepository(db);

    final shift = await shifts.open(opening: 100000, user: admin); // 100.000 د.ل
    final customer = Customer(
      id: newId('c'),
      name: 'زبون تجربة',
      phone: '0912345678',
    );
    await customers.save(customer, userName: admin.name);

    final product = (await products.all(onlyActive: true)).first;
    final line = CartLine(
      productId: product.id,
      name: product.name,
      price: product.price,
      cost: product.cost,
      qty: 2,
    );

    // 1) تعليق السلة مع عربون 5.000 د.ل.
    const depositAmount = 5000;
    final held = HeldCart(
      id: 'h-test',
      label: 'فاتورة معلّقة',
      createdAt: DateTime.now().millisecondsSinceEpoch,
      lines: [line],
      customerId: customer.id,
      customerName: customer.name,
    );
    final deposit = await deposits.take(
      amount: depositAmount,
      user: admin,
      shift: shift,
      customerId: customer.id,
      customerName: customer.name,
      heldId: held.id,
    );
    expect(deposit.isOpen, isTrue, reason: 'العربون لسه ما اتخصم');

    // 2) العربون المتاح يظهر، ودرج الوردية زاد بمقدار العربون.
    final open = await deposits.open(customerId: customer.id);
    expect(open.length, 1);
    expect(open.first.amount, depositAmount);
    expect(await shifts.expectedCash(shift), 100000 + depositAmount,
        reason: 'العهدة + العربون المحصّل');

    // 3) إتمام الفاتورة مع خصم العربون.
    final total = line.lineTotal; // السطر نفسه بكمية 2
    final dueNow = total - depositAmount;
    final sale = await sales.commit(
      lines: [
        CartLine(
          productId: product.id,
          name: product.name,
          price: product.price,
          cost: product.cost,
          qty: 2,
        ),
      ],
      discount: 0,
      payMethod: 'كاش',
      paid: dueNow,
      user: admin,
      shift: shift,
      customerId: customer.id,
      depositIds: [deposit.id],
    );

    expect(sale.total, total, reason: 'إجمالي الفاتورة ما ينقص بالعربون');
    expect(sale.depositUsed, depositAmount, reason: 'العربون مخصوم من المطلوب');
    expect(sale.change, 0);

    // 4) العربون اتقفل وما يرجع يظهر في المتاح.
    expect(await deposits.open(customerId: customer.id), isEmpty);

    // 5) الدرج: العربون اندفع مرة، والفاتورة زادت بالصافي بعد العربون فقط.
    expect(await shifts.expectedCash(shift), 100000 + depositAmount + dueNow,
        reason: 'ما فيه عدّ مزدوج للعربون');

    // 6) محاولة استعمال نفس العربون مرة ثانية ما تخصم شي.
    final second = await sales.commit(
      lines: [
        CartLine(
          productId: product.id,
          name: product.name,
          price: product.price,
          cost: product.cost,
          qty: 1,
        ),
      ],
      discount: 0,
      payMethod: 'كاش',
      paid: product.price,
      user: admin,
      shift: shift,
      customerId: customer.id,
      depositIds: [deposit.id],
    );
    expect(second.depositUsed, 0, reason: 'العربون المستعمل ما ينخصمش مرتين');

    // 7) الفاتورة المعلّقة تُحفظ وتُرجع من JSON زي ما هي.
    final restored = HeldCart.fromJson(held.toJson());
    expect(restored.id, held.id);
    expect(restored.lines.length, 1);
    expect(restored.customerId, customer.id);
    expect(restored.lines.first.qty, 2);

    // سجل التدقيق سليم بعد كل ده.
    final audit = AuditRepository(db);
    expect(await audit.firstBroken(), isNull);
    expect(await audit.headIssue(), isNull);
  });

  test('نص واتساب: أرقام صح، فاتورة فيها كل الأصناف، والرسائل ما تنكسر', () {
    // الأرقام الليبية المحلية تتحول لكود الدولة، والدولي يبقى زي ما هو.
    expect(WhatsApp.normalize('0912345678'), '218912345678');
    expect(WhatsApp.normalize('+218 91 234 5678'), '218912345678');
    expect(WhatsApp.normalize('00218912345678'), '218912345678');
    expect(WhatsApp.normalize('912345678'), '218912345678');
    expect(WhatsApp.normalize(''), '');
    expect(WhatsApp.normalize(null), '');
    expect(WhatsApp.normalize('447700900123'), '447700900123');

    final invoice = WhatsApp.invoiceText(
      shopName: 'متجر التجربة',
      number: 42,
      date: DateTime(2026, 12, 9, 21, 5),
      items: const [
        (name: 'عصير', qty: 2, net: 6000),
        (name: 'قهوة', qty: 1, net: 4000),
      ],
      total: 10000,
      payMethod: 'كاش',
      change: 2000,
      depositUsed: 3000,
      footer: 'شكراً لزيارتكم',
    );
    expect(invoice, contains('فاتورة رقم 42'));
    expect(invoice, contains('عصير'));
    expect(invoice, contains('قهوة'));
    expect(invoice, contains(Money.fmtCurrency(10000)));
    expect(invoice, contains('عربون مخصوم'));
    expect(invoice, contains('شكراً لزيارتكم'));
    expect(invoice, contains('21:05'));

    final reminder = WhatsApp.debtReminderText(
      shopName: 'متجر التجربة',
      customerName: 'أحمد',
      balance: 25000,
      days: 45,
    );
    expect(reminder, contains('أحمد'));
    expect(reminder, contains(Money.fmtCurrency(25000)));
    expect(reminder, contains('45'));

    final driver = WhatsApp.driverOrderText(
      shopName: 'متجر التجربة',
      number: 7,
      status: 'جاهز',
      total: 15000,
      deliveryFee: 2000,
      customerName: 'أحمد',
      customerPhone: '0912345678',
      address: 'شارع جمال عبد الناصر، بنغازي',
    );
    expect(driver, contains('رقم الطلب: 7'));
    expect(driver, contains('maps.google.com'));
    expect(driver, contains(Money.fmtCurrency(15000)));

    final summary = WhatsApp.dailySummaryText(
      shopName: 'متجر التجربة',
      date: DateTime(2026, 12, 9),
      salesCount: 12,
      revenue: 250000,
      profit: 60000,
      cashInDrawer: 180000,
      expenses: 20000,
      newDebts: 30000,
      lowStock: const ['عصير', 'قهوة'],
    );
    expect(summary, contains('عدد الفواتير: 12'));
    expect(summary, contains('عصير'));
  });

  test('تواريخ الصنف: منتهي، قرب ينتهي، وبدون تاريخ آخر الترتيب', () {
    final now = DateTime.now();
    final expired = Product(
      id: 'p1',
      name: 'حليب',
      price: 1000,
      expiryDate: now.subtract(const Duration(days: 3)).millisecondsSinceEpoch,
      createdAt: now.millisecondsSinceEpoch,
    );
    final soon = Product(
      id: 'p2',
      name: 'جبن',
      price: 1000,
      expiryDate: now.add(const Duration(days: 10)).millisecondsSinceEpoch,
      createdAt: now.millisecondsSinceEpoch,
    );
    const noDate = Product(id: 'p3', name: 'شاي', price: 1000);

    expect(expired.isExpired, isTrue);
    expect(soon.isExpiringSoon, isTrue);
    expect(noDate.daysToExpiry, isNull);
    expect(noDate.isExpired, isFalse);

    // نفس ترتيب شاشة المخزون: المنتهي أول، وبعده الأقرب، وبدون تاريخ آخر.
    final list = [noDate, soon, expired];
    list.sort((a, b) {
      if (a.expiryDate == null && b.expiryDate == null) return a.name.compareTo(b.name);
      if (a.expiryDate == null) return 1;
      if (b.expiryDate == null) return -1;
      return a.expiryDate!.compareTo(b.expiryDate!);
    });
    expect(list.map((product) => product.id).toList(), ['p1', 'p2', 'p3']);

    // التواريخ تتحفظ وترجع من قاعدة البيانات.
    final restored = Product.fromMap(expired.toMap());
    expect(restored.expiryDate, expired.expiryDate);
    expect(restored.createdAt, expired.createdAt);
  });
}
