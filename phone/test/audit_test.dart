import 'package:flutter_test/flutter_test.dart';
import 'package:gpos/core/audit.dart';

void main() {
  test('تجزئة سجل التدقيق تتغير مع أي تعديل', () {
    final first = AuditHasher.hash(
      seq: 1,
      ts: 1000,
      user: 'المدير',
      action: 'بيع',
      detail: 'فاتورة 1',
      prev: '',
    );
    final second = AuditHasher.hash(
      seq: 2,
      ts: 2000,
      user: 'المدير',
      action: 'بيع',
      detail: 'فاتورة 2',
      prev: first,
    );
    expect(first.length, 64);
    expect(second, isNot(first));

    final tampered = AuditHasher.hash(
      seq: 2,
      ts: 2000,
      user: 'المدير',
      action: 'بيع',
      detail: 'فاتورة 3',
      prev: first,
    );
    expect(tampered, isNot(second));
  });
}
