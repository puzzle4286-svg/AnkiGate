import 'dart:io';

import 'package:anki_gate/app/app_settings.dart';
import 'package:anki_gate/app/theme.dart';
import 'package:anki_gate/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('version shown in Settings matches pubspec', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    expect(appVersion, line.split(':').last.trim().split('+').first);
  });

  Future<void> pump(WidgetTester tester, AppSettings s, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ListenableBuilder(
        listenable: s,
        builder: (_, _) => MaterialApp(
          theme: buildTheme(s.appearance, s.accent, style: s.style),
          home: SettingsScreen(settings: s),
        ),
      ),
    );
  }

  for (final size in const [Size(412, 915), Size(900, 408)]) {
    testWidgets('settings fit at $size in every appearance and style', (tester) async {
      final s = AppSettings.defaults();
      for (final mode in AppearanceMode.values) {
        for (final style in AppStyle.values) {
          s
            ..appearance = mode
            ..style = style;
          await pump(tester, s, size);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$mode $style');
        }
      }
    });
  }

  testWidgets('choosing Black, Neon and Indigo updates the settings', (tester) async {
    final s = AppSettings.defaults();
    await pump(tester, s, const Size(412, 915));

    await tester.tap(find.text('Black'));
    await tester.tap(find.text('Neon'));
    // Closed, Slate (last) isn't shown; opening "Accent" shows the whole palette.
    expect(find.bySemanticsLabel('Slate accent'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Accent, Blue'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Slate accent'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Indigo accent'));
    await tester.pumpAndSettle();

    expect(s.appearance, AppearanceMode.black);
    expect(s.style, AppStyle.neon);
    expect(s.accent, AccentPalette.indigo);
    expect(find.textContaining('no effect with Grayscale'), findsNothing);

    await tester.tap(find.text('Grayscale'));
    await tester.pumpAndSettle();
    expect(find.textContaining('no effect with Grayscale'), findsOneWidget);
  });

  test('black appearance uses true black surfaces', () {
    final theme = buildTheme(AppearanceMode.black, AccentPalette.teal);
    expect(theme.colorScheme.surface, Colors.black);
    expect(theme.scaffoldBackgroundColor, Colors.black);
  });

  testWidgets('closed accent row keeps the selected accent in view', (tester) async {
    final s = AppSettings.defaults()..accent = AccentPalette.slate;
    await pump(tester, s, const Size(412, 915));
    expect(find.bySemanticsLabel('Slate accent'), findsOneWidget);
    expect(find.bySemanticsLabel('Brown accent'), findsNothing);
  });

  testWidgets('progress popup switch warns it is the only sign of counting', (tester) async {
    tester.view.physicalSize = const Size(412, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    bool? changed;
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          settings: AppSettings.defaults(),
          showPopup: true,
          onShowPopupChanged: (v) => changed = v,
        ),
      ),
    );
    expect(find.textContaining('only sign that your answers are being counted'), findsOneWidget);
    await tester.tap(find.text('Progress popup'));
    await tester.pump();
    expect(changed, isFalse);
  });

  testWidgets('no popup option before the gate settings load', (tester) async {
    await pump(tester, AppSettings.defaults(), const Size(412, 915));
    expect(find.text('Progress popup'), findsNothing);
  });
}
