import 'dart:convert';

import 'package:crypto/crypto.dart';

/// حالة الترخيص: تجربة 14 يوم بدون إنترنت، ومفتاح تنشيط محلي.
///
/// الحماية من تغيير الساعة: نحفظ آخر وقت شفناه، ولو رجع الوقت للخلف
/// نوقف التشغيل لحد ما يرجع الوقت طبيعي.
class LicenseStatus {
  const LicenseStatus({
    required this.licensed,
    required this.trialDaysLeft,
    required this.clockTampered,
  });

  final bool licensed;
  final int trialDaysLeft;
  final bool clockTampered;

  bool get canSell => licensed || (trialDaysLeft > 0 && !clockTampered);

  String get label {
    if (licensed) return 'مرخّص';
    if (clockTampered) return 'ساعة الجهاز غير طبيعية، رجّع التاريخ الصحيح';
    if (trialDaysLeft <= 0) return 'انتهت التجربة، فعّل النسخة';
    return 'تجربة: باقي $trialDaysLeft يوم';
  }
}

/// مفتاح التنشيط: GPOS-XXXX-XXXX-XXXX، والتحقق محلي (بدون إنترنت).
class License {
  const License._();

  static const int trialDays = 14;
  /// سرّ الترخيص يجي وقت البناء من مستودع الأسرار، مو مكتوب في الكود.
  /// flutter build apk --dart-define=GPOS_LICENSE_SECRET=...
  static const String _secret =
      String.fromEnvironment('GPOS_LICENSE_SECRET', defaultValue: 'SET-VIA-DART-DEFINE');

  static String _checksum(String body) {
    final digest = sha256.convert(utf8.encode('$_secret|$body')).toString();
    return digest.substring(0, 8).toUpperCase();
  }

  /// يبني مفتاح من أي نص (يستخدمه المولّد عند البيع).
  static String keyFor(String serial) {
    final digest = sha256.convert(utf8.encode('$serial|$_secret')).toString();
    final parts = [
      digest.substring(0, 4),
      digest.substring(4, 8),
      digest.substring(8, 12),
    ].map((part) => part.toUpperCase()).toList();
    return 'GPOS-${parts.join('-')}-${_checksum(parts.join('-'))}';
  }

  static bool isValidKey(String key) {
    final trimmed = key.trim().toUpperCase();
    final match = RegExp(r'^GPOS-([0-9A-F]{4})-([0-9A-F]{4})-([0-9A-F]{4})-([0-9A-F]{8})$')
        .firstMatch(trimmed);
    if (match == null) return false;
    final body = '${match.group(1)}-${match.group(2)}-${match.group(3)}';
    return _checksum(body) == match.group(4);
  }

  static LicenseStatus evaluate({
    required int firstRunTs,
    required int lastSeenTs,
    required String key,
    required DateTime now,
  }) {
    final nowTs = now.millisecondsSinceEpoch;
    final clockTampered = lastSeenTs > 0 && nowTs + const Duration(hours: 2).inMilliseconds < lastSeenTs;
    if (isValidKey(key)) {
      return LicenseStatus(licensed: true, trialDaysLeft: 0, clockTampered: clockTampered);
    }
    final elapsedDays = (nowTs - firstRunTs) ~/ Duration.millisecondsPerDay;
    final left = trialDays - elapsedDays;
    return LicenseStatus(
      licensed: false,
      trialDaysLeft: left < 0 ? 0 : left,
      clockTampered: clockTampered,
    );
  }
}
