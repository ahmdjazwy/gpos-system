import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../core/audit.dart';
import '../core/database.dart';
import '../core/money.dart';
import 'models.dart';

String newId([String prefix = '']) {
  final random = Random();
  return '$prefix${DateTime.now().microsecondsSinceEpoch}${random.nextInt(999)}';
}

/// كل عمليات الأصناف.
// ═══════════════════════════════════════════════════════════
// ProductRepository
// ═══════════════════════════════════════════════════════════
class ProductRepository {
  ProductRepository(this._db);

  final AppDatabase _db;

  Future<List<Product>> all({bool onlyActive = false}) async {
    final database = await _db.db;
    final rows = await database.query(
      'products',
      where: onlyActive ? 'active = 1' : null,
      orderBy: 'cat, name',
    );
    return rows.map(Product.fromMap).toList();
  }

  Future<List<String>> categories() async {
    final products = await all(onlyActive: true);
    final seen = <String>{};
    for (final product in products) {
      seen.add(product.category);
    }
    return seen.toList()..sort();
  }

  Future<void> save(Product product, {required String userName}) async {
    final database = await _db.db;
    final exists = await database.query('products',
        columns: ['id'], where: 'id = ?', whereArgs: [product.id], limit: 1);
    final isNew = exists.isEmpty;
    await _db.write((txn) async {
      final map = product.toMap();
      if (isNew) {
        map['created_at'] =
            product.createdAt > 0 ? product.createdAt : DateTime.now().millisecondsSinceEpoch;
        await txn.insert('products', map);
      } else {
        await txn.update('products', map, where: 'id = ?', whereArgs: [product.id]);
      }
    },
        action: isNew ? 'إضافة صنف' : 'تعديل صنف',
        detail: '${product.name} · السعر ${Money.fmt(product.price)}',
        user: userName);
  }

  /// استيراد دفعة أصناف من ملف (كلهم في معاملة واحدة).
  Future<int> importMany(List<Product> items, {required String userName}) async {
    if (items.isEmpty) return 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.write((txn) async {
      for (final product in items) {
        final map = product.toMap();
        map['created_at'] = product.createdAt > 0 ? product.createdAt : now;
        await txn.insert('products', map, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    },
        action: 'استيراد أصناف',
        detail: '${items.length} صنف من ملف',
        user: userName);
    return items.length;
  }

  /// تعديل الكمية يدوياً (جرد سريع) مع تسجيل حركة مخزون.
  Future<void> adjustStock(Product product, double newQty, {required String userName}) async {
    final diff = newQty - product.stock;
    if (diff == 0) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.write((txn) async {
      await txn.update('products', {'stock': newQty}, where: 'id = ?', whereArgs: [product.id]);
      await txn.insert('stock_moves', {
        'id': newId('m'),
        'ts': now,
        'product_id': product.id,
        'qty': diff,
        'kind': 'adjust',
        'ref': null,
        'note': 'تعديل يدوي',
      });
    },
        action: 'تعديل كمية',
        detail: '${product.name}: ${product.stock} → $newQty',
        user: userName);
  }
}

/// كل عمليات الفواتير.
// ═══════════════════════════════════════════════════════════
// SaleRepository
// ═══════════════════════════════════════════════════════════
class DepositRepository {
  DepositRepository(this._db);

  final AppDatabase _db;

  /// كل العربون المتاح (اللي لسه ما اتخصمش من فاتورة).
  Future<List<Deposit>> open({String? customerId}) async {
    final database = await _db.db;
    final rows = await database.query(
      'deposits',
      where: customerId == null
          ? 'sale_id IS NULL'
          : 'sale_id IS NULL AND customer_id = ?',
      whereArgs: customerId == null ? null : [customerId],
      orderBy: 'ts DESC',
    );
    return rows.map(Deposit.fromMap).toList();
  }

  Future<List<Deposit>> recent({int limit = 100}) async {
    final database = await _db.db;
    final rows = await database.query('deposits', orderBy: 'ts DESC', limit: limit);
    return rows.map(Deposit.fromMap).toList();
  }

  /// تحصيل عربون — داخل معاملة مع سطر التدقيق.
  Future<Deposit> take({
    required int amount,
    required User user,
    Shift? shift,
    String? customerId,
    String? customerName,
    String? note,
    String? heldId,
  }) async {
    if (amount <= 0) throw StateError('مبلغ العربون لازم يكون أكبر من صفر');
    final deposit = Deposit(
      id: newId('d'),
      ts: DateTime.now().millisecondsSinceEpoch,
      amount: amount,
      customerId: customerId,
      customerName: customerName,
      note: note,
      shiftId: shift?.id,
      user: user.name,
      heldId: heldId,
    );
    await _db.write((txn) async {
      await txn.insert('deposits', deposit.toMap());
    }, action: 'عربون', detail: 'تحصيل عربون ${Money.fmt(amount)}', user: user.name);
    return deposit;
  }

  Future<void> remove(String id, {required User user}) async {
    await _db.write((txn) async {
      await txn.delete('deposits', where: 'id = ? AND sale_id IS NULL', whereArgs: [id]);
    }, action: 'عربون', detail: 'حذف عربون', user: user.name);
  }
}

class SaleRepository {
  SaleRepository(this._db);

  final AppDatabase _db;

  Future<List<Sale>> recent({int limit = 50, int? since}) async {
    final database = await _db.db;
    final rows = await database.query(
      'sales',
      where: since == null ? null : 'ts >= ?',
      whereArgs: since == null ? null : [since],
      orderBy: 'ts DESC',
      limit: limit,
    );
    return rows.map((row) => Sale.fromMap(row)).toList();
  }

  Future<Sale> byId(String id) async {
    final database = await _db.db;
    final rows = await database.query('sales', where: 'id = ?', whereArgs: [id], limit: 1);
    final items = await database.query('sale_items',
        where: 'sale_id = ?', whereArgs: [id], orderBy: 'line_no');
    final paymentRows = await database.query('sale_payments',
        where: 'sale_id = ?', whereArgs: [id], orderBy: 'id');
    return Sale.fromMap(
      rows.first,
      items: items.map(SaleItem.fromMap).toList(),
      payments: {
        for (final row in paymentRows) row['method'] as String: row['amount'] as int,
      },
    );
  }

  /// إتمام بيع: كل شيء في معاملة واحدة
  /// (رقم الفاتورة + الفاتورة + أسطرها + خصم المخزون + حركات المخزون + سجل التدقيق).
  Future<Sale> commit({
    required List<CartLine> lines,
    required int discount,
    required String payMethod,
    required int paid,
    required User user,
    Shift? shift,
    String? customerId,
    String? note,
    String? giftCardId,
    int? change,
    String customerTier = '',
    double pointsToRedeem = 0,
    String fulfillment = 'none',
    int deliveryFee = 0,
    Map<String, int> payments = const {},
    List<String> depositIds = const [],
    String? deliveryAddress,
  }) async {
    if (lines.isEmpty) throw StateError('السلة فاضية');
    if (payMethod == 'دين' && (customerId == null || customerId.isEmpty)) {
      throw StateError('البيع بالدين يحتاج اختيار الزبون');
    }

    final subtotal = lines.fold<int>(0, (sum, line) => sum + line.lineTotal);
    final safeDiscount = discount.clamp(0, subtotal);
    // أجور التوصيل تُضاف بعد الخصم، وفقط لو الطلب توصيل.
    final fee = fulfillment == 'delivery' && deliveryFee > 0 ? deliveryFee : 0;
    final total = subtotal - safeDiscount + fee;
    final nets = _allocateDiscount(lines, safeDiscount);
    final now = DateTime.now().millisecondsSinceEpoch;
    final saleId = newId('s');

    Sale? created;
    await _db.write((txn) async {
      final counterRows = await txn.query('settings',
          where: 'k = ?', whereArgs: ['sale_counter'], limit: 1);
      final nextNumber = counterRows.isEmpty ? 1 : int.parse(counterRows.first['v'] as String) + 1;
      await txn.insert('settings', {'k': 'sale_counter', 'v': '$nextNumber'},
          conflictAlgorithm: ConflictAlgorithm.replace);

      // فحص الدين داخل المعاملة: الزبون لازم يكون موجود ومفعّل.
      if (payMethod == 'دين') {
        final rows = await txn.query('customers',
            columns: ['active'], where: 'id = ?', whereArgs: [customerId], limit: 1);
        if (rows.isEmpty || (rows.first['active'] as int? ?? 1) != 1) {
          throw StateError('الزبون غير موجود أو موقوف');
        }
      }
      // نقاط الولاء: استبدال قبل التسجيل وكسب بعده — داخل نفس المعاملة.
      var pointsUsed = 0.0;
      var pointsEarned = 0.0;
      var redeemValue = 0;
      if (customerId != null) {
        final cfg = await txn.query('settings',
            where: 'k IN (?, ?)',
            whereArgs: ['loyalty_point_value_m', 'loyalty_earn_per_dinar']);
        var pointValue = 10;
        var earnRate = 1.0;
        for (final row in cfg) {
          if (row['k'] == 'loyalty_point_value_m') {
            pointValue = int.tryParse(row['v'] as String) ?? 10;
          } else if (row['k'] == 'loyalty_earn_per_dinar') {
            earnRate = double.tryParse(row['v'] as String) ?? 1.0;
          }
        }
        if (pointsToRedeem > 0) {
          final custRows = await txn.query('customers',
              columns: ['loyalty_points'],
              where: 'id = ?',
              whereArgs: [customerId],
              limit: 1);
          final have =
              custRows.isEmpty ? 0.0 : (custRows.first['loyalty_points'] as num).toDouble();
          pointsUsed = pointsToRedeem > have ? have : pointsToRedeem;
          redeemValue = (pointsUsed * pointValue).round().clamp(0, total);
        }
        final payable = total - redeemValue;
        pointsEarned = ((payable / 1000.0) * earnRate * 100).round() / 100;
        await txn.rawUpdate(
          'UPDATE customers SET loyalty_points = loyalty_points - ? + ? WHERE id = ?',
          [pointsUsed, pointsEarned, customerId],
        );
      }
      // الضريبة: تُحسب على الصافي بعد الخصم، وتُخزَّن مع الفاتورة.
      var tax = 0;
      var taxBase = total;
      final taxRows = await txn.query('settings',
          where: 'k IN (?, ?, ?)',
          whereArgs: ['tax_enabled', 'tax_rate', 'tax_included']);
      var taxOn = false;
      var taxRate = 0.0;
      var taxIncluded = false;
      for (final row in taxRows) {
        final value = row['v'] as String? ?? '';
        switch (row['k']) {
          case 'tax_enabled':
            taxOn = value == '1';
          case 'tax_rate':
            taxRate = double.tryParse(value) ?? 0;
          case 'tax_included':
            taxIncluded = value == '1';
        }
      }
      if (taxOn && taxRate > 0) {
        final net = subtotal - safeDiscount;
        if (taxIncluded) {
          tax = (net * taxRate / (100 + taxRate)).round();
        } else {
          tax = (net * taxRate / 100).round();
          taxBase = net + tax + fee;
        }
      }
      final finalTotal = taxBase - redeemValue;

      // العربون: يُخصم من المطلوب، والفلوس اندفعت قبل كده في وردية سابقة.
      var depositSum = 0;
      if (depositIds.isNotEmpty) {
        final marks = List.filled(depositIds.length, '?').join(',');
        final depRows = await txn.query('deposits',
            where: 'id IN ($marks) AND sale_id IS NULL', whereArgs: depositIds);
        for (final row in depRows) {
          depositSum += row['amount'] as int? ?? 0;
        }
        if (depositSum > finalTotal) depositSum = finalTotal;
        for (final row in depRows) {
          await txn.update('deposits', {'sale_id': saleId},
              where: 'id = ?', whereArgs: [row['id']]);
        }
      }
      final dueNow = finalTotal - depositSum;

      // تقسيم الدفع: مجموع الدفعات لازم يساوي المطلوب بالملّيم.
      final split = {
        for (final entry in payments.entries)
          if (entry.value > 0) entry.key: entry.value,
      };
      if (split.isNotEmpty) {
        final sum = split.values.fold<int>(0, (a, b) => a + b);
        if (sum != dueNow) {
          throw StateError('مجموع الدفعات ${Money.fmt(sum)} لا يساوي المطلوب '
              '${Money.fmt(dueNow)}');
        }
      }

      created = Sale(
        id: saleId,
        number: nextNumber,
        ts: now,
        subtotal: subtotal,
        discount: safeDiscount,
        total: finalTotal,
        payMethod: split.length > 1 ? 'مقسّم' : payMethod,
        userName: user.name,
        paid: split.isEmpty ? paid : dueNow,
        change: change ?? max(0, paid - dueNow),
        pointsEarned: pointsEarned,
        pointsRedeemed: pointsUsed,
        customerTier: customerTier,
        tax: tax,
        depositUsed: depositSum,
        fulfillment: fulfillment,
        fulfillmentStatus: fulfillment == 'none' ? 'done' : 'pending',
        deliveryFee: fee,
        deliveryAddress: deliveryAddress,
        shiftId: shift?.id,
        customerId: customerId,
        note: note,
        giftCardId: giftCardId,
        items: [
          for (var i = 0; i < lines.length; i++)
            SaleItem(
              productId: lines[i].productId,
              name: lines[i].name,
              price: lines[i].price,
              cost: lines[i].cost,
              qty: lines[i].qty,
              net: nets[i],
              note: lines[i].note,
            ),
        ],
      );

      final sale = created!;
      if (giftCardId != null) {
        final rows = await txn.query('gift_cards',
            where: 'id = ?', whereArgs: [giftCardId], limit: 1);
        if (rows.isEmpty) throw StateError('بطاقة الهدية غير موجودة');
        final balance = rows.first['balance'] as int? ?? 0;
        if (balance < finalTotal) throw StateError('رصيد بطاقة الهدية غير كافٍ');
        final left = balance - finalTotal;
        await txn.update('gift_cards', {'balance': left, 'status': left == 0 ? 'used' : 'active'},
            where: 'id = ?', whereArgs: [giftCardId]);
      }
      await txn.insert('sales', sale.toMap());
      for (final entry in split.entries) {
        await txn.insert('sale_payments', {
          'sale_id': saleId,
          'method': entry.key,
          'amount': entry.value,
        });
      }
      for (var i = 0; i < sale.items.length; i++) {
        await txn.insert('sale_items', sale.items[i].toMap(saleId, i + 1));
      }

      // حماية أخيرة: ما نبيع صنف متتبَّع وكميته صفر إلا لو مسموح.
      final blockRows = await txn.query('settings',
          columns: ['v'], where: 'k = ?', whereArgs: ['block_zero_stock'], limit: 1);
      final blockZero = blockRows.isEmpty || (blockRows.first['v'] as String? ?? '1') == '1';
      for (final line in lines) {
        final productRows = await txn.query('products',
            columns: ['track', 'stock', 'oversell', 'name'],
            where: 'id = ?',
            whereArgs: [line.productId],
            limit: 1);
        final tracked = productRows.isNotEmpty && (productRows.first['track'] as int) == 1;
        if (!tracked) continue;
        final oversell = (productRows.first['oversell'] as int? ?? 0) == 1;
        final have = (productRows.first['stock'] as num? ?? 0).toDouble();
        if (blockZero && !oversell && line.qty > have) {
          final name = productRows.first['name'] as String? ?? line.name;
          final haveText = have % 1 == 0 ? have.toStringAsFixed(0) : have.toStringAsFixed(2);
          final wantText = line.qty % 1 == 0
              ? line.qty.toStringAsFixed(0)
              : line.qty.toStringAsFixed(2);
          throw StateError('المتوفر من $name: $haveText فقط، والمطلوب $wantText');
        }
        await txn.rawUpdate(
          'UPDATE products SET stock = stock - ? WHERE id = ?',
          [line.qty, line.productId],
        );
        await txn.insert('stock_moves', {
          'id': newId('m'),
          'ts': now,
          'product_id': line.productId,
          'qty': -line.qty,
          'kind': 'sale',
          'ref': saleId,
          'note': null,
        });
      }
    },
        action: 'بيع',
        detail: 'فاتورة بيع · ${Money.fmt(total)} · $payMethod · ${lines.length} صنف',
        user: user.name);

    return created!;
  }

  /// إلغاء آخر فاتورة (للمدير): يرجع المخزون ويعلّم الفاتورة ملغاة، داخل معاملة واحدة.
  Future<void> undoLast({required User user, Duration maxAge = const Duration(hours: 24)}) async {
    if (!user.isAdmin) throw StateError('إلغاء الفاتورة للمدير فقط');
    final database = await _db.db;
    final rows = await database.query('sales',
        where: "status != ?", whereArgs: ['void'], orderBy: 'ts DESC', limit: 1);
    if (rows.isEmpty) throw StateError('ما فيه فاتورة تلغى');
    final sale = Sale.fromMap(rows.first);
    if (DateTime.now().difference(sale.dateTime) > maxAge) {
      throw StateError('الفاتورة أقدم من ${maxAge.inHours} ساعة، استخدم الاسترجاع');
    }
    final items = await database.query('sale_items',
        where: 'sale_id = ?', whereArgs: [sale.id], orderBy: 'line_no');
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.write((txn) async {
      for (final row in items) {
        final productId = row['product_id'] as String? ?? '';
        final qty = (row['qty'] as num).toDouble();
        if (productId.isEmpty) continue;
        final productRows = await txn.query('products',
            columns: ['track'], where: 'id = ?', whereArgs: [productId], limit: 1);
        final tracked = productRows.isNotEmpty && (productRows.first['track'] as int) == 1;
        if (!tracked) continue;
        await txn.rawUpdate(
          'UPDATE products SET stock = stock + ? WHERE id = ?',
          [qty, productId],
        );
        await txn.insert('stock_moves', {
          'id': newId('m'),
          'ts': now,
          'product_id': productId,
          'qty': qty,
          'kind': 'void',
          'ref': sale.id,
          'note': null,
        });
      }
      // نقاط الولاء ترجع كما كانت.
      if (sale.customerId != null &&
          (sale.pointsEarned > 0 || sale.pointsRedeemed > 0)) {
        await txn.rawUpdate(
          'UPDATE customers SET loyalty_points = loyalty_points + ? - ? WHERE id = ?',
          [sale.pointsEarned, sale.pointsRedeemed, sale.customerId],
        );
      }
      await txn.update('sales', {'status': 'void'}, where: 'id = ?', whereArgs: [sale.id]);
    },
        action: 'إلغاء فاتورة',
        detail: 'فاتورة ${sale.number} · ${Money.fmt(sale.total)}',
        user: user.name);
  }

  /// فواتير الاستلام/التوصيل اللي ما تسلمت بعد.
  Future<List<Sale>> openFulfillment() async {
    final database = await _db.db;
    final rows = await database.query(
      'sales',
      where: "fulfillment <> 'none' AND fulfillment_status <> 'done'",
      orderBy: 'ts DESC',
      limit: 100,
    );
    return rows.map((row) => Sale.fromMap(row)).toList();
  }

  /// تغيير حالة التسليم: معلق → جاهز → تم.
  Future<void> setFulfillmentStatus({
    required String saleId,
    required String status,
    required User user,
  }) async {
    if (!const ['pending', 'ready', 'done'].contains(status)) {
      throw StateError('حالة تسليم غير صحيحة');
    }
    await _db.write((txn) async {
      final rows = await txn.query('sales',
          columns: ['fulfillment'], where: 'id = ?', whereArgs: [saleId], limit: 1);
      if (rows.isEmpty || (rows.first['fulfillment'] as String?) == 'none') {
        throw StateError('الفاتورة ليست استلام أو توصيل');
      }
      await txn.update('sales', {'fulfillment_status': status},
          where: 'id = ?', whereArgs: [saleId]);
    }, action: 'حالة تسليم', detail: '$saleId → $status', user: user.name);
  }

  /// الكميات المسترجعة سابقاً لكل سطر في الفاتورة (رقم السطر → كمية).
  Future<Map<int, double>> refundedByLine(String saleId) async {
    final database = await _db.db;
    final rows = await database.rawQuery(
      'SELECT line_no, SUM(qty) AS q FROM refund_items WHERE sale_id = ? GROUP BY line_no',
      [saleId],
    );
    return {
      for (final row in rows) (row['line_no'] as int): (row['q'] as num).toDouble(),
    };
  }

  /// استرجاع كامل للفاتورة (كل الكميات المتبقية).
  Future<Refund> refund({required String saleId, required User user, String? reason}) async {
    final sale = await byId(saleId);
    final already = await refundedByLine(saleId);
    final quantities = <int, double>{};
    for (var i = 0; i < sale.items.length; i++) {
      final remaining = sale.items[i].qty - (already[i + 1] ?? 0);
      if (remaining > 0) quantities[i + 1] = remaining;
    }
    if (quantities.isEmpty) throw StateError('الفاتورة مسترجعة بالكامل مسبقاً');
    return refundLines(sale: sale, quantities: quantities, user: user, reason: reason);
  }

  /// استرجاع جزئي: [quantities] رقم السطر (يبدأ من 1) → الكمية المسترجعة.
  /// المبلغ يوزَّع بنسبة سعر السطر بعد الخصم، والمخزون يرجع للأصناف المتابَعة.
  Future<Refund> refundLines({
    required Sale sale,
    required Map<int, double> quantities,
    required User user,
    String? reason,
  }) async {
    if (quantities.isEmpty) throw StateError('اختر صنفاً وكمية للاسترجاع');
    final already = await refundedByLine(sale.id);

    var amount = 0;
    var cogs = 0;
    final lines = <RefundLine>[];
    for (final entry in quantities.entries) {
      final lineNo = entry.key;
      final qty = entry.value;
      if (lineNo < 1 || lineNo > sale.items.length) throw StateError('سطر غير صحيح');
      final item = sale.items[lineNo - 1];
      final remaining = item.qty - (already[lineNo] ?? 0);
      if (qty <= 0) continue;
      if (qty > remaining + 0.0001) {
        throw StateError('الكمية المطلوبة أكبر من المتبقي في ${item.name}');
      }
      final lineAmount = item.qty == 0 ? 0 : (item.net * qty / item.qty).round();
      final lineCogs = (item.cost * qty).round();
      amount += lineAmount;
      cogs += lineCogs;
      lines.add(RefundLine(
        lineNo: lineNo,
        productId: item.productId,
        name: item.name,
        qty: qty,
        amount: lineAmount,
        cogs: lineCogs,
      ));
    }
    if (lines.isEmpty) throw StateError('اختر كمية أكبر من صفر');

    final now = DateTime.now().millisecondsSinceEpoch;
    final refund = Refund(
      id: newId('rf'),
      saleId: sale.id,
      ts: now,
      amount: amount,
      cogs: cogs,
      reason: reason,
      method: sale.payMethod,
      userName: user.name,
    );

    await _db.write((txn) async {
      await txn.insert('refunds', {
        'id': refund.id,
        'sale_id': refund.saleId,
        'ts': refund.ts,
        'amount': refund.amount,
        'cogs': refund.cogs,
        'reason': refund.reason,
        'method': refund.method,
        'user_name': refund.userName,
      });

      for (final line in lines) {
        await txn.insert('refund_items', {
          'refund_id': refund.id,
          'sale_id': sale.id,
          'line_no': line.lineNo,
          'product_id': line.productId,
          'name': line.name,
          'qty': line.qty,
          'amount': line.amount,
          'cogs': line.cogs,
        });

        final rows = await txn.query('products',
            columns: ['track'], where: 'id = ?', whereArgs: [line.productId], limit: 1);
        final tracked = rows.isNotEmpty && (rows.first['track'] as int) == 1;
        if (!tracked) continue;
        await txn.rawUpdate(
          'UPDATE products SET stock = stock + ? WHERE id = ?',
          [line.qty, line.productId],
        );
        await txn.insert('stock_moves', {
          'id': newId('m'),
          'ts': now,
          'product_id': line.productId,
          'qty': line.qty,
          'kind': 'refund',
          'ref': refund.id,
          'note': null,
        });
      }

      // هل رجع كل شيء؟ عندها تُعلَّم الفاتورة مسترجعة كاملة، وإلا "جزئي".
      var fullyRefunded = true;
      for (var i = 0; i < sale.items.length; i++) {
        final refunded = (already[i + 1] ?? 0) +
            lines.where((line) => line.lineNo == i + 1).fold<double>(0, (sum, line) => sum + line.qty);
        if (refunded + 0.0001 < sale.items[i].qty) {
          fullyRefunded = false;
          break;
        }
      }
      await txn.update('sales', {'status': fullyRefunded ? 'refunded' : 'partial'},
          where: 'id = ?', whereArgs: [sale.id]);

      // نقاط الولاء: يرجع المستبدل بنسبة المسترجع، ويُعكس المكتسب بنفس النسبة.
      if (sale.customerId != null &&
          (sale.pointsEarned > 0 || sale.pointsRedeemed > 0) &&
          sale.total > 0) {
        // أجور التوصيل ما ترجع مع الأصناف، فالنسبة تُحسب على المبلغ القابل للاسترجاع.
        final pool = sale.total - sale.deliveryFee;
        final frac = pool <= 0 ? 0.0 : amount / pool;
        final back = (sale.pointsRedeemed * frac * 100).round() / 100;
        final rev = (sale.pointsEarned * frac * 100).round() / 100;
        if (back != 0 || rev != 0) {
          await txn.rawUpdate(
            'UPDATE customers SET loyalty_points = loyalty_points + ? - ? WHERE id = ?',
            [back, rev, sale.customerId],
          );
        }
      }

      // فاتورة مدفوعة ببطاقة هدية: يرجع المبلغ لرصيد البطاقة في نفس المعاملة.
      if (sale.giftCardId != null && amount > 0) {
        final cardRows = await txn.query('gift_cards',
            where: 'id = ?', whereArgs: [sale.giftCardId], limit: 1);
        if (cardRows.isNotEmpty) {
          final balance = cardRows.first['balance'] as int? ?? 0;
          await txn.update('gift_cards', {'balance': balance + amount, 'status': 'active'},
              where: 'id = ?', whereArgs: [sale.giftCardId]);
        }
      }
    },
        action: 'استرجاع',
        detail: 'فاتورة رقم ${sale.number} · ${Money.fmt(amount)} · ${lines.length} سطر'
            '${reason == null || reason.trim().isEmpty ? '' : ' · السبب: ${reason.trim()}'}',
        user: user.name);

    return refund;
  }

  /// توزيع الخصم على الأسطر بنسبة قيمتها (والباقي على آخر سطر).
  List<int> _allocateDiscount(List<CartLine> lines, int discount) {
    final lineTotals = lines.map((line) => line.lineTotal).toList();
    final subtotal = lineTotals.fold<int>(0, (a, b) => a + b);
    if (discount == 0 || subtotal == 0) return lineTotals;
    final nets = <int>[];
    var allocated = 0;
    for (var i = 0; i < lineTotals.length; i++) {
      if (i == lineTotals.length - 1) {
        nets.add(lineTotals[i] - (discount - allocated));
      } else {
        final share = (discount * lineTotals[i]) ~/ subtotal;
        allocated += share;
        nets.add(lineTotals[i] - share);
      }
    }
    return nets;
  }

  /// إجماليات فترة (للتقارير).
  /// هامش الربح لكل صنف في المدة: بيع صافي، كلفة، ربح ونسبته.
  Future<List<Map<String, Object?>>> marginByProduct({
    required int from,
    required int to,
    int limit = 30,
  }) async {
    final database = await _db.db;
    return database.rawQuery(
      'SELECT si.name AS name, '
      'COALESCE(SUM(si.net),0) AS net, '
      'COALESCE(SUM(CAST(ROUND(si.cost * si.qty) AS INTEGER)),0) AS cost, '
      'COALESCE(SUM(si.qty),0) AS qty '
      'FROM sale_items si JOIN sales s ON s.id = si.sale_id '
      'WHERE s.ts >= ? AND s.ts < ? AND s.status != ? '
      'GROUP BY si.name ORDER BY (COALESCE(SUM(si.net),0) - '
      'COALESCE(SUM(CAST(ROUND(si.cost * si.qty) AS INTEGER)),0)) DESC LIMIT ?',
      [from, to, 'refunded', limit],
    );
  }

  Future<SalesSummary> summary({required int from, required int to}) async {
    final database = await _db.db;
    final salesRows = await database.rawQuery(
      'SELECT COUNT(*) AS c, COALESCE(SUM(total),0) AS t, COALESCE(SUM(discount),0) AS d '
      'FROM sales WHERE ts >= ? AND ts < ? AND status != ?',
      [from, to, 'refunded'],
    );
    final costRows = await database.rawQuery(
      'SELECT COALESCE(SUM(si.cost * si.qty),0) AS c FROM sale_items si '
      'JOIN sales s ON s.id = si.sale_id WHERE s.ts >= ? AND s.ts < ? AND s.status != ?',
      [from, to, 'refunded'],
    );
    final payRows = await database.rawQuery(
      'SELECT pay, COALESCE(SUM(total),0) AS t FROM sales WHERE ts >= ? AND ts < ? AND status != ? GROUP BY pay',
      [from, to, 'refunded'],
    );
    final taxRows = await database.rawQuery(
      'SELECT COALESCE(SUM(tax),0) AS t FROM sales WHERE ts >= ? AND ts < ? AND status != ?',
      [from, to, 'refunded'],
    );
    // حصة الضريبة من المرتجعات: تُخصم من ضريبة الفترة (صافي).
    final taxRefundRows = await database.rawQuery(
      'SELECT COALESCE(SUM(CASE WHEN s.total - s.delivery_fee > 0 '
      'THEN CAST(ROUND(s.tax * 1.0 * r.amount / (s.total - s.delivery_fee)) AS INTEGER) '
      'ELSE 0 END),0) AS t '
      'FROM refunds r JOIN sales s ON s.id = r.sale_id '
      'WHERE r.ts >= ? AND r.ts < ?',
      [from, to],
    );
    // المرتجعات تُخصم من الصافي، وضريبتها تُخصم من ضريبة الفترة.
    final refundRows = await database.rawQuery(
      'SELECT COALESCE(SUM(amount),0) AS a FROM refunds WHERE ts >= ? AND ts < ?',
      [from, to],
    );
    return SalesSummary(
      count: salesRows.first['c'] as int,
      revenue: (salesRows.first['t'] as num).toInt(),
      discount: (salesRows.first['d'] as num).toInt(),
      cost: (costRows.first['c'] as num).round(),
      tax: (taxRows.first['t'] as num).toInt() -
          (taxRefundRows.first['t'] as num).toInt(),
      refunds: (refundRows.first['a'] as num).toInt(),
      byPayMethod: {
        for (final row in payRows) row['pay'] as String: (row['t'] as num).toInt(),
      },
    );
  }

  /// مبيعات كل موظف في فترة (عدد الفواتير، الإجمالي، والربح).
  Future<List<Map<String, Object?>>> byEmployee({required int from, required int to}) async {
    final database = await _db.db;
    final rows = await database.rawQuery(
      'SELECT s.user_name AS name, COUNT(*) AS c, COALESCE(SUM(s.total),0) AS t '
      'FROM sales s WHERE s.ts >= ? AND s.ts < ? AND s.status != ? '
      'GROUP BY s.user_name ORDER BY t DESC',
      [from, to, 'refunded'],
    );
    final costRows = await database.rawQuery(
      'SELECT s.user_name AS name, COALESCE(SUM(si.cost * si.qty),0) AS c '
      'FROM sale_items si JOIN sales s ON s.id = si.sale_id '
      'WHERE s.ts >= ? AND s.ts < ? AND s.status != ? GROUP BY s.user_name',
      [from, to, 'refunded'],
    );
    final costByUser = {
      for (final row in costRows) row['name'] as String?: (row['c'] as num).toInt(),
    };
    return [
      for (final row in rows)
        {
          'name': row['name'] as String? ?? '',
          'count': (row['c'] as num).toInt(),
          'total': (row['t'] as num).toInt(),
          'profit': (row['t'] as num).toInt() - (costByUser[row['name'] as String?] ?? 0),
        },
    ];
  }

  /// مجموع الديون الجديدة (فواتير الدين) من وقت معيّن.
  Future<int> debtTotalSince(int from) async {
    final database = await _db.db;
    final rows = await database.rawQuery(
      'SELECT COALESCE(SUM(total),0) AS t FROM sales '
      'WHERE pay = ? AND status != ? AND ts >= ?',
      ['دين', 'refunded', from],
    );
    return (rows.first['t'] as num).toInt();
  }
}

/// ملخص مبيعات فترة.
class SalesSummary {
  const SalesSummary({
    required this.count,
    required this.revenue,
    required this.discount,
    required this.cost,
    required this.byPayMethod,
    this.tax = 0,
    this.refunds = 0,
  });

  final int count;
  final int revenue;
  final int discount;
  final int cost;
  final Map<String, int> byPayMethod;
  final int tax;
  final int refunds;

  /// الصافي بعد المرتجعات، والربح عليه.
  int get netRevenue => revenue - refunds;

  int get profit => netRevenue - cost;

  /// هامش الربح % على الصافي.
  double get marginPercent => netRevenue <= 0 ? 0 : (profit * 100 / netRevenue);
}

/// الورديات (فتح/إغلاق/قائمة).
// ═══════════════════════════════════════════════════════════
// ShiftRepository
// ═══════════════════════════════════════════════════════════
/// حضور وانصراف الموظفين (سجل بسيط: متى دخل ومتى خرج وكم ساعة).
class AttendanceRepository {
  AttendanceRepository(this._db);

  final AppDatabase _db;

  /// سجل مفتوح للموظف (دخل وما خرج).
  Future<Map<String, Object?>?> openFor(String userId) async {
    final database = await _db.db;
    final rows = await database.query(
      'attendance',
      where: 'user_id = ? AND out_ts IS NULL',
      whereArgs: [userId],
      orderBy: 'in_ts DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> clockIn(User user) async {
    final database = await _db.db;
    final open = await openFor(user.id);
    if (open != null) return;
    await database.insert('attendance', {
      'id': newId('at'),
      'user_id': user.id,
      'user_name': user.name,
      'in_ts': DateTime.now().millisecondsSinceEpoch,
      'out_ts': null,
      'note': null,
    });
  }

  Future<void> clockOut(User user) async {
    final database = await _db.db;
    final open = await openFor(user.id);
    if (open == null) return;
    await database.update(
      'attendance',
      {'out_ts': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [open['id']],
    );
  }

  /// سجلات فترة (افتراضياً من بداية اليوم).
  Future<List<Map<String, Object?>>> since(int from) async {
    final database = await _db.db;
    return database.query('attendance',
        where: 'in_ts >= ?', whereArgs: [from], orderBy: 'in_ts DESC');
  }

  /// مجموع ساعات كل موظف في فترة.
  Future<List<Map<String, Object?>>> hoursByUser({required int from, required int to}) async {
    final database = await _db.db;
    final rows = await database.query('attendance',
        where: 'in_ts >= ? AND in_ts < ?', whereArgs: [from, to]);
    final now = DateTime.now().millisecondsSinceEpoch;
    final totals = <String, int>{};
    final names = <String, String>{};
    for (final row in rows) {
      final name = row['user_name'] as String? ?? '';
      final inTs = row['in_ts'] as int? ?? now;
      final outTs = row['out_ts'] as int? ?? now;
      final ms = outTs - inTs;
      totals[name] = (totals[name] ?? 0) + (ms < 0 ? 0 : ms);
      names[name] = name;
    }
    final list = [
      for (final entry in totals.entries)
        {'name': entry.value == 0 ? '' : names[entry.key]!, 'ms': entry.value},
    ];
    list.sort((a, b) => (b['ms'] as int).compareTo(a['ms'] as int));
    return list;
  }
}

class ShiftRepository {
  ShiftRepository(this._db);

  final AppDatabase _db;

  Future<Shift?> active() async {
    final database = await _db.db;
    final rows = await database.query('shifts',
        where: 'closed_at IS NULL', orderBy: 'opened_at DESC', limit: 1);
    if (rows.isEmpty) return null;
    return Shift.fromMap(rows.first);
  }

  Future<List<Shift>> list({int limit = 30}) async {
    final database = await _db.db;
    final rows = await database.query('shifts', orderBy: 'opened_at DESC', limit: limit);
    return rows.map(Shift.fromMap).toList();
  }

  Future<Shift> open({required int opening, required User user}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final shift = Shift(
      id: newId('sh'),
      userName: user.name,
      openedAt: now,
      opening: opening,
    );
    await _db.write((txn) async {
      await txn.insert('shifts', shift.toMap());
    },
        action: 'فتح وردية',
        detail: 'عهدة البداية ${Money.fmt(opening)}',
        user: user.name);
    return shift;
  }

  /// المبلغ المتوقع في الدرج = عهدة البداية + مبيعات الكاش خلال الوردية.
  Future<int> expectedCash(Shift shift) async {
    final database = await _db.db;
    final rows = await database.rawQuery(
      'SELECT COALESCE(SUM(total),0) AS t FROM sales '
      'WHERE shift_id = ? AND pay = ? AND status != ?',
      [shift.id, 'كاش', 'refunded'],
    );
    // العربون اللي اندفع في هذه الوردية يدخل الدرج، واللي اتخصم منها يخرج.
    final dep = await database.rawQuery(
      'SELECT COALESCE(SUM(amount),0) AS t FROM deposits WHERE shift_id = ?',
      [shift.id],
    );
    final usedRows = await database.rawQuery(
      'SELECT COALESCE(SUM(deposit_used),0) AS t FROM sales '
      'WHERE shift_id = ? AND status != ?',
      [shift.id, 'refunded'],
    );
    return shift.opening +
        (rows.first['t'] as num).toInt() +
        (dep.first['t'] as num).toInt() -
        (usedRows.first['t'] as num).toInt();
  }

  Future<Shift> close({
    required Shift shift,
    required int counted,
    required User user,
    Map<int, int> counts = const {},
  }) async {
    final expected = await expectedCash(shift);
    final closed = Shift(
      id: shift.id,
      userName: shift.userName,
      openedAt: shift.openedAt,
      opening: shift.opening,
      closedAt: DateTime.now().millisecondsSinceEpoch,
      expected: expected,
      counted: counted,
      difference: counted - expected,
      note: shift.note,
      countJson: counts.isEmpty ? null : jsonEncode(counts),
    );
    await _db.write((txn) async {
      await txn.update('shifts', closed.toMap(), where: 'id = ?', whereArgs: [shift.id]);
    },
        action: 'إغلاق وردية',
        detail: 'المتوقع ${Money.fmt(expected)} · المعدود ${Money.fmt(counted)} · '
            'الفرق ${Money.fmt(counted - expected)}'
            '${counts.isEmpty ? '' : ' · الفئات $counts'}',
        user: user.name);
    return closed;
  }
}

/// المستخدمون وتسجيل الدخول.
// ═══════════════════════════════════════════════════════════
// UserRepository
// ═══════════════════════════════════════════════════════════
class UserRepository {
  UserRepository(this._db);

  final AppDatabase _db;

  Future<List<User>> all() async {
    final database = await _db.db;
    final rows = await database.query('users', where: 'active = 1', orderBy: 'role, name');
    return rows.map(User.fromMap).toList();
  }

  Future<User?> findById(String id) async {
    final database = await _db.db;
    final rows = await database.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return User.fromMap(rows.first);
  }
}

/// سجل التدقيق: القراءة وفحص السلامة.
// ═══════════════════════════════════════════════════════════
// AuditRepository
// ═══════════════════════════════════════════════════════════
class AuditRepository {
  AuditRepository(this._db);

  final AppDatabase _db;

  Future<List<AuditEntry>> recent({int limit = 100}) async {
    final database = await _db.db;
    final rows = await database.query('audit_entries', orderBy: 'seq DESC', limit: limit);
    return rows.map(AuditEntry.fromMap).toList();
  }

  /// يعيد أول صف مكسور، أو null إذا كانت السلسلة سليمة.
  Future<AuditEntry?> firstBroken() async {
    final database = await _db.db;
    final rows = await database.query('audit_entries', orderBy: 'seq ASC');
    var previousHash = '';
    for (final row in rows) {
      final entry = AuditEntry.fromMap(row);
      final expected = AuditHasher.hash(
        seq: entry.seq,
        ts: entry.ts,
        user: entry.user,
        action: entry.action,
        detail: entry.detail,
        prev: previousHash,
      );
      if (entry.prev != previousHash || entry.hash != expected) return entry;
      previousHash = entry.hash;
    }
    return null;
  }

  /// يفحص رأس السلسلة: لو آخر صف محذوف أو السلسلة مقطوعة يرجع رسالة.
  Future<String?> headIssue() async {
    final database = await _db.db;
    final settingsRows = await database.query('settings',
        where: 'k IN (?, ?)', whereArgs: ['audit_head_seq', 'audit_head_hash']);
    String? storedSeq;
    String? storedHash;
    for (final row in settingsRows) {
      if (row['k'] == 'audit_head_seq') storedSeq = row['v'] as String?;
      if (row['k'] == 'audit_head_hash') storedHash = row['v'] as String?;
    }
    final lastRows = await database.query('audit_entries', orderBy: 'seq DESC', limit: 1);
    if (lastRows.isEmpty) {
      return storedSeq == null ? null : 'سجل التدقيق فاضي ورأسه محفوظ ($storedSeq)';
    }
    final last = AuditEntry.fromMap(lastRows.first);
    if (storedSeq != null && storedSeq != '${last.seq}') {
      return 'رأس السلسلة محفوظ على #$storedSeq وآخر صف موجود #${last.seq}، فيه صفوف ناقصة';
    }
    if (storedHash != null && storedHash != last.hash) {
      return 'تجزئة آخر صف لا تطابق الرأس المحفوظ، السجل معدّل';
    }
    return null;
  }

  Future<int> count() async {
    final database = await _db.db;
    final rows = await database.rawQuery('SELECT COUNT(*) AS c FROM audit_entries');
    return rows.first['c'] as int;
  }
}

/// الزبائن وأرصدتهم (الدين = فواتير الآجل − السدادات).
// ═══════════════════════════════════════════════════════════
// CustomerRepository
// ═══════════════════════════════════════════════════════════
class CustomerRepository {
  CustomerRepository(this._db);

  final AppDatabase _db;

  Future<List<Customer>> all() async {
    final database = await _db.db;
    final rows = await database.query('customers', orderBy: 'name');
    return rows.map(Customer.fromMap).toList();
  }

  Future<void> save(Customer customer, {required String userName}) async {
    final database = await _db.db;
    final exists = await database.query('customers',
        columns: ['id'], where: 'id = ?', whereArgs: [customer.id], limit: 1);
    await _db.write((txn) async {
      final map = {
        'id': customer.id,
        'name': customer.name,
        'phone': customer.phone,
        'wa_user': customer.waUser,
        'note': customer.note,
        'credit_limit': customer.creditLimit,
        'created_at': DateTime.now().millisecondsSinceEpoch,
        'tier': customer.tier,
        'loyalty_points': customer.loyaltyPoints,
      };
      if (exists.isEmpty) {
        await txn.insert('customers', map);
      } else {
        await txn.update('customers', map, where: 'id = ?', whereArgs: [customer.id]);
      }
    },
        action: exists.isEmpty ? 'إضافة زبون' : 'تعديل زبون',
        detail: customer.name,
        user: userName);
  }

  /// رصيد الدين الحالي (موجب = على الزبون).
  Future<int> balance(String customerId) async {
    final database = await _db.db;
    final credit = await database.rawQuery(
      'SELECT COALESCE(SUM(total),0) AS t FROM sales '
      'WHERE customer_id = ? AND pay = ? AND status != ?',
      [customerId, 'دين', 'refunded'],
    );
    final paid = await database.rawQuery(
      'SELECT COALESCE(SUM(amount),0) AS t FROM debt_payments WHERE customer_id = ?',
      [customerId],
    );
    return (credit.first['t'] as num).toInt() - (paid.first['t'] as num).toInt();
  }

  /// أعمار الديون: لكل زبون عليه مبلغ، عمر أقدم جزء غير مسدد (FIFO).
  Future<List<DebtAging>> aging() async {
    final database = await _db.db;
    final debtRows = await database.rawQuery(
      'SELECT s.customer_id AS cid, s.ts AS ts, s.total AS total, c.name AS name, c.phone AS phone '
      'FROM sales s JOIN customers c ON c.id = s.customer_id '
      'WHERE s.pay = ? AND s.status != ? ORDER BY s.ts ASC',
      ['دين', 'refunded'],
    );
    if (debtRows.isEmpty) return const [];
    final payRows = await database.rawQuery(
      'SELECT customer_id, COALESCE(SUM(amount),0) AS t FROM debt_payments GROUP BY customer_id',
    );
    final paidByCustomer = {
      for (final row in payRows) row['customer_id'] as String: (row['t'] as num).toInt(),
    };
    final grouped = <String, List<Map<String, Object?>>>{};
    for (final row in debtRows) {
      final cid = row['cid'] as String?;
      if (cid == null) continue;
      grouped.putIfAbsent(cid, () => []).add(row);
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final result = <DebtAging>[];
    for (final entry in grouped.entries) {
      final sales = entry.value;
      var balance = 0;
      for (final sale in sales) {
        balance += sale['total'] as int? ?? 0;
      }
      var paidLeft = paidByCustomer[entry.key] ?? 0;
      balance -= paidLeft;
      if (balance <= 0) continue;
      // نوزّع السدادات على الأقدم أولاً عشان نعرف عمر الباقي.
      var oldestUnpaidTs = sales.first['ts'] as int? ?? now;
      for (final sale in sales) {
        final amount = sale['total'] as int? ?? 0;
        if (paidLeft >= amount) {
          paidLeft -= amount;
          continue;
        }
        oldestUnpaidTs = sale['ts'] as int? ?? oldestUnpaidTs;
        break;
      }
      final days = ((now - oldestUnpaidTs) / Duration.millisecondsPerDay).floor();
      result.add(DebtAging(
        customerId: entry.key,
        name: sales.first['name'] as String? ?? '',
        phone: sales.first['phone'] as String?,
        balance: balance,
        oldestDays: days < 0 ? 0 : days,
      ));
    }
    result.sort((a, b) => b.oldestDays.compareTo(a.oldestDays));
    return result;
  }

  Future<List<DebtPayment>> payments(String customerId) async {
    final database = await _db.db;
    final rows = await database.query('debt_payments',
        where: 'customer_id = ?', whereArgs: [customerId], orderBy: 'ts DESC');
    return rows
        .map((row) => DebtPayment(
              id: row['id'] as String,
              customerId: row['customer_id'] as String,
              ts: row['ts'] as int,
              amount: row['amount'] as int,
              method: row['method'] as String?,
              note: row['note'] as String?,
              userName: row['user_name'] as String?,
            ))
        .toList();
  }

  /// هل يمكن بيع هذا المبلغ بالدين لهذا الزبون؟
  Future<String?> checkCredit(String customerId, int amount) async {
    final database = await _db.db;
    final rows = await database.query('customers',
        columns: ['name', 'credit_limit'], where: 'id = ?', whereArgs: [customerId], limit: 1);
    if (rows.isEmpty) return 'الزبون غير موجود';
    final limit = rows.first['credit_limit'] as int? ?? 0;
    if (limit <= 0) return null;
    final current = await balance(customerId);
    if (current + amount > limit) {
      return 'تجاوز حد الدين (${Money.fmt(limit)}). المتبقي له: ${Money.fmt(limit - current)}';
    }
    return null;
  }

  Future<void> payDebt({
    required String customerId,
    required int amount,
    required User user,
    String? method,
  }) async {
    if (amount <= 0) throw StateError('المبلغ غير صحيح');
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.write((txn) async {
      // الفحص داخل المعاملة: لا يُقبل مبلغ أكبر من الدين مهما تغيّر بين الشاشة والحفظ.
      final debtRows = await txn.rawQuery(
        'SELECT COALESCE(SUM(total),0) AS debt FROM sales '
        'WHERE customer_id = ? AND pay = ? AND status != ?',
        [customerId, 'دين', 'refunded'],
      );
      final paidRows = await txn.rawQuery(
        'SELECT COALESCE(SUM(amount),0) AS paid FROM debt_payments WHERE customer_id = ?',
        [customerId],
      );
      final current = (debtRows.first['debt'] as num).toInt() -
          (paidRows.first['paid'] as num).toInt();
      if (amount > current) {
        throw StateError('المبلغ أكبر من الدين (${Money.fmt(current)})');
      }
      await txn.insert('debt_payments', {
        'id': newId('dp'),
        'customer_id': customerId,
        'ts': now,
        'amount': amount,
        'method': method,
        'note': null,
        'user_name': user.name,
      });
    },
        action: 'سداد دين',
        detail: 'الزبون $customerId · ${Money.fmt(amount)}',
        user: user.name);
  }

  /// كل فواتير الزبون (آجل ونقد) مع السدادات، لبيان الحساب.
  Future<List<Sale>> salesOf(String customerId) async {
    final database = await _db.db;
    final rows = await database.query('sales',
        where: 'customer_id = ?', whereArgs: [customerId], orderBy: 'ts DESC');
    return rows.map((row) => Sale.fromMap(row)).toList();
  }
}

/// الموردون وأرصدتهم (المستحق = مشتريات − مدفوع).
// ═══════════════════════════════════════════════════════════
// SupplierRepository
// ═══════════════════════════════════════════════════════════
class SupplierRepository {
  SupplierRepository(this._db);

  final AppDatabase _db;

  Future<List<Supplier>> all() async {
    final database = await _db.db;
    final rows = await database.query('suppliers', orderBy: 'name');
    return rows.map(Supplier.fromMap).toList();
  }

  Future<void> save(Supplier supplier, {required String userName}) async {
    final database = await _db.db;
    final exists = await database.query('suppliers',
        columns: ['id'], where: 'id = ?', whereArgs: [supplier.id], limit: 1);
    await _db.write((txn) async {
      final map = {
        'id': supplier.id,
        'name': supplier.name,
        'phone': supplier.phone,
        'note': supplier.note,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      };
      if (exists.isEmpty) {
        await txn.insert('suppliers', map);
      } else {
        await txn.update('suppliers', map, where: 'id = ?', whereArgs: [supplier.id]);
      }
    },
        action: exists.isEmpty ? 'إضافة مورد' : 'تعديل مورد',
        detail: supplier.name,
        user: userName);
  }

  Future<int> balance(String supplierId) async {
    final database = await _db.db;
    final rows = await database.rawQuery(
      'SELECT COALESCE(SUM(total - paid),0) AS t FROM purchases WHERE supplier_id = ?',
      [supplierId],
    );
    final paidRows = await database.rawQuery(
      'SELECT COALESCE(SUM(amount),0) AS t FROM supplier_payments WHERE supplier_id = ?',
      [supplierId],
    );
    return (rows.first['t'] as num).toInt() - (paidRows.first['t'] as num).toInt();
  }

  /// سداد للمورد: سطر نقدي مستقل في حركة الصندوق + تخفيض المستحق، في معاملة واحدة.
  Future<void> pay({
    required String supplierId,
    required int amount,
    required User user,
    String method = 'كاش',
    String? note,
  }) async {
    if (amount <= 0) throw StateError('المبلغ غير صحيح');
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.write((txn) async {
      final dueRows = await txn.rawQuery(
        'SELECT COALESCE(SUM(total - paid),0) AS t FROM purchases WHERE supplier_id = ?',
        [supplierId],
      );
      final paidRows = await txn.rawQuery(
        'SELECT COALESCE(SUM(amount),0) AS t FROM supplier_payments WHERE supplier_id = ?',
        [supplierId],
      );
      final due = (dueRows.first['t'] as num).toInt() - (paidRows.first['t'] as num).toInt();
      if (amount > due) {
        throw StateError('المبلغ أكبر من المستحق للمورد (${Money.fmt(due)})');
      }
      await txn.insert('supplier_payments', {
        'id': newId('sp'),
        'supplier_id': supplierId,
        'ts': now,
        'amount': amount,
        'pay': method,
        'note': note,
        'user_name': user.name,
      });
      // سطر نقدي مستقل في المصروفات = حركة صندوق خارجة.
      await txn.insert('expenses', {
        'id': newId('ex'),
        'ts': now,
        'cat': 'سداد مورد',
        'amount': amount,
        'pay': method,
        'note': note,
        'user_name': user.name,
      });
    },
        action: 'سداد مورد',
        detail: '$supplierId · ${Money.fmt(amount)} · $method',
        user: user.name);
  }
}

/// المشتريات: تسجيل فاتورة شراء تزيد المخزون وتزيد مستحق المورد.
// ═══════════════════════════════════════════════════════════
// PurchaseRepository
// ═══════════════════════════════════════════════════════════
class PurchaseRepository {
  PurchaseRepository(this._db);

  final AppDatabase _db;

  Future<List<Purchase>> recent({int limit = 50}) async {
    final database = await _db.db;
    final rows = await database.query('purchases', orderBy: 'ts DESC', limit: limit);
    return rows.map((row) => Purchase.fromMap(row)).toList();
  }

  Future<Purchase> record({
    required String? supplierId,
    required List<PurchaseItem> items,
    required int paid,
    required User user,
    String? note,
    String? invoicePhoto,
  }) async {
    if (items.isEmpty) throw StateError('لا توجد أصناف');
    final total = items.fold<int>(0, (sum, item) => sum + item.lineTotal);
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = newId('pu');
    Purchase? created;

    await _db.write((txn) async {
      final counterRows = await txn.query('settings',
          where: 'k = ?', whereArgs: ['purchase_counter'], limit: 1);
      final number = counterRows.isEmpty ? 1 : int.parse(counterRows.first['v'] as String) + 1;
      await txn.insert('settings', {'k': 'purchase_counter', 'v': '$number'},
          conflictAlgorithm: ConflictAlgorithm.replace);

      created = Purchase(
        id: id,
        ts: now,
        total: total,
        number: number,
        supplierId: supplierId,
        paid: paid,
        userName: user.name,
        note: note,
        invoicePhoto: invoicePhoto,
        items: items,
      );

      await txn.insert('purchases', {
        'id': id,
        'no': number,
        'ts': now,
        'supplier_id': supplierId,
        'total': total,
        'paid': paid,
        'status': 'received',
        'user_name': user.name,
        'note': note,
        'invoice_photo': invoicePhoto,
      });
      for (final item in items) {
        await txn.insert('purchase_items', item.toMap(id));
        final rows = await txn.query('products',
            columns: ['track'], where: 'id = ?', whereArgs: [item.productId], limit: 1);
        final tracked = rows.isNotEmpty && (rows.first['track'] as int) == 1;
        if (!tracked) continue;
        await txn.rawUpdate(
          'UPDATE products SET stock = stock + ?, cost = ? WHERE id = ?',
          [item.qty, item.cost, item.productId],
        );
        await txn.insert('stock_moves', {
          'id': newId('m'),
          'ts': now,
          'product_id': item.productId,
          'qty': item.qty,
          'kind': 'purchase',
          'ref': id,
          'note': null,
        });
      }
    },
        action: 'شراء',
        detail: 'فاتورة شراء رقم ${created!.number} · ${Money.fmt(total)} · ${items.length} صنف',
        user: user.name);

    return created!;
  }
}

/// المصروفات.
// ═══════════════════════════════════════════════════════════
// ExpenseRepository
// ═══════════════════════════════════════════════════════════
class ExpenseRepository {
  ExpenseRepository(this._db);

  final AppDatabase _db;

  Future<List<Expense>> recent({int limit = 100, int? since}) async {
    final database = await _db.db;
    final rows = await database.query('expenses',
        where: since == null ? null : 'ts >= ?',
        whereArgs: since == null ? null : [since],
        orderBy: 'ts DESC',
        limit: limit);
    return rows.map(Expense.fromMap).toList();
  }

  Future<void> add(Expense expense, {required User user}) async {
    await _db.write((txn) async {
      await txn.insert('expenses', expense.toMap());
    },
        action: 'مصروف',
        detail: '${expense.category ?? ''} · ${Money.fmt(expense.amount)}',
        user: user.name);
  }

  Future<int> totalSince(int from) async {
    final database = await _db.db;
    final rows = await database.rawQuery(
      'SELECT COALESCE(SUM(amount),0) AS t FROM expenses WHERE ts >= ?',
      [from],
    );
    return (rows.first['t'] as num).toInt();
  }
}


/// بطاقات الهدايا: إنشاء، شحن، وقراءة الرصيد.
// ═══════════════════════════════════════════════════════════
// GiftCardRepository
// ═══════════════════════════════════════════════════════════
class GiftCardRepository {
  GiftCardRepository(this._db);

  final AppDatabase _db;

  Future<List<GiftCard>> all({bool activeOnly = false}) async {
    final database = await _db.db;
    final rows = await database.query('gift_cards',
        where: activeOnly ? 'status = ? AND balance > 0' : null,
        whereArgs: activeOnly ? ['active'] : null,
        orderBy: 'created_ts DESC');
    return rows.map(GiftCard.fromMap).toList();
  }

  Future<GiftCard?> byId(String id) async {
    final database = await _db.db;
    final rows = await database.query('gift_cards', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : GiftCard.fromMap(rows.first);
  }

  Future<GiftCard?> byCode(String code) async {
    final database = await _db.db;
    final rows = await database.query('gift_cards',
        where: 'code = ?', whereArgs: [code.trim()], limit: 1);
    return rows.isEmpty ? null : GiftCard.fromMap(rows.first);
  }

  /// إنشاء بطاقة جديدة برصيد افتتاحي (المبلغ بالملّيم).
  Future<GiftCard> create({
    required String code,
    required int amount,
    required String user,
    String? note,
  }) async {
    final card = GiftCard(
      id: newId('g'),
      code: code.trim(),
      balance: amount,
      createdTs: DateTime.now().millisecondsSinceEpoch,
      note: note,
    );
    await _db.write((txn) async {
      await txn.insert('gift_cards', card.toMap());
    }, action: 'gift_card_create', detail: '${card.code} ${card.balance}', user: user);
    return card;
  }

  /// شحن رصيد بطاقة موجودة.
  Future<void> topUp({required String id, required int amount, required String user}) async {
    if (amount <= 0) throw StateError('المبلغ لازم يكون أكبر من صفر');
    await _db.write((txn) async {
      final rows = await txn.query('gift_cards', where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) throw StateError('البطاقة غير موجودة');
      final balance = rows.first['balance'] as int? ?? 0;
      final next = balance + amount;
      await txn.update('gift_cards', {'balance': next, 'status': 'active'},
          where: 'id = ?', whereArgs: [id]);
    }, action: 'gift_card_topup', detail: '$id $amount', user: user);
  }
}


/// قوائم الأسعار حسب نوع الزبون (تجزئة/جملة/أي نوع يكتبه المدير).
// ═══════════════════════════════════════════════════════════
// PriceListRepository
// ═══════════════════════════════════════════════════════════
class PriceListRepository {
  PriceListRepository(this._db);

  final AppDatabase _db;

  Future<List<String>> tiers() async {
    final database = await _db.db;
    final rows = await database.rawQuery(
        'SELECT DISTINCT tier FROM price_list_items WHERE tier <> \'\' ORDER BY tier');
    return rows.map((row) => row['tier'] as String).toList();
  }

  Future<List<PriceListItem>> forProduct(String productId) async {
    final database = await _db.db;
    final rows = await database.query('price_list_items',
        where: 'product_id = ?', whereArgs: [productId], orderBy: 'tier');
    return rows.map(PriceListItem.fromMap).toList();
  }

  /// أسعار نوع زبون كامل: product_id → السعر بالملّيم.
  Future<Map<String, int>> pricesForTier(String tier) async {
    if (tier.trim().isEmpty) return {};
    final database = await _db.db;
    final rows = await database.query('price_list_items',
        where: 'tier = ?', whereArgs: [tier.trim()]);
    return {
      for (final row in rows) row['product_id'] as String: row['price'] as int,
    };
  }

  Future<void> setPrice({
    required String productId,
    required String tier,
    required int price,
    required String user,
  }) async {
    final clean = tier.trim();
    if (clean.isEmpty) throw StateError('اكتب اسم نوع الزبون');
    if (price < 0) throw StateError('السعر لا يكون سالب');
    await _db.write((txn) async {
      await txn.insert(
        'price_list_items',
        {'product_id': productId, 'tier': clean, 'price': price},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }, action: 'قائمة أسعار', detail: '$productId · $clean: $price', user: user);
  }

  Future<void> remove({
    required String productId,
    required String tier,
    required String user,
  }) async {
    await _db.write((txn) async {
      await txn.delete('price_list_items',
          where: 'product_id = ? AND tier = ?', whereArgs: [productId, tier]);
    }, action: 'حذف سعر نوع', detail: '$productId · $tier', user: user);
  }
}

/// العروض التلقائية: خصم % عند كمية دنيا لصنف أو قسم.
// ═══════════════════════════════════════════════════════════
// PromotionRepository
// ═══════════════════════════════════════════════════════════
class PromotionRepository {
  PromotionRepository(this._db);

  final AppDatabase _db;

  Future<List<Promotion>> all({bool activeOnly = false}) async {
    final database = await _db.db;
    final rows = await database.query('promotions',
        where: activeOnly ? 'active = 1' : null, orderBy: 'created_ts DESC');
    return rows.map(Promotion.fromMap).toList();
  }

  Future<void> add({
    required String name,
    String? productId,
    String? category,
    required double minQty,
    required double percentOff,
    required String user,
    int? startsTs,
    int? endsTs,
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) throw StateError('اكتب اسم العرض');
    if ((productId == null || productId.isEmpty) && (category == null || category.isEmpty)) {
      throw StateError('حدّد صنف أو قسم للعرض');
    }
    if (percentOff <= 0 || percentOff > 100) throw StateError('نسبة الخصم بين 0 و 100');
    if (minQty < 0) throw StateError('الكمية الدنيا لا تكون سالبة');
    final promo = Promotion(
      id: newId('p'),
      name: clean,
      productId: (productId == null || productId.isEmpty) ? null : productId,
      category: (category == null || category.isEmpty) ? null : category,
      minQty: minQty,
      percentOff: percentOff,
      startsTs: startsTs,
      endsTs: endsTs,
    );
    await _db.write((txn) async {
      await txn.insert('promotions', {
        'id': promo.id,
        'name': promo.name,
        'product_id': promo.productId,
        'category': promo.category,
        'min_qty': promo.minQty,
        'percent_off': promo.percentOff,
        'active': 1,
        'created_ts': DateTime.now().millisecondsSinceEpoch,
        'starts_ts': promo.startsTs,
        'ends_ts': promo.endsTs,
      });
    }, action: 'عرض جديد', detail: '${promo.name} · ${promo.percentOff}%', user: user);
  }

  Future<void> setActive({required String id, required bool active, required String user}) async {
    await _db.write((txn) async {
      await txn.update('promotions', {'active': active ? 1 : 0},
          where: 'id = ?', whereArgs: [id]);
    }, action: 'تعديل عرض', detail: '$id → ${active ? 'مفعّل' : 'موقوف'}', user: user);
  }

  Future<void> remove({required String id, required String user}) async {
    await _db.write((txn) async {
      await txn.delete('promotions', where: 'id = ?', whereArgs: [id]);
    }, action: 'حذف عرض', detail: id, user: user);
  }
}

/// أمر شراء لسطر واحد قبل الاستلام.
class PurchaseOrderLine {
  PurchaseOrderLine({
    required this.productId,
    required this.name,
    required this.qty,
    this.receivedQty = 0,
    this.cost = 0,
  });

  final String productId;
  final String name;
  final double qty;
  double receivedQty;
  final int cost;

  double get remaining => qty - receivedQty;
}

/// أمر شراء: إنشاء (يدوي أو مسودة من الأصناف الناقصة)، واستلام كامل أو جزئي.
// ═══════════════════════════════════════════════════════════
// PurchaseOrderRepository
// ═══════════════════════════════════════════════════════════
class PurchaseOrderRepository {
  PurchaseOrderRepository(this._db);

  final AppDatabase _db;

  Future<List<Map<String, Object?>>> open() async {
    final database = await _db.db;
    return database.query('purchase_orders',
        where: 'status <> ?', whereArgs: ['received'], orderBy: 'ts DESC');
  }

  Future<List<PurchaseOrderLine>> lines(String orderId) async {
    final database = await _db.db;
    final rows = await database.query('purchase_order_items',
        where: 'order_id = ?', whereArgs: [orderId], orderBy: 'id');
    return [
      for (final row in rows)
        PurchaseOrderLine(
          productId: row['product_id'] as String,
          name: (row['name'] as String?) ?? '',
          qty: (row['qty'] as num).toDouble(),
          receivedQty: (row['received_qty'] as num?)?.toDouble() ?? 0,
          cost: row['cost'] as int? ?? 0,
        ),
    ];
  }

  Future<String> create({
    required String? supplierId,
    required List<PurchaseOrderLine> lines,
    required User user,
    String? note,
  }) async {
    if (lines.isEmpty) throw StateError('أضف صنفاً واحداً على الأقل');
    final id = newId('po');
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.write((txn) async {
      final counterRows = await txn.query('settings',
          where: 'k = ?', whereArgs: ['po_counter'], limit: 1);
      final number = counterRows.isEmpty ? 1 : int.parse(counterRows.first['v'] as String) + 1;
      await txn.insert('settings', {'k': 'po_counter', 'v': '$number'},
          conflictAlgorithm: ConflictAlgorithm.replace);
      await txn.insert('purchase_orders', {
        'id': id,
        'no': number,
        'ts': now,
        'supplier_id': supplierId,
        'status': 'ordered',
        'note': note,
        'user_name': user.name,
      });
      for (final line in lines) {
        await txn.insert('purchase_order_items', {
          'order_id': id,
          'product_id': line.productId,
          'name': line.name,
          'qty': line.qty,
          'received_qty': 0,
          'cost': line.cost,
        });
      }
    }, action: 'أمر شراء', detail: '${lines.length} صنف', user: user.name);
    return id;
  }

  /// مسودة أمر شراء من الأصناف اللي وصلت الحد الأدنى.
  Future<List<PurchaseOrderLine>> draftFromLowStock() async {
    final database = await _db.db;
    final rows = await database.rawQuery(
      'SELECT id, name, stock, min_stock, cost FROM products '
      'WHERE active = 1 AND track = 1 AND min_stock > 0 AND stock <= min_stock ORDER BY name',
    );
    return [
      for (final row in rows)
        PurchaseOrderLine(
          productId: row['id'] as String,
          name: row['name'] as String,
          qty: ((row['min_stock'] as num).toDouble() - (row['stock'] as num).toDouble())
              .clamp(1.0, 1000000.0)
              .toDouble(),
          cost: row['cost'] as int? ?? 0,
        ),
    ];
  }

  /// استلام أمر شراء: فاتورة شراء + تحديث المخزون والكلفة + دفعة صلاحية — معاملة واحدة.
  Future<void> receive({
    required String orderId,
    required Map<String, double> receivedQty, // product_id → الكمية المستلمة الآن
    required User user,
    int paid = 0,
    int? expiryTs,
    String? note,
  }) async {
    final orderRows = await (await _db.db).query('purchase_orders',
        where: 'id = ?', whereArgs: [orderId], limit: 1);
    if (orderRows.isEmpty) throw StateError('أمر الشراء غير موجود');
    final order = orderRows.first;
    final items = await lines(orderId);
    final now = DateTime.now().millisecondsSinceEpoch;
    final purchaseId = newId('pu');
    var total = 0;
    final receiving = <PurchaseOrderLine, double>{};

    for (final line in items) {
      final qty = receivedQty[line.productId] ?? 0;
      if (qty <= 0) continue;
      if (qty > line.remaining + 0.0001) {
        throw StateError('الكمية المستلمة أكبر من المتبقي في ${line.name}');
      }
      receiving[line] = qty;
      total += (line.cost * qty).round();
    }
    if (receiving.isEmpty) throw StateError('أدخل كمية مستلمة واحدة على الأقل');

    await _db.write((txn) async {
      final counterRows = await txn.query('settings',
          where: 'k = ?', whereArgs: ['purchase_counter'], limit: 1);
      final number = counterRows.isEmpty ? 1 : int.parse(counterRows.first['v'] as String) + 1;
      await txn.insert('settings', {'k': 'purchase_counter', 'v': '$number'},
          conflictAlgorithm: ConflictAlgorithm.replace);

      await txn.insert('purchases', {
        'id': purchaseId,
        'no': number,
        'ts': now,
        'supplier_id': order['supplier_id'],
        'total': total,
        'paid': paid,
        'status': 'received',
        'user_name': user.name,
        'note': note,
      });

      for (final entry in receiving.entries) {
        final line = entry.key;
        final qty = entry.value;
        await txn.insert('purchase_items', {
          'purchase_id': purchaseId,
          'product_id': line.productId,
          'name': line.name,
          'qty': qty,
          'cost': line.cost,
        });
        // كل سطور نفس الصنف في الأمر تتحدث معاً.
        await txn.rawUpdate(
          'UPDATE purchase_order_items SET received_qty = received_qty + ? '
          'WHERE order_id = ? AND product_id = ?',
          [qty, orderId, line.productId],
        );
        await txn.rawUpdate(
          'UPDATE products SET stock = stock + ?, cost = ? WHERE id = ?',
          [qty, line.cost, line.productId],
        );
        await txn.insert('stock_moves', {
          'id': newId('m'),
          'ts': now,
          'product_id': line.productId,
          'qty': qty,
          'kind': 'purchase',
          'ref': purchaseId,
          'note': null,
        });
        if (expiryTs != null) {
          await txn.insert('batches', {
            'id': newId('b'),
            'product_id': line.productId,
            'qty': qty,
            'cost': line.cost,
            'expiry_ts': expiryTs,
            'purchase_id': purchaseId,
            'created_ts': now,
          });
        }
      }

      // حالة الأمر: مستلم كامل أو جزئي.
      final leftRows = await txn.rawQuery(
        'SELECT COUNT(*) AS c FROM purchase_order_items '
        'WHERE order_id = ? AND received_qty + 0.0001 < qty',
        [orderId],
      );
      final left = (leftRows.first['c'] as int?) ?? 0;
      await txn.update('purchase_orders', {'status': left == 0 ? 'received' : 'partial'},
          where: 'id = ?', whereArgs: [orderId]);
    },
        action: 'استلام أمر شراء',
        detail: 'أمر $orderId · ${Money.fmt(total)}',
        user: user.name);
  }
}

/// دفعات الصلاحية: القريبة من الانتهاء والمخزون الراكد.
// ═══════════════════════════════════════════════════════════
// BatchRepository
// ═══════════════════════════════════════════════════════════
class BatchRepository {
  BatchRepository(this._db);

  final AppDatabase _db;

  Future<List<Map<String, Object?>>> nearExpiry({int days = 30}) async {
    final database = await _db.db;
    final limit = DateTime.now().add(Duration(days: days)).millisecondsSinceEpoch;
    return database.rawQuery(
      'SELECT b.product_id, p.name, SUM(b.qty) AS qty, MIN(b.expiry_ts) AS expiry_ts '
      'FROM batches b LEFT JOIN products p ON p.id = b.product_id '
      'WHERE b.qty > 0 AND b.expiry_ts IS NOT NULL AND b.expiry_ts <= ? '
      'GROUP BY b.product_id ORDER BY expiry_ts',
      [limit],
    );
  }

  Future<List<Map<String, Object?>>> deadStock({int days = 60}) async {
    final database = await _db.db;
    final since = DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch;
    return database.rawQuery(
      'SELECT p.id, p.name, p.stock, MAX(m.ts) AS last_move FROM products p '
      'LEFT JOIN stock_moves m ON m.product_id = p.id AND m.qty < 0 '
      'WHERE p.active = 1 AND p.track = 1 AND p.stock > 0 '
      'GROUP BY p.id HAVING last_move IS NULL OR last_move < ? ORDER BY p.stock DESC',
      [since],
    );
  }
}

/// الجرد الدوري: عدّ فعلي ثم اعتماد الفروقات كمخزون.
// ═══════════════════════════════════════════════════════════
// StockCountRepository
// ═══════════════════════════════════════════════════════════
class StockCountRepository {
  StockCountRepository(this._db);

  final AppDatabase _db;

  Future<String> start({required User user, String? note}) async {
    final id = newId('sc');
    final now = DateTime.now().millisecondsSinceEpoch;
    final database = await _db.db;
    final products = await database.query('products',
        columns: ['id', 'name', 'stock'],
        where: 'active = 1 AND track = 1',
        orderBy: 'name');
    await _db.write((txn) async {
      await txn.insert('stock_counts', {
        'id': id,
        'ts': now,
        'status': 'open',
        'note': note,
        'user_name': user.name,
      });
      for (final product in products) {
        await txn.insert('stock_count_items', {
          'count_id': id,
          'product_id': product['id'],
          'name': product['name'],
          'expected': (product['stock'] as num).toDouble(),
          'counted': (product['stock'] as num).toDouble(),
        });
      }
    }, action: 'بدء جرد', detail: '${products.length} صنف', user: user.name);
    return id;
  }

  Future<List<Map<String, Object?>>> all() async {
    final database = await _db.db;
    return database.query('stock_counts', orderBy: 'ts DESC', limit: 50);
  }

  Future<List<Map<String, Object?>>> items(String countId) async {
    final database = await _db.db;
    return database.query('stock_count_items',
        where: 'count_id = ?', whereArgs: [countId], orderBy: 'name');
  }

  Future<void> setCounted({
    required String countId,
    required String productId,
    required double counted,
    required User user,
  }) async {
    await _db.write((txn) async {
      await txn.update('stock_count_items', {'counted': counted},
          where: 'count_id = ? AND product_id = ?', whereArgs: [countId, productId]);
    }, action: 'عدّ صنف', detail: '$productId: $counted', user: user.name);
  }

  /// اعتماد الجرد: يطبّق الفروقات كمخزون ويسجل حركات.
  Future<int> approve({required String countId, required User user}) async {
    if (!user.isAdmin) throw StateError('اعتماد الجرد للمدير فقط');
    final rows = await items(countId);
    final now = DateTime.now().millisecondsSinceEpoch;
    var changed = 0;
    await _db.write((txn) async {
      for (final row in rows) {
        final expected = (row['expected'] as num).toDouble();
        final counted = (row['counted'] as num).toDouble();
        final diff = counted - expected;
        if (diff.abs() < 0.0001) continue;
        changed++;
        final productId = row['product_id'] as String;
        await txn.rawUpdate('UPDATE products SET stock = ? WHERE id = ?', [counted, productId]);
        await txn.insert('stock_moves', {
          'id': newId('m'),
          'ts': now,
          'product_id': productId,
          'qty': diff,
          'kind': 'count',
          'ref': countId,
          'note': null,
        });
      }
      await txn.update('stock_counts', {'status': 'approved'},
          where: 'id = ?', whereArgs: [countId]);
    }, action: 'اعتماد جرد', detail: '$changed صنف بفرق', user: user.name);
    return changed;
  }
}
