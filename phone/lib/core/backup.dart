import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// نسخ احتياطي واستعادة لقاعدة البيانات كاملة (ملف واحد).
class Backup {
  const Backup._();

  static const String dbName = 'gpos.db';

  /// ينسخ ملف قاعدة البيانات لمكان مؤقت ويرجعه للمشاركة/الحفظ.
  static Future<File> exportCopy() async {
    final dbPath = p.join(await getDatabasesPath(), dbName);
    final source = File(dbPath);
    if (!await source.exists()) throw StateError('ملف قاعدة البيانات غير موجود');
    final dir = await getTemporaryDirectory();
    final stamp = DateTime.now();
    final name = 'gpos-backup-${stamp.year}'
        '${stamp.month.toString().padLeft(2, '0')}'
        '${stamp.day.toString().padLeft(2, '0')}-'
        '${stamp.hour.toString().padLeft(2, '0')}'
        '${stamp.minute.toString().padLeft(2, '0')}.db';
    final target = File(p.join(dir.path, name));
    await source.copy(target.path);
    return target;
  }

  /// يستعيد نسخة فوق قاعدة البيانات الحالية. يحتاج إعادة فتح التطبيق.
  static Future<void> restoreFrom(File backup) async {
    if (!await backup.exists()) throw StateError('ملف النسخة غير موجود');
    final header = await backup.openRead(0, 16).first;
    final magic = String.fromCharCodes(header);
    if (!magic.startsWith('SQLite format 3')) {
      throw StateError('الملف ليس نسخة قاعدة بيانات صالحة');
    }
    final dbPath = p.join(await getDatabasesPath(), dbName);
    await backup.copy(dbPath);
  }
}
