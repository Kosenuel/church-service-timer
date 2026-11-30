import 'dart:convert';
import 'dart:io';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/scripture_search.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:church_service_timer/shared/finish_paint.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget_setup.dart';
import 'lyrics_page_test.dart' show openLyrics, settle;
import 'todays_plan_test.dart' show k, planTitles, reveal;

// Dragging the rows of Today's plan: from anywhere on a row, and what the
// row looks like while it is held, on every finish. A held row once turned
// the whole window blank under a finish (the dragged copy was wrapped in a
// popup frame); each finish is drawn here mid-drag.

late BibleSearchIndex index;

Future<AppController> open(
  WidgetTester t, {
  String finish = 'flat',
  Size size = const Size(1366, 768),
  bool desktop = true,
  Size? crop,
}) async {
  ScriptureIndex.useForTest(index);
  TodaysPlan.bibleLoader = (_) async => index.bible;
  final c = await openLyrics(
    t,
    size: size,
    desktop: desktop,
    running: false,
    finish: finish,
    crop: crop,
  );
  final plan = TodaysPlan.of(c);
  plan
    ..addLibrary(c.lyrics.library.byId('holy')!)
    ..addLibrary(c.lyrics.library.byId('amazing')!)
    ..addReady(index.bible.read('Psalm 23:1-3'));
  await settle(t);
  return c;
}

/// The words of row [n] of the plan (its title).
Finder title(String text) =>
    find.descendant(of: find.byKey(k('plan-list')), matching: find.text(text));

/// Holds row 2 part of the way down, with the mouse on its title, and leaves
/// it held.
Future<TestGesture> hold(WidgetTester t, {double by = 50}) async {
  final g = await t.startGesture(
    t.getCenter(title('Amazing Grace')),
    kind: PointerDeviceKind.mouse,
  );
  await t.pump(const Duration(milliseconds: 100));
  await g.moveBy(Offset(0, by * .4));
  await t.pump(const Duration(milliseconds: 100));
  await g.moveBy(Offset(0, by * .6));
  await t.pump(const Duration(milliseconds: 200));
  return g;
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await FinishTextures.instance.loadAll();
    final text = utf8.decode(
      gzip.decode(File('assets/bible/kjv.txt.gz').readAsBytesSync()),
    );
    index = BibleSearchIndex.build(Bible.parse(text));
  });

  group('the row while it is held', () {
    // Cashmere's whole window, then a corner (the Library and the plan) for
    // the others: texture does not compress.
    testWidgets('Cashmere, the whole window at 1366 x 768', (t) async {
      await open(t, finish: 'cashmere');
      final g = await hold(t);
      expect(t.takeException(), isNull);
      // Nothing behind the row went away: the page is all still there.
      expect(find.byKey(k('lyrics-search')), findsOneWidget);
      expect(find.byKey(k('plan-list')), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/finish/plan-drag-cashmere-1366.png'),
      );
      await g.up();
      await settle(t);
      expect(t.takeException(), isNull);
    });

    for (final finish in ['plastic', 'glass', 'walnut', 'flat']) {
      testWidgets('$finish, the Library and the plan', (t) async {
        await open(t, finish: finish, crop: const Size(900, 600));
        final g = await hold(t);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byKey(k('crop')),
          matchesGoldenFile('../goldens/finish/plan-drag-$finish.png'),
        );
        await g.up();
        await settle(t);
        expect(t.takeException(), isNull);
      });
    }
  });

  group('drag from anywhere on the row', () {
    testWidgets('a mouse drag that starts on the title moves the row', (
      t,
    ) async {
      final c = await open(t);
      final g = await hold(t, by: 90);
      await g.up();
      // ignore: avoid_print
      print('DBG1 ${t.getRect(find.byKey(k('plan-3')))}');
      await settle(t);
      // ignore: avoid_print
      print('DBG2 ${planTitles(c)} ${t.takeException()}');
      expect(planTitles(c), [
        'Holy, Holy, Holy',
        'Psalm 23:1-3',
        'Amazing Grace',
      ]);
      expect(t.takeException(), isNull);
    });

    testWidgets('a click on the title moves nothing', (t) async {
      final c = await open(t);
      await t.tap(title('Amazing Grace'));
      await settle(t);
      expect(planTitles(c), [
        'Holy, Holy, Holy',
        'Amazing Grace',
        'Psalm 23:1-3',
      ]);
    });

    testWidgets('the buttons on a row are still buttons', (t) async {
      final c = await open(t);
      final plan = TodaysPlan.of(c);
      final second = plan.items[1];
      await t.tap(find.byKey(k('plan-send-${second.number}')));
      await settle(t);
      expect(plan.isOnScreens(second), isTrue);
      // Pressing a button and pulling away does not carry the row with it.
      final g = await t.startGesture(
        t.getCenter(find.byKey(k('plan-down-${second.number}'))),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(0, 90));
      await g.up();
      await settle(t);
      expect(planTitles(c), [
        'Holy, Holy, Holy',
        'Amazing Grace',
        'Psalm 23:1-3',
      ]);
    });

    testWidgets('on a phone a press and hold, then a drag, moves a row', (
      t,
    ) async {
      final c = await open(t, size: const Size(360, 780), desktop: false);
      await reveal(t, title('Amazing Grace'));
      final g = await t.startGesture(t.getCenter(title('Amazing Grace')));
      await t.pump(const Duration(milliseconds: 700));
      // In small steps, as a finger moves: Flutter only swaps a row with a
      // taller one when the held row passes through the right place.
      for (var i = 0; i < 40; i++) {
        await g.moveBy(const Offset(0, 5));
        await t.pump(const Duration(milliseconds: 20));
      }
      await t.pump(const Duration(milliseconds: 200));
      await g.up();
      await settle(t);
      expect(planTitles(c), [
        'Holy, Holy, Holy',
        'Psalm 23:1-3',
        'Amazing Grace',
      ]);
      expect(t.takeException(), isNull);
    });

    testWidgets('on a phone a quick swipe scrolls and moves nothing', (
      t,
    ) async {
      final c = await open(t, size: const Size(360, 780), desktop: false);
      await reveal(t, title('Amazing Grace'));
      final list = find.byKey(k('lyrics-column-narrow'));
      final scroll = t.state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)).first,
      );
      final before = scroll.position.pixels;
      await t.timedDrag(
        title('Amazing Grace'),
        const Offset(0, -60),
        const Duration(milliseconds: 150),
      );
      await settle(t);
      expect(scroll.position.pixels, isNot(before));
      expect(planTitles(c), [
        'Holy, Holy, Holy',
        'Amazing Grace',
        'Psalm 23:1-3',
      ]);
    });
  });
}
