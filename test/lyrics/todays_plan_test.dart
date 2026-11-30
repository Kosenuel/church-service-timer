import 'dart:convert';
import 'dart:io';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/live/command_palette.dart';
import 'package:church_service_timer/lyrics/plan_paste.dart';
import 'package:church_service_timer/lyrics/scripture_memory.dart';
import 'package:church_service_timer/lyrics/scripture_search.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/widget_setup.dart';
import 'lyrics_page_test.dart' show openLyrics, settle, home;

// Today's plan on the Slides page: what is in it, how it is ordered, how it
// is stepped through, the preacher's references, and how it is kept for one
// service. See docs/LYRICS-DESIGN.md, "Today's plan".

late BibleSearchIndex index;

ValueKey<String> k(String key) => ValueKey(key);

Future<AppController> open(
  WidgetTester t, {
  Size size = const Size(1366, 768),
  bool desktop = true,
  double textScale = 1,
  bool enterSends = false,
  bool running = false,
}) async {
  ScriptureIndex.useForTest(index);
  TodaysPlan.bibleLoader = (_) async => index.bible;
  final c = await openLyrics(
    t,
    size: size,
    desktop: desktop,
    running: running,
    textScale: textScale,
  );
  if (c.state.bibleEnterSends != enterSends) {
    c.state.bibleEnterSends = enterSends;
    c.notifyChanged();
    await settle(t);
  }
  return c;
}

/// A short announcement for the Library.
LyricItem notice() => LyricItem(
  id: 'notice',
  kind: 'announcement',
  title: 'Youth camp sign-up',
  words: 'Names at the back table after the service.',
  detail: 'Saturday 5 December',
);

Future<void> type(WidgetTester t, String text) async {
  await t.enterText(find.byKey(k('lyrics-search')), text);
  await settle(t);
}

Future<void> ctrlEnter(WidgetTester t) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyEvent(LogicalKeyboardKey.enter);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await settle(t);
}

/// The titles of the plan's rows, top to bottom.
List<String> planTitles(AppController c) {
  final plan = TodaysPlan.of(c);
  return [for (final e in plan.items) plan.titleOf(e)];
}

/// On a phone, scrolls the page until [f] is fully in view, clear of the bar.
Future<void> reveal(WidgetTester t, Finder f) async {
  final list = find.byKey(k('lyrics-column-narrow'));
  await t.scrollUntilVisible(
    f,
    100,
    scrollable: find
        .descendant(of: list, matching: find.byType(Scrollable))
        .first,
  );
  final view = t.getRect(list);
  for (var i = 0; i < 12; i++) {
    final r = t.getRect(f);
    if (r.top >= view.top + 8 && r.bottom <= view.bottom - 8) return;
    await t.drag(list, Offset(0, r.bottom > view.bottom ? -80 : 80));
    await t.pump();
  }
}

/// On a phone, scrolls the page so [f] is at the top of the list, just under
/// the header, for a picture of what is below it.
Future<void> revealAtTop(WidgetTester t, Finder f) async {
  final list = find.byKey(k('lyrics-column-narrow'));
  await t.scrollUntilVisible(
    f,
    100,
    scrollable: find
        .descendant(of: list, matching: find.byType(Scrollable))
        .first,
  );
  await t.ensureVisible(f);
  await t.drag(list, const Offset(0, 130));
  await settle(t);
}

/// Presses Tab until the keyboard is on the button with [key].
Future<void> tabTo(WidgetTester t, String key) async {
  for (var i = 0; i < 120; i++) {
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus != null &&
        (focus.findAncestorWidgetOfExactType<IconButton>()?.key == k(key) ||
            focus.widget.key == k(key))) {
      return;
    }
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
  }
  fail('Tab never reached $key');
}

/// A plan of a song, a passage and an announcement, as a service has.
Future<void> threeThings(WidgetTester t, AppController c) async {
  await c.lyrics.save(notice());
  await t.tap(find.byKey(k('lyrics-item-plan-amazing')));
  await settle(t);
  TodaysPlan.of(c).addReady(index.bible.read('Psalm 23:1-3'));
  // The Library builds its rows as they come into view.
  final library = t.state<ScrollableState>(
    find
        .descendant(
          of: find.byKey(k('lyrics-column-stored')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  library.position.jumpTo(library.position.maxScrollExtent);
  await settle(t);
  await t.tap(find.byKey(k('lyrics-item-plan-notice')));
  await settle(t);
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    final text = utf8.decode(
      gzip.decode(File('assets/bible/kjv.txt.gz').readAsBytesSync()),
    );
    index = BibleSearchIndex.build(Bible.parse(text));
  });

  group('what is kept', () {
    test('a plan is read back as it was saved', () {
      final plan = TodaysPlanData(
        day: '2026-11-29',
        counter: 7,
        entries: [
          const PlanEntry(number: 2, itemId: 'amazing', shown: true),
          PlanEntry(
            number: 5,
            book: 'Psalms',
            reference: 'Psalm 23:1-2',
            version: 'KJV',
            verses: const [
              LyricVerse(23, 1, 'The LORD'),
              LyricVerse(23, 2, 'He'),
            ],
            revision: 1,
            source: 'listening',
            heardAs: 'the lord is my shepherd',
            saved: true,
          ),
        ],
      );
      final back = TodaysPlanData.tryRead(
        jsonDecode(jsonEncode(plan.toJson())),
      )!;
      expect(back.day, '2026-11-29');
      expect(back.counter, 7);
      expect(back.entries.map((e) => e.number), [2, 5]);
      expect(back.entries[0].itemId, 'amazing');
      expect(back.entries[0].shown, isTrue);
      final p = back.entries[1];
      expect(p.reference, 'Psalm 23:1-2');
      expect(p.verses.map((v) => v.verse), [1, 2]);
      expect(p.revision, 1);
      expect(p.source, 'listening');
      expect(p.heardAs, 'the lord is my shepherd');
      expect(p.saved, isTrue);
      expect(p.shown, isFalse);
    });

    test('anything that is not a plan reads as no plan, never an error', () {
      for (final odd in <Object?>[
        null,
        3,
        'plan',
        {},
        {'day': 'Sunday', 'entries': []},
        {'day': '2026-11-29', 'entries': 'x'},
        {'day': '2026-11-29', 'entries': []},
        {
          'day': '2026-11-29',
          'entries': [
            3,
            null,
            {'n': 'x'},
            {'n': 1},
          ],
        },
      ]) {
        expect(TodaysPlanData.tryRead(odd), isNull, reason: '$odd');
      }
      // One bad entry among good ones is dropped, the rest kept.
      final some = TodaysPlanData.tryRead({
        'day': '2026-11-29',
        'entries': [
          {'n': 1, 'id': 'amazing'},
          {'n': 2, 'book': 'Psalms', 'ref': 'Psalm 23', 'ver': 'KJV'},
          {'n': 3, 'id': 'holy'},
        ],
      })!;
      expect(some.entries.map((e) => e.number), [1, 3]);
      expect(some.counter, 3);
    });

    test('it is on this device only: saved, and never in a backup', () {
      final s = AppState.fresh(const Stamp(0, 0, 'x'));
      expect(s.toJson().containsKey('todaysPlan'), isFalse);
      s.todaysPlan = const TodaysPlanData(
        day: '2026-11-29',
        counter: 1,
        entries: [PlanEntry(number: 1, itemId: 'amazing')],
      );
      expect(s.toJson()['todaysPlan'], isA<Map>());
      expect(AppState.fromJson(s.toJson()).todaysPlan!.entries, hasLength(1));
      final backup = exportBackup(s, const Stamp(0, 0, 'x'));
      expect(backup, isNot(contains('todaysPlan')));
      // Saved data from before the plan has none.
      expect(
        AppState.fromJson(s.toJson()..remove('todaysPlan')).todaysPlan,
        isNull,
      );
    });

    test('it offers to be cleared only once a later day’s service runs', () {
      final plan = const TodaysPlanData(
        day: '2026-11-22',
        counter: 1,
        entries: [PlanEntry(number: 1, itemId: 'amazing')],
      );
      Session service(String day, {bool quick = false, bool active = true}) {
        final at = DateTime.parse('${day}T09:30:00').millisecondsSinceEpoch;
        final s = Session(id: 's', anchor: Stamp(0, at, 'x'));
        s.phase = active ? 'active' : 'idle';
        s.quickTimer = quick;
        s.run = RunMetrics.fresh(Stamp(0, at, 'x'), 1);
        return s;
      }

      expect(planIsFromEarlier(plan, service('2026-11-29')), isTrue);
      expect(planIsFromEarlier(plan, service('2026-11-22')), isFalse);
      // A plan made the evening before is safe until a service starts.
      expect(
        planIsFromEarlier(plan, service('2026-11-29', active: false)),
        isFalse,
      );
      expect(
        planIsFromEarlier(plan, service('2026-11-29', quick: true)),
        isFalse,
      );
      expect(planIsFromEarlier(null, service('2026-11-29')), isFalse);
      expect(planDayName('2026-11-29'), 'Sunday 29 Nov');
    });
  });

  group('adding', () {
    testWidgets('a Library row adds a song, once, on the end', (t) async {
      final c = await open(t);
      expect(find.byKey(k('plan-empty')), findsOneWidget);
      await t.tap(find.byKey(k('lyrics-item-plan-amazing')));
      await settle(t);
      await t.tap(find.byKey(k('lyrics-item-plan-holy')));
      await settle(t);
      expect(planTitles(c), ['Amazing Grace', 'Holy, Holy, Holy']);
      expect(find.byKey(k('plan-empty')), findsNothing);
      expect(find.text('TODAY’S PLAN · 2'), findsOneWidget);
      // Once the song is in the plan its button says so and does nothing.
      expect(find.byTooltip('In today’s plan'), findsNWidgets(2));
      expect(
        t
            .widget<IconButton>(find.byKey(k('lyrics-item-plan-amazing')))
            .onPressed,
        isNull,
      );
      expect(t.takeException(), isNull);
    });

    testWidgets(
      'the search puts a passage on the end, and a number follows on',
      (t) async {
        final c = await open(t);
        await t.tap(find.byKey(k('lyrics-item-plan-amazing')));
        await settle(t);
        await type(t, 'john 3 16');
        await ctrlEnter(t);
        // Ctrl+Enter with the setting off sends it too, and it is in the plan.
        expect(planTitles(c), ['Amazing Grace', 'John 3:16']);
        expect(c.lyrics.slide!.reference, 'John 3:16 · KJV');
        await type(t, 'psalm 23:1-3');
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(t);
        expect(planTitles(c), ['Amazing Grace', 'John 3:16', 'Psalm 23:1-3']);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'with Enter sends on, Enter shows it and keeps it under Recent, not in the plan',
      (t) async {
        final c = await open(t, enterSends: true);
        await type(t, 'john 3 16');
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(t);
        expect(c.lyrics.slide!.reference, 'John 3:16 · KJV');
        expect(planTitles(c), isEmpty);
        expect(ScriptureMemory.of(c).recents.map((r) => r.reference), [
          'John 3:16',
        ]);
        // Its slides are in the middle column, with a way into the plan.
        expect(find.byKey(k('lyrics-slides-title')), findsOneWidget);
        expect(find.byKey(k('lyrics-slides-add-to-plan')), findsOneWidget);
        await t.tap(find.byKey(k('lyrics-slides-add-to-plan')));
        await settle(t);
        expect(planTitles(c), ['John 3:16']);
        // The plan's row says it is on the screens; the button has gone, and
        // the next verse and Save to Library are on its row now.
        expect(find.byKey(k('lyrics-slides-add-to-plan')), findsNothing);
        expect(find.textContaining('On the screens'), findsWidgets);
        expect(find.byKey(k('plan-next-1')), findsOneWidget);
        expect(c.lyrics.showing, isTrue);
      },
    );

    testWidgets(
      'a passage shown from the search box can have its verse added once it is in the plan',
      (t) async {
        final c = await open(t, enterSends: true);
        await type(t, 'john 3 16');
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(t);
        expect(planTitles(c), isEmpty);
        // Ctrl+Enter adds it to the plan without showing it again.
        await type(t, 'john 3 16');
        await ctrlEnter(t);
        // Added without being shown again; it is what is on the screens.
        expect(planTitles(c), ['John 3:16']);
        expect(
          TodaysPlan.of(c).isOnScreens(TodaysPlan.of(c).items.single),
          isTrue,
        );
        await t.tap(find.byKey(k('plan-next-1')));
        await settle(t);
        expect(planTitles(c), ['John 3:16-17']);
        // The screens gained the verse.
        expect(c.lyrics.slide!.text, contains('For God sent not his Son'));
      },
    );

    testWidgets('a passage in the plan has no Edit button, a song has', (
      t,
    ) async {
      final c = await open(t);
      TodaysPlan.of(c).addReady(index.bible.read('John 3:16'));
      await settle(t);
      await t.tap(find.byKey(k('plan-send-1')));
      await settle(t);
      expect(c.lyrics.item!.kind, 'scripture');
      expect(find.byKey(k('lyrics-slides-title')), findsOneWidget);
      expect(find.byKey(k('lyrics-edit-selected')), findsNothing);
      // A saved passage from the Library is an item to edit.
      await c.lyrics.save(
        LyricItem(
          id: 'saved',
          kind: 'scripture',
          title: 'John 3:16',
          version: 'KJV',
          verses: index.bible.read('John 3:16').verses,
        ),
      );
      c.lyrics.selectedId = 'saved';
      c.notifyChanged();
      await settle(t);
      expect(find.byKey(k('lyrics-edit-selected')), findsOneWidget);
    });

    testWidgets('a Library item that is deleted leaves the plan', (t) async {
      final c = await open(t);
      await threeThings(t, c);
      expect(planTitles(c), [
        'Amazing Grace',
        'Psalm 23:1-3',
        'Youth camp sign-up',
      ]);
      await c.lyrics.delete('notice');
      await settle(t);
      expect(planTitles(c), ['Amazing Grace', 'Psalm 23:1-3']);
      expect(t.takeException(), isNull);
    });
  });

  group('rows', () {
    testWidgets('Send puts a song’s first slide up; sent items are done', (
      t,
    ) async {
      final c = await open(t);
      await threeThings(t, c);
      final plan = TodaysPlan.of(c);
      await t.tap(find.byKey(k('plan-send-1')));
      await settle(t);
      expect(c.lyrics.item!.id, 'amazing');
      expect(c.lyrics.index, 0);
      expect(plan.items[0].shown, isTrue);
      expect(plan.isOnScreens(plan.items[0]), isTrue);
      expect(find.byKey(k('plan-next-tag-2')), findsOneWidget);
      // Sending the next one marks the first done and the second on.
      await t.tap(find.byKey(k('plan-send-2')));
      await settle(t);
      expect(plan.isOnScreens(plan.items[1]), isTrue);
      expect(plan.items[0].shown, isTrue);
      expect(plan.isOnScreens(plan.items[0]), isFalse);
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
      // Clear and the second is done too, the third is up next.
      c.lyrics.clear();
      await settle(t);
      expect(plan.nextUp()!.number, 3);
      expect(t.takeException(), isNull);
    });

    testWidgets('anything shown from the Library marks its row done', (
      t,
    ) async {
      final c = await open(t);
      await t.tap(find.byKey(k('lyrics-item-plan-amazing')));
      await settle(t);
      c.lyrics.show('amazing', 1);
      expect(TodaysPlan.of(c).items.single.shown, isTrue);
    });

    testWidgets('up and down move a row, by tap and by keyboard', (t) async {
      final c = await open(t);
      await threeThings(t, c);
      await t.tap(find.byKey(k('plan-down-1')));
      await settle(t);
      expect(planTitles(c), [
        'Psalm 23:1-3',
        'Amazing Grace',
        'Youth camp sign-up',
      ]);
      await t.tap(find.byKey(k('plan-up-3')));
      await settle(t);
      expect(planTitles(c), [
        'Psalm 23:1-3',
        'Youth camp sign-up',
        'Amazing Grace',
      ]);
      // The first has no up, the last no down.
      expect(
        t.widget<IconButton>(find.byKey(k('plan-up-2'))).onPressed,
        isNull,
      );
      expect(
        t.widget<IconButton>(find.byKey(k('plan-down-1'))).onPressed,
        isNull,
      );
      // With the keyboard: Tab to a button, Enter presses it.
      await tabTo(t, 'plan-up-1');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(t);
      expect(planTitles(c), [
        'Psalm 23:1-3',
        'Amazing Grace',
        'Youth camp sign-up',
      ]);
      expect(t.takeException(), isNull);
    });

    testWidgets('a row can be dragged on a computer', (t) async {
      final c = await open(t);
      await threeThings(t, c);
      expect(find.byKey(k('plan-drag-1')), findsOneWidget);
      await t.timedDrag(
        find.byKey(k('plan-drag-1')),
        const Offset(0, 130),
        const Duration(milliseconds: 400),
      );
      await settle(t);
      // The first row went down past the second.
      expect(planTitles(c), [
        'Psalm 23:1-3',
        'Amazing Grace',
        'Youth camp sign-up',
      ]);
      expect(t.takeException(), isNull);
    });

    testWidgets('on a phone there is no drag handle, only up and down', (
      t,
    ) async {
      final c = await open(t, size: const Size(360, 780), desktop: false);
      await c.lyrics.save(notice());
      TodaysPlan.of(c)
        ..addLibrary(c.lyrics.library.byId('amazing')!)
        ..addReady(index.bible.read('John 3:16'));
      await settle(t);
      await reveal(t, find.byKey(k('plan-down-1')));
      expect(find.byKey(k('plan-drag-1')), findsNothing);
      expect(find.byKey(k('plan-down-1')), findsOneWidget);
      await t.tap(find.byKey(k('plan-down-1')));
      await settle(t);
      expect(planTitles(c), ['John 3:16', 'Amazing Grace']);
      expect(t.takeException(), isNull);
    });

    testWidgets('remove asks nothing and Undo puts it back where it was', (
      t,
    ) async {
      final c = await open(t);
      await threeThings(t, c);
      await t.tap(find.byKey(k('plan-remove-2')));
      await settle(t);
      expect(planTitles(c), ['Amazing Grace', 'Youth camp sign-up']);
      expect(
        find.text('Removed “Psalm 23:1-3” from the plan.'),
        findsOneWidget,
      );
      await t.tap(find.byKey(k('plan-undo')));
      await settle(t);
      expect(planTitles(c), [
        'Amazing Grace',
        'Psalm 23:1-3',
        'Youth camp sign-up',
      ]);
    });

    testWidgets('Clear the plan empties it and Undo brings it all back', (
      t,
    ) async {
      final c = await open(t);
      await threeThings(t, c);
      await t.tap(find.byKey(k('plan-clear')));
      await settle(t);
      expect(planTitles(c), isEmpty);
      expect(find.byKey(k('plan-empty')), findsOneWidget);
      expect(find.byKey(k('plan-clear')), findsNothing);
      await t.tap(find.byKey(k('plan-undo')));
      await settle(t);
      expect(planTitles(c), [
        'Amazing Grace',
        'Psalm 23:1-3',
        'Youth camp sign-up',
      ]);
    });

    testWidgets('a passage keeps next verse, whole chapter and save', (
      t,
    ) async {
      final c = await open(t);
      TodaysPlan.of(c).addReady(index.bible.read('Psalm 23:1-2'));
      await settle(t);
      await t.tap(find.byKey(k('plan-next-1')));
      await settle(t);
      expect(TodaysPlan.of(c).byNumber(1)!.reference, 'Psalm 23:1-3');
      await t.tap(find.byKey(k('plan-chapter-1')));
      await settle(t);
      expect(TodaysPlan.of(c).byNumber(1)!.reference, 'Psalm 23');
      await t.tap(find.byKey(k('plan-save-1')));
      await settle(t);
      expect(
        c.state.lyrics.items.where((i) => i.kind == 'scripture').single.title,
        'Psalm 23',
      );
      expect(find.text('In Library'), findsOneWidget);
      // A song has none of these.
      await t.tap(find.byKey(k('lyrics-item-plan-amazing')));
      await settle(t);
      expect(find.byKey(k('plan-next-2')), findsNothing);
      expect(find.byKey(k('plan-save-2')), findsNothing);
    });
  });

  group('stepping through the plan', () {
    testWidgets('at the end of a song Next stays, and Next in plan goes on', (
      t,
    ) async {
      final c = await open(t);
      await threeThings(t, c);
      final plan = TodaysPlan.of(c);
      await t.tap(find.byKey(k('plan-send-1')));
      await settle(t);
      expect(find.byKey(k('plan-next-in-plan')), findsOneWidget);
      expect(find.text('Next in plan: Psalm 23:1-3'), findsOneWidget);
      // Four verses, then Next does nothing more.
      for (var i = 0; i < 6; i++) {
        c.lyrics.next(selected: c.lyrics.selectedId);
      }
      expect(c.lyrics.item!.id, 'amazing');
      expect(c.lyrics.index, 3);
      await t.tap(find.byKey(k('plan-next-in-plan')));
      await settle(t);
      expect(c.lyrics.slide!.reference, 'Psalm 23:1-3 · KJV');
      expect(plan.isOnScreens(plan.items[1]), isTrue);
      expect(find.text('Next in plan: Youth camp sign-up'), findsOneWidget);
    });

    testWidgets('a passage keeps walking past its end; the plan waits', (
      t,
    ) async {
      final c = await open(t);
      TodaysPlan.of(c)
        ..addReady(index.bible.read('Zechariah 1:9-10'))
        ..addReady(index.bible.read('John 3:16'));
      TodaysPlan.of(c).send(1);
      await settle(t);
      c.lyrics.next();
      c.lyrics.next();
      expect(c.lyrics.beyond, isTrue);
      expect(
        TodaysPlan.of(c).isOnScreens(TodaysPlan.of(c).items.first),
        isTrue,
      );
      await settle(t);
      expect(find.text('Next in plan: John 3:16'), findsOneWidget);
    });

    testWidgets('the N key sends the next item, and never while typing', (
      t,
    ) async {
      final c = await open(t);
      await threeThings(t, c);
      // Nothing from the plan is up: the first one not done is next.
      await t.sendKeyEvent(LogicalKeyboardKey.keyN);
      await settle(t);
      expect(c.lyrics.item!.id, 'amazing');
      await t.sendKeyEvent(LogicalKeyboardKey.keyN);
      await settle(t);
      expect(c.lyrics.slide!.reference, 'Psalm 23:1-3 · KJV');
      // Typing an n in the search box is typing.
      await t.tap(find.byKey(k('lyrics-search')));
      await t.enterText(find.byKey(k('lyrics-search')), 'n');
      await t.sendKeyEvent(LogicalKeyboardKey.keyN);
      await settle(t);
      expect(c.lyrics.slide!.reference, 'Psalm 23:1-3 · KJV');
      expect(t.takeException(), isNull);
    });

    testWidgets('at the end of the plan there is no Next in plan', (t) async {
      final c = await open(t);
      TodaysPlan.of(c).addReady(index.bible.read('John 3:16'));
      TodaysPlan.of(c).send(1);
      await settle(t);
      expect(TodaysPlan.of(c).nextUp(), isNull);
      expect(find.byKey(k('plan-next-in-plan')), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.keyN);
      await settle(t);
      expect(c.lyrics.slide!.reference, 'John 3:16 · KJV');
    });

    testWidgets('Go back still works after a plan item is sent', (t) async {
      final c = await open(t);
      await threeThings(t, c);
      await t.tap(find.byKey(k('plan-send-1')));
      await settle(t);
      await t.tap(find.byKey(k('plan-send-2')));
      await settle(t);
      expect(c.lyrics.slide!.reference, 'Psalm 23:1-3 · KJV');
      await t.sendKeyEvent(LogicalKeyboardKey.backspace);
      await settle(t);
      expect(c.lyrics.item!.id, 'amazing');
    });

    testWidgets('on a phone Next in plan is in the bar along the bottom', (
      t,
    ) async {
      final c = await open(t, size: const Size(360, 780), desktop: false);
      TodaysPlan.of(c)
        ..addLibrary(c.lyrics.library.byId('amazing')!)
        ..addLibrary(c.lyrics.library.byId('holy')!);
      await settle(t);
      final bar = find.byKey(k('lyrics-bar'));
      expect(
        find.descendant(of: bar, matching: find.byKey(k('plan-next-in-plan'))),
        findsOneWidget,
      );
      await t.tap(find.byKey(k('plan-next-in-plan')));
      await settle(t);
      expect(c.lyrics.item!.id, 'amazing');
      expect(find.text('Next in plan: Holy, Holy, Holy'), findsOneWidget);
    });
  });

  group('the preacher’s references', () {
    test('lines are checked against the Bible as well as read', () {
      final lines = readPastedReferences(
        'John 3:16; Rom 8:28-30, Ps 23\nMark 99\nthe sermon',
        index.bible,
      );
      expect([for (final l in lines) l.ok], [true, true, true, false, false]);
      expect(lines[1].understood, 'Romans 8:28-30');
      expect(lines[2].understood, 'Psalm 23');
      expect(lines[3].problem, contains('There is no chapter 99 in Mark'));
    });

    testWidgets('paste, see what was understood, add them in order', (t) async {
      final c = await open(t);
      await t.tap(find.byKey(k('lyrics-item-plan-amazing')));
      await settle(t);
      await t.ensureVisible(find.byKey(k('plan-paste')));
      await t.tap(find.byKey(k('plan-paste')));
      await settle(t);
      expect(find.byKey(k('plan-paste-hint')), findsOneWidget);
      expect(
        t.widget<FilledButton>(find.byKey(k('plan-paste-add'))).onPressed,
        isNull,
      );
      await t.enterText(
        find.byKey(k('plan-paste-field')),
        'John 3:16; Rom 8:28-30, Ps 23\nthe sermon is on love\nMark 99',
      );
      await settle(t);
      expect(
        find.text('3 passages understood · 2 lines not understood'),
        findsOneWidget,
      );
      expect(find.text('Romans 8:28-30'), findsOneWidget);
      expect(find.text('You typed “Rom 8:28-30”'), findsOneWidget);
      expect(find.text('the sermon is on love'), findsOneWidget);
      expect(
        find.textContaining('There is no chapter 99 in Mark'),
        findsOneWidget,
      );
      expect(find.text('Add 3 to the plan'), findsOneWidget);
      await t.tap(find.byKey(k('plan-paste-add')));
      await settle(t);
      expect(planTitles(c), [
        'Amazing Grace',
        'John 3:16',
        'Romans 8:28-30',
        'Psalm 23',
      ]);
      expect(find.byKey(k('plan-paste-field')), findsNothing);
      expect(find.text('Added 3 passages to the plan.'), findsOneWidget);
      // Pasting them again adds nothing twice.
      await t.ensureVisible(find.byKey(k('plan-paste')));
      await t.tap(find.byKey(k('plan-paste')));
      await settle(t);
      await t.enterText(
        find.byKey(k('plan-paste-field')),
        'John 3:16\nJohn 3:17',
      );
      await settle(t);
      await t.tap(find.byKey(k('plan-paste-add')));
      await settle(t);
      expect(planTitles(c).sublist(1), [
        'John 3:16',
        'Romans 8:28-30',
        'Psalm 23',
        'John 3:17',
      ]);
      expect(
        find.text('Added 1 passage to the plan. 1 was already there.'),
        findsOneWidget,
      );
    });

    testWidgets('Cancel adds nothing, and keys typed in the box are typing', (
      t,
    ) async {
      final c = await open(t);
      await t.tap(find.byKey(k('plan-paste')));
      await settle(t);
      await t.enterText(find.byKey(k('plan-paste-field')), 'b p n John 3:16');
      await t.sendKeyEvent(LogicalKeyboardKey.keyB);
      await t.sendKeyEvent(LogicalKeyboardKey.keyP);
      await t.sendKeyEvent(LogicalKeyboardKey.keyN);
      await settle(t);
      expect(c.lyrics.black, isFalse);
      expect(c.lyrics.panicking, isFalse);
      await t.tap(find.byKey(k('plan-paste-cancel')));
      await settle(t);
      expect(planTitles(c), isEmpty);
    });
  });

  group('one service', () {
    testWidgets('it is saved on this device as it changes, and read back', (
      t,
    ) async {
      final c = await open(t);
      await threeThings(t, c);
      await t.tap(find.byKey(k('plan-send-1')));
      await settle(t);
      await t.runAsync(() => c.pendingWrite ?? Future<void>.value());
      await settle(t);
      final saved = c.state.todaysPlan!;
      expect(saved.entries, hasLength(3));
      expect(saved.entries[0].itemId, 'amazing');
      expect(saved.entries[0].shown, isTrue);
      expect(saved.entries[1].reference, 'Psalm 23:1-3');
      expect(saved.day, matches(RegExp(r'^\d{4}-\d\d-\d\d$')));
      // A restart: a new controller reads the same saved data.
      final port = FakePort()..data = jsonEncode(c.state.toJson());
      final again = AppController(port);
      await again.initialize(startTicker: false);
      final plan = TodaysPlan.of(again);
      expect(
        [for (final e in plan.items) plan.titleOf(e)],
        ['Amazing Grace', 'Psalm 23:1-3', 'Youth camp sign-up'],
      );
      expect(plan.items[0].shown, isTrue);
      expect(plan.items[1].verses, hasLength(3));
      // A new entry carries on the numbering.
      plan.addReady(index.bible.read('John 3:16'));
      expect(plan.items.last.number, 4);
    });

    testWidgets('an emptied plan is not kept', (t) async {
      final c = await open(t);
      await threeThings(t, c);
      TodaysPlan.of(c).clear();
      await t.runAsync(() => c.pendingWrite ?? Future<void>.value());
      await settle(t);
      expect(c.state.todaysPlan, isNull);
      expect(c.state.toJson().containsKey('todaysPlan'), isFalse);
    });

    testWidgets('a service that starts on a later day offers to clear it', (
      t,
    ) async {
      final c = await open(t, running: true);
      await threeThings(t, c);
      final plan = TodaysPlan.of(c);
      // Made today: a service running is no reason to ask.
      expect(plan.offersClear, isFalse);
      expect(find.byKey(k('plan-stale')), findsNothing);
      // Made a week ago, and a service is running today.
      final started = DateTime.parse(planDay(c.state.session.run!.startedWall));
      final old = planDay(
        started.subtract(const Duration(days: 7)).millisecondsSinceEpoch,
      );
      plan.restore(TodaysPlanData(day: old, counter: 3, entries: plan.items));
      await settle(t);
      expect(plan.offersClear, isTrue);
      expect(find.byKey(k('plan-stale')), findsOneWidget);
      expect(
        find.textContaining('This plan is from ${planDayName(old)}'),
        findsOneWidget,
      );
      // Keep it: it is today's now, and the offer goes.
      await t.tap(find.byKey(k('plan-stale-keep')));
      await settle(t);
      expect(find.byKey(k('plan-stale')), findsNothing);
      expect(planTitles(c), hasLength(3));
      // Or clear it, with Undo.
      plan.restore(TodaysPlanData(day: old, counter: 3, entries: plan.items));
      await settle(t);
      await t.tap(find.byKey(k('plan-stale-clear')));
      await settle(t);
      expect(planTitles(c), isEmpty);
      await t.tap(find.byKey(k('plan-undo')));
      await settle(t);
      expect(planTitles(c), hasLength(3));
      expect(find.byKey(k('plan-stale')), findsOneWidget);
    });

    testWidgets('with no service running the offer waits', (t) async {
      final c = await open(t);
      await threeThings(t, c);
      final plan = TodaysPlan.of(c);
      plan.restore(
        TodaysPlanData(day: '2020-01-05', counter: 3, entries: plan.items),
      );
      await settle(t);
      expect(plan.offersClear, isFalse);
      expect(find.byKey(k('plan-stale')), findsNothing);
    });
  });

  group('words', () {
    testWidgets('Commands has Next in plan while the plan has a next item', (
      t,
    ) async {
      final c = await open(t);
      expect(
        home(t).paletteCommands().any((e) => e.id == 'slides-next-in-plan'),
        isFalse,
      );
      await threeThings(t, c);
      final next = home(
        t,
      ).paletteCommands().singleWhere((e) => e.id == 'slides-next-in-plan');
      expect(next.label, 'Next in plan');
      expect(next.detail, 'Amazing Grace');
      expect(next.keys, 'N');
      await next.run();
      await settle(t);
      expect(c.lyrics.item!.id, 'amazing');
    });

    testWidgets('no word of the old tray is left on the page', (t) async {
      final c = await open(t);
      await threeThings(t, c);
      await t.tap(find.byKey(const ValueKey('scripture-enter-help')));
      await t.pump();
      await type(t, 'john 3 16');
      final words = [
        for (final w in t.widgetList<Text>(find.byType(Text)))
          if (w.data != null) w.data!,
      ];
      expect(words.where((w) => RegExp(r'\bReady\b').hasMatch(w)), isEmpty);
      expect(
        find.textContaining('adds a passage to today’s plan'),
        findsOneWidget,
        reason: 'the line under the Enter sends switch',
      );
    });
  });

  group('screenshots of the plan', () {
    Future<AppController> mixed(
      WidgetTester t, {
      Size? size,
      bool desktop = true,
      double textScale = 1,
    }) async {
      final c = await open(
        t,
        size: size ?? const Size(1366, 768),
        desktop: desktop,
        textScale: textScale,
      );
      await c.lyrics.save(notice());
      await c.lyrics.save(
        LyricItem(
          id: 'well2',
          kind: 'song',
          title: 'Great Is Thy Faithfulness',
          words: 'Verse 1\nGreat is Thy faithfulness, O God my Father',
          by: 'Thomas Chisholm',
        ),
      );
      final plan = TodaysPlan.of(c);
      plan
        ..addLibrary(c.lyrics.library.byId('holy')!)
        ..addLibrary(c.lyrics.library.byId('amazing')!)
        ..addReady(index.bible.read('Psalm 23:1-3'))
        ..addLibrary(c.lyrics.library.byId('notice')!)
        ..addReady(index.bible.read('Romans 8:28-30'))
        ..addLibrary(c.lyrics.library.byId('well2')!);
      // The first is done, the second is on the screens.
      plan.send(plan.items[0].number);
      plan.send(plan.items[1].number);
      await settle(t);
      return c;
    }

    testWidgets(
      '1366 x 768: songs, passages and a notice, one on the screens',
      (t) async {
        await mixed(t);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/plan-1366.png'),
        );
      },
    );

    testWidgets(
      'a phone: the plan under the picture, Next in plan in the bar',
      (t) async {
        await mixed(t, size: const Size(360, 780), desktop: false);
        // The plan is a card under the picture: scroll it into view.
        await revealAtTop(t, find.byKey(k('plan-heading')));
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/plan-phone.png'),
        );
      },
    );

    testWidgets(
      '1366 x 768: a passage shown from the search box, not in the plan',
      (t) async {
        final c = await open(t, enterSends: true);
        await type(t, 'john 3 16');
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(t);
        expect(planTitles(c), isEmpty);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/plan-shown-1366.png'),
        );
      },
    );

    for (final scale in [1.0, 1.6]) {
      testWidgets('a phone at text $scale: a passage shown, not in the plan', (
        t,
      ) async {
        final c = await open(
          t,
          size: const Size(360, 780),
          desktop: false,
          textScale: scale,
          enterSends: true,
        );
        c.lyrics.showTransient(shownPassage(index.bible.read('John 3:16')));
        await settle(t);
        await revealAtTop(t, find.byKey(k('lyrics-slides-add-to-plan')));
        expect(find.byKey(k('lyrics-slides-add-to-plan')), findsOneWidget);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/plan-shown-phone-$scale.png'),
        );
      });
    }

    testWidgets('a phone with text at 1.6', (t) async {
      await mixed(
        t,
        size: const Size(360, 780),
        desktop: false,
        textScale: 1.6,
      );
      // The plan is a card under the picture: scroll it into view.
      await revealAtTop(t, find.byKey(k('plan-heading')));
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/plan-phone-1.6.png'),
      );
    });

    testWidgets('1366 x 768: the empty plan says how to add things', (t) async {
      await open(t);
      expect(find.byKey(k('plan-empty')), findsOneWidget);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/plan-empty-1366.png'),
      );
    });

    testWidgets('a phone: the empty plan', (t) async {
      await open(t, size: const Size(360, 780), desktop: false);
      await revealAtTop(t, find.byKey(k('plan-heading')));
      expect(find.byKey(k('plan-empty')), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/plan-empty-phone.png'),
      );
    });

    Future<void> pasted(WidgetTester t) async {
      await t.tap(find.byKey(k('plan-paste')));
      await settle(t);
      await t.enterText(
        find.byKey(k('plan-paste-field')),
        'John 3:16; Rom 8:28-30, Ps 23\nthe sermon is on love\nMark 99',
      );
      await settle(t);
    }

    testWidgets('1366 x 768: pasting the preacher’s references', (t) async {
      await open(t);
      await pasted(t);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/plan-paste-1366.png'),
      );
    });

    testWidgets('a phone: pasting the preacher’s references', (t) async {
      await open(t, size: const Size(360, 780), desktop: false);
      await reveal(t, find.byKey(k('plan-paste')));
      await pasted(t);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/plan-paste-phone.png'),
      );
    });
  });
}
