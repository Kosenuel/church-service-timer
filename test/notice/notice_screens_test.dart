import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/main.dart';
import 'package:church_service_timer/screens/screens_panel.dart';
import 'package:church_service_timer/shared/device_words.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens/screens_panel_test.dart' show PcPort, service;
import '../support/widget_setup.dart';

/// The Shows notices switch on each group's card on the Screens page.
void main() {
  setUpAll(loadAppFonts);
  tearDown(() => desktopWording = false);

  Future<AppController> open(WidgetTester t, Size size) async {
    setScreen(t, size);
    desktopWording = true;
    late AppController c;
    await t.runAsync(() async => c = await service(PcPort()));
    await t.pumpWidget(TimerApp(controller: c));
    await t.pumpAndSettle();
    t.takeException();
    final button = find.byKey(const ValueKey('live-screens-button'));
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pumpAndSettle();
    expect(find.byType(ScreensPage), findsOneWidget);
    return c;
  }

  testWidgets('every card has Shows notices under Shows cues, on to begin '
      'with, and one tap turns it off and on', (t) async {
    final c = await open(t, const Size(1920, 1700));
    for (final g in c.screens.setup.groups) {
      final cues = find.byKey(ValueKey('group-${g.id}-cues'));
      final notices = find.byKey(ValueKey('group-${g.id}-notices'));
      expect(notices, findsOneWidget, reason: g.name);
      expect(t.widget<SwitchListTile>(notices).value, isTrue, reason: g.name);
      expect(
        t.getRect(notices).top,
        greaterThan(t.getRect(cues).bottom - 1),
        reason: 'under Shows cues',
      );
    }
    expect(find.text('Shows notices'), findsWidgets);
    final notices = find.byKey(const ValueKey('group-room-notices'));
    await t.ensureVisible(notices);
    await t.runAsync(() async {
      await t.tap(notices);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pumpAndSettle();
    expect(c.screens.setup.byId('room')!.notices, isFalse);
    expect(c.screens.setup.byId('room')!.cues, isFalse, reason: 'separate');
    expect(find.byType(AlertDialog), findsNothing);
    expect(t.takeException(), isNull);
    await expectLater(
      find.byType(Home),
      matchesGoldenFile('../goldens/notice-screens-1920-room-off.png'),
    );
    await t.runAsync(() async {
      await t.tap(notices);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pumpAndSettle();
    expect(c.screens.setup.byId('room')!.notices, isTrue);
  });

  testWidgets('a scene applied leaves the switches as they are', (t) async {
    final c = await open(t, const Size(1366, 768));
    await t.runAsync(() async {
      await c.screens.setNotices('stage', false);
      final id = (await c.screens.saveScene('Test'))!;
      await c.screens.setShow('room', 'timer');
      await c.screens.setNotices('stage', true);
      await c.screens.applyScene(id);
    });
    expect(c.screens.setup.byId('stage')!.notices, isTrue);
    expect(c.screens.setup.byId('room')!.show, isNot('timer'));
  });
}
