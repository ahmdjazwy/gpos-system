// مسار بيع من الواجهة: صنف في السلة → شاشة الدفع → تأكيد → إيصال.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:gpos/core/database.dart';
import 'package:gpos/core/i18n.dart';
import 'package:gpos/data/models.dart';
import 'package:gpos/data/repositories.dart';
import 'package:gpos/state/app_state.dart';
import 'package:gpos/ui/screens/cart_sheet.dart';
import 'package:gpos/ui/screens/pay_gate_screen.dart';
import 'package:gpos/ui/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late AppState state;

  setUp(() async {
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
    await state.init();
    state.stopSyncLoop();
    state.currentUser = const User(id: 'u1', name: 'مدير', role: 'admin', pinHash: 'x');
    await state.refreshProducts();
  });

  testWidgets('بيع كاش من السلة إلى الإيصال', (tester) async {
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final product = state.productList.first;
    expect(state.addProduct(product), isNull);

    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        theme: AppTheme.build(palette: state.themePalette),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, inner) => Directionality(
          textDirection: L.isEnglish ? TextDirection.ltr : TextDirection.rtl,
          child: inner ?? const SizedBox.shrink(),
        ),
        home: const Scaffold(body: CartSheet()),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 400));

    final payButton = find.byIcon(Icons.point_of_sale);
    expect(payButton, findsOneWidget, reason: 'زر الدفع ما ظهر');
    await tester.ensureVisible(payButton);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(payButton);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(PayGateScreen), findsOneWidget);

    final paid = ((state.total + 5000) / 1000).toStringAsFixed(3);
    await tester.enterText(find.byType(TextField).first, paid);
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.textContaining('تأكيد الدفع').first);
    await tester.pump(const Duration(milliseconds: 800));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(milliseconds: 400));

    // السلة تفرّغت = البيع انسجل فعلاً (ما تفرّغت إلا بعد نجاح الحفظ)
    expect(state.cart, isEmpty, reason: 'السلة ما تفرّغت بعد البيع');
    expect(find.byType(PayGateScreen), findsNothing, reason: 'شاشة الدفع ما انقفلت');
  });

  testWidgets('تعليق فاتورة من شاشة السلة', (tester) async {
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final product = state.productList.first;
    expect(state.addProduct(product), isNull);
    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        theme: AppTheme.build(palette: state.themePalette),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, inner) => Directionality(
          textDirection: L.isEnglish ? TextDirection.ltr : TextDirection.rtl,
          child: inner ?? const SizedBox.shrink(),
        ),
        home: const Scaffold(body: CartSheet()),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 400));

    final holdButton = find.text('علّق');
    expect(holdButton, findsOneWidget, reason: 'زر التعليق ما ظهر');
    await tester.ensureVisible(holdButton);
    await tester.tap(holdButton);
    await tester.pump(const Duration(milliseconds: 400));
    // نأكد نافذة العربون بدون مبلغ
    final noDeposit = find.text('بدون عربون');
    expect(noDeposit, findsOneWidget, reason: 'نافذة التعليق ما ظهرت');
    await tester.tap(noDeposit);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 200));

    expect(state.cart, isEmpty, reason: 'السلة ما انمسحت بعد التعليق');
    expect(state.heldCarts.length, 1, reason: 'الفاتورة المعلّقة ما انحفظت');
  });
}
