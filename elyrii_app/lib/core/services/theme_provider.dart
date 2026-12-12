import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Provider for managing app theme state
/// Replaces the previous ThemeSwitcher InheritedWidget for consistency with Provider pattern
class ThemeProvider extends ChangeNotifier {
  static const String _themeModeKey = 'theme_mode';

  ThemeMode _themeMode = ThemeMode.system;
  SharedPreferences? _prefs;

  ThemeMode get themeMode => _themeMode;

  /// Initialize the provider with saved preferences
  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    final savedMode = _prefs?.getString(_themeModeKey);
    if (savedMode != null) {
      _themeMode = ThemeMode.values.firstWhere(
        (mode) => mode.name == savedMode,
        orElse: () => ThemeMode.system,
      );
      notifyListeners();
    }
  }

  /// Set a specific theme mode
  void setThemeMode(ThemeMode mode, {bool persist = true}) {
    if (_themeMode != mode) {
      _themeMode = mode;
      if (persist) _saveThemeMode();
      notifyListeners();
    }
  }

  Future<void> _saveThemeMode() async {
    await _prefs?.setString(_themeModeKey, _themeMode.name);
  }
}
