import 'package:flutter/material.dart';

import '../models/mcast_state.dart';

/// Semantic theme palette for MCAST supporting light, dark, and minimal architectural surfaces.
@immutable
class McastPalette extends ThemeExtension<McastPalette> {
  const McastPalette({
    this.minimal = false,
    required this.bg,
    required this.surface,
    required this.surfaceSubtle,
    required this.surfaceHover,
    required this.ink,
    required this.border,
    required this.borderSubtle,
    required this.borderStrong,
    required this.deepOcean,
    required this.signalBlue,
    required this.steelDark,
    required this.steelMid,
    required this.steelLight,
    required this.ok,
    required this.okSurface,
    required this.warn,
    required this.warnSurface,
    required this.danger,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.actionFill,
    required this.onAction,
    required this.buttonBorderStrong,
    required this.tooltipBg,
    required this.tooltipFg,
    required this.coverInk,
    required this.coverScreenBg,
    required this.grain,
    required this.switchTrackOffBorder,
    required this.switchKnobOff,
  });

  final bool minimal;
  final Color bg;
  final Color surface;
  final Color surfaceSubtle;
  final Color surfaceHover;
  final Color ink;
  final Color border;
  final Color borderSubtle;
  final Color borderStrong;
  final Color deepOcean;
  final Color signalBlue;
  final Color steelDark;
  final Color steelMid;
  final Color steelLight;
  final Color ok;
  final Color okSurface;
  final Color warn;
  final Color warnSurface;
  final Color danger;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color actionFill;
  final Color onAction;
  final Color buttonBorderStrong;
  final Color tooltipBg;
  final Color tooltipFg;
  final Color coverInk;
  final Color coverScreenBg;
  final Color grain;
  final Color switchTrackOffBorder;
  final Color switchKnobOff;

  static const McastPalette light = McastPalette(
    bg: Color(0xFFF4F5F7),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFE9EDF2),
    surfaceHover: Color(0xFFDDE3EC),
    ink: Color(0xFF11141A),
    border: Color(0xFFD0D7E2),
    borderSubtle: Color(0xFFE4E8EF),
    borderStrong: Color(0xFF1E2430),
    deepOcean: Color(0xFF163B7A),
    signalBlue: Color(0xFF2155B8),
    steelDark: Color(0xFF2A3446),
    steelMid: Color(0xFF64748B),
    steelLight: Color(0xFFDCE3EE),
    ok: Color(0xFF0F766E),
    okSurface: Color(0xFFE7F5F1),
    warn: Color(0xFFB45309),
    warnSurface: Color(0xFFFEF3C7),
    danger: Color(0xFFB91C1C),
    textPrimary: Color(0xFF11141A),
    textSecondary: Color(0xFF475569),
    textMuted: Color(0xFF7B8798),
    actionFill: Color(0xFF11141A),
    onAction: Color(0xFFFFFFFF),
    buttonBorderStrong: Color(0xFF11141A),
    tooltipBg: Color(0xFF11141A),
    tooltipFg: Color(0xFFFFFFFF),
    coverInk: Color(0xFF11141A),
    coverScreenBg: Color(0xFFFFFFFF),
    grain: Color(0x0911141A),
    switchTrackOffBorder: Color(0xFF94A3B8),
    switchKnobOff: Color(0xFF2A3446),
  );

  static const McastPalette dark = McastPalette(
    bg: Color(0xFF0E131B),
    surface: Color(0xFF161D28),
    surfaceSubtle: Color(0xFF1F2837),
    surfaceHover: Color(0xFF283447),
    ink: Color(0xFFEDF2F8),
    border: Color(0xFF2D3A4F),
    borderSubtle: Color(0xFF222D3E),
    borderStrong: Color(0xFF4F627E),
    deepOcean: Color(0xFF2559AD),
    signalBlue: Color(0xFF3B82F6),
    steelDark: Color(0xFF334155),
    steelMid: Color(0xFF7D90AB),
    steelLight: Color(0xFF243044),
    ok: Color(0xFF10B981),
    okSurface: Color(0xFF102A24),
    warn: Color(0xFFF59E0B),
    warnSurface: Color(0xFF2A2112),
    danger: Color(0xFFDC2626),
    textPrimary: Color(0xFFEDF2F8),
    textSecondary: Color(0xFF9EB0C7),
    textMuted: Color(0xFF6B7C93),
    actionFill: Color(0xFF2559AD),
    onAction: Color(0xFFFFFFFF),
    buttonBorderStrong: Color(0xFF6B85AD),
    tooltipBg: Color(0xFFEDF2F8),
    tooltipFg: Color(0xFF0E131B),
    coverInk: Color(0xFF070A0F),
    coverScreenBg: Color(0xFF131B26),
    grain: Color(0x10EDF2F8),
    switchTrackOffBorder: Color(0xFF4F627E),
    switchKnobOff: Color(0xFF9EB0C7),
  );

  static const McastPalette minimalLight = McastPalette(
    minimal: true,
    bg: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFF5F6F8),
    surfaceHover: Color(0xFFECEDF0),
    ink: Color(0xFF18191C),
    border: Color(0xFFE6E8EC),
    borderSubtle: Color(0xFFF0F1F4),
    borderStrong: Color(0xFFD4D7DD),
    deepOcean: Color(0xFF1F2329),
    signalBlue: Color(0xFF343A44),
    steelDark: Color(0xFF4B5563),
    steelMid: Color(0xFF8E95A3),
    steelLight: Color(0xFFF3F4F6),
    ok: Color(0xFF0F766E),
    okSurface: Color(0xFFEBF7F4),
    warn: Color(0xFFB45309),
    warnSurface: Color(0xFFFEF7E0),
    danger: Color(0xFFDC2626),
    textPrimary: Color(0xFF18191C),
    textSecondary: Color(0xFF5C616B),
    textMuted: Color(0xFF9196A1),
    actionFill: Color(0xFF1F2329),
    onAction: Color(0xFFFFFFFF),
    buttonBorderStrong: Color(0xFF1F2329),
    tooltipBg: Color(0xFF18191C),
    tooltipFg: Color(0xFFFFFFFF),
    coverInk: Color(0xFF18191C),
    coverScreenBg: Color(0xFFFFFFFF),
    grain: Color(0x00000000),
    switchTrackOffBorder: Color(0xFFC5C9D2),
    switchKnobOff: Color(0xFF6B7280),
  );

  static const McastPalette minimalDark = McastPalette(
    minimal: true,
    bg: Color(0xFF1F2023),
    surface: Color(0xFF26272B),
    surfaceSubtle: Color(0xFF2F3136),
    surfaceHover: Color(0xFF383A40),
    ink: Color(0xFFECEEF2),
    border: Color(0xFF393B42),
    borderSubtle: Color(0xFF2F3136),
    borderStrong: Color(0xFF464952),
    deepOcean: Color(0xFFE4E6EB),
    signalBlue: Color(0xFFFFFFFF),
    steelDark: Color(0xFF393B42),
    steelMid: Color(0xFF8B909A),
    steelLight: Color(0xFF2F3136),
    ok: Color(0xFF10B981),
    okSurface: Color(0xFF172C26),
    warn: Color(0xFFF59E0B),
    warnSurface: Color(0xFF312818),
    danger: Color(0xFFEF4444),
    textPrimary: Color(0xFFECEEF2),
    textSecondary: Color(0xFFA6AAB3),
    textMuted: Color(0xFF787D87),
    actionFill: Color(0xFFE4E6EB),
    onAction: Color(0xFF1F2023),
    buttonBorderStrong: Color(0xFFE4E6EB),
    tooltipBg: Color(0xFFECEEF2),
    tooltipFg: Color(0xFF1F2023),
    coverInk: Color(0xFF1F2023),
    coverScreenBg: Color(0xFF1F2023),
    grain: Color(0x00000000),
    switchTrackOffBorder: Color(0xFF525660),
    switchKnobOff: Color(0xFFA6AAB3),
  );

  @override
  McastPalette copyWith({
    bool? minimal,
    Color? bg,
    Color? surface,
    Color? surfaceSubtle,
    Color? surfaceHover,
    Color? ink,
    Color? border,
    Color? borderSubtle,
    Color? borderStrong,
    Color? deepOcean,
    Color? signalBlue,
    Color? steelDark,
    Color? steelMid,
    Color? steelLight,
    Color? ok,
    Color? okSurface,
    Color? warn,
    Color? warnSurface,
    Color? danger,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? actionFill,
    Color? onAction,
    Color? buttonBorderStrong,
    Color? tooltipBg,
    Color? tooltipFg,
    Color? coverInk,
    Color? coverScreenBg,
    Color? grain,
    Color? switchTrackOffBorder,
    Color? switchKnobOff,
  }) {
    return McastPalette(
      minimal: minimal ?? this.minimal,
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      surfaceHover: surfaceHover ?? this.surfaceHover,
      ink: ink ?? this.ink,
      border: border ?? this.border,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      borderStrong: borderStrong ?? this.borderStrong,
      deepOcean: deepOcean ?? this.deepOcean,
      signalBlue: signalBlue ?? this.signalBlue,
      steelDark: steelDark ?? this.steelDark,
      steelMid: steelMid ?? this.steelMid,
      steelLight: steelLight ?? this.steelLight,
      ok: ok ?? this.ok,
      okSurface: okSurface ?? this.okSurface,
      warn: warn ?? this.warn,
      warnSurface: warnSurface ?? this.warnSurface,
      danger: danger ?? this.danger,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      actionFill: actionFill ?? this.actionFill,
      onAction: onAction ?? this.onAction,
      buttonBorderStrong: buttonBorderStrong ?? this.buttonBorderStrong,
      tooltipBg: tooltipBg ?? this.tooltipBg,
      tooltipFg: tooltipFg ?? this.tooltipFg,
      coverInk: coverInk ?? this.coverInk,
      coverScreenBg: coverScreenBg ?? this.coverScreenBg,
      grain: grain ?? this.grain,
      switchTrackOffBorder: switchTrackOffBorder ?? this.switchTrackOffBorder,
      switchKnobOff: switchKnobOff ?? this.switchKnobOff,
    );
  }

  @override
  McastPalette lerp(ThemeExtension<McastPalette>? other, double t) {
    if (other is! McastPalette) return this;
    Color lc(Color a, Color b) => Color.lerp(a, b, t) ?? a;
    return McastPalette(
      minimal: t < 0.5 ? minimal : other.minimal,
      bg: lc(bg, other.bg),
      surface: lc(surface, other.surface),
      surfaceSubtle: lc(surfaceSubtle, other.surfaceSubtle),
      surfaceHover: lc(surfaceHover, other.surfaceHover),
      ink: lc(ink, other.ink),
      border: lc(border, other.border),
      borderSubtle: lc(borderSubtle, other.borderSubtle),
      borderStrong: lc(borderStrong, other.borderStrong),
      deepOcean: lc(deepOcean, other.deepOcean),
      signalBlue: lc(signalBlue, other.signalBlue),
      steelDark: lc(steelDark, other.steelDark),
      steelMid: lc(steelMid, other.steelMid),
      steelLight: lc(steelLight, other.steelLight),
      ok: lc(ok, other.ok),
      okSurface: lc(okSurface, other.okSurface),
      warn: lc(warn, other.warn),
      warnSurface: lc(warnSurface, other.warnSurface),
      danger: lc(danger, other.danger),
      textPrimary: lc(textPrimary, other.textPrimary),
      textSecondary: lc(textSecondary, other.textSecondary),
      textMuted: lc(textMuted, other.textMuted),
      actionFill: lc(actionFill, other.actionFill),
      onAction: lc(onAction, other.onAction),
      buttonBorderStrong: lc(buttonBorderStrong, other.buttonBorderStrong),
      tooltipBg: lc(tooltipBg, other.tooltipBg),
      tooltipFg: lc(tooltipFg, other.tooltipFg),
      coverInk: lc(coverInk, other.coverInk),
      coverScreenBg: lc(coverScreenBg, other.coverScreenBg),
      grain: lc(grain, other.grain),
      switchTrackOffBorder: lc(switchTrackOffBorder, other.switchTrackOffBorder),
      switchKnobOff: lc(switchKnobOff, other.switchKnobOff),
    );
  }
}

/// Design tokens for MCAST: cool-tech hardcover whitepaper (light) and blueprint obsidian (dark).
class McastColors {
  McastColors._();

  static McastPalette of(BuildContext context) {
    return Theme.of(context).extension<McastPalette>() ?? McastPalette.light;
  }

  // Static light palette aliases retained for const contexts and compatibility.
  static const Color bg = Color(0xFFF4F5F7);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceSubtle = Color(0xFFE9EDF2);
  static const Color surfaceHover = Color(0xFFDDE3EC);

  static const Color ink = Color(0xFF11141A);
  static const Color border = Color(0xFFD0D7E2);
  static const Color borderSubtle = Color(0xFFE4E8EF);
  static const Color borderStrong = Color(0xFF1E2430);

  static const Color deepOcean = Color(0xFF163B7A);
  static const Color signalBlue = Color(0xFF2155B8);
  static const Color steelDark = Color(0xFF2A3446);
  static const Color steelMid = Color(0xFF64748B);
  static const Color steelLight = Color(0xFFDCE3EE);

  static const Color accent = deepOcean;
  static const Color ok = Color(0xFF0F766E);
  static const Color warn = Color(0xFFB45309);
  static const Color warnSurface = Color(0xFFFEF3C7);
  static const Color danger = Color(0xFFB91C1C);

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

/// Physical-pixel-aligned border helper to avoid sub-pixel blur at 125% / 150% / 175% DPI.
class McastBorder {
  McastBorder._();

  static double px(BuildContext context, [double logical = 1.0]) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    if (dpr <= 0) return logical;
    final phys = (logical <= 1.25 && dpr < 1.85)
        ? 1
        : (logical * dpr).round().clamp(1, 8);
    return phys / dpr;
  }
}

ThemeData _buildTheme(Brightness brightness, McastPalette p) {
  final scheme = brightness == Brightness.dark
      ? ColorScheme.dark(
          primary: p.deepOcean,
          secondary: p.ink,
          surface: p.surface,
          error: p.danger,
          onPrimary: p.onAction,
          onSurface: p.textPrimary,
        )
      : ColorScheme.light(
          primary: p.deepOcean,
          secondary: p.ink,
          surface: p.surface,
          error: p.danger,
          onPrimary: p.onAction,
          onSurface: p.textPrimary,
        );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.bg,
    fontFamily: 'Microsoft YaHei UI',
    extensions: [p],
    dividerColor: p.border,
    dividerTheme: DividerThemeData(
      color: p.border,
      thickness: 1,
      space: 1,
    ),
    cardTheme: CardThemeData(
      color: p.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(McastRadius.md),
        side: BorderSide(color: p.borderStrong, width: 1),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: p.tooltipBg,
        borderRadius: BorderRadius.circular(McastRadius.sm),
        border: Border.all(color: p.tooltipBg, width: 1),
      ),
      textStyle: TextStyle(
        color: p.tooltipFg,
        fontSize: 11.5,
        height: 1.2,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: p.actionFill,
        foregroundColor: p.onAction,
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
        backgroundColor: p.surface,
        foregroundColor: p.textPrimary,
        side: BorderSide(color: p.borderStrong, width: 1),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(McastRadius.sm),
        ),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      ),
    ),
  );
}

ThemeData mcastTheme({int style = McastThemeStyle.classic}) => _buildTheme(
      Brightness.light,
      style == McastThemeStyle.minimal ? McastPalette.minimalLight : McastPalette.light,
    );

ThemeData mcastDarkTheme({int style = McastThemeStyle.classic}) => _buildTheme(
      Brightness.dark,
      style == McastThemeStyle.minimal ? McastPalette.minimalDark : McastPalette.dark,
    );
