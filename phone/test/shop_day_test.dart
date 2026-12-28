import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:gpos/core/database.dart';
import 'package:gpos/core/money.dart';
import 'package:gpos/data/models.dart';
import 'package:gpos/data/repositories.dart';

/// محاكاة يوم محل كامل: بيع، خصم، ضريبة، استرجاع، ومطابقة الأرقام بالملّيم.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('يوم محل: بيع بخصم وضريبة ثم استرجاع، والأرقام تتطابق', () async {
    final db = AppDatabase.instance;
    await db.resetForTests();
    final products = ProductRepository(db);
    final sales = SaleRepository(db);
    final users = UserRepository(db);

    await db.putSetting('tax_enabled', '1');
    await db.putSetting('tax_rate', '10');
    await db.putSetting('tax_included', '0');

    const admin = User(id: 'u1', name: 'مدير', role: 'admin', pinHash: 'x');
    final list = await products.all(onlyActive: true);
    final first = list[0];
    final second = list[1];

    // سطرين: واحد بكمية 2 وواحد بكمية 1.
    final lines = [
      CartLine(
        productId: first.id,
        name: first.name,
        price: first.price,
        cost: first.cost,
        qty: 2,
      ),
      CartLine(
        productId: second.id,
        name: second.name,
        price: second.price,
        cost: second.cost,
        qty: 1,
      ),
    ];
    final subtotal = lines.fold<int>(0, (sum, line) => sum + line.lineTotal);
    const discount = 500; // نصف دينار
    final net = subtotal - discount;
    final expectedTax = (net * 10 / 100).round();

    final sale = await sales.commit(
      lines: lines,
      discount: discount,
      payMethod: 'كاش',
      paid: net + expectedTax,
      user: admin,
    );

    expect(sale.subtotal, subtotal, reason: 'المجموع قبل الخصم');
    expect(sale.discount, discount);
    expect(sale.tax, expectedTax, reason: 'الضريبة 10% على الصافي بعد الخصم');
    expect(sale.total, net + expectedTax, reason: 'الإجمالي = صافي + ضريبة');
    expect(sale.deliveryFee, 0);

    // استرجاع السطر الأول كامل.
    final refund = await sales.refundLines(
      sale: sale,
      quantities: {1: 2},
      user: admin,
    );
    final expectedRefund = sale.items[0].net;
    expect(refund.amount, expectedRefund, reason: 'المرتجع بسعر السطر بعد الخصم');

    // ملخص اليوم: الصافي بعد المرتجع، والربح عليه.
    final now = DateTime.now();
    final summary = await sales.summary(
      from: now.millisecondsSinceEpoch - 3600000,
      to: now.millisecondsSinceEpoch + 3600000,
    );
    expect(summary.revenue, sale.total);
    expect(summary.refunds, refund.amount);
    expect(summary.netRevenue, sale.total - refund.amount);
    expect(summary.profit, summary.netRevenue - summary.cost);

    // هامش الأصناف يرجع صفوفاً ولا يكسر.
    final margin = await sales.marginByProduct(
      from: now.millisecondsSinceEpoch - 3600000,
      to: now.millisecondsSinceEpoch + 3600000,
    );
    expect(margin, isNotEmpty);

    // سجل التدقيق متصل وسليم بعد كل العمليات.
    final audit = AuditRepository(db);
    expect(await audit.firstBroken(), isNull);
    expect(await audit.headIssue(), isNull);

    // المال دائماً ملّيم صحيح: لا كسور.
    expect(Money.fmt(sale.total), matches(RegExp(r'^\d{1,3}(,\d{3})*\.\d{3}$')));

    // المستخدمون المزروعون موجودون.
    expect(await users.all(), isNotEmpty);
  });
}
