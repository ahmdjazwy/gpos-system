// حساب واتساب للزبون: خانة اختيارية تُحفظ وتُقرأ، والرقم ما صار شرط.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:gpos/core/database.dart';
import 'package:gpos/core/whatsapp.dart';
import 'package:gpos/data/models.dart';
import 'package:gpos/data/repositories.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('زبون بحساب واتساب بدون رقم: ينحفظ ويرجع بالحساب', () async {
    final db = AppDatabase.instance;
    await db.resetForTests();
    final customers = CustomerRepository(db);

    await customers.save(
      const Customer(id: 'c1', name: 'سالم الفيتوري', waUser: 'salem.f'),
      userName: 'مدير',
    );

    final rows = await customers.all();
    expect(rows.length, 1);
    expect(rows.first.name, 'سالم الفيتوري');
    expect(rows.first.phone, isNull);
    expect(rows.first.waUser, 'salem.f');
  });

  test('زبون بالرقم والحساب معاً: الاثنين ينحفظون', () async {
    final db = AppDatabase.instance;
    await db.resetForTests();
    final customers = CustomerRepository(db);

    await customers.save(
      const Customer(
        id: 'c2',
        name: 'نورا',
        phone: '+218911234567',
        waUser: 'nora_shop',
      ),
      userName: 'مدير',
    );

    final rows = await customers.all();
    expect(rows.first.phone, '+218911234567');
    expect(rows.first.waUser, 'nora_shop');
  });

  test('بدون رقم: واتساب يفتح شاشة الاختيار برسالة جاهزة (ما يوقف)', () {
    // wa.me/?text= هي شاشة اختيار جهة الاتصال — نفس السلوك المطلوب لما ما فيه رقم.
    expect(WhatsApp.normalize(null), '');
    expect(WhatsApp.normalize(''), '');
    expect(WhatsApp.normalize('0912345678'), '218912345678');
  });
}
