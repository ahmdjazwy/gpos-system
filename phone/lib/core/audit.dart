import 'dart:convert';

import 'package:crypto/crypto.dart';

/// سجل تدقيق مقاوم للعبث.
///
/// كل صف يحمل تجزئة SHA-256 للسلسلة: (تجزئة الصف السابق | رقم الصف | الوقت |
/// المستخدم | العملية | التفاصيل). أي تعديل أو حذف لصف قديم يكسر السلسلة
/// ويظهر عند فحص السلامة.
class AuditHasher {
  const AuditHasher._();

  static String hash({
    required int seq,
    required int ts,
    required String user,
    required String action,
    required String detail,
    required String prev,
  }) {
    final payload = '$prev|$seq|$ts|$user|$action|$detail';
    return sha256.convert(utf8.encode(payload)).toString();
  }
}
