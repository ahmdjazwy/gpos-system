// شاشة الافتتاح: تقعد 5 ثواني بالضبط، والتحميل يمشي معاها مو بعدها.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:gpos/app.dart';
import 'package:gpos/core/database.dart';
import 'package:gpos/data/repositories.dart';
import 'package:gpos/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late AppState state;

  Future<void> boot() async {
    final db = AppDatabase.instance;
    await db.resetForTests();
    state = AppState(
      db: db,
      products: ProductRepository(db),
      sales: SaleRepository(db),
      shifts: ShiftRepository(db),
      users: UserRepository(db),
      audit: AuditRepository(db),
      customers: CustomerRepository(db),
      suppliers: SupplierRepository(db),
      purchases: PurchaseRepository(db),
      expenses: ExpenseRepository(db),
      giftCards: GiftCardRepository(db),
      priceLists: PriceListRepository(db),
      promotions: PromotionRepository(db),
      purchaseOrders: PurchaseOrderRepository(db),
      batches: BatchRepository(db),
      stockCounts: StockCountRepository(db),
      deposits: DepositRepository(db),
      attendance: AttendanceRepository(db),
    );
  }

  testWidgets('شاشة الافتتاح تقعد 5 ثواني والتحميل ما يزيد عليها', (tester) async {
    await tester.runAsync(boot);
    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: state,
      child: const MaterialApp(home: SplashGate(child: Text('الشاشة الرئيسية'))),
    ));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget,
        reason: 'شاشة الافتتاح ظاهرة');

    // التحميل خلص بسرعة (نص ثانية) — المفروض ما يقصّر ولا يطوّل المدة.
    state.markReady();
    await tester.pump(const Duration(seconds: 4));
    expect(find.byType(CircularProgressIndicator), findsOneWidget,
        reason: 'لسا ما كملت 5 ثواني');
    expect(find.text('الشاشة الرئيسية'), findsNothing);

    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.byType(CircularProgressIndicator), findsNothing,
        reason: 'بعد 5 ثواني الشاشة الافتتاحية تطلع');
    expect(find.text('الشاشة الرئيسية'), findsOneWidget);
  });

  testWidgets('لو التحميل أخذ أكثر من 5 ثواني، الشاشة تستنى التحميل', (tester) async {
    await tester.runAsync(boot);
    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: state,
      child: const MaterialApp(home: SplashGate(child: Text('الشاشة الرئيسية'))),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    expect(find.byType(CircularProgressIndicator), findsOneWidget,
        reason: 'الوقت كمل بس التحميل ما خلص');
    state.markReady();
    await tester.pump();
    expect(find.text('الشاشة الرئيسية'), findsOneWidget);
  });
}
