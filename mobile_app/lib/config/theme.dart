import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'typography.dart';

class AppTheme {
  // Apple & Android Tactile Feedback Integration (FeedbackGenerator / HapticFeedback)
  static void triggerHaptic() {
    try {
      HapticFeedback.lightImpact();
    } catch (_) {}
  }
  // ZUNO BuyBack Carbon Dark & Electric Lime Palette
  static const Color carbonDark = Color(0xFF111315);
  static const Color carbonSurface = Color(0xFF181B1F);
  static const Color electricLime = Color(0xFFA3E635);
  static const Color primaryGreen = Color(0xFF65A30D);
  static const Color darkGreen = Color(0xFF111315);
  static const Color deepForest = Color(0xFF181B1F);
  static const Color mintGreen = Color(0xFFA3E635);
  static const Color lightGreen = Color(0xFFF2FCE2);
  static const Color canvas = Color(0xFFF8FAFC);
  static const Color cardBg = Color(0xFFFFFFFF);
  static const Color textPrimary = Color(0xFF111315);
  static const Color textSecondary = Color(0xFF64748B);
  static const Color border = Color(0xFFE2E8F0);
  static const Color glassBorder = Color(0xCCFFFFFF);

  static const Color statusPending = Color(0xFFF59E0B);
  static const Color statusSuccess = Color(0xFF65A30D);
  static const Color statusPaid = Color(0xFF7C3AED);

  // Carbon Dark + Electric Lime Gradients
  static const LinearGradient heroGlassGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xFF111315),
      Color(0xFF181B1F),
      Color(0xFF283612),
    ],
  );

  static const LinearGradient frostedWhiteGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xE6FFFFFF),
      Color(0xB3FFFFFF),
      Color(0x80F2FCE2),
    ],
  );

  static ThemeData get theme => _buildTheme(null);

  static ThemeData themeFor(BuildContext context) => _buildTheme(context);

  static ThemeData _buildTheme(BuildContext? context) {
    final textTheme = context != null
        ? AppTypography.buildTextTheme(context, primaryColor: textPrimary, secondaryColor: textSecondary)
        : ThemeData.light().textTheme.apply(
              fontFamily: GoogleFonts.inter().fontFamily,
              fontFamilyFallback: AppTypography.fallbackFamilies,
            );

    return ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: canvas,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primaryGreen,
        primary: primaryGreen,
        secondary: darkGreen,
        surface: cardBg,
      ),
      fontFamily: GoogleFonts.inter().fontFamily,
      fontFamilyFallback: AppTypography.fallbackFamilies,
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: textPrimary,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: context != null
            ? AppTypography.pageTitle(context, color: textPrimary)
            : GoogleFonts.inter(
                color: textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                height: 1.25,
                letterSpacing: -0.2,
              ),
      ),
      cardTheme: CardThemeData(
        color: cardBg.withValues(alpha: 0.85),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: glassBorder, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: carbonDark,
          foregroundColor: electricLime,
          elevation: 4,
          shadowColor: carbonDark.withValues(alpha: 0.3),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.2,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.82),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: glassBorder, width: 1.5),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: glassBorder, width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: primaryGreen, width: 2),
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: ZoomPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }
}
