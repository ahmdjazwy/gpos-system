import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// تشفير أرقام الدخول (PIN) بخوارزمية PBKDF2-HMAC-SHA256.
/// لا يُحفظ الرقم نفسه أبداً، فقط ملح عشوائي + التجزئة.
class Pin {
  const Pin._();

  static const int _iterations = 60000;
  static const int _length = 32; // بايت

  /// يرجع نصاً بالشكل: pb1:الملح:التجزئة
  static String hash(String pin) {
    final salt = _randomBytes(16);
    final derived = _pbkdf2(pin, salt, _iterations, _length);
    return 'pb1:${_hex(salt)}:${_hex(derived)}';
  }

  /// التحقق من رقم دخول مقابل ما هو محفوظ.
  static bool verify(String stored, String pin) {
    final parts = stored.split(':');
    if (parts.length != 3 || parts[0] != 'pb1') return false;
    final salt = _unhex(parts[1]);
    final expected = parts[2];
    final derived = _pbkdf2(pin, salt, _iterations, _length);
    return _constantTimeEquals(_hex(derived), expected);
  }

  static List<int> _pbkdf2(String password, List<int> salt, int iterations, int length) {
    final hmac = Hmac(sha256, utf8.encode(password));
    final blockCount = (length / 32).ceil();
    final output = <int>[];
    for (var block = 1; block <= blockCount; block++) {
      final blockIndex = <int>[(block >> 24) & 0xff, (block >> 16) & 0xff, (block >> 8) & 0xff, block & 0xff];
      var u = hmac.convert([...salt, ...blockIndex]).bytes;
      final result = List<int>.from(u);
      for (var i = 1; i < iterations; i++) {
        u = hmac.convert(u).bytes;
        for (var j = 0; j < result.length; j++) {
          result[j] ^= u[j];
        }
      }
      output.addAll(result);
    }
    return output.sublist(0, length);
  }

  static List<int> _randomBytes(int length) {
    final random = Random.secure();
    return List<int>.generate(length, (_) => random.nextInt(256));
  }

  static String _hex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  static List<int> _unhex(String hex) {
    final out = <int>[];
    for (var i = 0; i + 1 < hex.length; i += 2) {
      out.add(int.parse(hex.substring(i, i + 2), radix: 16));
    }
    return out;
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
