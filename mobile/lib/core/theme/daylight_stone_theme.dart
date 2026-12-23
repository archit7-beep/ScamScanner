import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/risk_verdict.dart';

/// Daylight Stone light-first utility color tokens.
///
/// Warm stone canvas (`#F4F4F2`), crisp white cards (`#FFFFFF`), 1px hairline
/// borders (`#EBEBE8`), deep ink (`#121212`), and sparing Signal Orange (`#F26419`).
abstract final class AppColors {
  static const Color canvas = Color(0xFFF4F4F2);
  static const Color card = Color(0xFFFFFFFF);
  static const Color cardSubtle = Color(0xFFF8F8F6);
  static const Color hairline = Color(0xFFEBEBE8);
  static const Color hairlineStrong = Color(0xFFD6D6D1);

  static const Color ink = Color(0xFF121212);
  static const Color inkSecondary = Color(0xFF6C6C69);
  static const Color inkMuted = Color(0xFF8E8E89);
  static const Color dockInactive = Color(0xFF9A9A95);

  static const Color accent = Color(0xFFF26419);
  static const Color accentSoft = Color(0xFFFFF0E8);

  static const Color safeBg = Color(0xFFEAF6EE);
  static const Color safeText = Color(0xFF1F7A46);
  static const Color cautionBg = Color(0xFFFFF4E0);
  static const Color cautionText = Color(0xFFA35E00);
  static const Color dangerBg = Color(0xFFFDECEB);
  static const Color dangerText = Color(0xFFC0342B);

  // Backwards-compatible semantic aliases so shared widgets & screens stay light
  // and cohesive across prompts.
  static const Color navSurface = ink;
  static const Color sheet = card;
  static const Color field = cardSubtle;
  static const Color rule = hairline;
  static const Color ruleStrong = hairlineStrong;

  static const Color inkPrimary = ink;
  static const Color textPrimary = ink;
  static const Color textSecondary = inkSecondary;
  static const Color textMuted = inkMuted;
  static const Color neutralAction = ink;

  static const Color keyBg = ink;
  static const Color keyFg = card;

  static const Color border = hairline;
  static const Color subtleSurface = cardSubtle;

  static const Color riskHighAccent = dangerText;
  static const Color riskHighText = dangerText;
  static const Color riskHighWash = dangerBg;

  static const Color riskMedAccent = cautionText;
  static const Color riskMedText = cautionText;
  static const Color riskMedWash = cautionBg;

  static const Color riskLowAccent = safeText;
  static const Color riskLowText = safeText;
  static const Color riskLowWash = safeBg;

  static const Color infoAccent = accent;
  static const Color infoText = accent;
  static const Color infoWash = accentSoft;

  static const Color lowRisk = safeText;
  static const Color lowRiskBg = safeBg;
  static const Color mediumRisk = cautionText;
  static const Color mediumRiskBg = cautionBg;
  static const Color highRisk = dangerText;
  static const Color highRiskBg = dangerBg;

  static const Color verifiedGreen = safeText;
  static const Color verifiedGreenSoft = safeBg;
  static const Color warningAmber = cautionText;
  static const Color warningAmberSoft = cautionBg;
  static const Color alertCrimson = dangerText;
  static const Color alertCrimsonSoft = dangerBg;
  static const Color paperCanvas = canvas;
  static const Color elevatedSlip = card;
  static const Color quietSlip = cardSubtle;
  static const Color hairlineBorder = hairline;
  static const Color inkBlack = ink;
  static const Color mutedInk = inkMuted;

  static Color forTier(RiskTier tier) => switch (tier) {
        RiskTier.low => safeText,
        RiskTier.medium => cautionText,
        RiskTier.high => dangerText,
      };

  static Color textForTier(RiskTier tier) => forTier(tier);

  static Color accentForTier(RiskTier tier) => switch (tier) {
        RiskTier.low => safeText,
        RiskTier.medium => cautionText,
        RiskTier.high => dangerText,
      };

  static Color backgroundForTier(RiskTier tier) => switch (tier) {
        RiskTier.low => safeBg,
        RiskTier.medium => cautionBg,
        RiskTier.high => dangerBg,
      };
}

/// Crisp, tactile motion timings and gentle haptics respecting Settings.
abstract final class AppMotion {
  static const Duration fast = Duration(milliseconds: 190);
  static const Duration sheetSlide = Duration(milliseconds: 220);
  static const Duration shutterSnap = Duration(milliseconds: 180);
  static const Duration paperSlide = Duration(milliseconds: 220);
  static const Curve crispCurve = Curves.easeOutCubic;

  static Future<void> selectionTap({bool enabled = true}) async {
    if (!enabled) return;
    try {
      await HapticFeedback.selectionClick();
    } on MissingPluginException {
      // Safe no-op in host unit tests.
    } on PlatformException {
      // Non-fatal on devices without haptics.
    }
  }

  static Future<void> inkThud({
    bool enabled = true,
    bool heavy = false,
  }) async {
    if (!enabled) return;
    try {
      if (heavy) {
        await HapticFeedback.heavyImpact();
      } else {
        await HapticFeedback.selectionClick();
      }
    } on MissingPluginException {
      // Safe no-op in host unit tests.
    } on PlatformException {
      // Non-fatal on devices without haptics.
    }
  }
}

/// Daylight Stone typography (`Plus Jakarta Sans` UI/headings + `IBM Plex Mono`
/// strictly for amounts, VPAs, 12-digit UTRs, latency, and counts).
abstract final class AppText {
  static bool enableGoogleFonts = true;

  static bool get _shouldUseGoogleFonts {
    if (!enableGoogleFonts || !GoogleFonts.config.allowRuntimeFetching) {
      return false;
    }
    if (!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST')) {
      return false;
    }
    return true;
  }

  static TextStyle sans({
    double fontSize = 14,
    FontWeight fontWeight = FontWeight.w400,
    Color color = AppColors.ink,
    double letterSpacing = 0,
    double? height,
  }) {
    final base = TextStyle(
      fontFamilyFallback: const ['sans-serif'],
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
    );
    if (!_shouldUseGoogleFonts) return base;
    try {
      return GoogleFonts.plusJakartaSans(textStyle: base);
    } catch (_) {
      return base;
    }
  }

  /// Display headline helper kept compatible across features.
  static TextStyle serif({
    double fontSize = 24,
    FontWeight fontWeight = FontWeight.w700,
    Color color = AppColors.ink,
    double letterSpacing = -0.5,
    double? height,
  }) =>
      sans(
        fontSize: fontSize,
        fontWeight: fontWeight,
        color: color,
        letterSpacing: letterSpacing,
        height: height,
      );

  /// Tabular monospace (`IBM Plex Mono`) for INR, VPA, 12-digit UTR, latency, counts.
  static TextStyle mono({
    double fontSize = 12.5,
    FontWeight fontWeight = FontWeight.w500,
    Color color = AppColors.ink,
    double letterSpacing = 0,
    double? height,
  }) {
    final base = TextStyle(
      fontFamily: 'monospace',
      fontFamilyFallback: const ['monospace'],
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    if (!_shouldUseGoogleFonts) return base;
    try {
      return GoogleFonts.ibmPlexMono(textStyle: base);
    } catch (_) {
      return base;
    }
  }

  static TextStyle indexLabel({
    double fontSize = 10.5,
    Color color = AppColors.inkMuted,
  }) {
    return sans(
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
      color: color,
      letterSpacing: 0.9,
    );
  }
}

/// Daylight Stone light Material theme and flat 1px hairline surface helpers.
abstract final class AppTheme {
  static const String monospaceFamily = 'monospace';
  static bool enableGoogleFonts = true;

  static TextStyle displayStyle({
    double fontSize = 24,
    FontWeight fontWeight = FontWeight.w700,
    Color color = AppColors.ink,
    double letterSpacing = -0.5,
    double? height,
  }) =>
      AppText.sans(
        fontSize: fontSize,
        fontWeight: fontWeight,
        color: color,
        letterSpacing: letterSpacing,
        height: height,
      );

  static TextStyle bodyStyle({
    double fontSize = 14,
    FontWeight fontWeight = FontWeight.w400,
    Color color = AppColors.ink,
    double? height,
  }) =>
      AppText.sans(
        fontSize: fontSize,
        fontWeight: fontWeight,
        color: color,
        height: height,
      );

  static TextStyle monoStyle({
    double fontSize = 12.5,
    FontWeight fontWeight = FontWeight.w500,
    Color color = AppColors.ink,
  }) =>
      AppText.mono(
        fontSize: fontSize,
        fontWeight: fontWeight,
        color: color,
      );

  static BoxDecoration quietBoxDecoration({
    Color color = AppColors.card,
    double radius = 16,
    Color borderColor = AppColors.hairline,
  }) {
    return BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor, width: 1),
    );
  }

  static BoxDecoration heroBoxDecoration({
    Color color = AppColors.card,
    double radius = 18,
    Color borderColor = AppColors.hairlineStrong,
  }) {
    return BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor, width: 1),
    );
  }

  static BoxDecoration pillBoxDecoration({
    Color color = AppColors.cardSubtle,
    double radius = 999,
    Color borderColor = AppColors.hairline,
  }) {
    return BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor, width: 1),
    );
  }

  static ButtonStyle yellowPillButtonStyle() {
    return ElevatedButton.styleFrom(
      backgroundColor: AppColors.ink,
      foregroundColor: AppColors.card,
      elevation: 0,
      minimumSize: const Size(0, 44),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      textStyle: AppText.sans(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        color: AppColors.card,
      ),
    );
  }

  static ThemeData light() => daylightStone();
  static ThemeData carbon() => daylightStone();
  static ThemeData dark() => daylightStone();

  static ThemeData daylightStone() {
    AppText.enableGoogleFonts = enableGoogleFonts;

    const colorScheme = ColorScheme.light(
      primary: AppColors.ink,
      onPrimary: AppColors.card,
      secondary: AppColors.accent,
      onSecondary: AppColors.card,
      error: AppColors.dangerText,
      onError: AppColors.card,
      surface: AppColors.card,
      onSurface: AppColors.ink,
      surfaceContainerHighest: AppColors.cardSubtle,
      outline: AppColors.hairline,
    );

    final idleBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.hairline, width: 1),
    );
    final focusedBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.ink, width: 1.2),
    );
    final errorBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.dangerText, width: 1.2),
    );

    final baseTextTheme = ThemeData.light().textTheme;
    final body = AppText.sans(fontSize: 14, fontWeight: FontWeight.w400);

    final daylightTextTheme = baseTextTheme.copyWith(
      displaySmall: AppText.sans(
        fontSize: 28,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
      ),
      headlineMedium: AppText.sans(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
      titleLarge: AppText.sans(
        fontSize: 19,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
      titleMedium: AppText.sans(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
      ),
      bodyLarge: body.copyWith(fontSize: 15),
      bodyMedium: body,
      bodySmall: AppText.sans(
        fontSize: 12.5,
        color: AppColors.inkSecondary,
      ),
      labelLarge: AppText.sans(fontSize: 14, fontWeight: FontWeight.w600),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.canvas,
      canvasColor: AppColors.canvas,
      textTheme: daylightTextTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.canvas,
        foregroundColor: AppColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: AppText.sans(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: AppColors.ink,
          letterSpacing: -0.3,
        ),
        shape: const Border(
          bottom: BorderSide(color: AppColors.hairline, width: 1),
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.hairline, width: 1),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.hairline,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: AppColors.cardSubtle,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: idleBorder,
        enabledBorder: idleBorder,
        focusedBorder: focusedBorder,
        errorBorder: errorBorder,
        focusedErrorBorder: errorBorder,
        labelStyle: AppText.sans(fontSize: 13, color: AppColors.inkSecondary),
        hintStyle: AppText.sans(fontSize: 13.5, color: AppColors.inkMuted),
        helperStyle: AppText.sans(fontSize: 11.5, color: AppColors.inkMuted),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.ink,
          foregroundColor: AppColors.card,
          elevation: 0,
          minimumSize: const Size(0, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
          textStyle: AppText.sans(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: AppColors.card,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.ink,
          foregroundColor: AppColors.card,
          elevation: 0,
          minimumSize: const Size(0, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
          textStyle: AppText.sans(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: AppColors.card,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.ink,
          backgroundColor: AppColors.card,
          elevation: 0,
          side: const BorderSide(color: AppColors.hairlineStrong, width: 1),
          minimumSize: const Size(0, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: AppText.sans(fontSize: 13.5, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.ink,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: AppText.sans(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.card,
        selectedColor: AppColors.ink,
        side: const BorderSide(color: AppColors.hairline, width: 1),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        labelStyle: AppText.sans(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.inkSecondary,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          return AppColors.card;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? AppColors.ink
              : AppColors.hairlineStrong;
        }),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.ink,
        contentTextStyle: AppText.sans(
          fontSize: 13,
          color: AppColors.card,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
