import 'package:flutter/material.dart';

/// App-wide preferences: language (FR/EN) and theme mode.
class SettingsViewModel extends ChangeNotifier {
  SettingsViewModel({
    this._locale = const Locale('fr'),
    this._themeMode = ThemeMode.light,
  });

  static const supportedLocales = [Locale('fr'), Locale('en')];

  Locale _locale;
  Locale get locale => _locale;

  ThemeMode _themeMode;
  ThemeMode get themeMode => _themeMode;

  void setLocale(Locale locale) {
    if (locale == _locale) return;
    _locale = locale;
    notifyListeners();
  }

  void toggleLocale() => setLocale(
        _locale.languageCode == 'fr' ? const Locale('en') : const Locale('fr'),
      );

  void setThemeMode(ThemeMode mode) {
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
  }
}
