import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:gpos/core/database.dart';
import 'package:gpos/core/sync.dart';
import 'package:gpos/data/models.dart';
import 'package:gpos/data/repositories.dart';

/// مزامنة جهازين: نحاكي الجهاز الثاني بقاعدة بيانات ثانية على نفس الجهاز،
/// والخادم يشتغل على 127.0.0.1 — هذا اختبار حقيقي للمحرك، لكنه ليس تجربة
/// على تليفونين فعليين.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    // اختبار Flutter يمنع الشبكة افتراضياً؛ نحتاج الشبكة المحلية هنا.
    HttpOverrides.global = null;
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  const admin = User(id: 'u1', name: 'مدير', role: 'admin', pinHash: 'x');
  const portA = 18787;

  late AppDatabase dbA;
  late AppDatabase dbB;
  late SyncService syncA;
  late SyncService syncB;

  setUp(() async {
    dbA = AppDatabase.named('gpos_sync_a.db');
    dbB = AppDatabase.named('gpos_sync_b.db');
    await dbA.resetForTests();
    await dbB.resetForTests();
    await dbA.db;
    await dbB.db;
    syncA = SyncService(dbA, port: portA);
    syncB = SyncService(dbB, port: 18788);
    await syncA.startServer();
  });

  tearDown(() async {
    await syncA.stopServer();
    await syncB.stopServer();
  });

  test('جهازين: كل واحد يبيع لوحده، وبعد المزامنة الأصناف والكميات تتوافق', () async {
    final productsA = ProductRepository(dbA);
    final productsB = ProductRepository(dbB);
    final salesA = SaleRepository(dbA);

    // الجهاز الأول: صنف معروف + بيع (ينقص المخزون).
    final listA = await productsA.all();
    expect(listA, isNotEmpty);
    final shared = listA.first;
    await productsA.adjustStock(shared, shared.stock - 2, userName: admin.name);
    final afterSale = (await productsA.all()).firstWhere((p) => p.id == shared.id);

    // الجهاز الثاني: صنف جديد ما موجود عند الأول.
    const newProduct = Product(
      id: 'p-sync-new',
      name: 'صنف من الجهاز الثاني',
      price: 7500,
      cost: 5000,
      stock: 12,
      trackStock: true,
      barcode: '2000000000017',
    );
    await productsB.save(newProduct, userName: admin.name);

    // الجهاز الثاني يتصل بالأول.
    final result = await syncB.syncWith(host: '127.0.0.1', peerPort: portA);
    expect(result.peer, isNotEmpty);
    expect(result.pushed, greaterThan(0), reason: 'الجهاز الثاني عنده تعديل يبعته');

    // 1) الصنف الجديد وصل للأول.
    final onA = (await productsA.all()).where((p) => p.id == newProduct.id);
    expect(onA, isNotEmpty, reason: 'الصنف الجديد انتقل للجهاز الأول');
    expect(onA.first.stock, 12);

    // 2) تعديل الكمية وصل للثاني.
    final onB = (await productsB.all()).firstWhere((p) => p.id == shared.id);
    expect(onB.stock, afterSale.stock, reason: 'الكمية بعد البيع انتقلت للجهاز الثاني');

    // 3) مزامنة ثانية بدون تغييرات: ما تنقل شي.
    final second = await syncB.syncWith(host: '127.0.0.1', peerPort: portA);
    expect(second.pushed, 0);
    expect(second.pulled, 0);

    // 4) لو انقطع الرابط، كل جهاز يكمل شغل عادي (البيع ما يعتمد على الشبكة).
    final lines = [
      CartLine(
        productId: shared.id,
        name: shared.name,
        price: shared.price,
        cost: shared.cost,
        qty: 1,
      ),
    ];
    final sale = await salesA.commit(
      lines: lines,
      discount: 0,
      payMethod: 'كاش',
      paid: shared.price,
      user: admin,
    );
    expect(sale.total, greaterThan(0), reason: 'البيع شغّال بدون أي مزامنة');
  });

  test('المفضل ينتقل بين الجهازين مع المزامنة', () async {
    final productsA = ProductRepository(dbA);
    final productsB = ProductRepository(dbB);
    final shared = (await productsA.all()).first;
    await productsA.save(shared.copyWith(isFavorite: true), userName: admin.name);

    await syncB.syncWith(host: '127.0.0.1', peerPort: portA);

    final onB = (await productsB.all()).firstWhere((p) => p.id == shared.id);
    expect(onB.isFavorite, isTrue, reason: 'علامة المفضل انتقلت للجهاز الثاني');
  });

  test('تعارض: نفس الصنف اتعدّل في الجهازين، الأحدث يفوز ويطلع تنبيه للمالك', () async {
    final productsA = ProductRepository(dbA);
    final productsB = ProductRepository(dbB);

    // مزامنة أولى عشان الجهازين يعرفون نفس الأصناف.
    await syncB.syncWith(host: '127.0.0.1', peerPort: portA);
    final shared = (await productsA.all()).first;
    final onB = (await productsB.all()).firstWhere((p) => p.id == shared.id);

    // الجهاز الأول يعدّل الكمية، وبعدها الجهاز الثاني يعدّل نفس الصنف.
    await productsA.adjustStock(shared, shared.stock + 3, userName: admin.name);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await productsB.adjustStock(onB, onB.stock + 7, userName: admin.name);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    // مزامنة: تعديل الجهاز الثاني أحدث، فيفوز.
    final result = await syncB.syncWith(host: '127.0.0.1', peerPort: portA);
    expect(result.conflicts, greaterThan(0), reason: 'التعارض انسجّل للمراجعة');

    // الكمية عند الأول صارت كمية الثاني (الأحدث).
    final merged = (await productsA.all()).firstWhere((p) => p.id == shared.id);
    final expected = (await productsB.all()).firstWhere((p) => p.id == shared.id).stock;
    expect(merged.stock, expected, reason: 'الأحدث تعديلاً فاز');

    // التنبيه موجود في الجهاز الأول (اللي استقبل التعديل).
    final conflicts = await syncA.openConflicts();
    expect(conflicts, isNotEmpty);
    expect(conflicts.first.productId, shared.id);
    expect(conflicts.first.localQty, shared.stock + 3);
    expect(conflicts.first.remoteQty, onB.stock + 7);

    // المالك يختار كمية الجهاز الأول، والكمية ترجع لها.
    await syncA.resolveConflict(conflicts.first, keep: 'local');
    final resolved = (await productsA.all()).firstWhere((p) => p.id == shared.id);
    expect(resolved.stock, shared.stock + 3, reason: 'اختيار المالك هو اللي ينفّذ');
    expect(await syncA.openConflicts(), isEmpty, reason: 'التعارض اتقفل');
  });

  test('صنف خلص في جهاز: الثاني يشوفه صفر بعد المزامنة (سبب الطلب)', () async {
    final productsA = ProductRepository(dbA);
    final productsB = ProductRepository(dbB);

    await syncB.syncWith(host: '127.0.0.1', peerPort: portA);
    final shared = (await productsA.all()).first;
    final onB = (await productsB.all()).firstWhere((p) => p.id == shared.id);
    expect(onB.stock, shared.stock);

    // الجهاز الأول يبيع كل الكمية.
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await productsA.adjustStock(shared, 0, userName: admin.name);

    // مزامنة تلقائية (نفس اللي تصير كل 10 ثواني).
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final result = await syncB.syncWith(host: '127.0.0.1', peerPort: portA);
    expect(result.pulled, greaterThan(0), reason: 'التعديل وصل');

    final after = (await productsB.all()).firstWhere((p) => p.id == shared.id);
    expect(after.stock, 0, reason: 'الجهاز الثاني يشوف الصنف خلص');
    expect(after.stock <= 0, isTrue, reason: 'الشاشة تعرضه "خلص"');
  });
}
