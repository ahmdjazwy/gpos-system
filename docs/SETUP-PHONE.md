# بناء تطبيق التلفون (أندرويد)

## المتطلبات

- Flutter SDK (قناة stable) — المشروع يطلب Dart `^3.5.4` حسب `pubspec.yaml`.
- Android SDK مع build-tools، وJDK 17.
- تلفون أندرويد (أندرويد 6.0 / API 23 أو أحدث) أو محاكي.

## التشغيل

```bash
cd phone
flutter pub get
flutter run
```

## بناء ملف تثبيت

```bash
flutter build apk --release --dart-define=GPOS_LICENSE_SECRET=<السر من مستودع الأسرار>
```

- **سرّ الترخيص مو مكتوب في الكود.** `lib/core/license.dart` يقرأه من
  `GPOS_LICENSE_SECRET` وقت البناء. بدون تمريره، المفتاح اللي يتولّد من البناء
  ما يطابق مفاتيح النسخة المرخّصة عند العملاء.
- **التوقيع:** `android/app/build.gradle` يقرأ `android/key.properties` لو موجود
  ويوقّع بمفتاح الإصدار. لو الملف مو موجود، البناء يتوقّع بمفتاح التطوير
  (وهذا سبب إن APK الموجود حالياً موقّع بمفتاح تطوير — راجع `VERSIONS.md`).
  ملف `key.properties` والـ keystore ما ينزلوا في المستودع أبداً.
- رقم النسخة يُقرأ من `pubspec.yaml` (`version: 1.5.2+2031` يعني اسم 1.5.2 ورقم بناء 2031).

## الاختبارات

```bash
flutter test
```

## شكل الكود

خريطة الملفات في [`STRUCTURE.md`](STRUCTURE.md)، وقائمة الفحص قبل التسليم في
[`TEST-CHECKLIST.md`](TEST-CHECKLIST.md).
