import '../core/i18n.dart';
import '../core/money.dart';

/// مستخدم التطبيق (مدير أو كاشير).
class User {
  const User({
    required this.id,
    required this.name,
    required this.role,
    required this.pinHash,
    this.active = true,
  });

  final String id;
  final String name;
  final String role; // admin | staff
  final String pinHash;
  final bool active;

  bool get isAdmin => role == 'admin';

  factory User.fromMap(Map<String, Object?> map) => User(
        id: map['id'] as String,
        name: map['name'] as String,
        role: map['role'] as String,
        pinHash: map['pin'] as String,
        active: (map['active'] as int? ?? 1) == 1,
      );
}

/// صنف في المخزون.
class Product {
  const Product({
    required this.id,
    required this.name,
    required this.price,
    this.cost = 0,
    this.stock = 0,
    this.minStock = 0,
    this.category = 'عام',
    this.trackStock = false,
    this.active = true,
    this.barcode,
    this.imagePath,
    this.unavailable = false,
    this.unit = 'قطعة',
    this.byWeight = false,
    this.createdAt = 0,
    this.expiryDate,
    this.allowOversell = false,
    this.isFavorite = false,
  });

  final String id;
  final String name;
  final int price; // ملّيم
  final int cost; // ملّيم
  final double stock;
  final double minStock;
  final String category;
  final bool trackStock;
  final bool active;
  final String? barcode;
  final String? imagePath;
  final bool unavailable; // موقوف مؤقتاً من البيع
  final String unit;

  /// يُباع بالوزن (كجم) بدل القطعة.
  final bool byWeight;

  /// تاريخ إضافة الصنف (مللي ثانية).
  final int createdAt;

  /// تاريخ انتهاء الصلاحية (مللي ثانية) — اختياري.
  final int? expiryDate;

  /// كم يوم باقي لانتهاء الصلاحية (سالب يعني منتهي). null = بدون تاريخ.
  int? get daysToExpiry {
    if (expiryDate == null) return null;
    final expiry = DateTime.fromMillisecondsSinceEpoch(expiryDate!);
    final today = DateTime.now();
    final expiryDay = DateTime(expiry.year, expiry.month, expiry.day);
    final todayDay = DateTime(today.year, today.month, today.day);
    return expiryDay.difference(todayDay).inDays;
  }

  /// يسمح ببيعه حتى لو الكمية صفر (للمحلات اللي ما تتبع المخزون بدقة).
  final bool allowOversell;

  /// مفضل: يطلع أول شاشة البيع (زي الكمبيوتر).
  final bool isFavorite;

  bool get isExpired => (daysToExpiry ?? 1) < 0;

  /// قرب ينتهي: باقي 30 يوم أو أقل.
  bool get isExpiringSoon {
    final days = daysToExpiry;
    return days != null && days >= 0 && days <= 30;
  }

  bool get lowStock => trackStock && stock <= minStock;

  Product copyWith({
    String? name,
    int? price,
    int? cost,
    double? stock,
    double? minStock,
    String? category,
    bool? trackStock,
    bool? active,
    String? barcode,
    String? imagePath,
    bool? unavailable,
    String? unit,
    bool? byWeight,
    int? createdAt,
    int? expiryDate,
    bool? allowOversell,
    bool? isFavorite,
    bool clearExpiry = false,
  }) {
    return Product(
      id: id,
      name: name ?? this.name,
      price: price ?? this.price,
      cost: cost ?? this.cost,
      stock: stock ?? this.stock,
      minStock: minStock ?? this.minStock,
      category: category ?? this.category,
      trackStock: trackStock ?? this.trackStock,
      active: active ?? this.active,
      barcode: barcode ?? this.barcode,
      imagePath: imagePath ?? this.imagePath,
      unavailable: unavailable ?? this.unavailable,
      unit: unit ?? this.unit,
      byWeight: byWeight ?? this.byWeight,
      createdAt: createdAt ?? this.createdAt,
      expiryDate: clearExpiry ? null : (expiryDate ?? this.expiryDate),
      allowOversell: allowOversell ?? this.allowOversell,
      isFavorite: isFavorite ?? this.isFavorite,
    );
  }

  factory Product.fromMap(Map<String, Object?> map) => Product(
        id: map['id'] as String,
        name: map['name'] as String,
        price: map['price'] as int,
        cost: map['cost'] as int? ?? 0,
        stock: (map['stock'] as num? ?? 0).toDouble(),
        minStock: (map['min_stock'] as num? ?? 0).toDouble(),
        category: map['cat'] as String? ?? 'عام',
        trackStock: (map['track'] as int? ?? 0) == 1,
        active: (map['active'] as int? ?? 1) == 1,
        barcode: map['barcode'] as String?,
        imagePath: map['image'] as String?,
        unavailable: (map['off'] as int? ?? 0) == 1,
        unit: map['unit'] as String? ?? 'قطعة',
        byWeight: (map['by_weight'] as int? ?? 0) == 1,
        createdAt: map['created_at'] as int? ?? 0,
        expiryDate: map['expiry_date'] as int?,
        allowOversell: (map['oversell'] as int? ?? 0) == 1,
        isFavorite: (map['is_fav'] as int? ?? 0) == 1,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'price': price,
        'cost': cost,
        'stock': stock,
        'min_stock': minStock,
        'cat': category,
        'track': trackStock ? 1 : 0,
        'active': active ? 1 : 0,
        'barcode': barcode,
        'image': imagePath,
        'off': unavailable ? 1 : 0,
        'unit': unit,
        'by_weight': byWeight ? 1 : 0,
        'created_at': createdAt,
        'expiry_date': expiryDate,
        'oversell': allowOversell ? 1 : 0,
        'is_fav': isFavorite ? 1 : 0,
      };

  /// المفضلة أولاً، وبعدها باقي الأصناف بنفس ترتيبها الأصلي.
  static List<Product> favoritesFirst(Iterable<Product> items) {
    final favorites = <Product>[];
    final rest = <Product>[];
    for (final item in items) {
      (item.isFavorite ? favorites : rest).add(item);
    }
    return [...favorites, ...rest];
  }
}

/// سطر في سلة البيع الحالية (قبل إتمام الفاتورة).
class CartLine {
  CartLine({
    required this.productId,
    required this.name,
    required this.price,
    required this.cost,
    this.qty = 1,
    this.note,
    this.promoName,
    this.category = '',
  }) : basePrice = price;

  final String productId;
  final String name;

  /// السعر الأصلي للصنف (قبل قائمة الأسعار أو العرض).
  final int basePrice;

  /// السعر الفعلي في السلة بعد قائمة الأسعار/العرض.
  int price;
  final int cost;

  /// اسم العرض المطبّق (للعرض في الشاشة).
  String? promoName;

  /// قسم الصنف (لعروض القسم).
  final String category;
  double qty;
  String? note;

  int get lineTotal => (price * qty).round();
}

/// عربون: دفعة مقدمة على طلب، تُخصم من الفاتورة لما تكتمل.
class Deposit {
  const Deposit({
    required this.id,
    required this.ts,
    required this.amount,
    this.customerId,
    this.customerName,
    this.note,
    this.shiftId,
    this.user,
    this.saleId,
    this.heldId,
  });

  final String id;
  final int ts;
  final int amount;
  final String? customerId;
  final String? customerName;
  final String? note;
  final String? shiftId;
  final String? user;
  /// الفاتورة اللي استهلكت العربون (null = لسه متاح).
  final String? saleId;
  /// الفاتورة المعلّقة المرتبطة (اختياري).
  final String? heldId;

  bool get isOpen => saleId == null;

  factory Deposit.fromMap(Map<String, Object?> map) => Deposit(
        id: map['id'] as String,
        ts: map['ts'] as int? ?? 0,
        amount: map['amount'] as int? ?? 0,
        customerId: map['customer_id'] as String?,
        customerName: map['customer_name'] as String?,
        note: map['note'] as String?,
        shiftId: map['shift_id'] as String?,
        user: map['user'] as String?,
        saleId: map['sale_id'] as String?,
        heldId: map['held_id'] as String?,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'ts': ts,
        'customer_id': customerId,
        'customer_name': customerName,
        'amount': amount,
        'note': note,
        'shift_id': shiftId,
        'user': user,
        'sale_id': saleId,
        'held_id': heldId,
      };
}

/// فاتورة معلّقة: سلة محفوظة ترجع لها بعدين.
class HeldCart {
  HeldCart({
    required this.id,
    required this.label,
    required this.lines,
    required this.createdAt,
    this.customerId,
    this.customerName,
    this.discount = 0,
    this.fulfillment = 'none',
    this.deliveryFee = 0,
  });

  final String id;
  final String label;
  final List<CartLine> lines;
  final int createdAt;
  final String? customerId;
  final String? customerName;
  final int discount;
  final String fulfillment;
  final int deliveryFee;

  int get total => lines.fold<int>(0, (sum, line) => sum + line.lineTotal) - discount;

  Map<String, Object?> toJson() => {
        'id': id,
        'label': label,
        'created_at': createdAt,
        'customer_id': customerId,
        'customer_name': customerName,
        'discount': discount,
        'fulfillment': fulfillment,
        'delivery_fee': deliveryFee,
        'lines': [
          for (final line in lines)
            {
              'product_id': line.productId,
              'name': line.name,
              'price': line.price,
              'base_price': line.basePrice,
              'cost': line.cost,
              'qty': line.qty,
              'note': line.note,
              'promo': line.promoName,
              'cat': line.category,
            },
        ],
      };

  factory HeldCart.fromJson(Map<String, Object?> json) => HeldCart(
        id: json['id'] as String,
        label: json['label'] as String? ?? '',
        createdAt: json['created_at'] as int? ?? 0,
        customerId: json['customer_id'] as String?,
        customerName: json['customer_name'] as String?,
        discount: json['discount'] as int? ?? 0,
        fulfillment: json['fulfillment'] as String? ?? 'none',
        deliveryFee: json['delivery_fee'] as int? ?? 0,
        lines: [
          for (final raw in (json['lines'] as List? ?? const []))
            CartLine(
              productId: (raw as Map)['product_id'] as String,
              name: raw['name'] as String,
              price: raw['price'] as int,
              cost: raw['cost'] as int? ?? 0,
              qty: (raw['qty'] as num?)?.toDouble() ?? 1,
              note: raw['note'] as String?,
              promoName: raw['promo'] as String?,
              category: raw['cat'] as String? ?? '',
            ),
        ],
      );
}

/// سطر داخل فاتورة محفوظة.
class SaleItem {
  const SaleItem({
    required this.productId,
    required this.name,
    required this.price,
    required this.cost,
    required this.qty,
    required this.net,
    this.note,
  });

  final String productId;
  final String name;
  final int price;
  final int cost;
  final double qty;
  final int net; // بعد توزيع الخصم
  final String? note;

  factory SaleItem.fromMap(Map<String, Object?> map) => SaleItem(
        productId: map['product_id'] as String? ?? '',
        name: map['name'] as String,
        price: map['price'] as int,
        cost: map['cost'] as int? ?? 0,
        qty: (map['qty'] as num).toDouble(),
        net: map['net'] as int,
        note: map['note'] as String?,
      );

  Map<String, Object?> toMap(String saleId, int lineNo) => {
        'sale_id': saleId,
        'line_no': lineNo,
        'product_id': productId,
        'name': name,
        'price': price,
        'cost': cost,
        'qty': qty,
        'net': net,
        'note': note,
      };
}

/// فاتورة بيع.
class Sale {
  const Sale({
    required this.id,
    required this.number,
    required this.ts,
    required this.subtotal,
    required this.discount,
    required this.total,
    required this.payMethod,
    required this.userName,
    this.paid = 0,
    this.change = 0,
    this.customerId,
    this.shiftId,
    this.status = 'done',
    this.note,
    this.giftCardId,
    this.pointsEarned = 0,
    this.pointsRedeemed = 0,
    this.customerTier = '',
    this.fulfillment = 'none',
    this.fulfillmentStatus = 'pending',
    this.deliveryFee = 0,
    this.tax = 0,
    this.depositUsed = 0,
    this.deliveryAddress,
    this.payments = const {},
    this.items = const [],
  });

  final String id;
  final int number;
  final int ts;
  final int subtotal;
  final int discount;
  final int total;
  final String payMethod;
  final String userName;
  final int paid;
  final int change;
  final String? customerId;
  final String? shiftId;
  final String status; // done | refunded
  final String? note;
  final String? giftCardId;
  final double pointsEarned;
  final double pointsRedeemed;
  final String customerTier;
  final String fulfillment; // none | pickup | delivery
  final String fulfillmentStatus; // pending | ready | done
  final int deliveryFee;
  final int tax;
  /// عربون مخصوم من هذه الفاتورة (بالملّيم).
  final int depositUsed;
  /// عنوان التوصيل (اختياري).
  final String? deliveryAddress;
  /// تقسيم الدفع: طريقة الدفع → المبلغ (فاضية يعني دفعة واحدة).
  final Map<String, int> payments;
  final List<SaleItem> items;

  bool get hasFulfillment => fulfillment != 'none';

  String get fulfillmentLabel => L.tr(switch (fulfillment) {
        'pickup' => 'استلام لاحق',
        'delivery' => 'توصيل',
        _ => 'فوري',
      });

  String get fulfillmentStatusLabel => L.tr(switch (fulfillmentStatus) {
        'ready' => 'جاهز',
        'done' => 'تم التسليم',
        _ => 'معلق',
      });

  int get costTotal => items.fold(0, (sum, item) => sum + (item.cost * item.qty).round());
  int get profit => total - costTotal;
  DateTime get dateTime => DateTime.fromMillisecondsSinceEpoch(ts);

  factory Sale.fromMap(
    Map<String, Object?> map, {
    List<SaleItem> items = const [],
    Map<String, int> payments = const {},
  }) =>
      Sale(
        id: map['id'] as String,
        number: map['no'] as int,
        ts: map['ts'] as int,
        subtotal: map['subtotal'] as int,
        discount: map['discount'] as int,
        total: map['total'] as int,
        payMethod: map['pay'] as String,
        userName: map['user_name'] as String,
        paid: map['paid'] as int? ?? 0,
        change: map['change'] as int? ?? 0,
        customerId: map['customer_id'] as String?,
        shiftId: map['shift_id'] as String?,
        status: map['status'] as String? ?? 'done',
        note: map['note'] as String?,
        giftCardId: map['gift_card_id'] as String?,
        pointsEarned: (map['points_earned'] as num?)?.toDouble() ?? 0,
        pointsRedeemed: (map['points_redeemed'] as num?)?.toDouble() ?? 0,
        customerTier: (map['customer_tier'] as String?) ?? '',
        fulfillment: (map['fulfillment'] as String?) ?? 'none',
        fulfillmentStatus: (map['fulfillment_status'] as String?) ?? 'pending',
        deliveryFee: map['delivery_fee'] as int? ?? 0,
        tax: map['tax'] as int? ?? 0,
        depositUsed: map['deposit_used'] as int? ?? 0,
        deliveryAddress: map['delivery_address'] as String?,
        payments: payments,
        items: items,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'no': number,
        'ts': ts,
        'subtotal': subtotal,
        'discount': discount,
        'total': total,
        'pay': payMethod,
        'paid': paid,
        'change': change,
        'customer_id': customerId,
        'user_name': userName,
        'shift_id': shiftId,
        'status': status,
        'note': note,
        'gift_card_id': giftCardId,
        'points_earned': pointsEarned,
        'points_redeemed': pointsRedeemed,
        'customer_tier': customerTier,
        'fulfillment': fulfillment,
        'fulfillment_status': fulfillmentStatus,
        'delivery_fee': deliveryFee,
        'tax': tax,
        'deposit_used': depositUsed,
        'delivery_address': deliveryAddress,
      };
}

/// وردية كاش: تُفتح بعهدة وتُغلق بالعدّ الفعلي.
class Shift {
  const Shift({
    required this.id,
    required this.userName,
    required this.openedAt,
    required this.opening,
    this.closedAt,
    this.expected,
    this.counted,
    this.difference,
    this.note,
    this.countJson,
  });

  final String id;
  final String userName;
  final int openedAt;
  final int opening;
  final int? closedAt;
  final int? expected;
  final int? counted;
  final int? difference;
  final String? note;
  /// عدّ الفئات وقت الإغلاق (JSON: فئة → عدد).
  final String? countJson;

  bool get isOpen => closedAt == null;

  factory Shift.fromMap(Map<String, Object?> map) => Shift(
        id: map['id'] as String,
        userName: map['user_name'] as String,
        openedAt: map['opened_at'] as int,
        opening: map['opening'] as int,
        closedAt: map['closed_at'] as int?,
        expected: map['expected'] as int?,
        counted: map['counted'] as int?,
        difference: map['diff'] as int?,
        note: map['note'] as String?,
        countJson: map['count_json'] as String?,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'count_json': countJson,
        'user_name': userName,
        'opened_at': openedAt,
        'closed_at': closedAt,
        'opening': opening,
        'expected': expected,
        'counted': counted,
        'diff': difference,
        'note': note,
      };
}

/// حركة مخزون (بيع، شراء، تسوية...).
class StockMove {
  const StockMove({
    required this.id,
    required this.ts,
    required this.productId,
    required this.qty,
    required this.kind,
    this.ref,
    this.note,
  });

  final String id;
  final int ts;
  final String productId;
  final double qty; // موجب = إدخال، سالب = إخراج
  final String kind;
  final String? ref;
  final String? note;

  Map<String, Object?> toMap() => {
        'id': id,
        'ts': ts,
        'product_id': productId,
        'qty': qty,
        'kind': kind,
        'ref': ref,
        'note': note,
      };
}

/// صف في سجل التدقيق.
class AuditEntry {
  const AuditEntry({
    required this.seq,
    required this.ts,
    required this.user,
    required this.action,
    required this.detail,
    required this.prev,
    required this.hash,
  });

  final int seq;
  final int ts;
  final String user;
  final String action;
  final String detail;
  final String prev;
  final String hash;

  factory AuditEntry.fromMap(Map<String, Object?> map) => AuditEntry(
        seq: map['seq'] as int,
        ts: map['ts'] as int,
        user: map['user'] as String,
        action: map['action'] as String,
        detail: map['detail'] as String? ?? '',
        prev: map['prev'] as String,
        hash: map['hash'] as String,
      );
}

/// زبون (يُستخدم للدين لاحقاً).
class Customer {
  const Customer({
    required this.id,
    required this.name,
    this.phone,
    this.waUser,
    this.note,
    this.creditLimit = 0,
    this.tier = '',
    this.loyaltyPoints = 0,
  });

  final String id;
  final String name;
  final String? phone;

  /// حساب/يوزر الواتساب (اختياري) — للعرض والبحث، والرقم يبقى هو اللي يفتح الشات.
  final String? waUser;
  final String? note;

  /// أقصى دين مسموح (0 = بدون حد).
  final int creditLimit;

  /// نوع الزبون / قائمة السعر (فاضي = تجزئة).
  final String tier;

  /// نقاط الولاء (تزيد مع كل فاتورة مربوطة بالزبون).
  final double loyaltyPoints;

  factory Customer.fromMap(Map<String, Object?> map) => Customer(
        id: map['id'] as String,
        name: map['name'] as String,
        phone: map['phone'] as String?,
        waUser: map['wa_user'] as String?,
        note: map['note'] as String?,
        creditLimit: map['credit_limit'] as int? ?? 0,
        tier: (map['tier'] as String?) ?? '',
        loyaltyPoints: (map['loyalty_points'] as num?)?.toDouble() ?? 0,
      );
}

/// كمية مسترجعة من سطر فاتورة.
class RefundLine {
  const RefundLine({
    required this.lineNo,
    required this.productId,
    required this.name,
    required this.qty,
    required this.amount,
    required this.cogs,
  });

  final int lineNo;
  final String productId;
  final String name;
  final double qty;
  final int amount;
  final int cogs;
}

/// تنسيق مبلغ للطباعة داخل النماذج.
String moneyText(int milli) => Money.fmt(milli);

/// دفعة سداد من زبون على دينه.
class DebtPayment {
  const DebtPayment({
    required this.id,
    required this.customerId,
    required this.ts,
    required this.amount,
    this.method,
    this.note,
    this.userName,
  });

  final String id;
  final String customerId;
  final int ts;
  final int amount;
  final String? method;
  final String? note;
  final String? userName;

  Map<String, Object?> toMap() => {
        'id': id,
        'customer_id': customerId,
        'ts': ts,
        'amount': amount,
        'method': method,
        'note': note,
        'user_name': userName,
      };
}

/// مورد (بضاعة تُشترى منه).
class Supplier {
  const Supplier({required this.id, required this.name, this.phone, this.note});

  final String id;
  final String name;
  final String? phone;
  final String? note;

  factory Supplier.fromMap(Map<String, Object?> map) => Supplier(
        id: map['id'] as String,
        name: map['name'] as String,
        phone: map['phone'] as String?,
        note: map['note'] as String?,
      );
}

/// سطر في فاتورة شراء.
class PurchaseItem {
  const PurchaseItem({
    required this.productId,
    required this.name,
    required this.qty,
    required this.cost,
  });

  final String productId;
  final String name;
  final double qty;
  final int cost;

  int get lineTotal => (cost * qty).round();

  factory PurchaseItem.fromMap(Map<String, Object?> map) => PurchaseItem(
        productId: map['product_id'] as String? ?? '',
        name: map['name'] as String? ?? '',
        qty: (map['qty'] as num? ?? 0).toDouble(),
        cost: map['cost'] as int? ?? 0,
      );

  Map<String, Object?> toMap(String purchaseId) => {
        'purchase_id': purchaseId,
        'product_id': productId,
        'name': name,
        'qty': qty,
        'cost': cost,
      };
}

/// فاتورة شراء من مورد.
class Purchase {
  const Purchase({
    required this.id,
    required this.ts,
    required this.total,
    this.number,
    this.supplierId,
    this.paid = 0,
    this.userName,
    this.note,
    this.invoicePhoto,
    this.items = const [],
  });

  final String id;
  final int ts;
  final int total;
  final int? number;
  final String? supplierId;
  final int paid;
  final String? userName;
  final String? note;
  /// مسار صورة فاتورة المورد (اختياري).
  final String? invoicePhoto;
  final List<PurchaseItem> items;

  factory Purchase.fromMap(Map<String, Object?> map, {List<PurchaseItem> items = const []}) =>
      Purchase(
        id: map['id'] as String,
        ts: map['ts'] as int,
        total: map['total'] as int? ?? 0,
        number: map['no'] as int?,
        supplierId: map['supplier_id'] as String?,
        paid: map['paid'] as int? ?? 0,
        userName: map['user_name'] as String?,
        note: map['note'] as String?,
        invoicePhoto: map['invoice_photo'] as String?,
        items: items,
      );
}

/// نبض اليوم: أرقام سريعة للمالك على شاشة البيع.
class DayPulse {
  const DayPulse({
    required this.salesCount,
    required this.revenue,
    required this.yesterdayRevenue,
    required this.cashInDrawer,
    required this.unpaidCount,
    required this.unpaidTotal,
    required this.lowStockCount,
    required this.expiringCount,
  });

  final int salesCount;
  final int revenue;
  final int yesterdayRevenue;
  final int cashInDrawer;
  final int unpaidCount;
  final int unpaidTotal;
  final int lowStockCount;
  final int expiringCount;

  /// الفرق عن نفس الفترة أمس (نسبة مئوية).
  double get changePercent =>
      yesterdayRevenue <= 0 ? 0 : ((revenue - yesterdayRevenue) * 100 / yesterdayRevenue);

  bool get up => revenue >= yesterdayRevenue;
}

/// ملخص يوم للمالك (يُرسل على واتساب أو يظهر كتنبيه داخل التطبيق).
class DailySummary {
  const DailySummary({
    required this.date,
    required this.salesCount,
    required this.revenue,
    required this.profit,
    required this.cashInDrawer,
    required this.expenses,
    required this.newDebts,
    required this.lowStock,
  });

  final DateTime date;
  final int salesCount;
  final int revenue;
  final int profit;
  final int cashInDrawer;
  final int expenses;
  final int newDebts;
  final List<String> lowStock;
}

/// دين زبون مع عمر أقدم فاتورة غير مسددة (لتذكير واتساب).
class DebtAging {
  const DebtAging({
    required this.customerId,
    required this.name,
    required this.balance,
    required this.oldestDays,
    this.phone,
  });

  final String customerId;
  final String name;
  final int balance;
  /// عمر أقدم جزء غير مسدد بالأيام.
  final int oldestDays;
  final String? phone;

  /// الشريحة: 30 / 60 / 90 / أكثر.
  String get bucket {
    if (oldestDays >= 90) return '90+';
    if (oldestDays >= 60) return '60';
    if (oldestDays >= 30) return '30';
    return '0';
  }
}

/// مصروف تشغيلي (إيجار، كهرباء، رواتب...).
class Expense {
  const Expense({
    required this.id,
    required this.ts,
    required this.amount,
    this.category,
    this.pay,
    this.note,
    this.userName,
  });

  final String id;
  final int ts;
  final int amount;
  final String? category;
  final String? pay;
  final String? note;
  final String? userName;

  Map<String, Object?> toMap() => {
        'id': id,
        'ts': ts,
        'cat': category,
        'amount': amount,
        'pay': pay,
        'note': note,
        'user_name': userName,
      };

  factory Expense.fromMap(Map<String, Object?> map) => Expense(
        id: map['id'] as String,
        ts: map['ts'] as int,
        amount: map['amount'] as int,
        category: map['cat'] as String?,
        pay: map['pay'] as String?,
        note: map['note'] as String?,
        userName: map['user_name'] as String?,
      );
}

/// استرجاع (كامل أو جزئي) لفاتورة.
class Refund {
  const Refund({
    required this.id,
    required this.saleId,
    required this.ts,
    required this.amount,
    this.cogs = 0,
    this.reason,
    this.method,
    this.userName,
  });

  final String id;
  final String saleId;
  final int ts;
  final int amount;
  final int cogs;
  final String? reason;
  final String? method;
  final String? userName;

  factory Refund.fromMap(Map<String, Object?> map) => Refund(
        id: map['id'] as String,
        saleId: map['sale_id'] as String,
        ts: map['ts'] as int,
        amount: map['amount'] as int,
        cogs: map['cogs'] as int? ?? 0,
        reason: map['reason'] as String?,
        method: map['method'] as String?,
        userName: map['user_name'] as String?,
      );
}


/// بطاقة هدية برصيد (تُخصم في الدفع وتُعاد في الاسترجاع).
class GiftCard {
  const GiftCard({
    required this.id,
    required this.code,
    required this.balance,
    required this.createdTs,
    this.status = 'active',
    this.note,
  });

  final String id;
  final String code;
  final int balance;
  final int createdTs;
  final String status; // active | used
  final String? note;

  bool get active => status == 'active' && balance > 0;

  factory GiftCard.fromMap(Map<String, Object?> map) => GiftCard(
        id: map['id'] as String,
        code: map['code'] as String,
        balance: map['balance'] as int? ?? 0,
        createdTs: map['created_ts'] as int? ?? 0,
        status: map['status'] as String? ?? 'active',
        note: map['note'] as String?,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'code': code,
        'balance': balance,
        'status': status,
        'created_ts': createdTs,
        'note': note,
      };
}


/// سعر صنف في قائمة سعر معيّنة (نوع زبون).
class PriceListItem {
  const PriceListItem({required this.productId, required this.tier, required this.price});

  final String productId;
  final String tier;
  final int price;

  factory PriceListItem.fromMap(Map<String, Object?> map) => PriceListItem(
        productId: map['product_id'] as String,
        tier: map['tier'] as String,
        price: map['price'] as int? ?? 0,
      );
}

/// عرض تلقائي: خصم % عند كمية دنيا لصنف أو قسم.
class Promotion {
  const Promotion({
    required this.id,
    required this.name,
    this.productId,
    this.category,
    this.minQty = 0,
    this.percentOff = 0,
    this.active = true,
    this.startsTs,
    this.endsTs,
  });

  final String id;
  final String name;
  final String? productId;
  final String? category;
  final double minQty;
  final double percentOff;
  final bool active;
  final int? startsTs;
  final int? endsTs;

  /// هل العرض ساري الآن (مفعّل وداخل مدته)؟
  bool liveAt(DateTime now) {
    if (!active) return false;
    final ts = now.millisecondsSinceEpoch;
    if (startsTs != null && ts < startsTs!) return false;
    if (endsTs != null && ts > endsTs!) return false;
    return true;
  }

  factory Promotion.fromMap(Map<String, Object?> map) => Promotion(
        id: map['id'] as String,
        name: map['name'] as String,
        productId: map['product_id'] as String?,
        category: map['category'] as String?,
        minQty: (map['min_qty'] as num?)?.toDouble() ?? 0,
        percentOff: (map['percent_off'] as num?)?.toDouble() ?? 0,
        startsTs: map['starts_ts'] as int?,
        endsTs: map['ends_ts'] as int?,
        active: (map['active'] as int? ?? 1) == 1,
      );
}
