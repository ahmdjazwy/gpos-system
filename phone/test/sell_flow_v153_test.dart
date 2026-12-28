// فحص شاشة البيع: ضغطة قصيرة = بيانات الصنف، ضغطة مطوّلة = للسلة،
// وشريط السلة اللي يطلع تحت ويفتح السلة، وشاشة نتيجة الدفع.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:gpos/core/database.dart';
import 'package:gpos/core/i18n.dart';
import 'package:gpos/core/money.dart';
import 'package:gpos/data/models.dart';
import 'package:gpos/data/repositories.dart';
import 'package:gpos/state/app_state.dart';
import 'package:gpos/ui/screens/cart_sheet.dart';
import 'package:gpos/ui/screens/payment_result_screen.dart';
import 'package:gpos/ui/screens/sell_screen.dart';
import 'package:gpos/ui/theme/app_theme.dart';
import 'package:gpos/core/printer_setup.dart';
import 'package:gpos/ui/widgets/price_tag_tile.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // خط عربي حقيقي عشان الصور الملتقطة تطلع بالعربي مو مربعات.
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
    // أيقونات Material عشان تطلع صح في الصور.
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
    await state.refreshProducts();
  }

  Future<void> pumpSell(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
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
        home: const Scaffold(body: RepaintBoundary(child: SellScreen())),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('ضغطة قصيرة تفتح بيانات الصنف وما تضيف للسلة', (tester) async {
    await tester.runAsync(boot);
    await pumpSell(tester);
    expect(state.cart, isEmpty);

    await tester.tap(find.text(state.visibleProducts.first.name).first);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text(L.tr('أضف للسلة')), findsWidgets, reason: 'ورقة الصنف انفتحت');
    expect(state.cart, isEmpty, reason: 'الضغطة القصيرة ما تضيف شي');
  });

  testWidgets('ضغطة مطوّلة تضيف، وشريط السلة يطلع بالعدد والإجمالي', (tester) async {
    await tester.runAsync(boot);
    await pumpSell(tester);
    expect(find.textContaining('السلة ('), findsNothing, reason: 'قبل الإضافة ما فيه شريط');

    final products = state.visibleProducts;
    final first = products[0];
    final second = products[1];

    await tester.longPress(find.text(first.name).first);
    await tester.pump(const Duration(milliseconds: 600));
    expect(state.cart.length, 1);
    expect(state.shoppingMode, isTrue, reason: 'الضغطة المطوّلة تدخّل وضع التسوق');
    expect(find.textContaining('السلة ('), findsOneWidget, reason: 'الشريط طلع بعد الإضافة');
    expect(find.text(Money.fmtCurrency(state.total)), findsWidgets, reason: 'الإجمالي ظهر');

    await tester.longPress(find.text(second.name).first);
    await tester.pump(const Duration(milliseconds: 600));
    expect(state.cart.length, 2);
    final expected = first.price + second.price;
    expect(state.total, expected, reason: 'الإجمالي = مجموع الصنفين');

    // الشريط يفتح السلة.
    await tester.tap(find.textContaining('السلة (').first);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(CartSheet), findsOneWidget, reason: 'السلة انفتحت من الشريط');
    // نترك استعلامات قاعدة البيانات تخلص قبل ما نفكّ الشجرة.
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 150));
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('وضع التسوق: الكمية تظهر على البطاقة و+/- تعدّل من الشاشة', (tester) async {
    await tester.runAsync(boot);
    await pumpSell(tester);
    final product = state.visibleProducts.first;

    await tester.longPress(find.text(product.name).first);
    await tester.pump(const Duration(milliseconds: 500));
    expect(state.shoppingMode, isTrue);
    expect(find.text(L.tr('وضع التسوق: عدّل الكمية من البطاقة بـ − و +')), findsOneWidget,
        reason: 'شريط وضع التسوق ظاهر');

    final card = find.byType(PriceTagTile).first;
    expect(find.descendant(of: card, matching: find.byIcon(Icons.add)), findsOneWidget,
        reason: 'زر + على البطاقة');
    expect(find.descendant(of: card, matching: find.byIcon(Icons.remove)), findsOneWidget,
        reason: 'زر − على البطاقة');

    // نزيد وحدة من البطاقة نفسها.
    await tester.tap(find.descendant(of: card, matching: find.byIcon(Icons.add)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.cart.first.qty, 2, reason: 'الكمية صارت 2 من الشاشة');

    // ننقص لين تخلص، والوضع يطلع لوحده.
    await tester.tap(find.descendant(of: card, matching: find.byIcon(Icons.remove)));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.descendant(of: card, matching: find.byIcon(Icons.remove)));
    await tester.pump(const Duration(milliseconds: 200));
    expect(state.cart, isEmpty);
    expect(state.shoppingMode, isFalse, reason: 'طلع من وضع التسوق لما فرغت السلة');

    // ونقدر نطلع منه يدوياً كمان.
    await tester.longPress(find.text(product.name).first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(state.shoppingMode, isTrue);
    await tester.tap(find.text(L.tr('إنهاء')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.shoppingMode, isFalse, reason: 'زر إنهاء يطلّع من الوضع');
    expect(state.cart.length, 1, reason: 'الأصناف باقية في السلة');

    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 150));
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('شاشة نتيجة الدفع: تأكيد، ورفض', (tester) async {
    await tester.runAsync(boot);
    await pumpSell(tester);
    final product = state.visibleProducts.first;
    state.addProduct(product);
    await tester.pump();

    // نجاح.
    final sale = (await tester.runAsync(
        () => state.checkout(payMethod: 'كاش', paid: state.total, change: 0)))!;
    await tester.pump();
    showPaymentResult(tester.element(find.byType(SellScreen)), ok: true, sale: sale);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(L.tr('تم تأكيد الدفع')), findsOneWidget);
    expect(find.text(L.tr('طباعة الإيصال')), findsOneWidget);
    await tester.tap(find.text(L.tr('بيع جديد')));
    await tester.pump(const Duration(milliseconds: 400));

    // فشل.
    showPaymentResult(tester.element(find.byType(SellScreen)),
        ok: false, message: 'تعذر إتمام البيع: تجربة');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(L.tr('تم رفض الدفع')), findsOneWidget);
    expect(find.text(L.tr('إعادة المحاولة')), findsOneWidget);
    await tester.tap(find.text(L.tr('رجوع للسلة')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(L.tr('تم رفض الدفع')), findsNothing, reason: 'الشاشة اتقفلت');
    // نترك استعلامات قاعدة البيانات تخلص قبل ما نفكّ الشجرة.
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 150));
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('الباركود في شاشة البيع يدخل السلة مو المخزون', (tester) async {
    await tester.runAsync(boot);
    await pumpSell(tester);
    final product = state.visibleProducts.first;
    // نحط باركود للصنف الأول عشان نمسحه.
    await tester.runAsync(
        () => state.products.save(product.copyWith(barcode: '2000000000017'), userName: 'admin'));
    await tester.runAsync(() => state.refreshProducts());
    await tester.pump();

    final stockBefore = product.stock;
    expect(state.cart, isEmpty);

    await tester.runAsync(
        () => handleScannedCode(tester.element(find.byType(SellScreen)), '2000000000017'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(state.cart.length, 1, reason: 'الصنف دخل السلة');
    expect(state.cart.first.productId, product.id);
    final after = state.productList.firstWhere((p) => p.id == product.id);
    expect(after.stock, stockBefore, reason: 'المخزون ما نقص قبل البيع');
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('شاشة إتمام البيع تبيّن الطابعة الحالية وتسمح بتغييرها', (tester) async {
    await tester.runAsync(boot);
    await pumpSell(tester);
    state.addProduct(state.visibleProducts.first);
    await tester.pump();
    final sale = (await tester.runAsync(
        () => state.checkout(payMethod: 'كاش', paid: state.total, change: 0)))!;
    await tester.pump();

    showDialog<void>(
      context: tester.element(find.byType(SellScreen)),
      builder: (_) => ReceiptDialog(sale: sale, footer: 'شكراً'),
    );
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.textContaining(L.tr('الطابعة:')), findsOneWidget,
        reason: 'الطابعة الحالية ظاهرة قبل الطباعة');
    expect(find.textContaining(L.tr('نافذة طباعة النظام')), findsWidgets,
        reason: 'لو ما فيه طابعة محفوظة يبان إنها نافذة النظام');
    expect(find.text(L.tr('تغيير الطابعة')), findsOneWidget);
    expect(find.text(L.tr('طباعة')), findsOneWidget);

    // نحفظ طابعة، لازم تبان بالاسم.
    await tester.runAsync(() => state.saveSetting(kPrinterSetting, 'Xprinter XP-80'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('Xprinter XP-80'), findsOneWidget,
        reason: 'اسم الطابعة المحفوظة ظاهر');

    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 150));
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('اسم وهاتف الزبون في السلة: ينحفظ كزبون جديد ويروح للفاتورة', (tester) async {
    await tester.runAsync(boot);
    await pumpSell(tester);
    state.addProduct(state.visibleProducts.first);
    await tester.pump();

    state.setCartCustomerContact(name: 'سالم الفيتوري', phone: '0912345678');
    await tester.pump();

    final sale = (await tester.runAsync(() => state.checkout(
          payMethod: 'كاش',
          paid: state.total,
          change: 0,
        )))!;
    await tester.pump();

    expect(sale.customerId, isNotNull, reason: 'الفاتورة مربوطة بزبون');
    final customers = (await tester.runAsync(() => state.customers.all()))!;
    final saved = customers.where((item) => item.id == sale.customerId).toList();
    expect(saved, hasLength(1), reason: 'الزبون انضاف لقائمة الزبائن');
    expect(saved.first.name, 'سالم الفيتوري');
    expect(saved.first.phone, '0912345678', reason: 'الهاتف محفوظ للواتساب');

    // بيعة بدون اسم ولا هاتف تكمل عادي.
    state.addProduct(state.visibleProducts.first);
    await tester.pump();
    final walkIn = (await tester.runAsync(() => state.checkout(
          payMethod: 'كاش',
          paid: state.total,
          change: 0,
        )))!;
    expect(walkIn.customerId, isNull, reason: 'الزبون العابر بدون بيانات يكمل');

    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 150));
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('صور الشاشة: قبل الإضافة، بعد صنفين، والسلة', (tester) async {
    await tester.runAsync(boot);
    await pumpSell(tester);
    await tester.pump();
    await expectLater(find.byType(SellScreen), matchesGoldenFile('goldens/sell_before.png'));

    final products = state.visibleProducts;
    await tester.longPress(find.text(products[0].name).first);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.longPress(find.text(products[1].name).first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await expectLater(find.byType(SellScreen), matchesGoldenFile('goldens/sell_after_two.png'));

    await tester.tap(find.textContaining('السلة (').first);
    await tester.pump(const Duration(milliseconds: 700));
    // نكتب اسم وهاتف الزبون عشان تبان في الصورة.
    await tester.enterText(
        find.widgetWithText(TextFormField, L.tr('اسم الزبون (اختياري)')).first, 'سالم الفيتوري');
    await tester.enterText(
        find.widgetWithText(TextFormField, L.tr('رقم الهاتف (للواتساب)')).first, '0912345678');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await expectLater(
        find.byType(MaterialApp), matchesGoldenFile('goldens/cart_sheet.png'));

    await tester.pump(const Duration(milliseconds: 100));
    final sale = (await tester.runAsync(
        () => state.checkout(payMethod: 'كاش', paid: state.total, change: 0)))!;
    showPaymentResult(tester.element(find.byType(CartSheet)), ok: true, sale: sale);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 100));
    await expectLater(
        find.byType(Dialog), matchesGoldenFile('goldens/payment_confirmed.png'));
    // نترك استعلامات قاعدة البيانات تخلص قبل ما نفكّ الشجرة.
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 150));
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
