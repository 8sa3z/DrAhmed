import 'package:flutter/material.dart';

/// هوية DR.AHMED: تركوازي + أخضر بحري غامق، مع بنفسجي وليلكي للتفاصيل، على خلفية فاتحة مايلة لليلكي.
/// (أسماء gold* بقيت كما هي حتى لا تتغير الشاشات؛ قيمها الآن تركوازية)
class AppColors {
  static const gold = Color(0xFF08979D); // لون الشعار الأصلي
  static const goldDeep = Color(0xFF055B5C); // نسخة أغمق للنصوص والأزرار (تباين كافٍ على الأبيض)
  static const goldLight = Color(0xFF6EC6CA); // للوضع الليلي
  static const goldBright = Color(0xFFCCABD8); // ذهبي فاتح على الخلفيات الغامقة
  static const charcoal = Color(0xFF055B5C); // لون خلفية الشعار
  static const charcoalDeep = Color(0xFF034647);
  static const lightBg = Color(0xFFF4F1F7);
  static const darkBg = Color(0xFF0F1A1B);
  static const darkSurface = Color(0xFF172526);

  static const success = Color(0xFF2E7D4F);
  static const warning = Color(0xFFB7791F);
  static const danger = Color(0xFFC0392B);
  static const info = Color(0xFF2F8FB5);
  static const purple = Color(0xFF8474A1);
  static const lilac = Color(0xFFCCABD8);
}

class AppTheme {
  static const _headings = 'Cairo';
  static const _body = 'Tajawal';

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness b) {
    final isDark = b == Brightness.dark;
    final scheme = ColorScheme.fromSeed(seedColor: AppColors.gold, brightness: b).copyWith(
      primary: isDark ? AppColors.goldLight : AppColors.goldDeep,
      onPrimary: isDark ? const Color(0xFF241A05) : Colors.white,
      secondary: isDark ? const Color(0xFFC9CCD3) : AppColors.charcoal,
      onSecondary: isDark ? AppColors.charcoal : Colors.white,
      surface: isDark ? AppColors.darkSurface : Colors.white,
      error: AppColors.danger,
    );

    final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: b, fontFamily: _body);
    final text = base.textTheme.copyWith(
      displaySmall: base.textTheme.displaySmall?.copyWith(fontFamily: _headings, fontWeight: FontWeight.w700),
      headlineMedium: base.textTheme.headlineMedium?.copyWith(fontFamily: _headings, fontWeight: FontWeight.w700),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(fontFamily: _headings, fontWeight: FontWeight.w700),
      titleLarge: base.textTheme.titleLarge?.copyWith(fontFamily: _headings, fontWeight: FontWeight.w700),
      titleMedium: base.textTheme.titleMedium?.copyWith(fontFamily: _headings, fontWeight: FontWeight.w600),
      titleSmall: base.textTheme.titleSmall?.copyWith(fontFamily: _headings, fontWeight: FontWeight.w600),
      labelLarge: base.textTheme.labelLarge?.copyWith(fontFamily: _body, fontWeight: FontWeight.w700),
    );

    final radius = BorderRadius.circular(16);
    return base.copyWith(
      textTheme: text,
      scaffoldBackgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      appBarTheme: AppBarTheme(
        backgroundColor: isDark ? AppColors.darkSurface : Colors.white,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface, fontSize: 20),
        shape: Border(
          bottom: BorderSide(color: AppColors.gold.withValues(alpha: isDark ? 0.35 : 0.45)),
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: isDark ? Colors.white10 : const Color(0xFFE3DCEB)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? const Color(0xFF262A30) : const Color(0xFFFAF8FC),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: isDark ? Colors.white12 : const Color(0xFFD6CCE0)),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontFamily: _body, fontWeight: FontWeight.w700, fontSize: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontFamily: _body, fontWeight: FontWeight.w700, fontSize: 15),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        labelStyle: const TextStyle(fontFamily: _body),
      ),
      dialogTheme: DialogThemeData(shape: RoundedRectangleBorder(borderRadius: radius)),
      // شريط التنقل السفلي بهوية الشعار: فحمي مع ذهبي
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: isDark ? AppColors.charcoalDeep : AppColors.charcoal,
        indicatorColor: AppColors.gold.withValues(alpha: 0.28),
        surfaceTintColor: Colors.transparent,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            color: s.contains(WidgetState.selected) ? AppColors.goldBright : Colors.white.withValues(alpha: 0.72),
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => TextStyle(
            fontFamily: _body,
            fontSize: 12,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: s.contains(WidgetState.selected) ? AppColors.goldBright : Colors.white.withValues(alpha: 0.72),
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: isDark ? AppColors.charcoalDeep : AppColors.charcoal,
        indicatorColor: AppColors.gold.withValues(alpha: 0.28),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: isDark ? AppColors.goldLight : AppColors.goldDeep,
        foregroundColor: isDark ? const Color(0xFF241A05) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      tabBarTheme: TabBarThemeData(
        indicatorColor: scheme.primary,
        labelColor: scheme.primary,
        labelStyle: const TextStyle(fontFamily: _body, fontWeight: FontWeight.w700),
        unselectedLabelStyle: const TextStyle(fontFamily: _body, fontWeight: FontWeight.w500),
      ),
      dividerTheme: DividerThemeData(color: isDark ? Colors.white10 : const Color(0xFFE5DFEC), space: 1),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );
  }
}
