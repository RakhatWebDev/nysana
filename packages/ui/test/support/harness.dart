import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_ui/nysana_ui.dart';

/// [child] inside a themed, localised app with a Scaffold.
Widget harness(
  Widget child, {
  Brightness brightness = Brightness.light,
  Locale locale = const Locale('en'),
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: NysanaTheme.of(brightness),
  locale: locale,
  localizationsDelegates: NysanaUiLocalizations.localizationsDelegates,
  supportedLocales: NysanaUiLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

extension PumpHarness on WidgetTester {
  Future<void> pumpHarness(
    Widget child, {
    Brightness brightness = Brightness.light,
    Locale locale = const Locale('en'),
  }) => pumpWidget(harness(child, brightness: brightness, locale: locale));
}
