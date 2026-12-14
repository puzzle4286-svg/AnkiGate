import 'package:anki_gate/gate_model.dart';
import 'package:anki_gate/popup_position_screen.dart';
import 'package:anki_gate/settings_screen.dart';
import 'package:anki_gate/app/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('dragging the popup reports its new place, kept on screen', (tester) async {
    final changes = <Offset>[];
    await tester.pumpWidget(
      MaterialApp(
        home: PopupPositionScreen(
          initial: const Offset(defaultPopupX, defaultPopupY),
          onChanged: changes.add,
        ),
      ),
    );
    final popup = find.byKey(const ValueKey('popup-preview'));
    await tester.drag(popup, const Offset(0, 300));
    await tester.pump();
    expect(changes, hasLength(1));
    expect(changes.last.dy, greaterThan(defaultPopupY));

    // Far past the bottom edge: the popup stops at the edge, not off screen.
    await tester.drag(popup, const Offset(0, 5000));
    await tester.pump();
    expect(changes.last.dy, lessThan(1));
    final frame = tester.getRect(find.byType(AspectRatio));
    expect(tester.getRect(popup).bottom, lessThanOrEqualTo(frame.bottom));

    await tester.tap(find.text('Center horizontally'));
    await tester.pump();
    expect(changes.last.dx, 0.5);
    await tester.tap(find.text('Center vertically'));
    await tester.pump();
    expect(changes.last, const Offset(0.5, 0.5));
    final centre = tester.getCenter(popup);
    expect(centre.dx, closeTo(frame.center.dx, 0.5));
    expect(centre.dy, closeTo(frame.center.dy, 0.5));

    await tester.tap(find.text('Reset'));
    await tester.pump();
    expect(changes.last, const Offset(defaultPopupX, defaultPopupY));
  });

  test('popup position survives JSON and stays within the screen', () {
    final s = GateSettings.fromJson({'popupX': 0.2, 'popupY': 0.9});
    final back = GateSettings.fromJson(s.toJson());
    expect((back.popupX, back.popupY), (0.2, 0.9));
    final odd = GateSettings.fromJson({'popupX': 3, 'popupY': -1});
    expect((odd.popupX, odd.popupY), (1.0, 0.0));
    final old = GateSettings.fromJson(const {});
    expect((old.popupX, old.popupY), (defaultPopupX, defaultPopupY));
  });

  testWidgets('settings open the popup position screen', (tester) async {
    tester.view.physicalSize = const Size(412, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          settings: AppSettings.defaults(),
          showPopup: true,
          popupPosition: const Offset(0.5, 0.12),
        ),
      ),
    );
    await tester.tap(find.text('Popup position'));
    await tester.pumpAndSettle();
    expect(find.byType(PopupPositionScreen), findsOneWidget);
  });
}
