import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists the selected appearance (light, dark or device) and the app's
/// colour. Keep these notifiers as the single source of truth for the app.
class ThemeController {
  ThemeController._();

  static const String _preferenceKey = 'horizon_theme_mode';
  static const String _accentPreferenceKey = 'horizon_accent_color';
  static const String _legacyPreferenceKey = 'ledgerpro_theme_mode';
  static const String _legacyAccentPreferenceKey = 'ledgerpro_accent_color';
  static const String _customPrefix = 'custom:';
  static const String _textScaleKey = 'sydex_text_scale';
  static const String _highContrastKey = 'sydex_high_contrast';

  /// Text sizes offered in Settings, multiplied with the phone's own setting.
  static const Map<String, double> textScaleChoices = <String, double>{
    'Normal': 1.0,
    'Large': 1.12,
    'Extra large': 1.25,
  };

  // Many owners read the app without glasses, so new installs start Large.
  static final ValueNotifier<double> textScale = ValueNotifier<double>(1.12);
  static final ValueNotifier<bool> highContrast = ValueNotifier<bool>(false);

  /// Rebuilds the app when any appearance setting changes.
  static final Listenable appearance = Listenable.merge([
    themeMode,
    accentColor,
    textScale,
    highContrast,
  ]);

  static Future<void> setTextScale(double value) async {
    textScale.value = value;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setDouble(_textScaleKey, value);
  }

  static Future<void> setHighContrast(bool value) async {
    highContrast.value = value;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_highContrastKey, value);
  }

  /// The colour palette offered in Settings. Every colour keeps white text
  /// readable on buttons and headers. Existing names are kept so saved
  /// choices from earlier versions still load.
  static const Map<String, Color> accentChoices = <String, Color>{
    'Emerald': Color(0xFF13795B),
    'Forest': Color(0xFF1B5E45),
    'Teal': Color(0xFF0F766E),
    'Ocean': Color(0xFF1D5FA8),
    'Royal blue': Color(0xFF3446B8),
    'Indigo': Color(0xFF4F46B5),
    'Plum': Color(0xFF7A3E8E),
    'Rose': Color(0xFFB4325A),
    'Maroon': Color(0xFF8E2A2A),
    'Rust': Color(0xFFB4501C),
    'Bronze': Color(0xFF8A6116),
    'Slate': Color(0xFF3E4C59),
  };

  static const String defaultAccentName = 'Emerald';

  // Fresh installs start in Light mode; people can still pick Dark mode or
  // follow the device in Settings.
  static final ValueNotifier<ThemeMode> themeMode = ValueNotifier<ThemeMode>(
    ThemeMode.light,
  );
  static final ValueNotifier<Color> accentColor = ValueNotifier<Color>(
    accentChoices[defaultAccentName]!,
  );

  static Future<void> loadTheme() async {
    final preferences = await SharedPreferences.getInstance();
    final saved =
        preferences.getString(_preferenceKey) ??
        preferences.getString(_legacyPreferenceKey);

    themeMode.value = switch (saved) {
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.light,
    };
    final savedAccent =
        preferences.getString(_accentPreferenceKey) ??
        preferences.getString(_legacyAccentPreferenceKey);
    accentColor.value =
        _colorFromSaved(savedAccent) ?? accentChoices[defaultAccentName]!;
    textScale.value = preferences.getDouble(_textScaleKey) ?? 1.12;
    highContrast.value = preferences.getBool(_highContrastKey) ?? false;
    if (saved != null) {
      await preferences.setString(_preferenceKey, saved);
    }
    if (savedAccent != null) {
      await preferences.setString(_accentPreferenceKey, savedAccent);
    }
  }

  static Color? _colorFromSaved(String? saved) {
    if (saved == null) return null;
    if (saved.startsWith(_customPrefix)) {
      final value = int.tryParse(
        saved.substring(_customPrefix.length),
        radix: 16,
      );
      return value == null ? null : readableAccent(Color(value));
    }
    return accentChoices[saved];
  }

  static Future<void> setThemeMode(ThemeMode mode) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };

    // Persist the choice and then notify the MaterialApp to rebuild.
    await preferences.setString(_preferenceKey, saved);
    themeMode.value = mode;
  }

  static Future<void> setAccent(String name) async {
    final color = accentChoices[name];
    if (color == null) return;
    // Notify first so the entire MaterialApp repaints as soon as the user
    // taps a colour. Persistence must not delay visual feedback.
    accentColor.value = color;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_accentPreferenceKey, name);
  }

  /// Saves any colour picked with the custom colour picker.
  static Future<void> setCustomAccent(Color color) async {
    final readable = readableAccent(color);
    accentColor.value = readable;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _accentPreferenceKey,
      '$_customPrefix${readable.toARGB32().toRadixString(16).padLeft(8, '0')}',
    );
  }

  /// Darkens a colour just enough that white text on it stays readable
  /// (WCAG 4.5:1), so a very light custom pick never makes buttons unreadable.
  static Color readableAccent(Color color) {
    var hsl = HSLColor.fromColor(color.withValues(alpha: 1));
    var current = hsl.toColor();
    var guard = 0;
    while (_contrastWithWhite(current) < 4.5 && guard < 60) {
      hsl = hsl.withLightness((hsl.lightness - .01).clamp(0.0, 1.0));
      current = hsl.toColor();
      guard++;
    }
    return current;
  }

  static double _contrastWithWhite(Color color) =>
      1.05 / (color.computeLuminance() + .05);

  /// Name of the selected palette colour, or 'Custom'.
  static String get accentName => accentChoices.entries
      .firstWhere(
        (entry) => entry.value.toARGB32() == accentColor.value.toARGB32(),
        orElse: () => const MapEntry('Custom', Colors.transparent),
      )
      .key;

  /// Compatibility method used by the Settings screen.
  static Future<void> setTheme(ThemeMode mode) => setThemeMode(mode);

  static Future<void> toggleTheme() async {
    // A manual toggle switches explicitly between Light and Dark.
    // Selecting "Use device setting" in Settings returns to system mode.
    await setThemeMode(
      themeMode.value == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark,
    );
  }
}
