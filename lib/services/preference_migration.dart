import 'package:shared_preferences/shared_preferences.dart';

/// Moves settings saved by earlier versions of the app (theme, colour,
/// currency, tutorial, recent searches, notifications) to Sydex keys, so
/// nobody loses their settings after updating. Runs once at startup; old
/// keys are removed after they are copied.
class PreferenceMigration {
  PreferenceMigration._();

  // Prefixes used by earlier versions, in order of preference.
  static const _earlierPrefixes = ['horizon_', 'ledgerpro_'];
  static const _prefix = 'sydex_';

  static Future<void> run() async {
    final preferences = await SharedPreferences.getInstance();
    for (final earlier in _earlierPrefixes) {
      final keys = preferences
          .getKeys()
          .where((key) => key.startsWith(earlier))
          .toList();
      for (final key in keys) {
        final newKey = '$_prefix${key.substring(earlier.length)}';
        final value = preferences.get(key);
        if (!preferences.containsKey(newKey) && value != null) {
          switch (value) {
            case final String v:
              await preferences.setString(newKey, v);
            case final bool v:
              await preferences.setBool(newKey, v);
            case final int v:
              await preferences.setInt(newKey, v);
            case final double v:
              await preferences.setDouble(newKey, v);
            case final List<String> v:
              await preferences.setStringList(newKey, v);
          }
        }
        await preferences.remove(key);
      }
    }
  }
}
