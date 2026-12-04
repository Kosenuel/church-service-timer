import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/library_tabs.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget_setup.dart';
import 'lyrics_page_test.dart';

// The Library's tab row (arrows, the wheel, the chosen tab whole in view)
// and the swipe across the list. See docs/LYRICS-DESIGN.md, "The Library
// tabs".

ValueKey<String> k(String key) => ValueKey(key);

const _names = [
  'Songs',
  'Bible verses',
  'Announcements',
  'Sermons',
  'Pictures',
  'All',
];

/// Connects a mouse, as a PC has: the arrows are drawn only then.
Future<void> plugMouse(WidgetTester t) async {
  final g = await t.createGesture(kind: PointerDeviceKind.mouse);
  await g.addPointer(location: const Offset(700, 380));
  addTearDown(g.removePointer);
  await t.pump();
}

/// A tab row [width] wide on its own, with the first tab chosen.
Future<ValueNotifier<int>> row(
  WidgetTester t,
  double width, {
  bool mouse = true,
}) async {
  setScreen(t, const Size(800, 400));
  if (mouse) await plugMouse(t);
  final chosen = ValueNotifier(0);
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: ValueListenableBuilder<int>(
              valueListenable: chosen,
              builder: (context, at, _) => LibraryTabRow(
                key: k('row'),
                names: _names,
                selected: at,
                onSelect: (i) => chosen.value = i,
                tabKey: (i) => k('tab-$i'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pump();
  await t.pump();
  return chosen;
}

Rect tab(WidgetTester t, int i) => t.getRect(find.byKey(k('tab-$i')));
Rect box(WidgetTester t) => t.getRect(find.byKey(k('row')));

final earlier = find.byKey(k('lyrics-tabs-earlier'));
final more = find.byKey(k('lyrics-tabs-more'));

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BibleLibrary.load();
  });

  group('the tab row', () {
    testWidgets('an arrow shows only at an end that has hidden tabs', (
      t,
    ) async {
      await row(t, 300);
      expect(earlier, findsNothing);
      expect(more, findsOneWidget);
      await t.tap(more);
      await settle(t);
      expect(earlier, findsOneWidget);
      // Keep going to the end: now only the way back shows.
      for (var i = 0; i < 4; i++) {
        if (more.evaluate().isEmpty) break;
        await t.tap(more);
        await settle(t);
      }
      expect(more, findsNothing);
      expect(earlier, findsOneWidget);
      await t.tap(earlier);
      await settle(t);
      expect(more, findsOneWidget);
    });

    testWidgets('no arrows without a mouse: a phone swipes instead', (t) async {
      final chosen = await row(t, 300, mouse: false);
      expect(earlier, findsNothing);
      expect(more, findsNothing);
      // The chosen tab is still brought whole into view.
      chosen.value = 5;
      await settle(t);
      expect(tab(t, 5).right, lessThanOrEqualTo(box(t).right + .5));
    });

    testWidgets('no arrows when every tab fits', (t) async {
      await row(t, 800);
      expect(earlier, findsNothing);
      expect(more, findsNothing);
    });

    testWidgets('a chosen tab out of view is scrolled whole into view, '
        'clear of the arrow', (t) async {
      final chosen = await row(t, 300);
      for (final i in [5, 2, 4, 0, 3, 1]) {
        chosen.value = i;
        await settle(t);
        final r = tab(t, i), b = box(t);
        expect(r.left, greaterThanOrEqualTo(b.left - .5), reason: 'tab $i');
        expect(r.right, lessThanOrEqualTo(b.right + .5), reason: 'tab $i');
        final arrow = i < _names.length - 1 && i > 0 ? 36 : 0;
        if (i > 0 && i < _names.length - 1) {
          expect(r.left, greaterThanOrEqualTo(b.left + arrow - 1));
          expect(r.right, lessThanOrEqualTo(b.right - arrow + 1));
        }
      }
    });

    testWidgets('the mouse wheel over the row scrolls it sideways', (t) async {
      await row(t, 300);
      final before = tab(t, 0).left;
      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      await t.sendEventToBinding(mouse.hover(box(t).center));
      await t.sendEventToBinding(mouse.scroll(const Offset(0, 120)));
      await t.pump();
      expect(tab(t, 0).left, lessThan(before - 50));
      expect(earlier, findsOneWidget);
      await t.sendEventToBinding(mouse.scroll(const Offset(0, -400)));
      await t.pump();
      expect(tab(t, 0).left, moreOrLessEquals(before));
    });

    testWidgets('a tab is a button that says if it is chosen', (t) async {
      await row(t, 300);
      final handle = t.ensureSemantics();
      expect(
        t.getSemantics(find.byKey(k('tab-0'))),
        matchesSemantics(
          label: 'Songs',
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
          hasTapAction: true,
          hasFocusAction: true,
          isFocusable: true,
        ),
      );
      expect(
        t.getSemantics(find.byKey(k('tab-1'))),
        matchesSemantics(
          label: 'Bible verses',
          isButton: true,
          hasSelectedState: true,
          hasTapAction: true,
          hasFocusAction: true,
          isFocusable: true,
        ),
      );
      handle.dispose();
    });
  });

  group('the Library on the Slides page', () {
    Future<void> swipe(
      WidgetTester t,
      double by, {
      PointerDeviceKind kind = PointerDeviceKind.touch,
      String from = 'lyrics-item-holy',
    }) async {
      await t.dragFrom(
        t.getCenter(find.byKey(k(from))),
        Offset(by, 0),
        kind: kind,
      );
      await settle(t);
    }

    testWidgets('a swipe along the list changes the tab, only with a finger', (
      t,
    ) async {
      final c = await openLyrics(t, running: false);
      await tapTab(t, 'song');
      expect(c.state.slidesTab, 'song');
      // The mouse does not slide the list.
      await swipe(t, -220, kind: PointerDeviceKind.mouse);
      expect(c.state.slidesTab, 'song');
      // A finger moving left shows the next tab; right, the one before.
      await swipe(t, -220);
      expect(c.state.slidesTab, 'scripture');
      expect(find.byKey(k('lyrics-item-holy')), findsNothing);
      await swipe(t, 220, from: 'lyrics-library-empty');
      expect(c.state.slidesTab, 'song');
      expect(find.byKey(k('lyrics-item-holy')), findsOneWidget);
      // The ends hold: nothing before Songs.
      await swipe(t, 220);
      expect(c.state.slidesTab, 'song');
      expect(find.byKey(k('lyrics-item-holy')), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('a short sideways drag springs back', (t) async {
      final c = await openLyrics(t, running: false);
      await tapTab(t, 'song');
      await swipe(t, -30);
      expect(c.state.slidesTab, 'song');
      expect(find.byKey(k('lyrics-item-holy')), findsOneWidget);
      // The rows are back where they were.
      expect(t.getRect(find.byKey(k('lyrics-item-holy'))).left, lessThan(120));
    });

    testWidgets('the rows follow the finger', (t) async {
      await openLyrics(t, running: false);
      await tapTab(t, 'song');
      final at = t.getCenter(find.byKey(k('lyrics-item-holy')));
      final left = t.getRect(find.byKey(k('lyrics-item-holy'))).left;
      final tabsLeft = t.getRect(find.byKey(k('lyrics-tabs'))).left;
      final g = await t.startGesture(at, kind: PointerDeviceKind.touch);
      await g.moveBy(const Offset(-40, 0));
      await g.moveBy(const Offset(-60, 0));
      await t.pump();
      expect(
        t.getRect(find.byKey(k('lyrics-item-holy'))).left,
        lessThan(left - 50),
      );
      // The tabs and the tools do not move with them.
      expect(
        t.getRect(find.byKey(k('lyrics-tabs'))).left,
        moreOrLessEquals(tabsLeft),
      );
      await g.up();
      await settle(t);
    });

    testWidgets('scrolling up and down, tapping a row and starting on the '
        'tabs do not change the tab', (t) async {
      final c = await openLyrics(t, running: false);
      await tapTab(t, 'song');
      await t.dragFrom(
        t.getCenter(find.byKey(k('lyrics-item-holy'))),
        const Offset(10, -120),
        kind: PointerDeviceKind.touch,
      );
      await settle(t);
      expect(c.state.slidesTab, 'song');
      await t.tap(find.byKey(k('lyrics-item-holy')));
      await settle(t);
      expect(c.lyrics.selectedId, 'holy');
      expect(c.state.slidesTab, 'song');
      // A drag that starts on the tab row moves the row, not the list.
      await t.dragFrom(
        t.getCenter(find.byKey(k('lyrics-tabs'))),
        const Offset(-200, 0),
        kind: PointerDeviceKind.touch,
      );
      await settle(t);
      expect(c.state.slidesTab, 'song');
    });

    testWidgets('select mode keeps ticking, and swiping still works', (
      t,
    ) async {
      final c = await openLyrics(t, running: false);
      await tapTab(t, 'song');
      await t.longPress(find.byKey(k('lyrics-item-holy')));
      await settle(t);
      await t.tap(find.byKey(k('lyrics-item-amazing')));
      await settle(t);
      expect(c.lyrics.selectedId, isNot('amazing'));
      await swipe(t, -220);
      expect(c.state.slidesTab, 'scripture');
    });

    testWidgets('with Reduced motion the tab changes at once', (t) async {
      final c = await openLyrics(t, running: false);
      await c.commit(
        (draft, _) =>
            draft.appearance = draft.appearance.copyWith(reducedMotion: true),
      );
      await settle(t);
      await tapTab(t, 'song');
      await t.dragFrom(
        t.getCenter(find.byKey(k('lyrics-item-holy'))),
        const Offset(-220, 0),
        kind: PointerDeviceKind.touch,
      );
      await t.pump();
      expect(c.state.slidesTab, 'scripture');
    });

    testWidgets('a swipe is left alone while searching', (t) async {
      final c = await openLyrics(t, running: false);
      await tapTab(t, 'song');
      await t.enterText(find.byKey(k('lyrics-search')), 'grace');
      await settle(t);
      await t.dragFrom(
        t.getCenter(find.byKey(k('search-library-amazing'))),
        const Offset(-220, 0),
        kind: PointerDeviceKind.touch,
      );
      await settle(t);
      expect(c.state.slidesTab, 'song');
    });

    testWidgets('Ctrl+Tab and Ctrl+Shift+Tab move between tabs, round the '
        'ends', (t) async {
      final c = await openLyrics(t, running: false);
      await tapTab(t, 'song');
      Future<void> press({bool shift = false}) async {
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await settle(t);
      }

      await press();
      expect(c.state.slidesTab, 'scripture');
      await press(shift: true);
      expect(c.state.slidesTab, 'song');
      await press(shift: true);
      expect(c.state.slidesTab, 'all');
      await press();
      expect(c.state.slidesTab, 'song');
    });

    testWidgets('on a phone the sheet swipes too, and its tab stays whole', (
      t,
    ) async {
      final c = await openLyrics(
        t,
        size: const Size(360, 780),
        desktop: false,
        running: false,
      );
      await t.scrollUntilVisible(
        find.byKey(k('lyrics-picker')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(k('lyrics-column-narrow')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      // Whole, not just in sight: the plan's button above it moves it down.
      await t.ensureVisible(find.byKey(k('lyrics-picker')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(k('lyrics-picker')));
      await settle(t);
      await tapTab(t, 'song');
      await swipe(t, -200);
      expect(c.state.slidesTab, 'scripture');
      final tabs = t.getRect(find.byKey(k('lyrics-tabs')));
      final chosen = t.getRect(find.byKey(k('lyrics-tab-scripture')));
      expect(chosen.left, greaterThanOrEqualTo(tabs.left - .5));
      expect(chosen.right, lessThanOrEqualTo(tabs.right + .5));
    });
  });

  group('goldens', () {
    testWidgets('the Library column at 1366: the arrow at each end', (t) async {
      await openLyrics(t, running: false, crop: const Size(440, 400));
      await plugMouse(t);
      for (final (tab, name) in [
        ('song', 'start'),
        ('announcement', 'middle'),
        ('all', 'end'),
      ]) {
        await tapTab(t, tab);
        await settle(t);
        expect(more.evaluate().isNotEmpty, tab != 'all', reason: tab);
        expect(earlier.evaluate().isNotEmpty, tab != 'song', reason: tab);
        await expectLater(
          find.byKey(k('crop')),
          matchesGoldenFile('../goldens/library-tabs-$name-1366.png'),
        );
      }
    });

    testWidgets('the tab row in each finish', (t) async {
      await plugMouse(t);
      for (final finish in ['cashmere', 'glass', 'plastic', 'walnut']) {
        await openLyrics(
          t,
          running: false,
          finish: finish,
          crop: const Size(480, 330),
        );
        await settle(t);
        await expectLater(
          find.byKey(k('crop')),
          matchesGoldenFile('../goldens/finish/library-tabs-$finish.png'),
        );
        await t.pumpWidget(const SizedBox());
      }
    });
  });
}
