import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pay_flow_ui/app/theme/theme_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Preferences extends Fake implements SharedPreferencesAsync {
  final values = <String, bool>{};

  @override
  Future<bool?> getBool(String key) async => values[key];

  @override
  Future<void> setBool(String key, bool value) async {
    values[key] = value;
  }
}

void main() {
  test('switches immediately and restores both themes on restart', () async {
    final preferences = _Preferences();
    final controller = ThemeController(preferences: preferences);
    await controller.load();
    expect(controller.mode, ThemeMode.light);

    final saved = controller.setDarkMode(true);
    expect(controller.mode, ThemeMode.dark);
    await saved;
    final restarted = ThemeController(preferences: preferences);
    await restarted.load();
    expect(restarted.mode, ThemeMode.dark);

    await Future.wait([
      restarted.setDarkMode(false),
      restarted.setDarkMode(true),
      restarted.setDarkMode(false),
    ]);
    await controller.load();
    expect(controller.mode, ThemeMode.light);
  });
}
