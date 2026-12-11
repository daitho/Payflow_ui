import 'package:flutter/material.dart';

import 'app/app.dart';
import 'app/localization/locale_controller.dart';
import 'app/theme/theme_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final localeController = LocaleController();
  final themeController = ThemeController();
  await Future.wait([localeController.load(), themeController.load()]);

  runApp(PayFlowApp(
    localeController: localeController,
    themeController: themeController,
  ));
}
