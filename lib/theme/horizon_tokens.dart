import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

/// Sydex visual tokens: a quiet "private ledger" palette.
///
/// One deep evergreen carries the brand, brass is reserved for a single
/// marker (the balance hero and the active navigation item), and semantic
/// colours only ever appear on figures and badges, never as tile fills.
abstract final class HorizonTokens {
  static const fontFamily = 'SchibstedGrotesk';

  // Brand
  static const navy = Color(0xFF0B2E24); // deep evergreen panels
  static const navySoft = Color(0xFF123C30);
  static const green = Color(0xFF0E3B2E);
  static const greenBright = Color(0xFF17573F);
  static const greenSoft = Color(0xFFE6ECE8);
  static const brass = Color(0xFFA8875A);
  static const brassSoft = Color(0xFFD9C29A);

  // Neutrals (light)
  static const background = Color(0xFFF3F4F1);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceSunken = Color(0xFFF7F8F6);
  static const border = Color(0xFFE2E5E0);
  static const borderStrong = Color(0xFFCCD2CC);
  static const text = Color(0xFF111A16);
  static const muted = Color(0xFF66716B);
  static const faint = Color(0xFF97A09B);

  // Neutrals (dark)
  static const darkBackground = Color(0xFF0D1311);
  static const darkSurface = Color(0xFF141C19);
  static const darkSurfaceRaised = Color(0xFF1B2521);
  static const darkBorder = Color(0xFF26312C);
  static const darkText = Color(0xFFECEFEC);
  static const darkMuted = Color(0xFF9AA59F);

  // Semantic — used on figures and small badges only.
  static const success = Color(0xFF1F7A55);
  static const successSoft = Color(0xFFE6F0EA);
  static const danger = Color(0xFFB4413C);
  static const dangerSoft = Color(0xFFF6E8E6);
  static const warning = Color(0xFF9A6B1F);
  static const warningSoft = Color(0xFFF4ECDD);

  static const radiusSmall = 12.0;
  static const radiusCard = 18.0;
  static const radiusLarge = 24.0;
  static const pagePadding = 20.0;
  static const spacing = <double>[4, 8, 12, 16, 20, 24, 32, 40, 48];

  /// Tabular numerals for columns of figures that must align. Not applied
  /// globally: in this face they also widen commas and full stops.
  static const tabular = <FontFeature>[FontFeature.tabularFigures()];

  static TextTheme textTheme(TextTheme base) {
    TextStyle? tune(
      TextStyle? style, {
      required double size,
      required FontWeight weight,
      double letterSpacing = 0,
      double? height,
    }) => style?.copyWith(
      fontFamily: fontFamily,
      fontSize: size,
      fontWeight: weight,
      letterSpacing: letterSpacing,
      height: height,
    );

    return base.copyWith(
      displayLarge: tune(
        base.displayLarge,
        size: 52,
        weight: FontWeight.w700,
        letterSpacing: -1.8,
        height: 1.04,
      ),
      displayMedium: tune(
        base.displayMedium,
        size: 42,
        weight: FontWeight.w700,
        letterSpacing: -1.4,
        height: 1.06,
      ),
      displaySmall: tune(
        base.displaySmall,
        size: 34,
        weight: FontWeight.w700,
        letterSpacing: -1.1,
        height: 1.1,
      ),
      headlineLarge: tune(
        base.headlineLarge,
        size: 30,
        weight: FontWeight.w700,
        letterSpacing: -0.9,
        height: 1.12,
      ),
      headlineMedium: tune(
        base.headlineMedium,
        size: 26,
        weight: FontWeight.w700,
        letterSpacing: -0.7,
        height: 1.15,
      ),
      headlineSmall: tune(
        base.headlineSmall,
        size: 22,
        weight: FontWeight.w700,
        letterSpacing: -0.5,
        height: 1.2,
      ),
      titleLarge: tune(
        base.titleLarge,
        size: 18,
        weight: FontWeight.w600,
        letterSpacing: -0.25,
        height: 1.25,
      ),
      titleMedium: tune(
        base.titleMedium,
        size: 15,
        weight: FontWeight.w600,
        letterSpacing: -0.1,
        height: 1.3,
      ),
      titleSmall: tune(
        base.titleSmall,
        size: 13.5,
        weight: FontWeight.w600,
        height: 1.3,
      ),
      bodyLarge: tune(
        base.bodyLarge,
        size: 15.5,
        weight: FontWeight.w400,
        height: 1.5,
      ),
      bodyMedium: tune(
        base.bodyMedium,
        size: 14,
        weight: FontWeight.w400,
        height: 1.45,
      ),
      bodySmall: tune(
        base.bodySmall,
        size: 12.5,
        weight: FontWeight.w400,
        height: 1.4,
      ),
      labelLarge: tune(
        base.labelLarge,
        size: 14,
        weight: FontWeight.w600,
        letterSpacing: 0,
      ),
      labelMedium: tune(
        base.labelMedium,
        size: 12,
        weight: FontWeight.w500,
        letterSpacing: 0.1,
      ),
      labelSmall: tune(
        base.labelSmall,
        size: 11,
        weight: FontWeight.w500,
        letterSpacing: 0.2,
      ),
    );
  }
}
