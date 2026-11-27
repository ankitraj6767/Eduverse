import 'package:material_ui/material_ui.dart';

import 'edu_brand_palette.dart';

abstract final class EduSpace {
  static const xs = 8.0;
  static const s = 12.0;
  static const m = 16.0;
  static const l = 24.0;
  static const xl = 32.0;
  static const xxl = 48.0;
  static const radius = 24.0;
  static const breakpoint = 760.0;
}

abstract final class EduTheme {
  static const seed = Color(eduDefaultBrandArgb);

  static ThemeData build(Brightness brightness, {Color brand = seed}) {
    final scheme = ColorScheme.fromSeed(
      seedColor: brand,
      brightness: brightness,
      contrastLevel: 0.25,
    );
    final base = ThemeData(useMaterial3: true, colorScheme: scheme);
    return base.copyWith(
      scaffoldBackgroundColor: scheme.surface,
      textTheme: base.textTheme.copyWith(
        displaySmall: base.textTheme.displaySmall?.copyWith(
          fontWeight: FontWeight.w800,
          height: 1.05,
          letterSpacing: -1.8,
        ),
        headlineMedium: base.textTheme.headlineMedium?.copyWith(
          fontWeight: FontWeight.w800,
          height: 1.12,
          letterSpacing: -0.65,
        ),
        bodyLarge: base.textTheme.bodyLarge?.copyWith(height: 1.55),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: scheme.surfaceContainerLowest,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 18,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }
}
