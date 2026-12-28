import 'package:flutter/material.dart';

/// خط احتياطي لاتيني: خط الكوفي العربي ما فيه النقطة والفواصل اللاتينية.
const List<String> kFontFallback = <String>['Latin'];

/// ألوان هوية GPOS الليبية: رمل وكريم، أخضر نخيل غامق، طيني، وذهبي.
class AppColors {
  const AppColors._();

  static const Color cream = Color(0xFFF4ECD9);
  static const Color paper = Color(0xFFFFFDF6);
  static const Color palm = Color(0xFF0F3D2A);
  static const Color palmDark = Color(0xFF0A2C1E);
  static const Color terracotta = Color(0xFFC4552E);
  static const Color gold = Color(0xFFD4A94E);
  static const Color ink = Color(0xFF241F14);
  static const Color muted = Color(0xFF8A7D63);
  static const Color line = Color(0xFFE6DCC2);
  static const Color success = Color(0xFF0F7B45);
  static const Color danger = Color(0xFFA8231C);
}

/// ألوان الثيم الحالي: كل شاشة تقرأ من هنا بدل ما تثبّت اللون.
class GposColors extends ThemeExtension<GposColors> {
  const GposColors({
    required this.bar,
    required this.barDark,
    required this.background,
    required this.surface,
    required this.accent,
    required this.gold,
  });

  final Color bar;
  final Color barDark;
  final Color background;
  final Color surface;
  final Color accent;
  final Color gold;

  static const GposColors light = GposColors(
    bar: AppColors.palm,
    barDark: AppColors.palmDark,
    background: AppColors.cream,
    surface: AppColors.paper,
    accent: AppColors.terracotta,
    gold: AppColors.gold,
  );

  static const GposColors navy = GposColors(
    bar: Color(0xFF1B2A4A),
    barDark: Color(0xFF111C33),
    background: Color(0xFFE8ECF3),
    surface: Color(0xFFF7F9FC),
    accent: Color(0xFF3E6FA3),
    gold: Color(0xFFC8A96A),
  );

  static const GposColors emerald = GposColors(
    bar: Color(0xFF0C5A3C),
    barDark: Color(0xFF073B27),
    background: Color(0xFFE9F2EC),
    surface: Color(0xFFF7FBF8),
    accent: Color(0xFFB4762B),
    gold: Color(0xFFD9B667),
  );

  static GposColors of(String name) {
    switch (name) {
      case 'navy':
        return navy;
      case 'emerald':
        return emerald;
      default:
        return light;
    }
  }

  static GposColors current(BuildContext context) =>
      Theme.of(context).extension<GposColors>() ?? light;

  @override
  GposColors copyWith({
    Color? bar,
    Color? barDark,
    Color? background,
    Color? surface,
    Color? accent,
    Color? gold,
  }) {
    return GposColors(
      bar: bar ?? this.bar,
      barDark: barDark ?? this.barDark,
      background: background ?? this.background,
      surface: surface ?? this.surface,
      accent: accent ?? this.accent,
      gold: gold ?? this.gold,
    );
  }

  @override
  GposColors lerp(covariant ThemeExtension<GposColors>? other, double t) {
    if (other is! GposColors) return this;
    return GposColors(
      bar: Color.lerp(bar, other.bar, t)!,
      barDark: Color.lerp(barDark, other.barDark, t)!,
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      gold: Color.lerp(gold, other.gold, t)!,
    );
  }
}

/// اختصار: context.gc.bar بدل استدعاء طويل.
extension GposColorsContext on BuildContext {
  GposColors get gc => GposColors.current(this);
}

/// سمة التطبيق: خط كوفي للعناوين، أرقام بعرض ثابت للمبالغ.
/// ثلاثة ثيمات: فاتح (الافتراضي)، كحلي، زمردي.
class AppTheme {
  const AppTheme._();

  static const List<String> palettes = ['light', 'navy', 'emerald'];

  /// ألوان الشريط والخلفية والبطاقات لكل ثيم.
  static (Color bar, Color background, Color surface, Color accent) palette(String name) {
    final c = GposColors.of(name);
    return (c.bar, c.background, c.surface, c.accent);
  }

  static ThemeData build({String palette = 'light'}) {
    final gc = GposColors.of(palette);
    final colors = AppTheme.palette(palette);
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: ColorScheme.fromSeed(
        seedColor: colors.$1,
        primary: colors.$1,
        secondary: colors.$4,
        surface: colors.$3,
      ),
      scaffoldBackgroundColor: colors.$2,
      extensions: <ThemeExtension<dynamic>>[gc],
      fontFamily: 'Kufi',
      fontFamilyFallback: kFontFallback,
    );

    return base.copyWith(
      appBarTheme: AppBarTheme(
        backgroundColor: colors.$1,
        foregroundColor: const Color(0xFFF3EAD7),
        elevation: 0,
        centerTitle: false,
        titleTextStyle: const TextStyle(
          fontFamily: 'Kufi',
      fontFamilyFallback: kFontFallback,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          color: Color(0xFFF3EAD7),
        ),
      ),
      cardTheme: CardTheme(
        color: gc.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: AppColors.line),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: gc.accent,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 52),
          textStyle: const TextStyle(
            fontFamily: 'Kufi',
      fontFamilyFallback: kFontFallback,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: gc.bar,
          side: BorderSide(color: gc.bar),
          minimumSize: const Size(0, 48),
          textStyle: const TextStyle(fontFamily: 'Kufi',
      fontFamilyFallback: kFontFallback, fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: gc.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: gc.bar, width: 1.6),
        ),
        labelStyle: const TextStyle(color: AppColors.muted, fontFamily: 'Kufi'),
      ),
      textTheme: base.textTheme.apply(
        bodyColor: AppColors.ink,
        displayColor: AppColors.ink,
        fontFamily: 'Kufi',
      fontFamilyFallback: kFontFallback,
      ),
      dividerColor: AppColors.line,
      snackBarTheme: SnackBarThemeData(
        backgroundColor: gc.barDark,
        contentTextStyle: const TextStyle(fontFamily: 'Kufi',
      fontFamilyFallback: kFontFallback, color: Colors.white),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// نمط أرقام المبالغ: عرض ثابت لتتراصف الأعمدة.
  static const TextStyle mono = TextStyle(
    fontFamily: 'monospace',
    fontFeatures: [FontFeature.tabularFigures()],
    fontWeight: FontWeight.w700,
  );
}
