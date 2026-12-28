import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/database.dart';
import '../core/license.dart';
import '../core/money.dart';
import '../core/i18n.dart';
import '../core/pin.dart';
import '../core/sync.dart';
import '../data/models.dart';
import '../data/repositories.dart';

/// حالة التطبيق المشتركة: المستخدم الحالي، الأصناف، السلة، الوردية، الإعدادات.
class AppState extends ChangeNotifier {
  AppState({
    required this.db,
    required this.products,
    required this.sales,
    required this.shifts,
    required this.users,
    required this.audit,
    required this.customers,
    required this.suppliers,
    required this.purchases,
    required this.expenses,
    required this.giftCards,
    required this.priceLists,
    required this.promotions,
    required this.purchaseOrders,
    required this.batches,
    required this.stockCounts,
    required this.deposits,
    required this.attendance,
  });

  final AppDatabase db;
  final ProductRepository products;
  final SaleRepository sales;
  final ShiftRepository shifts;
  final UserRepository users;
  final AuditRepository audit;
  final CustomerRepository customers;
  final SupplierRepository suppliers;
  final PurchaseRepository purchases;
  final ExpenseRepository expenses;
  final GiftCardRepository giftCards;
  final PriceListRepository priceLists;
  final PromotionRepository promotions;
  final PurchaseOrderRepository purchaseOrders;
  final BatchRepository batches;
  final StockCountRepository stockCounts;
  final DepositRepository deposits;
  final AttendanceRepository attendance;

  /// محرّك المزامنة بين جهازين (بدون إنترنت).
  late final SyncService sync = SyncService(db);

  /// مؤقّت المزامنة التلقائية كل 10 ثواني.
  Timer? _syncTimer;
  bool _syncing = false;

  User? currentUser;
  List<Product> productList = [];
  List<CartLine> cart = [];

  /// وضع التسوق: يبدأ بالضغطة المطوّلة، وتظهر فيه أزرار +/- على بطاقات الأصناف.
  bool shoppingMode = false;

  /// اسم وهاتف الزبون لهذي الفاتورة بس (اختياري، ويكفي للواتساب).
  String cartCustomerName = '';
  String cartCustomerPhone = '';

  void setCartCustomerContact({String? name, String? phone}) {
    if (name != null) cartCustomerName = name.trim();
    if (phone != null) cartCustomerPhone = phone.trim();
    notifyListeners();
  }

  /// يزيد كل ما تغيّر شي يأثر على نبض اليوم (بيع، استرجاع، تعليق، استرجاع معلّقة).
  /// نبض اليوم يستخدمه كمفتاح بدل ما يعيد قراءة الأرقام مع كل ضغطة في السلة.
  int pulseToken = 0;
  /// فواتير معلّقة محفوظة (تشتغل بدون إنترنت وتبقى بعد إغلاق التطبيق).
  List<HeldCart> heldCarts = [];
  /// العربون المتاح (المحصّل ولم يُخصم بعد).
  List<Deposit> openDeposits = [];
  /// العربون المختار ليُخصم من الفاتورة الحالية.
  List<String> depositIds = [];
  Shift? activeShift;
  Map<String, String> settings = {};
  String searchQuery = '';
  String? categoryFilter;
  int discount = 0;
  /// نوع التسليم: فوري / استلام لاحق / توصيل.
  String fulfillment = 'none';
  /// أجور التوصيل بالملّيم (تُطبّق فقط لو التسليم توصيل).
  int deliveryFee = 0;
  /// عنوان التوصيل (يُحفظ مع الفاتورة ويُرسل للمندوب).
  String deliveryAddress = '';
  bool busy = false;
  /// حالة الترخيص (تجربة 14 يوم أو مفتاح مفعّل).
  LicenseStatus licenseStatus =
      const LicenseStatus(licensed: false, trialDaysLeft: License.trialDays, clockTampered: false);

  /// الزبون المختار للسلة (يحدد قائمة السعر ونقاط الولاء).
  Customer? cartCustomer;
  Map<String, int> _tierPrices = {};
  List<Promotion> _activePromos = [];

  bool get isLoggedIn => currentUser != null;
  bool get isAdmin => currentUser?.isAdmin ?? false;

  /// لغة الواجهة: ar أو en.
  String get appLocale => settings['app_locale'] == 'en' ? 'en' : 'ar';

  Future<void> setAppLocale(String value) async {
    await saveSetting('app_locale', value == 'en' ? 'en' : 'ar');
    notifyListeners();
  }

  /// الثيم المختار: light / navy / emerald.
  String get themePalette => settings['theme_palette'] ?? 'light';

  Future<void> setThemePalette(String palette) async {
    await saveSetting('theme_palette', palette);
    notifyListeners();
  }

  String get storeName => settings['store_name'] ?? 'متجري';
  String get receiptFooter => settings['receipt_footer'] ?? 'شكراً لزيارتكم';
  List<String> get wallets =>
      (settings['wallets'] ?? '').split('|').where((w) => w.trim().isNotEmpty).toList();

  // -------------------------------------------------------------- التهيئة

  /// خلص التحميل الأولي؟ الشاشة الافتتاحية تستنى هالعلم مع مؤقت الـ5 ثواني.
  bool isReady = false;

  /// يعلّم إن التحميل خلص (أو فشل) عشان الشاشة الافتتاحية تعرف تطلع.
  void markReady() {
    if (isReady) return;
    isReady = true;
    notifyListeners();
  }

  Future<void> init() async {
    settings = await db.allSettings();
    await _refreshLicense();
    await refreshProducts();
    activeShift = await shifts.active();
    _loadHeldCarts();
    await _loadDeposits();
    await _startSyncIfEnabled();
    startSyncLoop();
    markReady();
  }

  /// يقرأ/يحدّث بصمة الترخيص: أول تشغيل، آخر وقت شفناه، والمفتاح.
  Future<void> _refreshLicense() async {
    final now = DateTime.now();
    final nowTs = now.millisecondsSinceEpoch;
    var firstRun = int.tryParse(settings['first_run_ts'] ?? '') ?? 0;
    if (firstRun == 0) {
      firstRun = nowTs;
      await saveSetting('first_run_ts', '$nowTs');
    }
    final lastSeen = int.tryParse(settings['last_seen_ts'] ?? '') ?? 0;
    licenseStatus = License.evaluate(
      firstRunTs: firstRun,
      lastSeenTs: lastSeen,
      key: settings['license_key'] ?? '',
      now: now,
    );
    if (nowTs > lastSeen) await saveSetting('last_seen_ts', '$nowTs');
  }

  /// تفعيل بمفتاح شراء (يتحقق محلياً بدون إنترنت).
  Future<bool> activateLicense(String key) async {
    if (!License.isValidKey(key)) return false;
    await saveSetting('license_key', key.trim().toUpperCase());
    await _refreshLicense();
    notifyListeners();
    return true;
  }

  Future<void> refreshProducts() async {
    productList = await products.all(onlyActive: true);
    notifyListeners();
  }

  Future<void> saveSetting(String key, String value) async {
    await db.putSetting(key, value);
    settings = await db.allSettings();
    notifyListeners();
  }

  // --------------------------------------------------------------- الدخول

  /// قفل الدخول بعد محاولات خاطئة: 5 محاولات = قفل 5 دقائق.
  static const int maxLoginAttempts = 5;
  static const int lockMinutes = 5;

  Future<String?> login(String userId, String pin) async {
    final user = await users.findById(userId);
    if (user == null) return 'المستخدم غير موجود';
    final lockTs = int.tryParse(settings['lock_$userId'] ?? '') ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (lockTs > now) {
      final left = ((lockTs - now) / 60000).ceil();
      return 'الحساب مقفل، جرّب بعد $left دقيقة';
    }
    if (!Pin.verify(user.pinHash, pin)) {
      final fails = (int.tryParse(settings['fails_$userId'] ?? '') ?? 0) + 1;
      if (fails >= maxLoginAttempts) {
        await saveSetting('fails_$userId', '0');
        await saveSetting(
            'lock_$userId', '${now + const Duration(minutes: lockMinutes).inMilliseconds}');
        return 'تم قفل الحساب $lockMinutes دقائق بعد $maxLoginAttempts محاولات خاطئة';
      }
      await saveSetting('fails_$userId', '$fails');
      return 'الرقم السري غير صحيح (محاولة $fails من $maxLoginAttempts)';
    }
    await saveSetting('fails_$userId', '0');
    await saveSetting('lock_$userId', '0');
    currentUser = user;
    notifyListeners();
    return null;
  }

  void logout() {
    currentUser = null;
    cart = [];
    discount = 0;
    notifyListeners();
  }

  // ---------------------------------------------------------------- السلة

  List<String> get categories {
    final seen = <String>{};
    for (final product in productList) {
      seen.add(product.category);
    }
    final list = seen.toList()..sort();
    return list;
  }

  List<Product> get visibleProducts {
    final query = searchQuery.trim();
    return Product.favoritesFirst(productList.where((product) {
      final matchesCategory = categoryFilter == null || product.category == categoryFilter;
      if (!matchesCategory) return false;
      if (query.isEmpty) return true;
      return product.name.contains(query) ||
          (product.barcode ?? '').contains(query);
    }).toList());
  }

  int get subtotal => cart.fold(0, (sum, line) => sum + line.lineTotal);
  int get deliveryFeeApplied => fulfillment == 'delivery' ? deliveryFee : 0;

  int get total => subtotal - discount.clamp(0, subtotal) + deliveryFeeApplied;
  double get cartCount => cart.fold(0, (sum, line) => sum + line.qty);

  /// منع البيع عند صفر مخزون (يمكن إيقافه من الإعدادات أو لصنف معيّن).
  bool get blockZeroStock => (settings['block_zero_stock'] ?? '1') == '1';

  /// الكمية المتاحة فعلاً لهذا الصنف (المخزون ناقص اللي في السلة).
  double stockLeftFor(Product product) {
    final index = cart.indexWhere((line) => line.productId == product.id);
    final inCart = index < 0 ? 0.0 : cart[index].qty;
    return product.stock - inCart;
  }

  /// لو الصنف ممنوع بيعه الآن يرجّع رسالة، وإلا null.
  String? sellBlockReason(Product product, {double qty = 1}) {
    if (!product.trackStock || product.allowOversell) return null;
    if (!blockZeroStock) return null;
    final left = stockLeftFor(product);
    if (left <= 0) return '${L.tr('خلص من المخزون:')} ${product.name}';
    if (qty > left) {
      return '${L.tr('المتوفر من')} ${product.name} ${L.tr('هو')} '
          '${left % 1 == 0 ? left.toStringAsFixed(0) : left.toStringAsFixed(2)}';
    }
    return null;
  }

  /// يرجّع رسالة لو الصنف ما انضاف، أو null لو انضاف.
  String? addProduct(Product product, {double qty = 1}) {
    if (product.unavailable) return L.tr('الصنف موقوف من البيع');
    final blocked = sellBlockReason(product, qty: qty);
    if (blocked != null) return blocked;
    final index = cart.indexWhere((line) => line.productId == product.id);
    if (index >= 0) {
      cart[index].qty += qty;
    } else {
      cart.add(CartLine(
        productId: product.id,
        name: product.name,
        price: product.price,
        cost: product.cost,
        category: product.category,
        qty: qty,
      ));
    }
    _reprice();
    notifyListeners();
    return null;
  }

  // ------------------------------------------------------------- المزامنة

  bool get syncEnabled => settings['sync_enabled'] == '1';

  Future<void> _startSyncIfEnabled() async {
    if (!syncEnabled) return;
    try {
      await sync.startServer();
    } catch (_) {
      // المنفذ مشغول أو الشبكة مطفية — التطبيق يكمل بدون مزامنة.
    }
  }

  Future<void> setSyncEnabled(bool value) async {
    await saveSetting('sync_enabled', value ? '1' : '0');
    if (value) {
      await _startSyncIfEnabled();
      startSyncLoop();
    } else {
      stopSyncLoop();
      await sync.stopServer();
    }
  }

  /// يشغّل المزامنة التلقائية كل 10 ثواني (لو المزامنة مفعّلة وفيه عنوان محفوظ).
  void startSyncLoop() {
    _syncTimer?.cancel();
    _syncTimer = null;
    if (!syncEnabled) return;
    if ((settings['sync_peer_host'] ?? '').trim().isEmpty) return;
    _syncTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      autoSyncQuietly();
    });
  }

  void stopSyncLoop() {
    _syncTimer?.cancel();
    _syncTimer = null;
  }

  bool get syncLoopRunning => _syncTimer != null;

  @override
  void dispose() {
    _syncTimer?.cancel();
    super.dispose();
  }

  /// مزامنة الآن مع جهاز ثاني بالعنوان المعطى.
  Future<SyncResult> syncNow(String host) async {
    final target = host.trim();
    if (target.isEmpty) throw StateError('اكتب عنوان الجهاز الثاني');
    final result = await sync.syncWith(host: target);
    await refreshProducts();
    notifyListeners();
    return result;
  }

  /// مزامنة تلقائية بعد البيع (تفشل بصمت لو الجهاز الثاني ما موجود).
  Future<void> autoSyncQuietly() async {
    if (!syncEnabled || _syncing) return;
    final host = settings['sync_peer_host'] ?? '';
    if (host.trim().isEmpty) return;
    _syncing = true;
    try {
      final result = await sync.syncWith(host: host.trim());
      // نحدّث الأصناف بس لو فعلاً جاء شي جديد (عشان الشاشة ما تتحرك كل 10 ثواني).
      if (result.pulled > 0) {
        await refreshProducts();
        notifyListeners();
      }
    } catch (_) {
      // ما فيه اتصال — البيع تم عادي والبيانات تتبادل لما يرجع الرابط.
    } finally {
      _syncing = false;
    }
  }

  // ----------------------------------------------------------------- العربون

  Future<void> _loadDeposits() async {
    try {
      openDeposits = await deposits.open();
      depositIds =
          depositIds.where((id) => openDeposits.any((deposit) => deposit.id == id)).toList();
    } catch (_) {
      openDeposits = [];
    }
  }

  /// العربون اللي ينفع لهذه الفاتورة: عربون بدون زبون، أو عربون نفس الزبون.
  List<Deposit> get availableDeposits {
    final customer = cartCustomer;
    if (customer == null) {
      return openDeposits.where((deposit) => deposit.customerId == null).toList();
    }
    return openDeposits
        .where((deposit) => deposit.customerId == null || deposit.customerId == customer.id)
        .toList();
  }

  int get depositTotal {
    var sum = 0;
    for (final id in depositIds) {
      final match = openDeposits.where((deposit) => deposit.id == id);
      if (match.isNotEmpty) sum += match.first.amount;
    }
    return sum;
  }

  void toggleDeposit(String id) {
    if (depositIds.contains(id)) {
      depositIds = [...depositIds]..remove(id);
    } else {
      depositIds = [...depositIds, id];
    }
    notifyListeners();
  }

  void clearDeposits() {
    depositIds = [];
    notifyListeners();
  }

  /// تحصيل عربون جديد (نقداً، يدخل درج الوردية).
  Future<Deposit> takeDeposit({
    required int amount,
    String? customerId,
    String? customerName,
    String? note,
    String? heldId,
  }) async {
    final user = currentUser;
    if (user == null) throw StateError('لا يوجد مستخدم');
    final deposit = await deposits.take(
      amount: amount,
      user: user,
      shift: activeShift,
      customerId: customerId,
      customerName: customerName,
      note: note,
      heldId: heldId,
    );
    await _loadDeposits();
    notifyListeners();
    return deposit;
  }

  Future<void> deleteDeposit(String id) async {
    final user = currentUser;
    if (user == null) throw StateError('لا يوجد مستخدم');
    await deposits.remove(id, user: user);
    depositIds = depositIds.where((item) => item != id).toList();
    await _loadDeposits();
    notifyListeners();
  }

  /// مجموع العربون المحصّل لفاتورة معلّقة معيّنة.
  int depositForHeld(String heldId) {
    var sum = 0;
    for (final deposit in openDeposits) {
      if (deposit.heldId == heldId) sum += deposit.amount;
    }
    return sum;
  }

  // ------------------------------------------------------ الفواتير المعلّقة

  void _loadHeldCarts() {
    final raw = settings['held_carts'];
    if (raw == null || raw.trim().isEmpty) {
      heldCarts = [];
      return;
    }
    try {
      final list = jsonDecode(raw) as List;
      heldCarts = [
        for (final item in list) HeldCart.fromJson(Map<String, Object?>.from(item as Map)),
      ];
    } catch (_) {
      heldCarts = [];
    }
  }

  Future<void> _saveHeldCarts() async {
    await saveSetting('held_carts', jsonEncode([for (final cart in heldCarts) cart.toJson()]));
  }

  /// يعلّق السلة الحالية ويفرّغ الشاشة لزبون جديد. يرجّع الفاتورة المعلّقة.
  Future<HeldCart?> holdCurrentCart({String? label}) async {
    if (cart.isEmpty) return null;
    final now = DateTime.now().millisecondsSinceEpoch;
    final held = HeldCart(
      id: 'h$now',
      label: (label == null || label.trim().isEmpty)
          ? '${L.tr('فاتورة')} ${heldCarts.length + 1}'
          : label.trim(),
      createdAt: now,
      lines: [
        for (final line in cart)
          CartLine(
            productId: line.productId,
            name: line.name,
            price: line.price,
            cost: line.cost,
            qty: line.qty,
            note: line.note,
            promoName: line.promoName,
            category: line.category,
          ),
      ],
      customerId: cartCustomer?.id,
      customerName: cartCustomer?.name,
      discount: discount,
      fulfillment: fulfillment,
      deliveryFee: deliveryFee,
    );
    heldCarts = [...heldCarts, held];
    clearCart();
    pulseToken++;
    await _saveHeldCarts();
    notifyListeners();
    return held;
  }

  /// يرجع لفاتورة معلّقة. لو فيه سلة مفتوحة يعلّقها أول عشان ما تضيع.
  Future<void> resumeHeldCart(String id) async {
    final index = heldCarts.indexWhere((held) => held.id == id);
    if (index < 0) return;
    final held = heldCarts[index];
    if (cart.isNotEmpty) await holdCurrentCart();
    heldCarts = [...heldCarts]..removeWhere((item) => item.id == held.id);
    pulseToken++;
    cart = [
      for (final line in held.lines)
        CartLine(
          productId: line.productId,
          name: line.name,
          price: line.price,
          cost: line.cost,
          qty: line.qty,
          note: line.note,
          promoName: line.promoName,
          category: line.category,
        ),
    ];
    discount = held.discount;
    fulfillment = held.fulfillment;
    deliveryFee = held.deliveryFee;
    if (held.customerId != null) {
      final all = await customers.all();
      final match = all.where((c) => c.id == held.customerId);
      cartCustomer = match.isEmpty ? null : match.first;
    } else {
      cartCustomer = null;
    }
    // عربون هذه الفاتورة يتحدد تلقائياً لما ترجع لها.
    await _loadDeposits();
    depositIds = [
      for (final deposit in openDeposits)
        if (deposit.heldId == held.id) deposit.id,
    ];
    await _saveHeldCarts();
    notifyListeners();
  }

  /// يحذف فاتورة معلّقة بدون ما يرجع لها.
  Future<void> deleteHeldCart(String id) async {
    heldCarts = [...heldCarts]..removeWhere((item) => item.id == id);
    await _saveHeldCarts();
    notifyListeners();
  }

  void changeQty(String productId, double delta) {
    final index = cart.indexWhere((line) => line.productId == productId);
    if (index < 0) return;
    cart[index].qty += delta;
    if (cart[index].qty <= 0) cart.removeAt(index);
    if (cart.isEmpty) shoppingMode = false;
    _reprice();
    notifyListeners();
  }

  /// يدخل/يطلع من وضع التسوق (الضغطة المطوّلة تدخّله).
  void setShoppingMode(bool on) {
    if (shoppingMode == on) return;
    shoppingMode = on && cart.isNotEmpty;
    notifyListeners();
  }

  void removeLine(String productId) {
    cart.removeWhere((line) => line.productId == productId);
    if (cart.isEmpty) shoppingMode = false;
    notifyListeners();
  }

  void setNote(String productId, String? note) {
    final index = cart.indexWhere((line) => line.productId == productId);
    if (index < 0) return;
    cart[index].note = (note == null || note.trim().isEmpty) ? null : note.trim();
    notifyListeners();
  }

  /// يختار الزبون للسلة ويعيد تسعير الأسطر حسب قائمة سعره والعروض.
  Future<void> setCartCustomer(Customer? customer) async {
    cartCustomer = customer;
    cartCustomerName = customer?.name ?? '';
    cartCustomerPhone = customer?.phone ?? '';
    _tierPrices = customer == null ? {} : await priceLists.pricesForTier(customer.tier);
    _activePromos = (await promotions.all(activeOnly: true))
        .where((promo) => promo.liveAt(DateTime.now()))
        .toList();
    _reprice();
    notifyListeners();
  }

  /// إعادة تحميل الأسعار والعروض ثم تسعير السلة (بعد تعديل عرض أو سعر).
  Future<void> reloadPricing() async {
    _tierPrices = cartCustomer == null ? {} : await priceLists.pricesForTier(cartCustomer!.tier);
    _activePromos = (await promotions.all(activeOnly: true))
        .where((promo) => promo.liveAt(DateTime.now()))
        .toList();
    _reprice();
    notifyListeners();
  }

  /// السعر الفعلي لسطر: قائمة سعر الزبون ثم العرض التلقائي.
  void _reprice() {
    for (final line in cart) {
      if (line.productId.isEmpty) continue; // مبلغ حر: سعره ثابت
      var price = _tierPrices[line.productId] ?? line.basePrice;
      String? promoName;
      for (final promo in _activePromos) {
        final matches = (promo.productId != null && promo.productId == line.productId) ||
            (promo.category != null &&
                promo.category!.isNotEmpty &&
                promo.category == line.category);
        if (!matches) continue;
        if (line.qty + 0.0001 < promo.minQty) continue;
        price = (price * (1 - promo.percentOff / 100)).round();
        promoName = promo.name;
        break;
      }
      line.price = price;
      line.promoName = promoName;
    }
  }

  void setDiscount(int value) {
    discount = value.clamp(0, subtotal);
    notifyListeners();
  }

  void clearCart() {
    cart = [];
    discount = 0;
    cartCustomer = null;
    cartCustomerName = '';
    cartCustomerPhone = '';
    fulfillment = 'none';
    deliveryFee = 0;
    deliveryAddress = '';
    _tierPrices = {};
    notifyListeners();
  }

  void setFulfillment(String value) {
    fulfillment = const ['pickup', 'delivery'].contains(value) ? value : 'none';
    if (fulfillment != 'delivery') {
      deliveryFee = 0;
      deliveryAddress = '';
    }
    notifyListeners();
  }

  void setDeliveryFee(int value) {
    deliveryFee = value < 0 ? 0 : value;
    notifyListeners();
  }

  void setDeliveryAddress(String value) {
    deliveryAddress = value;
  }

  /// نبض اليوم: أرقام سريعة تظهر للمالك أول ما يفتح البرنامج.
  Future<DayPulse> dayPulse() async {
    final now = DateTime.now();
    final startHour = int.tryParse(settings['day_start_hour'] ?? '0') ?? 0;
    var from = DateTime(now.year, now.month, now.day, startHour);
    if (from.isAfter(now)) from = from.subtract(const Duration(days: 1));
    final to = now.add(const Duration(minutes: 1));
    final span = to.millisecondsSinceEpoch - from.millisecondsSinceEpoch;
    final today = await sales.summary(
      from: from.millisecondsSinceEpoch,
      to: to.millisecondsSinceEpoch,
    );
    var yesterdayRevenue = 0;
    try {
      final yesterday = await sales.summary(
        from: from.millisecondsSinceEpoch - span,
        to: from.millisecondsSinceEpoch,
      );
      yesterdayRevenue = yesterday.netRevenue;
    } catch (_) {
      yesterdayRevenue = 0;
    }
    var cash = 0;
    final shift = activeShift;
    if (shift != null) {
      try {
        cash = await shifts.expectedCash(shift);
      } catch (_) {
        cash = 0;
      }
    } else {
      cash = today.byPayMethod['كاش'] ?? 0;
    }
    var unpaidCount = 0;
    var unpaidTotal = 0;
    try {
      final debts = await customers.aging();
      unpaidCount = debts.length;
      unpaidTotal = debts.fold<int>(0, (sum, item) => sum + item.balance);
    } catch (_) {
      unpaidCount = 0;
    }
    final lowStock = productList.where((product) => product.lowStock).length;
    final expiring = productList
        .where((product) => product.isExpired || product.isExpiringSoon)
        .length;
    return DayPulse(
      salesCount: today.count,
      revenue: today.netRevenue,
      yesterdayRevenue: yesterdayRevenue,
      cashInDrawer: cash,
      unpaidCount: unpaidCount,
      unpaidTotal: unpaidTotal,
      lowStockCount: lowStock,
      expiringCount: expiring,
    );
  }

  /// ملخص اليوم للمالك: مبيعات، ربح، كاش في الدرج، مصروفات، ديون، أصناف ناقصة.
  Future<DailySummary> todaySummary() async {
    final now = DateTime.now();
    final startHour = int.tryParse(settings['day_start_hour'] ?? '0') ?? 0;
    var from = DateTime(now.year, now.month, now.day, startHour);
    if (from.isAfter(now)) from = from.subtract(const Duration(days: 1));
    final to = now.add(const Duration(minutes: 1));
    final summary = await sales.summary(
      from: from.millisecondsSinceEpoch,
      to: to.millisecondsSinceEpoch,
    );
    var cash = 0;
    final shift = activeShift;
    if (shift != null) {
      try {
        cash = await shifts.expectedCash(shift);
      } catch (_) {
        cash = 0;
      }
    } else {
      cash = summary.byPayMethod['كاش'] ?? 0;
    }
    var expenses = 0;
    try {
      expenses = await this.expenses.totalSince(from.millisecondsSinceEpoch);
    } catch (_) {
      expenses = 0;
    }
    var newDebts = 0;
    try {
      newDebts = await sales.debtTotalSince(from.millisecondsSinceEpoch);
    } catch (_) {
      newDebts = 0;
    }
    final lowStock = [
      for (final product in productList)
        if (product.lowStock) product.name,
    ];
    return DailySummary(
      date: now,
      salesCount: summary.count,
      revenue: summary.netRevenue,
      profit: summary.profit,
      cashInDrawer: cash,
      expenses: expenses,
      newDebts: newDebts,
      lowStock: lowStock,
    );
  }

  /// سطر مبلغ حر: خدمة أو طلب خاص بدون صنف في المخزون.
  void addOpenLine({required String name, required int price}) {
    if (price <= 0) return;
    cart.add(CartLine(
      productId: '',
      name: name.trim().isEmpty ? 'مبلغ حر' : name.trim(),
      price: price,
      cost: 0,
      qty: 1,
    ));
    notifyListeners();
  }

  /// أقصى نسبة خصم للكاشير قبل ما يحتاج موافقة مدير.
  double get staffMaxDiscountPercent =>
      double.tryParse(settings['staff_max_discount_pct'] ?? '10') ?? 10;

  /// هل الخصم الحالي يحتاج موافقة مدير؟
  bool get discountNeedsApproval {
    if (isAdmin) return false;
    final sub = subtotal;
    if (sub <= 0) return false;
    return discount * 100 > sub * staffMaxDiscountPercent;
  }

  /// يتحقق من رقم مدير (أي مستخدم دوره admin) للموافقة على الخصم.
  Future<bool> verifyAdminPin(String pin) async {
    final all = await users.all();
    for (final user in all) {
      if (user.isAdmin && user.active && Pin.verify(user.pinHash, pin)) return true;
    }
    return false;
  }

  void setSearch(String value) {
    searchQuery = value;
    notifyListeners();
  }

  void setCategory(String? value) {
    categoryFilter = value;
    notifyListeners();
  }

  // ------------------------------------------------------------- الفواتير

  Future<Sale> checkout({
    required String payMethod,
    required int paid,
    String? customerId,
    String? giftCardId,
    int? change,
    double pointsToRedeem = 0,
    String fulfillment = 'none',
    int deliveryFee = 0,
    Map<String, int> payments = const {},
  }) async {
    final user = currentUser;
    if (user == null) throw StateError('لا يوجد مستخدم');
    if (!licenseStatus.canSell) throw StateError(licenseStatus.label);
    busy = true;
    notifyListeners();
    try {
      // اسم/هاتف مكتوب بالسلة بدون زبون محفوظ: نضيفه لقائمة الزبائن عشان
      // الفاتورة والواتساب يلاقونه بعدين.
      var effectiveCustomerId = customerId;
      final typedPhone = cartCustomerPhone.trim();
      final typedName = cartCustomerName.trim();
      if ((effectiveCustomerId == null || effectiveCustomerId.isEmpty) &&
          (typedPhone.isNotEmpty || typedName.isNotEmpty)) {
        try {
          final all = await customers.all();
          var match = typedPhone.isEmpty
              ? const <Customer>[]
              : all.where((item) => (item.phone ?? '').trim() == typedPhone).toList();
          if (match.isEmpty) {
            final created = Customer(
              id: newId('cu'),
              name: typedName.isEmpty ? typedPhone : typedName,
              phone: typedPhone.isEmpty ? null : typedPhone,
            );
            await customers.save(created, userName: user.name);
            match = [created];
          }
          effectiveCustomerId = match.first.id;
        } catch (_) {
          // لو فشل الحفظ ما نمنع البيع.
        }
      }

      final sale = await sales.commit(
        lines: cart,
        discount: discount,
        payMethod: payMethod,
        paid: paid,
        user: user,
        shift: activeShift,
        customerId: effectiveCustomerId,
        giftCardId: giftCardId,
        change: change,
        customerTier: cartCustomer?.tier ?? '',
        pointsToRedeem: pointsToRedeem,
        fulfillment: fulfillment,
        deliveryFee: deliveryFeeApplied,
        payments: payments,
        depositIds: depositIds,
        deliveryAddress: deliveryAddress.trim().isEmpty ? null : deliveryAddress.trim(),
      );
      depositIds = [];
      clearCart();
      pulseToken++;
      await _loadDeposits();
      await autoSyncQuietly();
      await refreshProducts();
      return sale;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// استرجاع كامل لفاتورة (للمدير فقط).
  /// إلغاء آخر فاتورة (للمدير فقط).
  Future<void> undoLastSale() async {
    final user = currentUser;
    if (user == null) throw StateError('لا يوجد مستخدم');
    await sales.undoLast(user: user);
    pulseToken++;
    await refreshProducts();
    notifyListeners();
  }

  Future<void> refundSale(Sale sale, {String? reason}) async {
    final user = currentUser;
    if (user == null) throw StateError('لا يوجد مستخدم');
    if (!user.isAdmin) throw StateError('الاسترجاع للمدير فقط');
    await sales.refund(saleId: sale.id, user: user, reason: reason);
    pulseToken++;
    await refreshProducts();
    notifyListeners();
  }

  Future<SalesSummary> summaryToday() async {
    final now = DateTime.now();
    final startHour = int.tryParse(settings['day_start_hour'] ?? '0') ?? 0;
    final start = DateTime(now.year, now.month, now.day).subtract(Duration(hours: startHour));
    return sales.summary(
      from: start.millisecondsSinceEpoch,
      to: now.millisecondsSinceEpoch + 1000,
    );
  }

  // ------------------------------------------------------------- الورديات

  Future<void> openShift(int opening) async {
    final user = currentUser;
    if (user == null) throw StateError('لا يوجد مستخدم');
    activeShift = await shifts.open(opening: opening, user: user);
    notifyListeners();
  }

  Future<Shift> closeShift(int counted, {Map<int, int> counts = const {}}) async {
    final shift = activeShift;
    final user = currentUser;
    if (shift == null || user == null) throw StateError('لا توجد وردية مفتوحة');
    final closed =
        await shifts.close(shift: shift, counted: counted, user: user, counts: counts);
    activeShift = null;
    notifyListeners();
    return closed;
  }

  Future<int> expectedCash() async {
    final shift = activeShift;
    if (shift == null) return 0;
    return shifts.expectedCash(shift);
  }

  // ------------------------------------------------------------- مساعدات

  /// استيراد أصناف من ملف CSV.
  Future<int> importProducts(List<Product> items) async {
    final count = await products.importMany(items, userName: currentUser?.name ?? 'النظام');
    await refreshProducts();
    notifyListeners();
    return count;
  }

  Future<void> saveProduct(Product product) async {
    await products.save(product, userName: currentUser?.name ?? 'النظام');
    await refreshProducts();
  }

  Future<void> adjustStock(Product product, double newQty) async {
    await products.adjustStock(product, newQty, userName: currentUser?.name ?? 'النظام');
    await refreshProducts();
  }

  String get money => Money.fmt(0); // مساعدة تنسيق سريعة في الواجهة
}
