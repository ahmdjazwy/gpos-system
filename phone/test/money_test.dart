import 'package:flutter_test/flutter_test.dart';
import 'package:gpos/core/money.dart';

void main() {
  group('Money.parse', () {
    test('يقرأ الأرقام العادية', () {
      expect(Money.parse('12.5'), 12500);
      expect(Money.parse('12'), 12000);
      expect(Money.parse('0.001'), 1);
    });

    test('يتجاهل الفواصل', () {
      expect(Money.parse('1,234.500'), 1234500);
    });

    test('يقرأ الأرقام العربية', () {
      expect(Money.parse('١٢٫٥'), 12500);
    });

    test('يقرب لأقرب ملّيم', () {
      expect(Money.parse('1.2345'), 1235);
      expect(Money.parse('1.2344'), 1234);
    });

    test('يرفض النص غير الصالح', () {
      expect(Money.parse(''), isNull);
      expect(Money.parse('abc'), isNull);
      expect(Money.parse('.'), isNull);
    });
  });

  test('التنسيق والقراءة متوافقان', () {
    for (final value in [0, 1, 999, 1000, 123456789]) {
      expect(Money.parse(Money.fmt(value)), value);
    }
  });
}
