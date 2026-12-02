import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Centralized, responsive typography system for ZUNO BuyBack.
/// Primary font: Inter, Tamil fallback: Noto Sans Tamil, System fallback: Roboto.
class AppTypography {
  static const double heroHeadingSize = 28;
  static const double pageTitleSize = 22;
  static const double sectionHeadingSize = 20;
  static const double cardTitleSize = 16;
  static const double productNameSize = 16;
  static const double bodyTextSize = 16;
  static const double secondaryDescriptionSize = 14;
  static const double buttonLabelSize = 16;
  static const double inputTextSize = 16;
  static const double inputLabelSize = 14;
  static const double priceDisplaySize = 30;
  static const double navigationLabelSize = 12;
  static const double captionSize = 12;
  static const double otpDigitSize = 28;

  static String? _cachedTamilFamily;

  static String get _tamilFontFamily =>
      _cachedTamilFamily ??= GoogleFonts.notoSansTamil().fontFamily ?? 'Noto Sans Tamil';

  static List<String> get fallbackFamilies => <String>[_tamilFontFamily, 'Roboto'];

  /// Stepped, non-linear scale factor based on logical screen width.
  /// Prevents disproportionate font inflation on tablets and foldables.
  static double widthScaleFactor(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < 360) return 0.94; // Small phones
    if (width < 412) return 1.00; // Standard phones
    if (width < 600) return 1.04; // Large phones
    return 1.08; // Tablets & foldables (capped)
  }

  static double _scaled(BuildContext context, double baseSize) =>
      baseSize * widthScaleFactor(context);

  static TextStyle _style(
    BuildContext context, {
    required double baseSize,
    FontWeight fontWeight = FontWeight.w400,
    double height = 1.5,
    Color? color,
    double? letterSpacing,
  }) {
    return GoogleFonts.inter(
      fontSize: _scaled(context, baseSize),
      fontWeight: fontWeight,
      height: height,
      color: color,
      letterSpacing: letterSpacing,
    ).copyWith(
      fontFamilyFallback: fallbackFamilies,
    );
  }

  static TextStyle heroHeading(BuildContext context, {Color? color}) =>
      _style(context, baseSize: heroHeadingSize, fontWeight: FontWeight.w700, height: 1.2, color: color, letterSpacing: -0.3);

  static TextStyle pageTitle(BuildContext context, {Color? color}) =>
      _style(context, baseSize: pageTitleSize, fontWeight: FontWeight.w700, height: 1.25, color: color, letterSpacing: -0.2);

  static TextStyle sectionHeading(BuildContext context, {Color? color}) =>
      _style(context, baseSize: sectionHeadingSize, fontWeight: FontWeight.w600, height: 1.25, color: color);

  static TextStyle cardTitle(BuildContext context, {Color? color}) =>
      _style(context, baseSize: cardTitleSize, fontWeight: FontWeight.w600, height: 1.3, color: color);

  static TextStyle productName(BuildContext context, {Color? color}) =>
      _style(context, baseSize: productNameSize, fontWeight: FontWeight.w600, height: 1.3, color: color);

  static TextStyle bodyText(BuildContext context, {Color? color, FontWeight fontWeight = FontWeight.w400}) =>
      _style(context, baseSize: bodyTextSize, fontWeight: fontWeight, height: 1.5, color: color);

  static TextStyle secondaryDescription(BuildContext context, {Color? color, FontWeight fontWeight = FontWeight.w400}) =>
      _style(context, baseSize: secondaryDescriptionSize, fontWeight: fontWeight, height: 1.5, color: color);

  static TextStyle buttonLabel(BuildContext context, {Color? color}) =>
      _style(context, baseSize: buttonLabelSize, fontWeight: FontWeight.w600, height: 1.25, color: color);

  static TextStyle inputText(BuildContext context, {Color? color}) =>
      _style(context, baseSize: inputTextSize, fontWeight: FontWeight.w500, height: 1.4, color: color);

  static TextStyle inputLabel(BuildContext context, {Color? color}) =>
      _style(context, baseSize: inputLabelSize, fontWeight: FontWeight.w500, height: 1.3, color: color);

  static TextStyle priceDisplay(BuildContext context, {Color? color}) =>
      _style(context, baseSize: priceDisplaySize, fontWeight: FontWeight.w700, height: 1.2, color: color, letterSpacing: -0.3)
          .copyWith(fontFamilyFallback: <String>['Roboto', _tamilFontFamily]);

  static TextStyle navigationLabel(BuildContext context, {Color? color, FontWeight fontWeight = FontWeight.w500}) =>
      _style(context, baseSize: navigationLabelSize, fontWeight: fontWeight, height: 1.25, color: color);

  static TextStyle caption(BuildContext context, {Color? color, FontWeight fontWeight = FontWeight.w400}) =>
      _style(context, baseSize: captionSize, fontWeight: fontWeight, height: 1.4, color: color);

  static TextStyle otpDigit(BuildContext context, {Color? color}) =>
      _style(context, baseSize: otpDigitSize, fontWeight: FontWeight.w700, height: 1.2, color: color, letterSpacing: 8);

  /// Builds a responsive Material 3 TextTheme using Inter + Noto Sans Tamil + Roboto.
  static TextTheme buildTextTheme(BuildContext context, {Color primaryColor = const Color(0xFF111827), Color secondaryColor = const Color(0xFF6B7280)}) {
    final base = GoogleFonts.interTextTheme();
    return base.copyWith(
      displaySmall: heroHeading(context, color: primaryColor),
      headlineMedium: pageTitle(context, color: primaryColor),
      headlineSmall: sectionHeading(context, color: primaryColor),
      titleMedium: cardTitle(context, color: primaryColor),
      titleSmall: inputLabel(context, color: primaryColor),
      bodyLarge: bodyText(context, color: primaryColor),
      bodyMedium: secondaryDescription(context, color: secondaryColor),
      bodySmall: caption(context, color: secondaryColor),
      labelLarge: buttonLabel(context, color: primaryColor),
      labelMedium: inputLabel(context, color: secondaryColor),
      labelSmall: navigationLabel(context, color: secondaryColor),
    );
  }
}
