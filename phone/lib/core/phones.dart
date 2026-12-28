/// فحص أرقام الهواتف: مقدمات دول معروفة وطول الرقم الوطني.

library;
class Phones {
  const Phones._();

  /// مقدمة الدولة → (أقل طول وطني، أطول طول وطني) بدون المقدمة.
  static const Map<String, (int, int)> _countries = {
    '218': (9, 9), // ليبيا
    '20': (10, 10), // مصر
    '216': (8, 8), // تونس
    '213': (9, 9), // الجزائر
    '212': (9, 9), // المغرب
    '222': (8, 8), // موريتانيا
    '249': (9, 9), // السودان
    '966': (9, 9), // السعودية
    '971': (9, 9), // الإمارات
    '974': (8, 8), // قطر
    '965': (8, 8), // الكويت
    '973': (8, 8), // البحرين
    '968': (8, 8), // عمان
    '962': (9, 9), // الأردن
    '961': (7, 8), // لبنان
    '963': (9, 9), // سوريا
    '964': (10, 10), // العراق
    '967': (9, 9), // اليمن
    '970': (9, 9), // فلسطين
    '90': (10, 10), // تركيا
    '44': (10, 10), // بريطانيا
    '33': (9, 9), // فرنسا
    '49': (10, 11), // ألمانيا
    '39': (9, 10), // إيطاليا
    '34': (9, 9), // إسبانيا
    '31': (9, 9), // هولندا
    '32': (9, 9), // بلجيكا
    '41': (9, 9), // سويسرا
    '46': (9, 10), // السويد
    '47': (8, 8), // النرويج
    '45': (8, 8), // الدنمارك
    '1': (10, 10), // أمريكا وكندا
  };

  /// يرجّع رسالة خطأ أو null لو الرقم مقبول.
  /// يقبل الفراغات والشرطات، ويقبل البدء بـ + أو 00 أو بدونها.
  static String? validate(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null; // الهاتف اختياري
    var digits = text.replaceAll(RegExp(r'[^0-9+]'), '');
    if (digits.startsWith('+')) digits = digits.substring(1);
    if (digits.startsWith('00')) digits = digits.substring(2);
    if (digits.length < 7) return 'الرقم قصير جداً';
    if (digits.length > 15) return 'الرقم طويل جداً';

    // نجرب المقدمات من الأطول للأقصر.
    final codes = _countries.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
    for (final code in codes) {
      if (!digits.startsWith(code)) continue;
      final national = digits.substring(code.length);
      final range = _countries[code]!;
      if (national.length < range.$1 || national.length > range.$2) {
        return 'طول الرقم غير صحيح لمقدمة +$code (المتوقع ${range.$1}${range.$1 == range.$2 ? '' : '-${range.$2}'} رقم)';
      }
      return null;
    }
    return 'مقدمة الدولة غير معروفة، اكتب الرقم بمقدمة الدولة مثل +218';
  }

  /// شكل موحد للحفظ: +218xxxxxxxxx
  static String normalize(String raw) {
    var digits = raw.replaceAll(RegExp(r'[^0-9+]'), '');
    if (digits.startsWith('00')) digits = digits.substring(2);
    if (!digits.startsWith('+')) digits = '+$digits';
    return digits;
  }
}
