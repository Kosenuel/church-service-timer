import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/main.dart';
import 'package:church_service_timer/shared/device_words.dart';
import 'package:church_service_timer/shared/finish_paint.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../live/desktop_layout_test.dart' show DesktopFakePort;
import '../support/fake_port.dart';
import '../support/widget_setup.dart';
import 'programs_desktop_test.dart' show harvest;

// Dragging the segments of the Programs editor: from anywhere on a row, and
// what the row looks like while it is held under a finish.

void main() {
  setUpAll(loadAppFonts);
  setUpAll(FinishTextures.instance.loadAll);
  setUp(() => desktopWording = true);
  tearDown(() => desktopWording = false);

  /// The editor open on [harvest].
  Future<AppController> editor(
    WidgetTester t, {
    Size size = const Size(1366, 768),
    String finish = 'flat',
    bool desktop = true,
  }) async {
    setScreen(t, size);
    final port = desktop ? DesktopFakePort() : FakePort();
    final c = AppController(port);
    await c.initialize(startTicker: false);
    await c.commit((draft, at) {
      draft.appearance = draft.appearance.copyWith(finish: finish);
      draft.saveTemplate(harvest());
    });
    await t.pumpWidget(TimerApp(controller: c));
    await t.pumpAndSettle();
    if (desktop) {
      final tab = find.byKey(const ValueKey('desktop-tab-1'));
      await t.tap(tab.evaluate().isEmpty ? find.text('Programs') : tab);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('template-row:Harvest Sunday')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('edit-program')));
      await t.pumpAndSettle();
    }
    expect(find.byType(TemplateEditor), findsOneWidget);
    return c;
  }

  Finder inEditor(String text) => find.descendant(
    of: find.byType(ReorderableListView),
    matching: find.text(text),
  );

  /// Where the editor's own segment list now has [names] (read from the
  /// rows on the screen, top to bottom).
  List<String> order(WidgetTester t) {
    final names = [for (final s in harvest().segments) s.name];
    final at = {
      for (final n in names)
        if (inEditor(n).evaluate().isNotEmpty) n: t.getTopLeft(inEditor(n)).dy,
    };
    return (at.keys.toList()..sort((a, b) => at[a]!.compareTo(at[b]!)));
  }

  Future<TestGesture> hold(
    WidgetTester t,
    String name, {
    double by = 60,
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) async {
    final g = await t.startGesture(t.getCenter(inEditor(name)), kind: kind);
    await t.pump(const Duration(milliseconds: 700));
    for (var i = 0; i < 6; i++) {
      await g.moveBy(Offset(0, by / 6));
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pump(const Duration(milliseconds: 200));
    return g;
  }

  testWidgets('Cashmere, the whole window while a segment is held', (t) async {
    await editor(t, finish: 'cashmere');
    final g = await hold(t, 'Praise & Worship', by: 30);
    expect(t.takeException(), isNull);
    // The editor is all still there behind the held row.
    expect(find.byType(TemplateEditor), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../goldens/finish/segment-drag-cashmere-1366.png'),
    );
    await g.up();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('a mouse drag that starts on the name moves the segment', (
    t,
  ) async {
    await editor(t);
    final before = order(t);
    expect(before.take(3), ['Welcome', 'Praise & Worship', 'Offering']);
    final g = await hold(t, 'Welcome', by: 70);
    await g.up();
    await t.pumpAndSettle();
    expect(order(t).take(3), ['Praise & Worship', 'Welcome', 'Offering']);
    expect(t.takeException(), isNull);
  });

  testWidgets('a click on a row still opens the segment', (t) async {
    await editor(t);
    await t.tap(inEditor('Welcome'));
    await t.pumpAndSettle();
    expect(find.text('Save segment'), findsOneWidget);
    expect(order(t).first, 'Welcome');
  });

  testWidgets('the duration and remove buttons are still buttons', (t) async {
    await editor(t);
    await t.tap(find.byKey(const ValueKey('segment-duration-0')));
    await t.pumpAndSettle();
    expect(find.byType(TemplateEditor), findsOneWidget);
    expect(find.text('Save segment'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
