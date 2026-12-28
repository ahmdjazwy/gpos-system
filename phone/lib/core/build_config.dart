/// إعدادات تُفرّق بين نسخة التجربة ونسخة الإصدار.
///
/// نسخة الإصدار (التي تُرفع لـ Google Play) تُبنى بالأمر:
///   flutter build appbundle --dart-define=GPOS_RELEASE=true
/// وفيها لا تُزرع بيانات تجريبية ولا أرقام سرية افتراضية.

library;
class BuildConfig {
  const BuildConfig._();

  static const bool isReleaseBuild = bool.fromEnvironment('GPOS_RELEASE');

  /// نسخة التجربة تزرع مستخدمين بأرقام سرية افتراضية لتسهيل التجربة.
  static bool get defaultPins => !isReleaseBuild;

  /// نسخة التجربة تزرع أصناف أمثلة.
  static bool get demoData => !isReleaseBuild;

  static const String appName = 'GPOS';
  static const String version = '1.5.2';
}
