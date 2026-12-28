import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'core/database.dart';
import 'data/repositories.dart';
import 'state/app_state.dart';

/// نقطة بداية التطبيق: نفتح قاعدة البيانات، نحمّل الحالة، ثم نعرض الواجهة.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final database = AppDatabase.instance;
  final state = AppState(
    db: database,
    products: ProductRepository(database),
    sales: SaleRepository(database),
    shifts: ShiftRepository(database),
    users: UserRepository(database),
    audit: AuditRepository(database),
    customers: CustomerRepository(database),
    suppliers: SupplierRepository(database),
    purchases: PurchaseRepository(database),
    expenses: ExpenseRepository(database),
    giftCards: GiftCardRepository(database),
    priceLists: PriceListRepository(database),
    promotions: PromotionRepository(database),
    purchaseOrders: PurchaseOrderRepository(database),
    batches: BatchRepository(database),
    stockCounts: StockCountRepository(database),
    deposits: DepositRepository(database),
    attendance: AttendanceRepository(database),
  );
  // التحميل يمشي بالخلف والواجهة تطلع فوراً: الشاشة الافتتاحية تعرض 5 ثواني
  // والتحميل يخلص في نفس الوقت، مو 5 ثواني + وقت التحميل.
  unawaited(state.init().catchError((Object error, StackTrace stack) {
    // لو فشل التحميل ما نعلّق المستخدم على شاشة الافتتاح.
    state.markReady();
  }));

  runApp(
    ChangeNotifierProvider<AppState>.value(
      value: state,
      child: const GPOSApp(),
    ),
  );
}
