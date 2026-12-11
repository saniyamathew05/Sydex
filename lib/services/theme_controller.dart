import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists the selected appearance and supports following the device theme.
///
/// ThemeMode.system means Flutter follows the operating system's brightness
/// automatically. Keep this notifier as the single source of truth for the app.
class ThemeController {
  ThemeController._();

  static const String _preferenceKey = 'horizon_theme_mode';
  static const String _accentPreferenceKey = 'horizon_accent_color';
  static const String _legacyPreferenceKey = 'ledgerpro_theme_mode';
  static const String _legacyAccentPreferenceKey = 'ledgerpro_accent_color';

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
    'Slate': Color(0xFF475569),
    'Graphite': Color(0xFF3D4148),
    'Ink': Color(0xFF141414),
  };

  /// New installs start with a colour instead of black.
  static const String defaultAccent = 'Emerald';

  // Start fresh installs in Light mode. Existing explicit user choices are
  // restored below.
  static final ValueNotifier<ThemeMode> themeMode = ValueNotifier<ThemeMode>(
    ThemeMode.light,
  );
  static final ValueNotifier<Color> accentColor = ValueNotifier<Color>(
    accentChoices[defaultAccent]!,
  );

  static Future<void> loadTheme() async {
    final preferences = await SharedPreferences.getInstance();
    final saved =
        preferences.getString(_preferenceKey) ??
        preferences.getString(_legacyPreferenceKey);

    themeMode.value = switch (saved) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.light,
    };
    final savedAccent =
        preferences.getString(_accentPreferenceKey) ??
        preferences.getString(_legacyAccentPreferenceKey);
    accentColor.value =
        accentChoices[savedAccent] ?? accentChoices[defaultAccent]!;
    if (saved != null) {
      await preferences.setString(_preferenceKey, saved);
    }
    if (savedAccent != null) {
      await preferences.setString(_accentPreferenceKey, savedAccent);
    }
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
    // taps an accent. Persistence must not delay visual feedback.
    accentColor.value = color;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_accentPreferenceKey, name);
  }

  static String get accentName => accentChoices.entries
      .firstWhere(
        (entry) => entry.value.toARGB32() == accentColor.value.toARGB32(),
        orElse: () => MapEntry(defaultAccent, accentChoices[defaultAccent]!),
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
