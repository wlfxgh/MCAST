import 'package:flutter/material.dart';

/// Design tokens for MCAST: cool-tech hardcover whitepaper with opaque architectural facets.
class McastColors {
  McastColors._();

  // Matte cool technical whitepaper stock
  static const Color bg = Color(0xFFF4F5F7);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceSubtle = Color(0xFFE9EDF2);
  static const Color surfaceHover = Color(0xFFDDE3EC);

  // Structural lines & ink
  static const Color ink = Color(0xFF11141A);
  static const Color border = Color(0xFFD0D7E2);
  static const Color borderSubtle = Color(0xFFE4E8EF);
  static const Color borderStrong = Color(0xFF1E2430);

  // Opaque architectural facet pigments
  static const Color deepOcean = Color(0xFF163B7A);
  static const Color signalBlue = Color(0xFF2155B8);
  static const Color steelDark = Color(0xFF2A3446);
  static const Color steelMid = Color(0xFF64748B);
  static const Color steelLight = Color(0xFFDCE3EE);

  // Semantic aliases
  static const Color accent = deepOcean;
  static const Color ok = Color(0xFF0F766E);
  static const Color warn = Color(0xFFB45309);
  static const Color warnSurface = Color(0xFFFEF3C7);
  static const Color danger = Color(0xFFB91C1C);

  // Typography inks
  static const Color textPrimary = Color(0xFF11141A);
  static const Color textSecondary = Color(0xFF475569);
  static const Color textMuted = Color(0xFF7B8798);
}

class McastRadius {
  McastRadius._();

  static const double none = 0.0;
  static const double sm = 4.0;
  static const double md = 5.0;
}

ThemeData mcastTheme() {
  const scheme = ColorScheme.light(
    primary: McastColors.deepOcean,
    secondary: McastColors.ink,
    surface: McastColors.surface,
    error: McastColors.danger,
    onPrimary: Colors.white,
    onSurface: McastColors.textPrimary,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: McastColors.bg,
    fontFamily: 'Microsoft YaHei UI',
    dividerColor: McastColors.border,
    dividerTheme: const DividerThemeData(
      color: McastColors.border,
      thickness: 1,
      space: 1,
    ),
    cardTheme: CardThemeData(
      color: McastColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(McastRadius.md),
        side: const BorderSide(color: McastColors.borderStrong, width: 1),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: McastColors.ink,
        borderRadius: BorderRadius.circular(McastRadius.sm),
        border: Border.all(color: McastColors.ink, width: 1),
      ),
      textStyle: const TextStyle(
        color: Colors.white,
        fontSize: 11.5,
        height: 1.2,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: McastColors.ink,
        foregroundColor: Colors.white,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(McastRadius.sm),
        ),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: McastColors.surface,
        foregroundColor: McastColors.textPrimary,
        side: const BorderSide(color: McastColors.borderStrong, width: 1),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(McastRadius.sm),
        ),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      ),
    ),
  );
}

@Deprecated('Use mcastTheme() instead.')
ThemeData mcastDarkTheme() => mcastTheme();
