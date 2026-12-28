/// صور فواتير الموردين: ناخد صورة بالكاميرا أو من المعرض ونخزنها في مجلد التطبيق
/// عشان تفضل موجودة بعد ما يتقفل التطبيق.
library;

import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class InvoicePhotos {
  const InvoicePhotos._();

  static final ImagePicker _picker = ImagePicker();

  /// يفتح الكاميرا أو المعرض ويرجّع مسار الصورة المنسوخة داخل مجلد التطبيق.
  static Future<String?> pick({bool camera = true}) async {
    final shot = await _picker.pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      imageQuality: 80,
      maxWidth: 1800,
    );
    if (shot == null) return null;
    return save(File(shot.path));
  }

  /// ينسخ صورة لمجلد التطبيق ويرجّع مسارها الدائم.
  static Future<String> save(File source) async {
    final docs = await getApplicationDocumentsDirectory();
    final folder = Directory(p.join(docs.path, 'invoice_photos'));
    if (!await folder.exists()) {
      await folder.create(recursive: true);
    }
    final name = 'inv_${DateTime.now().millisecondsSinceEpoch}${p.extension(source.path)}';
    final target = File(p.join(folder.path, name));
    await source.copy(target.path);
    return target.path;
  }

  /// هل الملف لسه موجود؟
  static Future<bool> exists(String? path) async {
    if (path == null || path.isEmpty) return false;
    return File(path).exists();
  }
}
