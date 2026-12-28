// صورة شاشة: خانة حساب واتساب في نموذج الزبون (اختيارية، بدون رقم).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:gpos/core/database.dart';
import 'package:gpos/data/models.dart';
import 'package:gpos/data/repositories.dart';
import 'package:gpos/state/app_state.dart';
import 'package:gpos/ui/screens/customers_screen.dart';
import 'package:gpos/ui/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final loader = FontLoader('Kufi');
    for (final file in [
      'assets/fonts/NotoKufiArabic-Regular.ttf',
      'assets/fonts/NotoKufiArabic-Medium.ttf',
      'assets/fonts/NotoKufiArabic-Bold.ttf',
      'assets/fonts/NotoKufiArabic-ExtraBold.ttf',
    ]) {
      loader.addFont(Future.value(ByteData.sublistView(File(file).readAsBytesSync())));
    }
    await loader.load();
    final latin = FontLoader('Latin')
      ..addFont(Future.value(
          ByteData.sublistView(File('assets/fonts/Roboto-Regular.ttf').readAsBytesSync())));
    await latin.load();
    // ignore: prefer_const_declarations
    final iconPath = '${Platform.environment['FLUTTER_ROOT'] ?? ''}'
        '/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    if (File(iconPath).existsSync()) {
      final icons = FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(File(iconPath).readAsBytesSync())));
      await icons.load();
    }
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
    await state.init();
    state.stopSyncLoop();
    state.currentUser = const User(id: 'u1', name: 'مدير', role: 'admin', pinHash: 'x');
    await state.customers.save(
      const Customer(id: 'c1', name: 'سالم الفيتوري', waUser: 'salem.f'),
      userName: 'مدير',
    );
    await state.customers.save(
      const Customer(id: 'c2', name: 'نورا', phone: '+218911234567', waUser: 'nora_shop'),
      userName: 'مدير',
    );
  }

  testWidgets('نموذج الزبون فيه خانة حساب واتساب', (tester) async {
    await tester.runAsync(boot);
    tester.view.physicalSize = const Size(1170, 2100);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.build(palette: state.themePalette),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, inner) => Directionality(
          textDirection: TextDirection.rtl,
          child: inner ?? const SizedBox.shrink(),
        ),
        home: const Scaffold(body: RepaintBoundary(child: CustomersScreen())),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.person_add_alt));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('حساب واتساب (اختياري)'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'حساب واتساب (اختياري)'), 'ahmed.shop');
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(find.byType(AlertDialog),
        matchesGoldenFile('goldens/customer_wa_dialog.png'));
  });
}
