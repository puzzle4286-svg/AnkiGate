import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme.dart';

/// How the app looks: appearance, accent and style. Stored on this device by
/// name, so values can be added to the enums without breaking saved choices.
///
/// Loaded before the first frame (see main), so the app never flashes the
/// default theme.
class AppSettings extends ChangeNotifier {
  AppSettings._(this._prefs)
    : _appearance = _read(_prefs, _appearanceKey, AppearanceMode.values, AppearanceMode.dark),
      _accent = _read(_prefs, _accentKey, AccentPalette.values, AccentPalette.teal),
      _style = _read(_prefs, _styleKey, AppStyle.values, AppStyle.flat);

  static Future<AppSettings> load() async => AppSettings._(await SharedPreferences.getInstance());

  /// Defaults only, nothing stored. For tests.
  @visibleForTesting
  AppSettings.defaults()
    : _prefs = null,
      _appearance = AppearanceMode.dark,
      _accent = AccentPalette.teal,
      _style = AppStyle.flat;

  final SharedPreferences? _prefs;

  static const _appearanceKey = 'theme.appearance';
  static const _accentKey = 'theme.accent';
  static const _styleKey = 'theme.style';

  AppearanceMode _appearance;
  AccentPalette _accent;
  AppStyle _style;

  AppearanceMode get appearance => _appearance;
  AccentPalette get accent => _accent;
  AppStyle get style => _style;

  set appearance(AppearanceMode v) => _set(() => _appearance = v, _appearanceKey, v.name);
  set accent(AccentPalette v) => _set(() => _accent = v, _accentKey, v.name);
  set style(AppStyle v) => _set(() => _style = v, _styleKey, v.name);

  void _set(VoidCallback change, String key, String name) {
    change();
    notifyListeners();
    _prefs?.setString(key, name);
  }

  static T _read<T extends Enum>(SharedPreferences? p, String key, List<T> values, T fallback) {
    final name = p?.getString(key);
    return values.where((v) => v.name == name).firstOrNull ?? fallback;
  }
}
