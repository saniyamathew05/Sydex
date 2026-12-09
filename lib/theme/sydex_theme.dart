import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;

import 'horizon_tokens.dart';

/// Builds the light and dark Material themes from one shared recipe so both
/// modes keep the same hierarchy: hairline borders instead of shadows, a
/// deliberate radius scale, and one brand colour.
abstract final class SydexTheme {
  static ThemeData light(Color accent, {bool highContrast = false}) => _build(
    highContrast: highContrast,
    brightness: Brightness.light,
    primary: accent,
    onPrimary: Colors.white,
    primaryContainer: Color.alphaBlend(
      accent.withValues(alpha: .09),
      Colors.white,
    ),
    onPrimaryContainer: Color.lerp(accent, Colors.black, .25)!,
    background: HorizonTokens.background,
    surface: HorizonTokens.surface,
    sunken: HorizonTokens.surfaceSunken,
    raised: const Color(0xFFEDEFEB),
    highest: const Color(0xFFE5E8E3),
    border: HorizonTokens.border,
    borderStrong: HorizonTokens.borderStrong,
    text: HorizonTokens.text,
    muted: HorizonTokens.muted,
    faint: HorizonTokens.faint,
    error: HorizonTokens.danger,
    errorContainer: HorizonTokens.dangerSoft,
    onErrorContainer: const Color(0xFF6E1F1B),
    inverse: const Color(0xFF14201B),
    onInverse: const Color(0xFFF1F3F0),
  );

  static ThemeData dark(Color accent, {bool highContrast = false}) {
    final primary = Color.lerp(accent, const Color(0xFFE8F2EC), .62)!;
    return _build(
      highContrast: highContrast,
      brightness: Brightness.dark,
      primary: primary,
      onPrimary: const Color(0xFF0B231B),
      primaryContainer: Color.alphaBlend(
        accent.withValues(alpha: .55),
        HorizonTokens.darkSurface,
      ),
      onPrimaryContainer: const Color(0xFFDDEDE4),
      background: HorizonTokens.darkBackground,
      surface: HorizonTokens.darkSurface,
      sunken: const Color(0xFF111816),
      raised: HorizonTokens.darkSurfaceRaised,
      highest: const Color(0xFF222D29),
      border: HorizonTokens.darkBorder,
      borderStrong: const Color(0xFF34413B),
      text: HorizonTokens.darkText,
      muted: HorizonTokens.darkMuted,
      faint: const Color(0xFF6E7A74),
      error: const Color(0xFFE58A83),
      errorContainer: const Color(0xFF3A1F1D),
      onErrorContainer: const Color(0xFFF6D3CF),
      inverse: const Color(0xFFE6EBE7),
      onInverse: const Color(0xFF111A16),
    );
  }

  static ThemeData _build({
    bool highContrast = false,
    required Brightness brightness,
    required Color primary,
    required Color onPrimary,
    required Color primaryContainer,
    required Color onPrimaryContainer,
    required Color background,
    required Color surface,
    required Color sunken,
    required Color raised,
    required Color highest,
    required Color border,
    required Color borderStrong,
    required Color text,
    required Color muted,
    required Color faint,
    required Color error,
    required Color errorContainer,
    required Color onErrorContainer,
    required Color inverse,
    required Color onInverse,
  }) {
    final isDark = brightness == Brightness.dark;
    // High contrast: secondary text and borders move much closer to the main
    // text colour so faded labels and outlines stay easy to read.
    if (highContrast) {
      muted = Color.lerp(muted, text, .55)!;
      faint = Color.lerp(faint, text, .5)!;
      border = Color.lerp(border, text, .28)!;
      borderStrong = Color.lerp(borderStrong, text, .4)!;
    }
    final scheme = ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: onPrimary,
      primaryContainer: primaryContainer,
      onPrimaryContainer: onPrimaryContainer,
      secondary: primary,
      onSecondary: onPrimary,
      secondaryContainer: primaryContainer,
      onSecondaryContainer: onPrimaryContainer,
      tertiary: isDark ? HorizonTokens.brassSoft : HorizonTokens.brass,
      onTertiary: isDark ? const Color(0xFF2A2010) : Colors.white,
      surface: surface,
      onSurface: text,
      surfaceContainerLowest: isDark ? sunken : Colors.white,
      surfaceContainerLow: sunken,
      surfaceContainer: isDark ? raised : const Color(0xFFF1F3EF),
      surfaceContainerHigh: raised,
      surfaceContainerHighest: highest,
      onSurfaceVariant: muted,
      outline: borderStrong,
      outlineVariant: border,
      error: error,
      onError: isDark ? const Color(0xFF3A0E0B) : Colors.white,
      errorContainer: errorContainer,
      onErrorContainer: onErrorContainer,
      inverseSurface: inverse,
      onInverseSurface: onInverse,
      inversePrimary: isDark ? HorizonTokens.green : primaryContainer,
      shadow: Colors.black,
      scrim: Colors.black,
      surfaceTint: Colors.transparent,
    );

    final base = isDark ? ThemeData.dark() : ThemeData.light();
    final textTheme = HorizonTokens.textTheme(
      base.textTheme,
    ).apply(bodyColor: text, displayColor: text);

    const controlRadius = BorderRadius.all(
      Radius.circular(HorizonTokens.radiusSmall),
    );
    const cardRadius = BorderRadius.all(
      Radius.circular(HorizonTokens.radiusCard),
    );
    const labelStyle = TextStyle(
      fontFamily: HorizonTokens.fontFamily,
      fontSize: 14,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
    );

    OutlineInputBorder outline(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: controlRadius,
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: HorizonTokens.fontFamily,
      textTheme: textTheme,
      primaryTextTheme: HorizonTokens.textTheme(
        base.primaryTextTheme,
      ).apply(bodyColor: onPrimary, displayColor: onPrimary),
      scaffoldBackgroundColor: background,
      canvasColor: background,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      iconTheme: IconThemeData(color: muted, size: 22),
      dividerColor: border,
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 20,
        iconTheme: IconThemeData(color: text, size: 22),
        actionsIconTheme: IconThemeData(color: text, size: 22),
        shape: Border(bottom: BorderSide(color: border)),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: cardRadius,
          side: BorderSide(color: border),
        ),
      ),
      listTileTheme: ListTileThemeData(
        textColor: text,
        iconColor: muted,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        minVerticalPadding: 10,
        shape: const RoundedRectangleBorder(borderRadius: controlRadius),
        titleTextStyle: textTheme.titleMedium,
        subtitleTextStyle: textTheme.bodySmall?.copyWith(color: muted),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? sunken : HorizonTokens.surfaceSunken,
        floatingLabelBehavior: FloatingLabelBehavior.auto,
        isDense: false,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: outline(border),
        enabledBorder: outline(border),
        disabledBorder: outline(border.withValues(alpha: .5)),
        focusedBorder: outline(primary, 1.6),
        errorBorder: outline(error),
        focusedErrorBorder: outline(error, 1.6),
        labelStyle: TextStyle(color: muted, fontWeight: FontWeight.w500),
        floatingLabelStyle: WidgetStateTextStyle.resolveWith(
          (states) => TextStyle(
            color: states.contains(WidgetState.error)
                ? error
                : states.contains(WidgetState.focused)
                ? primary
                : muted,
            fontWeight: FontWeight.w600,
          ),
        ),
        hintStyle: TextStyle(color: faint),
        helperStyle: TextStyle(color: muted, fontSize: 12),
        errorStyle: TextStyle(color: error, fontSize: 12),
        prefixIconColor: muted,
        suffixIconColor: muted,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          disabledBackgroundColor: highest,
          disabledForegroundColor: faint,
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: const RoundedRectangleBorder(borderRadius: controlRadius),
          textStyle: labelStyle,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          disabledBackgroundColor: highest,
          disabledForegroundColor: faint,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: const RoundedRectangleBorder(borderRadius: controlRadius),
          textStyle: labelStyle,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          backgroundColor: surface,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          side: BorderSide(color: borderStrong),
          shape: const RoundedRectangleBorder(borderRadius: controlRadius),
          textStyle: labelStyle,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          shape: const RoundedRectangleBorder(borderRadius: controlRadius),
          textStyle: labelStyle,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: text,
          shape: const RoundedRectangleBorder(borderRadius: controlRadius),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: surface,
          foregroundColor: muted,
          selectedBackgroundColor: primaryContainer,
          selectedForegroundColor: onPrimaryContainer,
          side: BorderSide(color: border),
          textStyle: labelStyle.copyWith(fontSize: 13),
          shape: const RoundedRectangleBorder(borderRadius: controlRadius),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: onPrimary,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 2,
        highlightElevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(18)),
        ),
        extendedTextStyle: labelStyle,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surface,
        selectedColor: primaryContainer,
        disabledColor: sunken,
        labelStyle: TextStyle(
          color: text,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        secondaryLabelStyle: TextStyle(
          color: onPrimaryContainer,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        side: BorderSide(color: border),
        checkmarkColor: onPrimaryContainer,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        shape: const StadiumBorder(),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor: primaryContainer,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        height: 76,
        indicatorShape: const StadiumBorder(),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: HorizonTokens.fontFamily,
            fontSize: 12.5,
            letterSpacing: 0.1,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? text : muted,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 24,
            color: states.contains(WidgetState.selected)
                ? onPrimaryContainer
                : muted,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: surface,
        indicatorColor: primaryContainer,
        selectedIconTheme: IconThemeData(color: onPrimaryContainer),
        unselectedIconTheme: IconThemeData(color: muted),
        selectedLabelTextStyle: TextStyle(
          color: text,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
        unselectedLabelTextStyle: TextStyle(color: muted, fontSize: 12),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: text,
        unselectedLabelColor: muted,
        indicatorColor: primary,
        dividerColor: border,
        indicatorSize: TabBarIndicatorSize.label,
        labelStyle: labelStyle,
        unselectedLabelStyle: labelStyle.copyWith(fontWeight: FontWeight.w500),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shadowColor: Colors.black.withValues(alpha: isDark ? .5 : .12),
        textStyle: TextStyle(color: text, fontSize: 14),
        shape: RoundedRectangleBorder(
          borderRadius: controlRadius,
          side: BorderSide(color: border),
        ),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: controlRadius,
              side: BorderSide(color: border),
            ),
          ),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: controlRadius,
              side: BorderSide(color: border),
            ),
          ),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: inverse,
          borderRadius: const BorderRadius.all(Radius.circular(8)),
        ),
        textStyle: TextStyle(
          color: onInverse,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      dataTableTheme: DataTableThemeData(
        headingTextStyle: TextStyle(
          color: muted,
          fontWeight: FontWeight.w600,
          fontSize: 12.5,
          letterSpacing: 0.1,
        ),
        dataTextStyle: TextStyle(color: text, fontSize: 14),
        headingRowColor: WidgetStatePropertyAll(sunken),
        dividerThickness: 1,
        horizontalMargin: 20,
        columnSpacing: 28,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: inverse,
        actionTextColor: isDark ? HorizonTokens.green : HorizonTokens.brassSoft,
        contentTextStyle: TextStyle(
          fontFamily: HorizonTokens.fontFamily,
          color: onInverse,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
        elevation: 0,
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        shape: const RoundedRectangleBorder(borderRadius: controlRadius),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleTextStyle: textTheme.headlineSmall,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: muted),
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(
            Radius.circular(HorizonTokens.radiusLarge),
          ),
          side: isDark ? BorderSide(color: border) : BorderSide.none,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        modalBackgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        showDragHandle: true,
        dragHandleColor: borderStrong,
        dragHandleSize: const Size(36, 4),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(HorizonTokens.radiusLarge),
          ),
        ),
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? onPrimary : null,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? primary : null,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.transparent
              : borderStrong,
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(5)),
        ),
        side: BorderSide(color: borderStrong, width: 1.5),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primary,
        linearTrackColor: highest,
        circularTrackColor: Colors.transparent,
        linearMinHeight: 6,
        borderRadius: const BorderRadius.all(Radius.circular(99)),
      ),
      badgeTheme: BadgeThemeData(
        backgroundColor: error,
        textColor: Colors.white,
        textStyle: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }
}
