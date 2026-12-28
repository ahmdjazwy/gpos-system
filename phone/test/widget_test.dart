import 'package:flutter_test/flutter_test.dart';
import 'package:gpos/core/money.dart';

void main() {
  test('تنسيق المبالغ بثلاث خانات', () {
    // بدون فاصل آلاف: 3.500 مو 3,500.000 — أسهل قراءة وما يلخبط.
    expect(Money.fmt(1234500), '1234.500');
    expect(Money.fmt(3500), '3.500');
    expect(Money.fmt(0), '0.000');
    expect(Money.fmt(-2500), '-2.500');
  });
}
