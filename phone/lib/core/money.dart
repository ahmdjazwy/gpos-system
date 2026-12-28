/// كل المبالغ في GPOS تُحفظ كأعداد صحيحة بالملّيم: 1 دينار = 1000 ملّيم.
/// لا نستخدم double في أي حساب مالي، لتجنّب أخطاء التقريب.

library;
class Money {
  const Money._();

  static const int perDinar = 1000;

  static const List<String> _arDigits = [
    '٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'
  ];

  /// تنسيق للعرض: 3.500 — بدون فاصل آلاف عشان ما يتلخبط مع الثلاث خانات.
  static String fmt(int milli) {
    final negative = milli < 0;
    final value = milli.abs();
    final whole = value ~/ perDinar;
    final fraction = (value % perDinar).toString().padLeft(3, '0');
    return '${negative ? '-' : ''}$whole.$fraction';
  }

  /// تنسيق مع رمز العملة: 1,234.500 د.ل
  static String fmtCurrency(int milli) => '${fmt(milli)} د.ل';

  /// تحويل ما يكتبه الكاشير إلى ملّيم.
  /// يقبل الأرقام العربية، الفاصلة العربية ٫، والفواصل الألفية.
  /// يرجع null إذا كان النص غير صالح.
  static int? parse(String raw) {
    var s = _toAsciiDigits(raw.trim());
    s = s.replaceAll('٬', '').replaceAll(',', '').replaceAll(' ', '').replaceAll('٫', '.');
    if (s.isEmpty) return null;
    final negative = s.startsWith('-');
    if (negative) s = s.substring(1);
    if (!RegExp(r'^\d*\.?\d*$').hasMatch(s)) return null;
    if (s.isEmpty || s == '.') return null;

    final parts = s.split('.');
    final wholePart = parts[0].isEmpty ? 0 : int.parse(parts[0]);
    var fractionPart = parts.length > 1 ? parts[1] : '';
    var value = wholePart * perDinar;

    if (fractionPart.length > 3) {
      final nextDigit = int.parse(fractionPart[3]);
      fractionPart = fractionPart.substring(0, 3);
      value += int.parse(fractionPart.padRight(3, '0'));
      if (nextDigit >= 5) value += 1; // تقريب نصف لأعلى
    } else {
      value += int.parse(fractionPart.padRight(3, '0'));
    }
    return negative ? -value : value;
  }

  /// تقريب رقم عشري إلى أقرب ملّيم (نصف لأعلى).
  static int fromDecimal(double value) => (value * perDinar).round();

  static String _toAsciiDigits(String input) {
    var out = input;
    for (var i = 0; i < _arDigits.length; i++) {
      out = out.replaceAll(_arDigits[i], '$i');
    }
    return out;
  }

}
