/// أدوات الباركود: EAN-13 (فحص خانة التحقق وتوليد أرقام داخلية).

library;
class Barcodes {
  const Barcodes._();

  /// خانة التحقق لـ EAN-13 من أول 12 رقماً.
  static int checkDigit(String first12) {
    if (first12.length != 12 || !RegExp(r'^\d{12}$').hasMatch(first12)) {
      throw ArgumentError('EAN-13 يحتاج 12 رقماً');
    }
    var sum = 0;
    for (var i = 0; i < 12; i++) {
      final digit = int.parse(first12[i]);
      sum += (i.isEven) ? digit : digit * 3;
    }
    return (10 - (sum % 10)) % 10;
  }

  static bool isValidEan13(String code) {
    if (code.length != 13 || !RegExp(r'^\d{13}$').hasMatch(code)) return false;
    return checkDigit(code.substring(0, 12)) == int.parse(code[12]);
  }

  /// رقم داخلي جديد يبدأ بـ 2 (محجوز للأصناف بدون باركود من المصنع).
  /// باركود الميزان: 13 رقم يبدأ بـ 2، بعدها 5 أرقام كود الصنف،
  /// بعدها 5 أرقام الوزن بالجرام، وآخر رقم تحقق.
  /// يرجّع (كود الصنف، الوزن بالكيلو) أو null لو ما يطابق.
  static (String code, double kg)? parseScale(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length != 13 || !digits.startsWith('2')) return null;
    if (!isValidEan13(digits)) return null;
    final code = digits.substring(1, 6);
    final grams = int.tryParse(digits.substring(6, 11));
    if (grams == null || grams <= 0) return null;
    return (code, grams / 1000.0);
  }

  static String nextInternal(List<String> existing) {
    var max = 0;
    for (final code in existing) {
      if (code.startsWith('2') && isValidEan13(code)) {
        final value = int.tryParse(code.substring(1, 12)) ?? 0;
        if (value > max) max = value;
      }
    }
    final base = '2${(max + 1).toString().padLeft(11, '0')}';
    return '$base${checkDigit(base)}';
  }
}
