/// مزامنة بين جهازين في نفس المحل بدون إنترنت.
///
/// كل جهاز يبيع لوحده ويشتغل عادي لو الرابط انقطع. لما الجهازين يكونون على نفس
/// شبكة الواي فاي، واحد يشغّل خادم صغير والتاني يتصل به، ويتبادلون الأصناف
/// والكميات. التعارض (نفس الصنف اتعدّل في الجهازين قبل المزامنة) يحلّه الأحدث
/// تعديلاً، ويطلع تنبيه للمالك يراجعه.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:sqflite/sqflite.dart';

import 'database.dart';
import 'money.dart';

/// نتيجة مزامنة واحدة.
class SyncResult {
  const SyncResult({
    required this.pulled,
    required this.pushed,
    required this.conflicts,
    required this.peer,
  });

  /// عدد الأصناف اللي جاءت من الجهاز الثاني.
  final int pulled;

  /// عدد الأصناف اللي راحت للجهاز الثاني.
  final int pushed;

  /// عدد التعارضات اللي انحلّت في هذه المزامنة.
  final int conflicts;

  /// اسم الجهاز اللي تزامنا معه.
  final String peer;
}

/// تعارض مزامنة بانتظار مراجعة المالك.
class SyncConflict {
  const SyncConflict({
    required this.id,
    required this.ts,
    required this.productId,
    required this.name,
    required this.localQty,
    required this.remoteQty,
    required this.localAt,
    required this.remoteAt,
    required this.winner,
    this.peer,
  });

  final String id;
  final int ts;
  final String productId;
  final String name;
  final double localQty;
  final double remoteQty;
  final int localAt;
  final int remoteAt;
  /// الجهاز اللي فاز بكميته: 'local' أو 'remote'.
  final String winner;
  final String? peer;

  factory SyncConflict.fromMap(Map<String, Object?> map) => SyncConflict(
        id: map['id'] as String,
        ts: map['ts'] as int? ?? 0,
        productId: map['product_id'] as String,
        name: map['name'] as String? ?? '',
        localQty: (map['local_qty'] as num?)?.toDouble() ?? 0,
        remoteQty: (map['remote_qty'] as num?)?.toDouble() ?? 0,
        localAt: map['local_at'] as int? ?? 0,
        remoteAt: map['remote_at'] as int? ?? 0,
        winner: map['winner'] as String? ?? 'local',
        peer: map['peer'] as String?,
      );
}

class SyncService {
  SyncService(this.db, {this.port = 8787});

  final AppDatabase db;
  final int port;

  static const String _stateKey = 'sync_last_at';

  HttpServer? _server;

  bool get isServing => _server != null;

  /// يفتح الخادم على هذا الجهاز عشان الجهاز الثاني يتصل به.
  Future<void> startServer() async {
    if (_server != null) return;
    await db.ensureDeviceId();
    final server = await HttpServer.bind(InternetAddress.anyIPv4, port, shared: false);
    _server = server;
    server.listen((request) async {
      try {
        await _handle(request);
      } catch (error) {
        request.response.statusCode = 500;
        request.response.write(jsonEncode({'error': '$error'}));
        await request.response.close();
      }
    });
  }

  Future<void> stopServer() async {
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> _handle(HttpRequest request) async {
    final database = await db.db;
    final path = request.uri.path;
    if (request.method == 'GET' && path == '/ping') {
      final device = await db.ensureDeviceId();
      final rows = await database.query('settings',
          columns: ['v'], where: 'k = ?', whereArgs: ['store_name'], limit: 1);
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'app': 'gpos',
        'device': device,
        'store': rows.isEmpty ? '' : rows.first['v'],
        'schema': AppDatabase.schemaVersion,
      }));
      await request.response.close();
      return;
    }
    if (request.method == 'GET' && path == '/products') {
      final since = int.tryParse(request.uri.queryParameters['since'] ?? '0') ?? 0;
      final products = await _productsSince(since);
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'device': await db.ensureDeviceId(),
        'products': products,
      }));
      await request.response.close();
      return;
    }
    if (request.method == 'POST' && path == '/apply') {
      final body = await utf8.decoder.bind(request).join();
      final decoded = jsonDecode(body) as Map<String, Object?>;
      final products = (decoded['products'] as List? ?? const [])
          .map((item) => Map<String, Object?>.from(item as Map))
          .toList();
      final peer = decoded['device'] as String? ?? 'جهاز';
      final applied = await applyRemote(products, peer: peer);
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'device': await db.ensureDeviceId(),
        'applied': applied.applied,
        'conflicts': applied.conflicts,
      }));
      await request.response.close();
      return;
    }
    request.response.statusCode = 404;
    await request.response.close();
  }

  /// يتصل بجهاز ثاني ويتبادل معه التعديلات في الاتجاهين.
  Future<SyncResult> syncWith({required String host, int? peerPort}) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5)
      ..idleTimeout = const Duration(seconds: 10);
    final targetPort = peerPort ?? port;
    final database = await db.db;
    final since = await lastSyncAt();
    try {
      // 1) نجيب اللي تغيّر عند الجهاز الثاني.
      final getRequest = await client.getUrl(Uri.parse('http://$host:$targetPort/products?since=$since'));
      final getResponse = await getRequest.close();
      final getBody = await utf8.decoder.bind(getResponse).join();
      final remoteJson = jsonDecode(getBody) as Map<String, Object?>;
      final remoteProducts = (remoteJson['products'] as List? ?? const [])
          .map((item) => Map<String, Object?>.from(item as Map))
          .toList();
      final peerDevice = remoteJson['device'] as String? ?? host;

      final pulledResult = await applyRemote(remoteProducts, peer: peerDevice);
      final pulled = pulledResult.applied;
      var remoteConflicts = pulledResult.conflicts;

      // 2) نبعت اللي تغيّر عندنا (بعد ما طبّقنا الجاي، عشان ما نرجع نرسل نفس الشي).
      final ours = await _productsSince(since);
      final postRequest = await client.postUrl(Uri.parse('http://$host:$targetPort/apply'));
      postRequest.headers.contentType = ContentType.json;
      postRequest.write(jsonEncode({
        'device': await db.ensureDeviceId(),
        'products': ours,
      }));
      final postResponse = await postRequest.close();
      final postBody = await utf8.decoder.bind(postResponse).join();
      try {
        final postJson = jsonDecode(postBody) as Map<String, Object?>;
        remoteConflicts += (postJson['conflicts'] as num?)?.toInt() ?? 0;
      } catch (_) {
        // الرد مو مفهوم — المزامنة نفسها نجحت، ما نكسر شي.
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      await database.insert('settings', {'k': _stateKey, 'v': '$now'},
          conflictAlgorithm: ConflictAlgorithm.replace);
      await database.insert('settings', {'k': 'sync_peer', 'v': peerDevice},
          conflictAlgorithm: ConflictAlgorithm.replace);
      final conflicts = remoteConflicts + await _conflictsSince(since);
      return SyncResult(
        pulled: pulled,
        pushed: ours.length,
        conflicts: conflicts,
        peer: peerDevice,
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<int> lastSyncAt() async {
    final database = await db.db;
    final rows = await database.query('settings',
        columns: ['v'], where: 'k = ?', whereArgs: [_stateKey], limit: 1);
    if (rows.isEmpty) return 0;
    return int.tryParse(rows.first['v'] as String? ?? '0') ?? 0;
  }

  Future<int> _conflictsSince(int since) async {
    final database = await db.db;
    final rows = await database.rawQuery(
      'SELECT COUNT(*) AS c FROM sync_conflicts WHERE ts > ?',
      [since],
    );
    return (rows.first['c'] as num).toInt();
  }

  /// الأصناف اللي اتعدّلت بعد وقت معيّن (أو الكل لو since = 0).
  Future<List<Map<String, Object?>>> _productsSince(int since) async {
    final database = await db.db;
    final rows = await database.query(
      'products',
      where: 'updated_at > ?',
      whereArgs: [since],
      orderBy: 'updated_at ASC',
    );
    return [
      for (final row in rows)
        {
          'id': row['id'],
          'name': row['name'],
          'price': row['price'],
          'cost': row['cost'],
          'stock': row['stock'],
          'min_stock': row['min_stock'],
          'cat': row['cat'],
          'track': row['track'],
          'active': row['active'],
          'barcode': row['barcode'],
          'image': row['image'],
          'off': row['off'],
          'unit': row['unit'],
          'by_weight': row['by_weight'],
          'created_at': row['created_at'],
          'expiry_date': row['expiry_date'],
          'oversell': row['oversell'],
          'is_fav': row['is_fav'],
          'updated_at': row['updated_at'],
          'device_id': row['device_id'],
        },
    ];
  }

  /// يطبّق أصناف جاءت من جهاز ثاني: الأحدث تعديلاً يفوز، والتعارض يُسجّل للمراجعة.
  /// يرجّع عدد الأصناف اللي اتغيّرت عندنا فعلاً.
  Future<({int applied, int conflicts})> applyRemote(
    List<Map<String, Object?>> remote, {
    required String peer,
  }) async {
    if (remote.isEmpty) return (applied: 0, conflicts: 0);
    final database = await db.db;
    final myDevice = await db.ensureDeviceId();
    final lastSync = await lastSyncAt();
    var changed = 0;
    var conflictCount = 0;

    await database.transaction((txn) async {
      for (final item in remote) {
        final id = item['id'] as String?;
        if (id == null || id.isEmpty) continue;
        final rows = await txn.query('products', where: 'id = ?', whereArgs: [id], limit: 1);
        final remoteAt = (item['updated_at'] as num?)?.toInt() ?? 0;
        final remoteQty = (item['stock'] as num?)?.toDouble() ?? 0;
        final remoteDevice = item['device_id'] as String? ?? peer;
        // تعديل جاي من نفس الجهاز ما يحتاج تطبيق.
        if (remoteDevice == myDevice) continue;

        if (rows.isEmpty) {
          // صنف جديد من الجهاز الثاني: نضيفه كما هو.
          final map = Map<String, Object?>.from(item);
          await txn.insert('products', map, conflictAlgorithm: ConflictAlgorithm.ignore);
          changed++;
          continue;
        }

        final local = rows.first;
        final localAt = (local['updated_at'] as num?)?.toInt() ?? 0;
        final localQty = (local['stock'] as num?)?.toDouble() ?? 0;
        if (remoteAt <= localAt) continue; // محلي أحدث، ما نغيّر شي

        // تعارض: الجهازين عدّلوا نفس الصنف بعد آخر مزامنة.
        if (localAt > lastSync && (localQty - remoteQty).abs() > 0.0001) {
          await txn.insert('sync_conflicts', {
            'id': 'sc-${DateTime.now().microsecondsSinceEpoch}-${item['id']}',
            'ts': DateTime.now().millisecondsSinceEpoch,
            'product_id': id,
            'name': local['name'],
            'local_qty': localQty,
            'remote_qty': remoteQty,
            'local_at': localAt,
            'remote_at': remoteAt,
            'winner': 'remote',
            'peer': peer,
            'seen': 0,
          });
          conflictCount++;
        }

        final map = Map<String, Object?>.from(item)..remove('id');
        await txn.update('products', map, where: 'id = ?', whereArgs: [id]);
        changed++;
      }
    });
    return (applied: changed, conflicts: conflictCount);
  }

  /// التعارضات اللي لسه ما انراجعت.
  Future<List<SyncConflict>> openConflicts() async {
    final database = await db.db;
    final rows = await database.query('sync_conflicts',
        where: 'seen = 0', orderBy: 'ts DESC', limit: 100);
    return rows.map(SyncConflict.fromMap).toList();
  }

  /// المالك يختار كمية أحد الجهازين ويتقفل التعارض.
  Future<void> resolveConflict(
    SyncConflict conflict, {
    required String keep,
  }) async {
    final database = await db.db;
    final qty = keep == 'remote' ? conflict.remoteQty : conflict.localQty;
    await database.transaction((txn) async {
      await txn.update('products', {'stock': qty}, where: 'id = ?', whereArgs: [conflict.productId]);
      await txn.update('sync_conflicts', {'seen': 1}, where: 'id = ?', whereArgs: [conflict.id]);
    });
  }

  /// عناوين هذا الجهاز على الشبكة المحلية (تظهر للمستخدم عشان يكتبها في الجهاز الثاني).
  Future<List<String>> localAddresses() async {
    try {
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      return [
        for (final interface in interfaces)
          for (final address in interface.addresses)
            if (!address.isLoopback) address.address,
      ];
    } catch (_) {
      return const [];
    }
  }

  /// نص مختصر لآخر مزامنة.
  static String describe(SyncResult result) {
    if (result.pulled == 0 && result.pushed == 0) {
      return 'ما فيه تغييرات · ${result.peer}';
    }
    return 'جاء ${result.pulled} · راح ${result.pushed} · ${result.peer}'
        '${result.conflicts > 0 ? ' · ${result.conflicts} تعارض' : ''}';
  }

  /// سطر ملخص للتعارض (يُعرض للمالك).
  static String describeConflict(SyncConflict conflict) {
    return '${conflict.name}: هذا الجهاز ${_qty(conflict.localQty)} · '
        'الجهاز الثاني ${_qty(conflict.remoteQty)}';
  }

  static String _qty(double value) =>
      value % 1 == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(2);

  /// يستخدمه الاختبار: يرجّع كل الأصناف (للمقارنة).
  Future<List<Map<String, Object?>>> dumpProducts() async {
    final database = await db.db;
    final rows = await database.query('products', orderBy: 'id');
    return [
      for (final row in rows)
        {'id': row['id'], 'name': row['name'], 'stock': row['stock'], 'price': row['price']},
    ];
  }

  /// يستخدمه الاختبار: سعر الصنف الحالي.
  Future<int> priceOf(String productId) async {
    final database = await db.db;
    final rows = await database.query('products',
        columns: ['price'], where: 'id = ?', whereArgs: [productId], limit: 1);
    return rows.isEmpty ? 0 : rows.first['price'] as int? ?? 0;
  }

  /// يستخدمه الاختبار: كل تعارضات المزامنة (حتى المراجعة).
  Future<List<SyncConflict>> allConflicts() async {
    final database = await db.db;
    final rows = await database.query('sync_conflicts', orderBy: 'ts DESC', limit: 200);
    return rows.map(SyncConflict.fromMap).toList();
  }

  /// ملخص قصير للعرض: عدد الأصناف الكلي (اختبار).
  Future<int> productCount() async {
    final database = await db.db;
    final rows = await database.rawQuery('SELECT COUNT(*) AS c FROM products');
    return (rows.first['c'] as num).toInt();
  }

  /// نص المال لعرض سعر الصنف في الشاشة.
  String formatPrice(int milli) => Money.fmtCurrency(milli);
}
