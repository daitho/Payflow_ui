import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeController extends ChangeNotifier {
  static const _preferenceKey = 'payflow.darkMode';
  final SharedPreferencesAsync _preferences;
  ThemeMode _mode = ThemeMode.light;
  Future<void> _pendingWrite = Future<void>.value();

  ThemeController({SharedPreferencesAsync? preferences})
      : _preferences = preferences ?? SharedPreferencesAsync();

  ThemeMode get mode => _mode;

  Future<void> load() async {
    try {
      final dark = await _preferences.getBool(_preferenceKey);
      _mode = dark == true ? ThemeMode.dark : ThemeMode.light;
    } catch (_) {
      _mode = ThemeMode.light;
    }
  }

  Future<void> setDarkMode(bool dark) {
    final next = dark ? ThemeMode.dark : ThemeMode.light;
    if (next == _mode) return _pendingWrite;
    _mode = next;
    notifyListeners();
    _pendingWrite = _pendingWrite.then((_) async {
      try {
        await _preferences.setBool(_preferenceKey, dark);
      } catch (_) {
        // Keep the selected theme for this session if storage is unavailable.
      }
    });
    return _pendingWrite;
  }
}
