import 'dart:convert';
import 'dart:io';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:church_service_timer/lyrics/scripture_memory.dart';
import 'package:church_service_timer/lyrics/scripture_search.dart';
import 'package:church_service_timer/lyrics/scripture_search_ui.dart';
import 'package:church_service_timer/main.dart';
import 'package:church_service_timer/pairing/pairing.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/widget_setup.dart';
import 'lyrics_page_test.dart' show openLyrics, settle, home;

late BibleSearchIndex index;

Future<void> type(WidgetTester t, String text) async {
  await t.enterText(find.byKey(const ValueKey('lyrics-search')), text);
  await settle(t);
}

Future<void> ctrlEnter(WidgetTester t) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyEvent(LogicalKeyboardKey.enter);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await settle(t);
}

/// Opens the Slides page. The tests of Today's plan and of the search
/// keys were written when Enter only put a passage in the plan; they run with the
/// setting Enter sends to the screens off, which is that behaviour. The
/// tests of the default (on) pass [enterSends].
Future<AppController> open(
  WidgetTester t, {
  Size size = const Size(1366, 768),
  bool desktop = true,
  double textScale = 1,
  bool enterSends = false,
}) async {
  ScriptureIndex.useForTest(index);
  TodaysPlan.bibleLoader = (_) async => index.bible;
  final c = await openLyrics(
    t,
    size: size,
    desktop: desktop,
    running: false,
    textScale: textScale,
  );
  if (c.state.bibleEnterSends != enterSends) {
    c.state.bibleEnterSends = enterSends;
    c.notifyChanged();
    await settle(t);
  }
  return c;
}

TodaysPlan trayOf(AppController c) => TodaysPlan.of(c);

class _Wire implements PairWire {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    final text = utf8.decode(
      gzip.decode(File('assets/bible/kjv.txt.gz').readAsBytesSync()),
    );
    index = BibleSearchIndex.build(Bible.parse(text));
  });

  group('excerpt', () {
    test('keeps the first match in view and moves the marks with it', () {
      final text =
          'Lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod tempor incididunt ut labore et dolore magna aliqua ${'x ' * 30}shadow here';
      final at = text.indexOf('shadow');
      final e = excerptAround(text, [(at, at + 6)], 80);
      expect(e.text, startsWith('… '));
      expect(e.text.substring(e.spans.single.$1, e.spans.single.$2), 'shadow');
      expect(e.text.length, lessThan(text.length));
    });
    test('short text and an early match are left alone', () {
      final e = excerptAround('The LORD is my shepherd', [(4, 8)], 80);
      expect(e.text, 'The LORD is my shepherd');
      final long = 'The LORD ${'word ' * 60}';
      final f = excerptAround(long, [(4, 8)], 80);
      expect(f.text, long);
      expect(f.spans.single, (4, 8));
    });
  });

  test('which keys open the search', () {
    bool key(
      LogicalKeyboardKey k, {
      bool control = false,
      bool typing = false,
    }) => isScriptureSearchKey(k, control: control, typing: typing);
    expect(key(LogicalKeyboardKey.slash), isTrue);
    expect(
      key(LogicalKeyboardKey.slash, typing: true),
      isFalse,
      reason: 'a / is text in a field',
    );
    expect(key(LogicalKeyboardKey.keyF, control: true), isTrue);
    expect(key(LogicalKeyboardKey.keyF, control: true, typing: true), isTrue);
    expect(key(LogicalKeyboardKey.keyF), isFalse);
    expect(key(LogicalKeyboardKey.slash, control: true), isFalse);
  });

  testWidgets('a reference finds the verse; Enter adds it to the plan', (
    t,
  ) async {
    final c = await open(t);
    await type(t, 'john 3 16');
    expect(find.byKey(const ValueKey('search-hit-0')), findsOneWidget);
    expect(find.text('John 3:16'), findsWidgets);
    expect(find.textContaining('For God so loved the world'), findsWidgets);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(t);
    expect(trayOf(c).items.single.reference, 'John 3:16');
    expect(find.byKey(const ValueKey('plan-1')), findsOneWidget);
    // Nothing went to the screens.
    expect(c.lyrics.showing, isFalse);
    expect(t.takeException(), isNull);
  });

  testWidgets('Send puts the passage on the screens like a library slide', (
    t,
  ) async {
    final c = await open(t);
    await type(t, 'psalm 23:1-3');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(t);
    await t.tap(find.byKey(const ValueKey('plan-send-1')));
    await settle(t);
    final l = c.lyrics;
    expect(l.showing, isTrue);
    expect(l.item!.kind, 'scripture');
    expect(l.slide!.reference, 'Psalm 23:1-3 · KJV');
    expect(l.slide!.text, contains('The LORD is my shepherd'));
    // The very same field a library slide sends.
    final field = l.field(LyricTarget.second)!;
    expect(field['kind'], 'scripture');
    expect(field['reference'], 'Psalm 23:1-3 · KJV');
    expect(field['bg'], l.look.background);
    expect(field['dim'], l.look.dim);
    expect(l.field(LyricTarget.web), isNotNull);
    // And only to the groups showing slides: Church Auditorium, not Stage.
    final phone = PairPeer('p', 'Pulpit', 'stage', _Wire());
    expect(
      c.decoratePairedSnapshot(phone, c.pairedSnapshot(false))['lyrics'],
      isNull,
      reason: 'Stage shows the timer',
    );
    expect(c.stageWindowSnapshot()['lyrics'], isA<Map>());
    // The library did not grow.
    expect(c.state.lyrics.items.where((i) => i.kind == 'scripture'), isEmpty);
    // The slide cards in the middle show what is on the screens.
    expect(find.byKey(const ValueKey('lyrics-slide-0')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Send follows the screen groups, Dim and Clear slide', (t) async {
    final c = await open(t);
    await t.runAsync(() async {
      await c.lyrics.setLook(c.lyrics.look.copyWith(dim: 25));
      // This computer in Stage (the timer); web screens stay in Church Auditorium.
      await c.screens.move(thisScreenKey, 'stage');
    });
    await type(t, 'john 3:16');
    await ctrlEnter(t);
    final l = c.lyrics;
    expect(l.showing, isTrue);
    // A passage from the plan goes exactly where a Library slide goes.
    expect(c.stageWindowSnapshot().containsKey('lyrics'), isFalse);
    expect((c.webStageSnapshot()['lyrics'] as Map)['dim'], 25);
    await t.tap(find.byKey(const ValueKey('lyrics-clear')));
    await settle(t);
    expect(l.showing, isFalse);
    expect(l.field(LyricTarget.web), isNull);
    // The plan still has it, to send again.
    expect(trayOf(c).items, hasLength(1));
  });

  testWidgets('Ctrl+Enter and a second tap send straight away', (t) async {
    final c = await open(t);
    await type(t, 'john 3:16');
    await ctrlEnter(t);
    expect(c.lyrics.slide!.text, contains('For God so loved'));
    c.lyrics.clear();
    await settle(t);
    await type(t, 'john 3:17');
    final hit = find.byKey(const ValueKey('search-hit-0'));
    await t.tap(hit);
    await t.pump(const Duration(milliseconds: 100));
    expect(c.lyrics.showing, isFalse, reason: 'one tap only prepares it');
    expect(trayOf(c).items.last.reference, 'John 3:17');
    await t.tap(hit);
    await settle(t);
    expect(c.lyrics.slide!.text, contains('For God sent not his Son'));
  });

  testWidgets('Up and Down move the highlight, Esc clears the box', (t) async {
    final c = await open(t);
    await type(t, 'psalm 23');
    final controller = _controllerOf(t);
    expect(controller.highlight, 0);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(controller.highlight, 3);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(controller.highlight, 2);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(t);
    expect(trayOf(c).items.last.reference, 'Psalm 23:2');
    // Esc clears the box and does not touch what is on the screens.
    c.lyrics.show('amazing', 0);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('lyrics-search')))
          .controller!
          .text,
      isEmpty,
    );
    expect(find.byKey(const ValueKey('scripture-results')), findsNothing);
    expect(
      c.lyrics.showing,
      isTrue,
      reason: 'Esc in the box is not Clear slide',
    );
    expect(find.byKey(const ValueKey('lyrics-item-amazing')), findsOneWidget);
  });

  testWidgets('b and space in the box are typing, not Black or Next', (
    t,
  ) async {
    final c = await open(t);
    c.lyrics.show('amazing', 0);
    await settle(t);
    await t.tap(find.byKey(const ValueKey('lyrics-search')));
    await t.sendKeyEvent(LogicalKeyboardKey.keyB);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settle(t);
    expect(c.lyrics.black, isFalse);
    expect(c.lyrics.index, 0);
    await t.enterText(find.byKey(const ValueKey('lyrics-search')), 'b ');
    await settle(t);
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('lyrics-search')))
          .controller!
          .text,
      'b ',
    );
    expect(c.lyrics.black, isFalse);
    expect(c.lyrics.index, 0);
  });

  testWidgets('a second Esc hands the keys back to the slides', (t) async {
    final c = await open(t);
    c.lyrics.show('amazing', 0);
    await type(t, 'john 3');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    expect(c.lyrics.showing, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    expect(
      c.lyrics.showing,
      isTrue,
      reason: 'the second Esc only leaves the box',
    );
    final f = FocusManager.instance.primaryFocus?.context;
    expect(f?.findAncestorWidgetOfExactType<EditableText>(), isNull);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settle(t);
    expect(c.lyrics.index, 1, reason: 'the arrow keys work without a click');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    expect(c.lyrics.showing, isFalse);
  });

  testWidgets('Tab reaches the box, results and the plan buttons in order', (
    t,
  ) async {
    final c = await open(t);
    trayOf(c).addReady(index.bible.read('John 3:16'));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('lyrics-search')));
    final seen = <Key?>[];
    Key? buttonKey() {
      final ctx = FocusManager.instance.primaryFocus?.context;
      return ctx?.findAncestorWidgetOfExactType<FilledButton>()?.key ??
          ctx?.findAncestorWidgetOfExactType<TextButton>()?.key ??
          ctx?.findAncestorWidgetOfExactType<IconButton>()?.key;
    }

    for (var i = 0; i < 30; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      seen.add(buttonKey());
    }
    for (final k in const [
      'plan-send-1',
      'plan-remove-1',
      'plan-next-1',
      'plan-chapter-1',
      'plan-save-1',
    ]) {
      expect(seen, contains(ValueKey(k)), reason: '$k reachable by Tab');
    }
    expect(
      seen.indexOf(const ValueKey('plan-send-1')),
      lessThan(seen.indexOf(const ValueKey('plan-save-1'))),
    );
    // And back with Shift+Tab.
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    expect(FocusManager.instance.primaryFocus, isNotNull);
    expect(t.takeException(), isNull);
  });

  testWidgets('a misspelt book is read, and says what is shown', (t) async {
    final c = await open(t);
    await type(t, 'jhon 3 16');
    expect(find.text('Showing John 3:16'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(t);
    expect(trayOf(c).items.single.reference, 'John 3:16');
    await type(t, 'john chapter three verse sixteen');
    expect(find.text('Showing John 3:16'), findsNothing);
    expect(find.byKey(const ValueKey('search-hit-0')), findsOneWidget);
    await type(t, 'jo 3');
    for (final b in ['Job', 'Joel', 'John', 'Jonah', 'Joshua']) {
      expect(find.byKey(ValueKey('search-book-$b')), findsOneWidget);
    }
  });

  testWidgets('only common words show the phrase and a hint', (t) async {
    await open(t);
    await type(t, 'thou art');
    expect(find.byKey(const ValueKey('search-hit-0')), findsOneWidget);
    expect(find.textContaining('Add another word'), findsOneWidget);
    await type(t, 'the');
    expect(find.textContaining('add another word'), findsOneWidget);
    expect(find.byKey(const ValueKey('search-hit-0')), findsNothing);
  });

  testWidgets('/ and Ctrl+F focus the box; Commands has it', (t) async {
    await open(t);
    bool inBox() {
      final f = FocusManager.instance.primaryFocus?.context;
      return f != null &&
              f.findAncestorWidgetOfExactType<EditableText>() != null ||
          f?.widget is EditableText;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    await settle(t);
    expect(inBox(), isFalse);
    await t.sendKeyEvent(LogicalKeyboardKey.slash);
    await settle(t);
    expect(inBox(), isTrue);
    // The / was a key, not text.
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('lyrics-search')))
          .controller!
          .text,
      isEmpty,
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await settle(t);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyF);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle(t);
    expect(inBox(), isTrue);

    FocusManager.instance.primaryFocus?.unfocus();
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyK);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle(t);
    final entry = find.byKey(const ValueKey('command-search-bible'));
    await t.ensureVisible(entry);
    await t.pump();
    expect(entry, findsOneWidget);
    await t.tap(entry);
    await settle(t);
    expect(inBox(), isTrue);
  });

  testWidgets('the Commands entry from another page lands in the box', (
    t,
  ) async {
    await open(t);
    await home(t).goToPage(0);
    await settle(t);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyK);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle(t);
    final entry = find.byKey(const ValueKey('command-search-bible'));
    await t.ensureVisible(entry);
    await t.pump();
    await t.tap(entry);
    await settle(t);
    expect(home(t).page, lyricsPage);
    final f = FocusManager.instance.primaryFocus?.context;
    expect(
      f?.findAncestorWidgetOfExactType<EditableText>() != null ||
          f?.widget is EditableText,
      isTrue,
    );
  });

  testWidgets('one box: Library first, then the Bible', (t) async {
    final c = await open(t);
    await type(t, 'grace');
    expect(
      find.byKey(const ValueKey('search-library-amazing')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('search-bible')), findsOneWidget);
    expect(find.byKey(const ValueKey('search-hit-0')), findsOneWidget);
    final library = t.getTopLeft(
      find.byKey(const ValueKey('search-library-amazing')),
    );
    final bible = t.getTopLeft(find.byKey(const ValueKey('search-hit-0')));
    expect(library.dy, lessThan(bible.dy));
    // A reference puts the Bible first.
    await type(t, 'john 3');
    expect(find.byKey(const ValueKey('search-library-amazing')), findsNothing);
    // Choosing a Library line selects it.
    await type(t, 'amazing');
    await t.tap(find.byKey(const ValueKey('search-library-amazing')));
    await settle(t);
    expect(c.lyrics.selectedId, 'amazing');
  });

  testWidgets('book candidates are chips; tapping one completes the box', (
    t,
  ) async {
    await open(t);
    await type(t, 'jo');
    for (final b in ['Job', 'Joel', 'John', 'Jonah', 'Joshua']) {
      expect(find.byKey(ValueKey('search-book-$b')), findsOneWidget);
    }
    await t.tap(find.byKey(const ValueKey('search-book-John')));
    await settle(t);
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('lyrics-search')))
          .controller!
          .text,
      'John ',
    );
  });

  testWidgets('a bad reference says what is wrong', (t) async {
    await open(t);
    await type(t, 'john 40');
    expect(
      find.text('There is no chapter 40 in John: it has 21 chapters.'),
      findsOneWidget,
    );
  });

  group('Today’s plan', () {
    testWidgets(
      'two passages, extend, save, remove, and it survives leaving the page',
      (t) async {
        final c = await open(t);
        final tray = trayOf(c);
        tray.addReady(index.bible.read('John 3:16'));
        tray.addReady(
          index.bible.read('Psalm 23:1-2'),
          source: 'listening',
          heardAs: 'the lord is my shepherd',
        );
        await settle(t);
        // The plan keeps the order things were added in.
        expect(tray.items.map((p) => p.reference), [
          'John 3:16',
          'Psalm 23:1-2',
        ]);
        expect(find.byKey(const ValueKey('plan-source-2')), findsOneWidget);
        expect(
          t.widget<Text>(find.byKey(const ValueKey('plan-source-2'))).data,
          'Suggested while listening · heard as “the lord is my shepherd”',
        );
        expect(find.byKey(const ValueKey('plan-source-1')), findsNothing);

        // + next verse.
        await t.tap(find.byKey(const ValueKey('plan-next-1')));
        await settle(t);
        expect(tray.byNumber(1)!.reference, 'John 3:16-17');
        expect(tray.byNumber(2)!.reference, 'Psalm 23:1-2');
        await t.tap(find.byKey(const ValueKey('plan-next-2')));
        await settle(t);
        expect(tray.byNumber(2)!.reference, 'Psalm 23:1-3');
        // Whole chapter.
        await t.tap(find.byKey(const ValueKey('plan-chapter-2')));
        await settle(t);
        expect(tray.byNumber(2)!.reference, 'Psalm 23');
        expect(tray.byNumber(2)!.verses, hasLength(6));
        await t.tap(find.byKey(const ValueKey('plan-chapter-2')));
        await settle(t);
        expect(find.text('That is already the whole chapter.'), findsOneWidget);

        // Save to Library, once.
        await t.tap(find.byKey(const ValueKey('plan-save-2')));
        await settle(t);
        final saved = c.state.lyrics.items.where((i) => i.kind == 'scripture');
        expect(saved.single.title, 'Psalm 23');
        expect(saved.single.version, 'KJV');
        expect(saved.single.verses, hasLength(6));
        expect(find.text('In Library'), findsOneWidget);

        // Leaving the page and coming back keeps the tray.
        await home(t).goToPage(0);
        await settle(t);
        await home(t).goToPage(lyricsPage);
        await settle(t);
        expect(find.byKey(const ValueKey('plan-1')), findsOneWidget);
        expect(find.byKey(const ValueKey('plan-2')), findsOneWidget);

        // Remove.
        await t.tap(find.byKey(const ValueKey('plan-remove-1')));
        await settle(t);
        expect(tray.items.map((p) => p.number), [2]);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'extending what is on the screens keeps the slide and adds the words',
      (t) async {
        final c = await open(t);
        final tray = trayOf(c);
        tray.addReady(index.bible.read('John 3:16'));
        tray.send(1);
        await settle(t);
        expect(c.lyrics.slide!.reference, 'John 3:16 · KJV');
        await t.tap(find.byKey(const ValueKey('plan-next-1')));
        await settle(t);
        expect(c.lyrics.slide!.reference, 'John 3:16-17 · KJV');
        expect(c.lyrics.showing, isTrue);
        // Its key changes, so every screen sees new words.
        expect(
          c.lyrics.field(LyricTarget.second)!['key'],
          contains('plan-1-1'),
        );
      },
    );

    testWidgets(
      'a long passage splits into slides, and Next steps through them',
      (t) async {
        final c = await open(t);
        trayOf(c).addReady(index.bible.read('Psalm 23'));
        trayOf(c).send(1);
        await settle(t);
        expect(c.lyrics.item!.slides.length, greaterThan(1));
        expect(c.lyrics.index, 0);
        c.lyrics.next(selected: c.lyrics.selectedId);
        expect(c.lyrics.index, 1);
        expect(
          c.lyrics.slide!.text,
          isNot(contains('The LORD is my shepherd')),
        );
      },
    );

    testWidgets('adding it twice leaves it where it is', (t) async {
      final c = await open(t);
      final tray = trayOf(c);
      tray.addReady(index.bible.read('John 3:16'));
      tray.addReady(index.bible.read('Psalm 23:1'));
      final again = tray.addReady(index.bible.read('John 3:16'));
      expect(again.number, 1);
      expect(tray.items.map((p) => p.reference), ['John 3:16', 'Psalm 23:1']);
      for (var i = 0; i < 50; i++) {
        tray.addReady(index.bible.read('Psalm 119:${i + 1}'));
      }
      // A full plan lets go of the oldest, and keeps the newest.
      expect(tray.items, hasLength(planLimit));
      expect(tray.items.last.reference, 'Psalm 119:50');
      await settle(t);
    });

    testWidgets('the end of a book says so', (t) async {
      final c = await open(t);
      final tray = trayOf(c);
      tray.addReady(index.bible.read('Revelation 22:21'));
      expect(await tray.extend(1), 'That is the end of Revelation.');
      tray.addReady(index.bible.read('Psalm 23:6'));
      expect(await tray.extend(2), isNull);
      expect(tray.byNumber(2)!.reference, 'Psalm 23:6–24:1');
    });
  });

  testWidgets('the index builds in an isolate and can be used', (t) async {
    ScriptureIndex.resetForTest();
    BibleLibrary_reset();
    await t.runAsync(() async {
      final built = await ScriptureIndex.load();
      expect(built.verseCount, 31102);
      expect(built.search('john 3:16').hits.single.reference, 'John 3:16');
      // ignore: avoid_print
      print(
        'Index built in an isolate from the asset in '
        '${ScriptureIndex.lastBuild!.inMilliseconds} ms.',
      );
      expect(ScriptureIndex.lastBuild!.inSeconds, lessThan(30));
    });
    expect(ScriptureIndex.state.value, ScriptureIndexState.ready);
  });

  testWidgets('before the index is ready the box says it is preparing', (
    t,
  ) async {
    ScriptureIndex.resetForTest();
    ScriptureIndex.state.value = ScriptureIndexState.preparing;
    TodaysPlan.bibleLoader = (_) async => index.bible;
    await openLyrics(t, running: false);
    await type(t, 'john 3');
    expect(find.text('Preparing search…'), findsOneWidget);
    // When it is ready the same text is answered without another keystroke.
    ScriptureIndex.useForTest(index);
    await settle(t);
    expect(find.text('Preparing search…'), findsNothing);
    expect(find.byKey(const ValueKey('search-hit-0')), findsOneWidget);
  });

  group('screens', () {
    final sizes = <(String, Size, bool, double)>[
      ('phone upright', const Size(360, 780), false, 1.0),
      ('phone upright text 1.6', const Size(360, 780), false, 1.6),
      ('phone sideways', const Size(780, 360), false, 1.0),
      ('1366 × 768', const Size(1366, 768), true, 1.0),
      ('1366 × 768 text 1.6', const Size(1366, 768), true, 1.6),
      ('1920 × 1080', const Size(1920, 1080), true, 1.0),
      ('1920 × 1080 text 1.6', const Size(1920, 1080), true, 1.6),
    ];
    for (final (name, size, desktop, scale) in sizes) {
      testWidgets('no overflow: $name', (t) async {
        final c = await open(t, size: size, desktop: desktop, textScale: scale);
        trayOf(c)
          ..addReady(index.bible.read('John 3:16-18'))
          ..addReady(
            index.bible.read('Psalm 23'),
            source: 'listening',
            heardAs: 'the lord is my shepherd i shall not want',
          );
        await settle(t);
        if (desktop) {
          await type(t, 'shadow valley death');
        } else {
          await t.tap(find.byKey(const ValueKey('scripture-search-launcher')));
          await settle(t);
          await t.enterText(
            find.byKey(const ValueKey('scripture-sheet-field')),
            'shadow valley death',
          );
          await settle(t);
        }
        expect(find.byKey(const ValueKey('search-hit-0')), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pump(const Duration(milliseconds: 100));
        expect(t.takeException(), isNull);
        // And a chapter, with thirty rows.
        if (desktop) {
          await type(t, 'psalm 119');
        } else {
          await t.enterText(
            find.byKey(const ValueKey('scripture-sheet-field')),
            'psalm 119',
          );
          await settle(t);
        }
        expect(t.takeException(), isNull);
      });
    }
  });

  group('goldens', () {
    testWidgets('desktop: a word search with the match marked', (t) async {
      await open(t, enterSends: true);
      await type(t, 'shadow valley death');
      expect(find.byKey(const ValueKey('search-hit-0')), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/scripture-search-words-1366.png'),
      );
    });

    testWidgets('desktop: a reference with the plan holding two', (t) async {
      final c = await open(t, enterSends: true);
      trayOf(c)
        ..addReady(index.bible.read('John 3:16'))
        ..addReady(
          index.bible.read('Psalm 23:1-3'),
          source: 'listening',
          heardAs: 'the lord is my shepherd',
        );
      await type(t, 'john 3');
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/scripture-search-reference-1366.png'),
      );
    });

    testWidgets('desktop: the plan with two passages and nothing typed', (
      t,
    ) async {
      final c = await open(t, enterSends: true);
      trayOf(c)
        ..addReady(index.bible.read('John 3:16-17'))
        ..addReady(
          index.bible.read('Psalm 23:1-3'),
          source: 'listening',
          heardAs: 'the lord is my shepherd',
        );
      trayOf(c).send(2);
      await settle(t);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/scripture-plan-1366.png'),
      );
    });

    testWidgets('desktop: nothing matches', (t) async {
      await open(t, enterSends: true);
      await type(t, 'zqxjv wvkqz');
      expect(find.byKey(const ValueKey('search-empty')), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/scripture-search-empty-1366.png'),
      );
    });

    testWidgets('phone: the page with the plan and the search field', (
      t,
    ) async {
      final c = await open(
        t,
        size: const Size(360, 780),
        desktop: false,
        enterSends: true,
      );
      trayOf(c)
        ..addReady(index.bible.read('John 3:16-17'))
        ..addReady(index.bible.read('Psalm 23:1-3'));
      await settle(t);
      // The plan is a card under the picture: scroll it to the top.
      final column = find.byKey(const ValueKey('lyrics-column-narrow'));
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('plan-heading')),
        100,
        scrollable: find
            .descendant(of: column, matching: find.byType(Scrollable))
            .first,
      );
      await t.ensureVisible(find.byKey(const ValueKey('plan-heading')));
      await t.drag(column, const Offset(0, 130));
      await settle(t);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/scripture-plan-phone.png'),
      );
    });

    testWidgets('phone: the search sheet with results', (t) async {
      await open(
        t,
        size: const Size(360, 780),
        desktop: false,
        enterSends: true,
      );
      await t.tap(find.byKey(const ValueKey('scripture-search-launcher')));
      await settle(t);
      await t.enterText(
        find.byKey(const ValueKey('scripture-sheet-field')),
        'shadow valley death',
      );
      await settle(t);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/scripture-search-words-phone.png'),
      );
    });

    testWidgets(
      'phone: with Enter sends off, tapping a result closes the sheet and fills the plan',
      (t) async {
        final c = await open(t, size: const Size(360, 780), desktop: false);
        await t.tap(find.byKey(const ValueKey('scripture-search-launcher')));
        await settle(t);
        await t.enterText(
          find.byKey(const ValueKey('scripture-sheet-field')),
          'john 3 16',
        );
        await settle(t);
        await t.tap(find.byKey(const ValueKey('search-hit-0')));
        await settle(t);
        expect(
          find.byKey(const ValueKey('scripture-sheet-field')),
          findsNothing,
        );
        expect(trayOf(c).items.single.reference, 'John 3:16');
        // The plan is a scroll down the page, under the picture.
        await t.scrollUntilVisible(
          find.byKey(const ValueKey('plan-1')),
          100,
          scrollable: find
              .descendant(
                of: find.byKey(const ValueKey('lyrics-column-narrow')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(find.byKey(const ValueKey('plan-1')), findsOneWidget);
        await t.scrollUntilVisible(
          find.byKey(const ValueKey('scripture-search-launcher')),
          -100,
          scrollable: find
              .descendant(
                of: find.byKey(const ValueKey('lyrics-column-narrow')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await settle(t);
        // And the play button sends it.
        await t.tap(find.byKey(const ValueKey('scripture-search-launcher')));
        await settle(t);
        await t.enterText(
          find.byKey(const ValueKey('scripture-sheet-field')),
          'john 3 17',
        );
        await settle(t);
        await t.tap(find.byTooltip('Send now').first);
        await settle(t);
        expect(c.lyrics.slide!.text, contains('For God sent not his Son'));
      },
    );
  });

  group('Enter sends to the screens', () {
    test('on by default, kept on this device only', () async {
      final c = AppController(FakePort());
      await c.initialize(startTicker: false);
      addTearDown(c.dispose);
      expect(c.state.bibleEnterSends, isTrue);
      // Missing in saved data from before it: on.
      expect(
        AppState.fromJson(
          c.state.toJson()..remove('bibleEnterSends'),
        ).bibleEnterSends,
        isTrue,
      );
      await c.commit((d, _) => d.bibleEnterSends = false);
      expect(AppState.fromJson(c.state.toJson()).bibleEnterSends, isFalse);
      // Not in a backup, and restoring one leaves it as this device has it.
      final backup = exportBackup(c.state, c.now);
      expect(backup, isNot(contains('bibleEnterSends')));
      expect(await c.restoreBackup(importBackup(backup, c.now)), isTrue);
      expect(c.state.bibleEnterSends, isFalse);
    });

    testWidgets(
      'Enter shows the passage on the screens and keeps it in Recent; Ctrl+Enter only adds it to the plan',
      (t) async {
        final c = await open(t, enterSends: true);
        await type(t, 'john 3 16');
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(t);
        expect(c.lyrics.showing, isTrue);
        expect(c.lyrics.slide!.text, contains('For God so loved'));
        expect(c.lyrics.slide!.passage, 'John 3:16 · KJV');
        // It is not in the plan, only under Recent, and the box is empty for
        // what comes next.
        expect(trayOf(c).items, isEmpty);
        expect(ScriptureMemory.of(c).recents.map((r) => r.reference), [
          'John 3:16',
        ]);
        expect(
          t
              .widget<TextField>(find.byKey(const ValueKey('lyrics-search')))
              .controller!
              .text,
          isEmpty,
        );
        c.lyrics.clear();
        await settle(t);
        await type(t, 'psalm 23:1');
        await ctrlEnter(t);
        expect(
          c.lyrics.showing,
          isFalse,
          reason: 'Ctrl+Enter does not show it',
        );
        expect(trayOf(c).items.single.reference, 'Psalm 23:1');
        expect(t.takeException(), isNull);
      },
    );

    testWidgets('a tap sends; the button on the result adds it to the plan', (
      t,
    ) async {
      final c = await open(t, enterSends: true);
      await type(t, 'john 3:17');
      await t.tap(find.byKey(const ValueKey('search-hit-0')));
      await settle(t);
      expect(c.lyrics.slide!.text, contains('For God sent not his Son'));
      expect(trayOf(c).items, isEmpty, reason: 'a tap only shows it');
      c.lyrics.clear();
      await settle(t);
      await type(t, 'john 3:18');
      await t.tap(
        find.byTooltip('Add to today’s plan, without showing it').first,
      );
      await settle(t);
      expect(c.lyrics.showing, isFalse);
      expect(trayOf(c).items.last.reference, 'John 3:18');
    });

    testWidgets(
      'the switch is under the box, says what the keys do and flips them',
      (t) async {
        final c = await open(t, enterSends: true);
        expect(find.text('Enter sends to the screens'), findsOneWidget);
        // The lines saying what the keys do stay shut until the i is pressed.
        expect(
          find.byKey(const ValueKey('scripture-enter-note')),
          findsNothing,
        );
        await t.tap(find.byKey(const ValueKey('scripture-enter-help')));
        await settle(t);
        expect(
          t
              .widget<Text>(find.byKey(const ValueKey('scripture-enter-note')))
              .data,
          contains('Enter or a tap shows a passage on the screens'),
        );
        await t.tap(find.byKey(const ValueKey('scripture-enter-sends')));
        await settle(t);
        expect(c.state.bibleEnterSends, isFalse);
        expect(
          t
              .widget<Text>(find.byKey(const ValueKey('scripture-enter-note')))
              .data,
          contains('Enter or a tap adds a passage to today’s plan'),
        );
        await type(t, 'john 3 16');
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(t);
        expect(c.lyrics.showing, isFalse);
        expect(trayOf(c).items.single.reference, 'John 3:16');
        await type(t, 'john 3 17');
        await ctrlEnter(t);
        expect(c.lyrics.slide!.text, contains('For God sent not his Son'));
        // The result's button is the play button now.
        await type(t, 'john 3 18');
        expect(find.byTooltip('Send now'), findsWidgets);
      },
    );
  });

  group('typing just a verse after a passage', () {
    testWidgets('18 after John 3:16-18 means John 3:18, and says so', (
      t,
    ) async {
      final c = await open(t, enterSends: true);
      await type(t, 'john 3 16-18');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(t);
      await type(t, '17');
      expect(
        t.widget<Text>(find.byKey(const ValueKey('search-followon'))).data,
        'Showing John 3:17 · after John 3:16-18',
      );
      expect(find.text('John 3:17'), findsWidgets);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(t);
      expect(c.lyrics.slide!.text, contains('For God sent not his Son'));
      expect(c.lyrics.slide!.passage, 'John 3:17 · KJV');
      // A range, and a chapter and verse.
      await type(t, '17-18');
      expect(
        t.widget<Text>(find.byKey(const ValueKey('search-followon'))).data,
        'Showing John 3:17-18 · after John 3:17',
      );
      await type(t, '4:2');
      expect(
        t.widget<Text>(find.byKey(const ValueKey('search-followon'))).data,
        'Showing John 4:2 · after John 3:17',
      );
      expect(find.text('John 4:2'), findsWidgets);
    });

    testWidgets('a readied passage counts, with the setting off', (t) async {
      final c = await open(t);
      await type(t, 'psalm 119:1');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(t);
      expect(c.lyrics.showing, isFalse);
      await type(t, '5');
      expect(find.text('Psalm 119:5'), findsWidgets);
      expect(find.byKey(const ValueKey('search-followon')), findsOneWidget);
    });

    testWidgets(
      'with no passage yet, or text that is not a verse, it is searched as before',
      (t) async {
        final c = await open(t, enterSends: true);
        await c.lyrics.save(
          LyricItem(
            id: 'h18',
            kind: 'song',
            title: 'Hymn 18',
            words: 'Verse 1\nWords',
          ),
        );
        await settle(t);
        await type(t, '18');
        expect(find.byKey(const ValueKey('search-followon')), findsNothing);
        expect(
          find.byKey(const ValueKey('search-library-h18')),
          findsOneWidget,
        );
        // After a passage the number is its verse, and the song is still
        // there under it, one tap away.
        await type(t, 'john 3 16');
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(t);
        await type(t, '18');
        expect(find.byKey(const ValueKey('search-followon')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('search-library-h18')),
          findsOneWidget,
        );
        // A number that is no verse of the chapter, and words, are not read as one.
        await type(t, '250');
        expect(find.byKey(const ValueKey('search-followon')), findsNothing);
        await type(t, 'love');
        expect(find.byKey(const ValueKey('search-followon')), findsNothing);
        expect(c.lyrics.slide!.passage, 'John 3:16 · KJV');
      },
    );

    testWidgets('the box hints at it once there is a passage', (t) async {
      await open(t, enterSends: true);
      expect(
        find.byKey(const ValueKey('scripture-followon-hint')),
        findsNothing,
      );
      await type(t, 'john 3 16');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(t);
      await t.tap(find.byKey(const ValueKey('scripture-enter-help')));
      await settle(t);
      expect(
        t
            .widget<Text>(find.byKey(const ValueKey('scripture-followon-hint')))
            .data,
        'Type just a verse, such as 18, to stay in John 3.',
      );
    });
  });

  group('Recents', () {
    testWidgets('the passages sent, newest first, each once, as chips', (
      t,
    ) async {
      final c = await open(t, enterSends: true);
      for (final q in ['john 3 16', 'psalm 23', 'john 3 16', 'romans 8 28']) {
        await type(t, q);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(t);
      }
      expect(
        [for (final r in ScriptureMemory.of(c).recents) r.reference],
        ['Romans 8:28', 'John 3:16', 'Psalm 23'],
      );
      expect(find.byKey(const ValueKey('recent-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('recent-3')), findsNothing);
      c.lyrics.clear();
      await settle(t);
      await t.tap(find.byKey(const ValueKey('recent-2')));
      await settle(t);
      expect(c.lyrics.slide!.passage, 'Psalm 23 · KJV');
      expect(
        ScriptureMemory.of(c).recents.first.reference,
        'Psalm 23',
        reason: 'the newest chip is the one just used',
      );
    });

    testWidgets('a chip readies instead when Enter does not send', (t) async {
      final c = await open(t);
      ScriptureMemory.of(c).sent(index.bible.read('John 3:16'));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('recent-0')));
      await settle(t);
      expect(c.lyrics.showing, isFalse);
      expect(trayOf(c).items.last.reference, 'John 3:16');
    });

    testWidgets('Clear empties Recent and the last passage, with Undo', (
      t,
    ) async {
      final c = await open(t, enterSends: true);
      for (final q in ['john 3 16', 'psalm 23']) {
        await type(t, q);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(t);
      }
      await t.tap(find.byKey(const ValueKey('scripture-enter-help')));
      await settle(t);
      expect(
        find.byKey(const ValueKey('scripture-followon-hint')),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('recent-clear')));
      await settle(t);
      expect(ScriptureMemory.of(c).recents, isEmpty);
      expect(ScriptureMemory.of(c).last, isNull);
      expect(find.byKey(const ValueKey('scripture-recents')), findsNothing);
      expect(find.text('RECENT'), findsNothing);
      // The hint about a bare verse number goes with it.
      expect(
        find.byKey(const ValueKey('scripture-followon-hint')),
        findsNothing,
      );
      expect(find.text('Recent passages cleared.'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('plan-undo')));
      await settle(t);
      expect(
        [for (final r in ScriptureMemory.of(c).recents) r.reference],
        ['Psalm 23', 'John 3:16'],
      );
      expect(ScriptureMemory.of(c).last!.reference, 'Psalm 23');
      expect(find.byKey(const ValueKey('recent-1')), findsOneWidget);
    });

    testWidgets('the x on a chip takes off just that one', (t) async {
      final c = await open(t, enterSends: true);
      for (final q in ['john 3 16', 'psalm 23', 'romans 8 28']) {
        await type(t, q);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(t);
      }
      final x = find.descendant(
        of: find.byKey(const ValueKey('recent-1')),
        matching: find.byIcon(Icons.close),
      );
      expect(find.byTooltip('Take “Psalm 23” off Recent'), findsOneWidget);
      await t.tap(x);
      await settle(t);
      expect(
        [for (final r in ScriptureMemory.of(c).recents) r.reference],
        ['Romans 8:28', 'John 3:16'],
      );
      // The last passage is left alone, so a bare number still follows on.
      expect(ScriptureMemory.of(c).last!.reference, 'Romans 8:28');
    });

    testWidgets('the x is reached with the keyboard', (t) async {
      final c = await open(t, enterSends: true);
      ScriptureMemory.of(c).sent(index.bible.read('John 3:16'));
      await settle(t);
      var reached = false;
      for (var i = 0; i < 60 && !reached; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
        final focus = FocusManager.instance.primaryFocus?.context;
        reached =
            focus != null &&
            find
                .descendant(
                  of: find.byKey(const ValueKey('recent-0')),
                  matching: find.byIcon(Icons.close),
                )
                .evaluate()
                .any(
                  (e) =>
                      focus.findAncestorWidgetOfExactType<InkWell>() ==
                          e.findAncestorWidgetOfExactType<InkWell>() ||
                      identical(focus, e),
                );
      }
      expect(reached, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(t);
      expect(ScriptureMemory.of(c).recents, isEmpty);
    });

    test('a saved passage put on the screens counts as sent', () async {
      final c = AppController(FakePort());
      await c.initialize(startTicker: false);
      addTearDown(c.dispose);
      BibleLibrary.adopt(index.bible);
      await c.lyrics.save(
        LyricItem(
          id: 'kept',
          kind: 'scripture',
          title: 'Psalm 23',
          version: 'KJV',
          verses: index.bible.read('Psalm 23').verses,
        ),
      );
      c.lyrics.show('kept', 0);
      expect(ScriptureMemory.of(c).recents.single.reference, 'Psalm 23');
      expect(ScriptureMemory.of(c).last!.reference, 'Psalm 23');
      // Pasted text from another translation is not a passage to follow on from.
      await c.lyrics.save(
        LyricItem(
          id: 'nlt',
          kind: 'scripture',
          title: 'Romans 8:28',
          version: 'NLT',
          words: 'Words.',
        ),
      );
      c.lyrics.show('nlt', 0);
      expect(ScriptureMemory.of(c).recents, hasLength(1));
    });

    test('about ten are kept, and a restart starts empty', () async {
      final c = AppController(FakePort());
      await c.initialize(startTicker: false);
      addTearDown(c.dispose);
      final memory = ScriptureMemory.of(c);
      for (var v = 1; v <= 12; v++) {
        memory.sent(index.bible.read('John 3:$v'));
      }
      expect(memory.recents, hasLength(10));
      expect(memory.recents.first.reference, 'John 3:12');
      expect(memory.recents.last.reference, 'John 3:3');
      expect(memory.last!.reference, 'John 3:12');
      // Not saved: a new app controller has nothing.
      final again = AppController(FakePort());
      await again.initialize(startTicker: false);
      addTearDown(again.dispose);
      expect(ScriptureMemory.of(again).recents, isEmpty);
      expect(ScriptureMemory.of(again).last, isNull);
    });
  });

  group('Verses per slide', () {
    Future<AppController> showing(WidgetTester t, String reference) async {
      final c = await open(t, enterSends: true);
      trayOf(c).addReady(index.bible.read(reference));
      trayOf(c).send(1);
      await settle(t);
      return c;
    }

    testWidgets('the choice is in the Look row and re-cuts what is showing', (
      t,
    ) async {
      final c = await showing(t, 'Psalm 23');
      List<LyricSlide> slides() => c.lyrics.slidesOf(c.lyrics.item!);
      expect(slides(), hasLength(3), reason: 'Fill the screen');
      // The slide of verses 5-6 is showing.
      c.lyrics.show(c.lyrics.item!.id, 2);
      expect(c.lyrics.slide!.shown, 'verses 5-6');
      await t.ensureVisible(find.byKey(const ValueKey('lyrics-look-header')));
      await t.tap(find.byKey(const ValueKey('lyrics-look-header')));
      await settle(t);
      for (final choice in ['fill', '1', '2', '3']) {
        expect(find.byKey(ValueKey('lyrics-verses-$choice')), findsOneWidget);
      }
      // The choice is lower in the column now that the Next box is above it:
      // scroll the column, as the page does for the rest.
      await t.drag(
        find.byKey(const ValueKey('lyrics-column-screens')),
        const Offset(0, -300),
      );
      await settle(t);
      await t.tap(find.byKey(const ValueKey('lyrics-verses-1')));
      await settle(t);
      expect(c.lyrics.look.versesPerSlide, '1');
      expect(slides(), hasLength(6));
      // Still on the verse that was showing, now alone.
      expect(c.lyrics.slide!.shown, 'verse 5');
      expect(find.byKey(const ValueKey('lyrics-slide-5')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('lyrics-verses-3')));
      await settle(t);
      expect(c.lyrics.slide!.shown, 'verses 4-6');
      expect(c.lyrics.index, 1);
      await t.tap(find.byKey(const ValueKey('lyrics-verses-fill')));
      await settle(t);
      expect(c.lyrics.slide!.shown, 'verses 5-6');
      expect(t.takeException(), isNull);
    });

    testWidgets(
      'it applies to the plan, search results sent and saved passages, not pasted text',
      (t) async {
        final c = await open(t, enterSends: true);
        await c.lyrics.setLook(c.lyrics.look.copyWith(versesPerSlide: '2'));
        await c.lyrics.save(
          LyricItem(
            id: 'saved',
            kind: 'scripture',
            title: 'Psalm 23',
            version: 'KJV',
            verses: index.bible.read('Psalm 23').verses,
          ),
        );
        await c.lyrics.save(
          LyricItem(
            id: 'pasted',
            kind: 'scripture',
            title: 'Psalm 23',
            version: 'NLT',
            words: 'The Lord is my shepherd.\n\nI have all that I need.',
          ),
        );
        final saved = c.lyrics.library.byId('saved')!;
        expect(c.lyrics.slidesOf(saved).map((s) => s.shown), [
          'verses 1-2',
          'verses 3-4',
          'verses 5-6',
        ]);
        final pasted = c.lyrics.library.byId('pasted')!;
        expect(c.lyrics.slidesOf(pasted), hasLength(2));
        expect(c.lyrics.slidesOf(pasted).first.passage, isEmpty);
        // From the search box.
        await type(t, 'psalm 23');
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(t);
        expect(c.lyrics.slide!.shown, 'verses 1-2');
        // The Library line says how many slides it makes.
        c.lyrics.clear();
        await settle(t);
        expect(saved.summaryFor('2'), 'KJV · 3 slides');
      },
    );

    test('it travels in a backup like the other Look settings', () async {
      final c = AppController(FakePort());
      await c.initialize(startTicker: false);
      addTearDown(c.dispose);
      // Like the rest of the look, it is in a backup that has stored songs.
      await c.lyrics.save(
        LyricItem(id: 's', kind: 'song', title: 'S', words: 'Words'),
      );
      await c.lyrics.setLook(c.lyrics.look.copyWith(versesPerSlide: '3'));
      final backup = exportBackup(c.state, c.now);
      expect(backup, contains('"versesPerSlide": "3"'));
      await c.lyrics.setLook(c.lyrics.look.copyWith(versesPerSlide: 'fill'));
      expect(await c.restoreBackup(importBackup(backup, c.now)), isTrue);
      expect(c.lyrics.look.versesPerSlide, '3');
      // A backup made before the setting reads as Fill the screen.
      final old = backup.replaceAll('"versesPerSlide": "3",', '');
      expect(old, isNot(contains('versesPerSlide')));
      expect(await c.restoreBackup(importBackup(old, c.now)), isTrue);
      expect(c.lyrics.look.versesPerSlide, 'fill');
    });
  });

  group('walking on past the passage', () {
    testWidgets(
      'Next and Previous move on from the passage and the page says so',
      (t) async {
        final c = await open(t, enterSends: true);
        await c.lyrics.setLook(c.lyrics.look.copyWith(versesPerSlide: '1'));
        trayOf(c).addReady(index.bible.read('Zechariah 1:9-10'));
        trayOf(c).send(1);
        await settle(t);
        final status = find.byKey(const ValueKey('lyrics-status'));
        expect(t.widget<Text>(status).data, 'Zechariah 1:9-10 · verse 9');
        expect(find.byKey(const ValueKey('lyrics-beyond')), findsNothing);
        await t.tap(find.byKey(const ValueKey('lyrics-next')));
        await settle(t);
        expect(t.widget<Text>(status).data, 'Zechariah 1:9-10 · verse 10');
        await t.tap(find.byKey(const ValueKey('lyrics-next')));
        await settle(t);
        expect(c.lyrics.beyond, isTrue);
        expect(t.widget<Text>(status).data, 'Zechariah 1:9-10 · verse 11');
        // A small tag on the status line; the old note is gone.
        expect(find.text('Beyond the passage'), findsOneWidget);
        expect(find.textContaining('Next and Previous carry on'), findsNothing);
        // No slide card is live or dashed next beyond the passage.
        expect(find.byKey(const ValueKey('lyrics-slide-0')), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('lyrics-next')));
        await settle(t);
        expect(c.lyrics.slide!.shown, 'verse 12');
        // The keys do the same.
        await t.tap(find.byKey(const ValueKey('lyrics-previous')));
        await t.tap(find.byKey(const ValueKey('lyrics-previous')));
        await settle(t);
        expect(c.lyrics.beyond, isFalse);
        expect(c.lyrics.slide!.shown, 'verse 10');
        expect(find.byKey(const ValueKey('lyrics-beyond')), findsNothing);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'the arrow keys step on past the end, and past it in the other direction',
      (t) async {
        final c = await open(t, enterSends: true);
        trayOf(c).addReady(index.bible.read('John 3:36'));
        trayOf(c).send(1);
        await settle(t);
        await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await settle(t);
        expect(c.lyrics.slide!.label, 'John 4:1');
        expect(c.lyrics.slide!.shown, 'verse 4:1');
        await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await settle(t);
        expect(c.lyrics.slide!.label, 'John 3:35');
        expect(c.lyrics.beyond, isTrue);
      },
    );

    test(
      'what is showing and what is next follow it, and the screens hear of it',
      () async {
        final c = AppController(FakePort());
        await c.initialize(startTicker: false);
        addTearDown(c.dispose);
        BibleLibrary.adopt(index.bible);
        final r = index.bible.read('John 3:35-36');
        c.lyrics.showTransient(
          LyricItem(
            id: 'p',
            kind: 'scripture',
            title: r.reference,
            version: 'KJV',
            verses: r.verses,
          ),
        );
        c.lyrics.next();
        expect(c.lyrics.slide!.label, 'John 4:1');
        final before = c.lyrics.field(LyricTarget.second)!['key'];
        c.lyrics.next();
        expect(c.lyrics.slide!.label, 'John 4:2');
        expect(c.lyrics.field(LyricTarget.second)!['key'], isNot(before));
        expect(c.lyrics.field(LyricTarget.second)!['beyond'], isTrue);
        expect(c.lyrics.statusLine, 'John 4:2 (beyond the passage)');
        expect(c.lyrics.nextSlide!.label, 'John 4:3');
        // Slides and timer: the words and what comes next.
        await c.screens.setShow('stage', 'monitor');
        final monitor = c.lyrics.confidenceField()!;
        expect(
          monitor['text'],
          startsWith('(Though Jesus himself baptized not'),
        );
        expect(monitor['reference'], 'John 4:2 · KJV');
        expect((monitor['next'] as Map)['label'], 'John 4:3');
        // Clear takes it all away.
        c.lyrics.clear();
        expect(c.lyrics.beyond, isFalse);
        expect(c.lyrics.slide, isNull);
      },
    );

    test('at the very end of the Bible Next stays where it is', () async {
      final c = AppController(FakePort());
      await c.initialize(startTicker: false);
      addTearDown(c.dispose);
      BibleLibrary.adopt(index.bible);
      final r = index.bible.read('Revelation 22:21');
      c.lyrics.showTransient(
        LyricItem(
          id: 'p',
          kind: 'scripture',
          title: r.reference,
          version: 'KJV',
          verses: r.verses,
        ),
      );
      c.lyrics.next();
      expect(c.lyrics.slide!.label, 'Revelation 22:21');
      expect(c.lyrics.beyond, isFalse);
      expect(c.lyrics.nextSlide, isNull);
    });

    testWidgets(
      '+ next verse and Whole chapter still widen the passage that was asked for',
      (t) async {
        final c = await open(t, enterSends: true);
        trayOf(c).addReady(index.bible.read('Psalm 23:1-2'));
        trayOf(c).send(1);
        await settle(t);
        expect(c.lyrics.slide!.passage, 'Psalm 23:1-2 · KJV');
        await t.tap(find.byKey(const ValueKey('plan-next-1')));
        await settle(t);
        expect(c.lyrics.slide!.passage, 'Psalm 23:1-3 · KJV');
        expect(c.lyrics.beyond, isFalse);
        await t.tap(find.byKey(const ValueKey('plan-chapter-1')));
        await settle(t);
        expect(c.lyrics.slide!.passage, 'Psalm 23 · KJV');
        expect(c.lyrics.slide!.shown, 'verses 1-3', reason: 'the slide stays');
      },
    );
  });

  group('Paste from another translation', () {
    testWidgets(
      'the Add row is + Song and + Announcement; the Bible tab has the paste button',
      (t) async {
        final c = await open(t, enterSends: true);
        expect(find.byKey(const ValueKey('lyrics-add-song')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('lyrics-add-announcement')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('lyrics-add-scripture')),
          findsNothing,
        );
        expect(find.text('+ Bible verses'), findsNothing);
        expect(
          find.byKey(const ValueKey('lyrics-paste-translation')),
          findsNothing,
        );
        await t.tap(find.byKey(const ValueKey('lyrics-tab-scripture')));
        await settle(t);
        expect(find.text('Paste from another translation'), findsOneWidget);
        expect(
          find.textContaining('paste one from another translation'),
          findsOneWidget,
        );
        await t.tap(find.byKey(const ValueKey('lyrics-paste-translation')));
        await settle(t);
        expect(find.text('Paste from another translation'), findsWidgets);
        expect(
          find.byKey(const ValueKey('lyrics-editor-pasted-intro')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('lyrics-editor-source')),
          findsNothing,
        );
        await t.enterText(
          find.byKey(const ValueKey('lyrics-editor-title')),
          'Romans 8:28',
        );
        await t.enterText(
          find.byKey(const ValueKey('lyrics-editor-version')),
          'NLT',
        );
        await t.enterText(
          find.byKey(const ValueKey('lyrics-editor-words')),
          'We know that God causes everything to work together.',
        );
        await t.tap(find.byKey(const ValueKey('lyrics-editor-save')));
        await settle(t);
        final item = c.state.lyrics.items.firstWhere(
          (i) => i.kind == 'scripture',
        );
        expect(item.version, 'NLT');
        expect(item.verses, isEmpty);
        // It shows the slides it always had, whatever Verses per slide says.
        await c.lyrics.setLook(c.lyrics.look.copyWith(versesPerSlide: '1'));
        expect(c.lyrics.slidesOf(item).single.reference, 'Romans 8:28 · NLT');
      },
    );

    testWidgets(
      'a saved Bible verses item still has its Edit, with the KJV lookup',
      (t) async {
        final c = await open(t, enterSends: true);
        await c.lyrics.save(
          LyricItem(
            id: 'kept',
            kind: 'scripture',
            title: 'John 3:16',
            version: 'KJV',
            verses: index.bible.read('John 3:16').verses,
          ),
        );
        await settle(t);
        await t.tap(find.byKey(const ValueKey('lyrics-item-menu-kept')));
        await settle(t);
        await t.tap(find.text('Edit'));
        await settle(t);
        expect(find.text('Edit Bible verses'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('lyrics-editor-source')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('lyrics-editor-reference')),
          findsOneWidget,
        );
      },
    );
  });

  group('screenshots of the page', () {
    Future<AppController> page(
      WidgetTester t, {
      Size size = const Size(1366, 768),
      bool desktop = true,
      double textScale = 1,
    }) async {
      final c = await open(
        t,
        size: size,
        desktop: desktop,
        textScale: textScale,
        enterSends: true,
      );
      trayOf(c).addReady(index.bible.read('Matthew 6:9-13'));
      trayOf(c).send(1);
      await settle(t);
      return c;
    }

    final narrow = find.descendant(
      of: find.byKey(const ValueKey('lyrics-column-narrow')),
      matching: find.byType(Scrollable),
    );

    /// Opens the Look row and scrolls the page so Verses per slide is in
    /// view, clear of the buttons along the bottom on a phone.
    Future<void> openLook(WidgetTester t) async {
      final look = find.byKey(const ValueKey('lyrics-look-header'));
      final verses = find.byKey(const ValueKey('lyrics-verses-per-slide'));
      final phone = narrow.evaluate().isNotEmpty;
      if (phone) {
        // The strip sits in the card, built before it is in view.
        await t.ensureVisible(look);
        // Clear of the page's top bar, as a person scrolls it.
        await t.drag(narrow.first, const Offset(0, 150));
        await settle(t);
      }
      await t.tap(look);
      await settle(t);
      if (phone) {
        await t.scrollUntilVisible(verses, 200, scrollable: narrow.first);
        await t.drag(narrow.first, const Offset(0, 170));
      } else {
        await t.drag(
          find.byKey(const ValueKey('lyrics-column-screens')),
          const Offset(0, -200),
        );
      }
      await settle(t);
      expect(verses, findsOneWidget);
    }

    testWidgets('1366 x 768: a slide of four verses, Verses per slide open', (
      t,
    ) async {
      final c = await page(t);
      expect(c.lyrics.slide!.shown, 'verses 9-12');
      await openLook(t);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/slides-verses-1366.png'),
      );
    });

    testWidgets('1920 x 1080: the slide in the preview and the choice open', (
      t,
    ) async {
      await page(t, size: const Size(1920, 1080));
      await openLook(t);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/slides-verses-1920.png'),
      );
    });

    testWidgets('a phone: the slide of four verses in the preview', (t) async {
      await page(t, size: const Size(360, 780), desktop: false);
      await t.drag(narrow.first, const Offset(0, -400));
      await settle(t);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/slides-verses-phone.png'),
      );
    });

    testWidgets('a phone with text at 1.6: the Verses per slide choice open', (
      t,
    ) async {
      await page(t, size: const Size(360, 780), desktop: false, textScale: 1.6);
      await openLook(t);
      expect(t.takeException(), isNull);
      expect(
        t.getRect(find.byKey(const ValueKey('lyrics-verses-per-slide'))).right,
        lessThanOrEqualTo(360),
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/slides-verses-choice-phone-1.6.png'),
      );
    });

    testWidgets('1366 x 768: beyond the passage', (t) async {
      final c = await open(t, enterSends: true);
      trayOf(c).addReady(index.bible.read('Zechariah 1:9-10'));
      trayOf(c).send(1);
      c.lyrics.next();
      c.lyrics.next();
      await settle(t);
      expect(c.lyrics.beyond, isTrue);
      expect(find.byKey(const ValueKey('lyrics-beyond')), findsOneWidget);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/slides-beyond-1366.png'),
      );
    });

    testWidgets(
      '1366 x 768: the Bible verses tab with Paste from another translation',
      (t) async {
        final c = await open(t, enterSends: true);
        await c.lyrics.save(
          LyricItem(
            id: 'kept',
            kind: 'scripture',
            title: 'John 3:16',
            version: 'KJV',
            verses: index.bible.read('John 3:16').verses,
          ),
        );
        await c.lyrics.save(
          LyricItem(
            id: 'nlt',
            kind: 'scripture',
            title: 'Romans 8:28',
            version: 'NLT',
            words: 'We know that God causes everything to work together.',
          ),
        );
        await t.tap(find.byKey(const ValueKey('lyrics-tab-scripture')));
        await settle(t);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/slides-bible-tab-1366.png'),
        );
      },
    );

    testWidgets('a phone with text at 1.6: the Bible verses tab', (t) async {
      await open(
        t,
        size: const Size(360, 780),
        desktop: false,
        textScale: 1.6,
        enterSends: true,
      );
      // The picker is further down now that the Next box is above it.
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('lyrics-picker')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('lyrics-column-narrow')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      // The plan is above the picker: bring it clear of the bar.
      await t.drag(
        find.byKey(const ValueKey('lyrics-column-narrow')),
        const Offset(0, 120),
      );
      await t.pump();
      await t.tap(find.byKey(const ValueKey('lyrics-picker')));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('lyrics-tab-scripture')));
      await settle(t);
      expect(
        find.byKey(const ValueKey('lyrics-paste-translation')),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/slides-bible-tab-phone-1.6.png'),
      );
    });
  });
}

// ignore: non_constant_identifier_names
void BibleLibrary_reset() {}

ScriptureSearchController _controllerOf(WidgetTester t) {
  final results = t.widget<ScriptureResults>(find.byType(ScriptureResults));
  return results.controller;
}
