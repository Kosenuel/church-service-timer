import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/lyric_stage.dart';
import 'package:church_service_timer/lyrics/screens_now_parts.dart';
import 'package:church_service_timer/lyrics/slides_parts.dart';
import 'package:church_service_timer/main.dart';
import 'package:church_service_timer/web_stage/web_stage_server.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/widget_setup.dart';
import 'lyrics_page_test.dart' show openLyrics, settle, home, tapTab;
import '../support/look_edit.dart';

// The tidied Slides page: one row of four buttons, a one-line status,
// Screens, Background and Look as rows that fold open, and Library tabs.
// See docs/LYRICS-DESIGN.md, "The Slides page".

ValueKey<String> k(String key) => ValueKey(key);

/// Psalm 23:1-3 as the Bible search saves it: one slide, named by its
/// reference, as the passage is.
LyricItem psalm() => LyricItem(
  id: 'psalm',
  kind: 'scripture',
  title: 'Psalm 23:1-3',
  version: 'KJV',
  verses: const [
    LyricVerse(23, 1, 'The LORD is my shepherd; I shall not want.'),
    LyricVerse(
      23,
      2,
      'He maketh me to lie down in green pastures: he leadeth me beside the still waters.',
    ),
    LyricVerse(
      23,
      3,
      'He restoreth my soul: he leadeth me in the paths of righteousness for his name’s sake.',
    ),
  ],
);

/// Whether [text] is drawn whole: as wide as it wants to be, not cut.
void expectWhole(WidgetTester t, Finder text, String reason) {
  for (final e in text.evaluate()) {
    final p = e.renderObject! as RenderParagraph;
    expect(
      p.getMaxIntrinsicWidth(double.infinity),
      lessThanOrEqualTo(p.size.width + .5),
      reason: '$reason: ${p.text.toPlainText()}',
    );
  }
}

/// The cell of the settings strip that has the keyboard, by its key.
String? focusedRow() {
  final context = FocusManager.instance.primaryFocus?.context;
  final key = context?.findAncestorWidgetOfExactType<SlidesSettingCell>()?.key;
  return key is ValueKey<String> ? key.value : null;
}

Future<void> openRow(WidgetTester t, String row) async {
  await t.ensureVisible(find.byKey(k('$row-header')));
  await t.tap(find.byKey(k('$row-header')));
  await settle(t);
}

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BibleLibrary.load();
  });

  group('the buttons', () {
    testWidgets('Previous and Next on one row, the four quiet ones in one '
        'strip, at every size and text scale', (t) async {
      for (final (size, desktop) in const [
        (Size(1366, 768), true),
        (Size(1920, 1080), true),
      ]) {
        for (final scale in [1.0, 1.6]) {
          final c = await openLyrics(
            t,
            size: size,
            desktop: desktop,
            textScale: scale,
          );
          c.lyrics.selectedId = 'amazing';
          c.lyrics.show('amazing', 1);
          await settle(t);
          final why = '$size ×$scale';
          expect(t.takeException(), isNull, reason: why);
          final previous = t.getRect(find.byKey(k('lyrics-previous')));
          final next = t.getRect(find.byKey(k('lyrics-next')));
          expect(next.top, moreOrLessEquals(previous.top), reason: why);
          expect(next.height, moreOrLessEquals(previous.height), reason: why);
          expect(next.left, greaterThan(previous.right), reason: why);
          expect(next.width, greaterThan(previous.width * 2), reason: why);
          // The strip: four equal cells at one height, under the two.
          final cells = [
            for (final b in ['clear', 'black', 'panic', 'back'])
              t.getRect(find.byKey(k('lyrics-$b'))),
          ];
          for (final r in cells) {
            expect(r.top, moreOrLessEquals(cells.first.top), reason: why);
            expect(r.height, moreOrLessEquals(cells.first.height), reason: why);
            expect(r.width, moreOrLessEquals(cells.first.width), reason: why);
            expect(r.top, greaterThan(next.bottom), reason: why);
          }
          await t.pumpWidget(const SizedBox());
        }
      }
    });

    testWidgets('on a phone the six buttons are along the bottom, as before', (
      t,
    ) async {
      for (final (size, scale) in const [
        (Size(360, 780), 1.0),
        (Size(360, 780), 1.6),
        (Size(780, 360), 1.0),
        (Size(1024, 768), 1.0),
      ]) {
        final c = await openLyrics(
          t,
          size: size,
          desktop: false,
          textScale: scale,
        );
        c.lyrics.show('amazing', 1);
        await settle(t);
        final why = '$size ×$scale';
        expect(t.takeException(), isNull, reason: why);
        final rects = [
          for (final b in ['previous', 'next', 'clear', 'black'])
            t.getRect(find.byKey(k('lyrics-$b'))),
        ];
        for (final r in rects) {
          expect(r.top, moreOrLessEquals(rects.first.top), reason: why);
          expect(r.height, moreOrLessEquals(rects.first.height), reason: why);
        }
        for (var i = 1; i < rects.length; i++) {
          expect(rects[i].left, greaterThan(rects[i - 1].right), reason: why);
        }
        for (final i in [0, 2, 3]) {
          expect(rects[1].width, greaterThan(rects[i].width), reason: why);
        }
        await t.pumpWidget(const SizedBox());
      }
    });

    testWidgets('show their keys on a computer', (t) async {
      await openLyrics(t);
      final go = find.byKey(k('lyrics-transport'));
      final strip = find.byKey(k('lyrics-safety'));
      for (final (row, word) in [
        (go, 'Previous'),
        (go, 'Next'),
        (strip, 'Clear'),
        (strip, 'Black'),
        (strip, 'Panic'),
        (strip, 'Go back'),
      ]) {
        expect(
          find.descendant(of: row, matching: find.text(word)),
          findsOneWidget,
          reason: word,
        );
      }
      for (final (row, key) in [
        (go, 'Space'),
        (strip, 'Esc'),
        (strip, 'B'),
        (strip, 'P'),
        (strip, 'Backspace'),
      ]) {
        expect(
          find.descendant(of: row, matching: find.text(key)),
          findsOneWidget,
          reason: key,
        );
      }
      // On a phone there are no key hints.
      await t.pumpWidget(const SizedBox());
      await openLyrics(
        t,
        size: const Size(360, 780),
        desktop: false,
        textScale: 1.6,
      );
      expect(
        find.descendant(
          of: find.byKey(k('lyrics-bar')),
          matching: find.text('Esc'),
        ),
        findsNothing,
      );
    });

    testWidgets('Black shows as lit while the screens are black', (t) async {
      final c = await openLyrics(t);
      c.lyrics.show('amazing', 0);
      await settle(t);
      await t.tap(find.byKey(k('lyrics-black')));
      await settle(t);
      expect(c.lyrics.black, isTrue);
      final black = t.widget<TextButton>(find.byKey(k('lyrics-black')));
      expect(
        black.style?.backgroundColor?.resolve({})?.a,
        greaterThan(0),
        reason: 'filled, as the one in force',
      );
      final handle = t.ensureSemantics();
      expect(
        t.getSemantics(find.byKey(k('lyrics-black'))),
        isSemantics(isToggled: true, hasToggledState: true),
      );
      handle.dispose();
    });
  });

  group('the status line', () {
    testWidgets('is one line and names a Bible passage once', (t) async {
      final c = await openLyrics(t, size: const Size(360, 780), desktop: false);
      await c.lyrics.save(psalm());
      c.lyrics.show('psalm', 0);
      await settle(t);
      final status = find.byKey(k('lyrics-status'));
      // On a phone the status is a scroll down: the picture, Next box and plan
      // come first.
      await t.scrollUntilVisible(
        status,
        200,
        scrollable: find
            .descendant(
              of: find.byKey(k('lyrics-column-narrow')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      // It used to read "Psalm 23:1-3 · Psalm 23:1-3 · on full screen…".
      expect(c.lyrics.statusLine, 'Psalm 23:1-3');
      // The passage asked for, and the verses showing.
      expect(t.widget<Text>(status).data, 'Psalm 23:1-3 · verses 1-3');
      expect(t.widget<Text>(status).maxLines, 1);
      expect(t.widget<Text>(status).softWrap, isFalse);

      c.lyrics.show('amazing', 1);
      await settle(t);
      expect(t.widget<Text>(status).data, 'Amazing Grace · Verse 2');
      expect(t.widget<Text>(find.byKey(k('lyrics-position'))).data, '2 of 4');
      c.lyrics.toggleBlack();
      await settle(t);
      expect(t.widget<Text>(status).data, 'Black on the screens');
      c.lyrics.toggleBlack();
      await t.runAsync(() async {
        await c.screens.setShow('room', 'timer');
        await c.screens.setShow('web', 'timer');
      });
      await settle(t);
      expect(
        t.widget<Text>(status).data,
        'Amazing Grace · Verse 2 · on no screen',
      );
      expect(t.takeException(), isNull);
    });

    test('a slide named like its item is not named twice', () async {
      final c = AppController(FakePort());
      await c.initialize(startTicker: false);
      String line(LyricItem item, [int i = 0]) {
        c.lyrics.showTransient(item, i);
        return c.lyrics.statusLine;
      }

      expect(line(psalm()), 'Psalm 23:1-3');
      expect(
        line(
          LyricItem(
            id: 'p',
            kind: 'scripture',
            title: 'Psalm 23',
            words: 'The Lord is my shepherd.\n\nHe restoreth my soul.',
          ),
          1,
        ),
        'Psalm 23 (2)',
      );
      expect(
        line(
          LyricItem(
            id: 'a',
            kind: 'announcement',
            title: 'Harvest lunch',
            words: 'All welcome',
          ),
        ),
        'Harvest lunch · Announcement',
      );
      expect(
        line(LyricItem(id: 's', kind: 'song', title: 'Holy', words: 'Holy')),
        'Holy · Slide 1',
      );
      c.dispose();
    });
  });

  // Tall, so every row and its controls are built without scrolling.
  const tall = Size(1366, 1700);

  group('the strip of settings', () {
    testWidgets('Background and Look start closed, open in place one at a '
        'time, and are not remembered', (t) async {
      final c = await openLyrics(t, size: tall, running: false);
      for (final row in ['lyrics-background-row', 'lyrics-look']) {
        expect(find.byKey(k('$row-header')), findsOneWidget);
        expect(find.byKey(k('$row-body')), findsNothing, reason: row);
      }
      // Closed, each says what is chosen.
      expect(find.text('Mountain dusk'), findsOneWidget);
      expect(
        find.text('Dim 40% · Medium · Centre · Gentle · Countdown'),
        findsOneWidget,
      );

      await openRow(t, 'lyrics-background-row');
      expect(find.byKey(k('lyrics-background-row-body')), findsOneWidget);
      await openRow(t, 'lyrics-look');
      expect(find.byKey(k('lyrics-look-body')), findsOneWidget);
      expect(
        find.byKey(k('lyrics-background-row-body')),
        findsNothing,
        reason: 'one section at a time',
      );
      expect(t.takeException(), isNull);

      // Kept in memory while the app runs, never saved: a section that was
      // open is still open on coming back, and nothing is written.
      await home(t).goToPage(0);
      await settle(t);
      await home(t).goToPage(lyricsPage);
      await settle(t);
      expect(c.state.slidesOpen, isEmpty);
      expect(
        find.byKey(k('lyrics-look-body')),
        findsOneWidget,
        reason: 'still open while the app is',
      );
      await openRow(t, 'lyrics-look');
      expect(find.byKey(k('lyrics-look-body')), findsNothing);

      // Not in a backup, and the tab is still kept apart.
      final backup = exportBackup(c.state, c.now);
      expect(backup, isNot(contains('slidesOpen')));
      expect(backup, isNot(contains('slidesTab')));
    });

    test(
      'saved data from before the rows, or odd values, read as closed',
      () async {
        final c = AppController(FakePort());
        await c.initialize(startTicker: false);
        final before = c.state.toJson()
          ..remove('slidesOpen')
          ..remove('slidesTab');
        c.dispose();
        final fresh = AppState.fromJson(before);
        expect(fresh.slidesOpen, isEmpty);
        expect(fresh.slidesTab, 'all');
        final json = fresh.toJson()
          ..['slidesOpen'] = ['look', 'nonsense', 3, null]
          ..['slidesTab'] = 'videos';
        final odd = AppState.fromJson(json);
        expect(odd.slidesOpen, {'look'});
        expect(odd.slidesTab, 'all');
        final kept = AppState.fromJson(
          fresh.toJson()..['slidesTab'] = 'announcement',
        );
        expect(kept.slidesTab, 'announcement');
      },
    );

    testWidgets('the Look row sums up the look as it is, and keeps every '
        'control', (t) async {
      final c = await openLyrics(t, size: tall, running: false);
      await c.lyrics.setLook(
        c.lyrics.look.edited(
          dim: 50,
          size: 'l',
          align: 'left',
          motion: 'still',
          chip: false,
        ),
      );
      await settle(t);
      expect(find.text('Dim 50% · Large · Left · Still'), findsOneWidget);
      await openRow(t, 'lyrics-look');
      for (final control in [
        'lyrics-dim',
        'lyrics-size',
        'lyrics-align',
        'lyrics-motion',
        'lyrics-chip-toggle',
      ]) {
        expect(find.byKey(k(control)), findsOneWidget, reason: control);
      }
      await t.tap(find.byKey(k('lyrics-chip-toggle')));
      await settle(t);
      expect(c.lyrics.look.chip, isTrue);
      await t.tap(find.text('S'));
      await settle(t);
      expect(c.lyrics.look.songs.size, 's');
      expect(
        find.text('Dim 50% · Small · Left · Still · Countdown'),
        findsOneWidget,
      );
      // Linen is never dimmed, and the row says so.
      await c.lyrics.setLook(c.lyrics.look.edited(background: 'linen'));
      await settle(t);
      expect(
        find.text('Not dimmed · Small · Left · Still · Countdown'),
        findsOneWidget,
      );
      expect(
        lyricLookSummary(const LyricsLook()),
        'Dim 70% · Medium · Centre · Gentle · Countdown',
      );
    });

    testWidgets('the background picker keeps its groups as chips, and the row '
        'names what is chosen', (t) async {
      final c = await openLyrics(t, size: tall, running: false);
      await openRow(t, 'lyrics-background-row');
      for (final g in ['designs', 'nature', 'people', 'yours']) {
        expect(find.byKey(k('lyrics-bg-group-$g')), findsOneWidget);
      }
      // The current background's group shows first.
      for (final id in lyricDrawnBackgrounds.keys) {
        expect(find.byKey(k('lyrics-bg-$id')), findsOneWidget, reason: id);
      }
      await t.tap(find.byKey(k('lyrics-bg-group-nature')));
      await settle(t);
      expect(find.byKey(k('lyrics-bg-aurora')), findsNothing);
      await t.ensureVisible(find.byKey(k('lyrics-bg-photo:candle')));
      await t.tap(find.byKey(k('lyrics-bg-photo:candle')));
      await settle(t);
      expect(c.lyrics.look.songs.background, 'photo:candle');
      expect(
        find.descendant(
          of: find.byKey(k('lyrics-background-row-header')),
          matching: find.text('Candle'),
        ),
        findsOneWidget,
      );
      await t.tap(find.byKey(k('lyrics-bg-group-people')));
      await settle(t);
      expect(
        find.byKey(k('lyrics-bg-photo:worship-crowd-hands')),
        findsOneWidget,
      );
      await t.tap(find.byKey(k('lyrics-bg-group-yours')));
      await settle(t);
      expect(find.byKey(k('lyrics-bg-own')), findsOneWidget);
      expect(find.byKey(k('lyrics-photo-credits')), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('Screens is one row: the groups showing slides, and Screens', (
      t,
    ) async {
      final c = await openLyrics(t, size: tall, running: false);
      final header = find.byKey(k('lyrics-screens-row-header'));
      expect(
        find.descendant(
          of: header,
          matching: find.text('Church Auditorium · Web Screens'),
        ),
        findsOneWidget,
      );
      // The old Send to chips are gone.
      expect(find.byKey(k('lyrics-send-stage')), findsNothing);
      expect(find.byKey(k('lyrics-send-note')), findsNothing);
      await openRow(t, 'lyrics-screens-row');
      expect(find.byKey(k('lyrics-send-note')), findsOneWidget);
      expect(find.byKey(k('lyrics-open-screens')), findsOneWidget);
      await t.runAsync(() => c.screens.setShow('stage', 'monitor'));
      await settle(t);
      expect(
        find.descendant(
          of: header,
          matching: find.text(
            'Church Auditorium · Stage Screens (with the timer) · Web Screens',
          ),
        ),
        findsOneWidget,
      );
      await t.runAsync(() async {
        await c.screens.setShow('room', 'timer');
        await c.screens.setShow('web', 'timer');
        await c.screens.setShow('stage', 'timer');
      });
      await settle(t);
      expect(
        find.descendant(of: header, matching: find.text('None showing slides')),
        findsOneWidget,
      );
      // One tap fixes it, in the row and beside the status line.
      expect(find.byKey(k('lyrics-fix-groups')), findsOneWidget);
      expect(find.byKey(k('lyrics-fix-groups-top')), findsOneWidget);
      await t.runAsync(() async {
        await t.tap(find.byKey(k('lyrics-fix-groups')));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await settle(t);
      expect(c.screens.groupOf(thisScreenKey).show, 'slides');
      expect(find.byKey(k('lyrics-fix-groups')), findsNothing);
    });

    testWidgets('Tab reaches the rows, Enter and Space open and close them, '
        'and a screen reader hears which', (t) async {
      final handle = t.ensureSemantics();
      final c = await openLyrics(t, size: tall);
      await t.tap(find.byKey(k('lyrics-item-amazing')));
      await settle(t);
      c.lyrics.show('amazing', 1);
      await settle(t);
      expect(
        t.getSemantics(find.byKey(k('lyrics-look-header'))),
        isSemantics(isButton: true, hasExpandedState: true, isExpanded: false),
      );
      // Tab, as a person would, until the Look row has the keyboard.
      for (var i = 0; i < 80 && focusedRow() != 'lyrics-look'; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
      }
      expect(focusedRow(), 'lyrics-look');
      expect(slidesFoldHasFocus(), isTrue);

      // Space opens it, and does not move the slides on.
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await settle(t);
      expect(find.byKey(k('lyrics-look-body')), findsOneWidget);
      expect(c.lyrics.index, 1, reason: 'Space opened the row');
      expect(
        t.getSemantics(find.byKey(k('lyrics-look-header'))),
        isSemantics(hasExpandedState: true, isExpanded: true),
      );
      // Enter closes it.
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(t);
      expect(find.byKey(k('lyrics-look-body')), findsNothing);
      expect(c.lyrics.index, 1);
      // The arrows, Esc and B still work with the row focused.
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await settle(t);
      expect(c.lyrics.index, 2);
      await t.sendKeyEvent(LogicalKeyboardKey.keyB);
      await settle(t);
      expect(c.lyrics.black, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.keyB);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      expect(c.lyrics.showing, isFalse);
      // So does / for the search box, and typing there is only typing.
      await t.sendKeyEvent(LogicalKeyboardKey.slash);
      await settle(t);
      expect(focusedRow(), isNull);
      for (final key in [
        LogicalKeyboardKey.keyB,
        LogicalKeyboardKey.space,
        LogicalKeyboardKey.arrowRight,
      ]) {
        await t.sendKeyEvent(key);
        await settle(t);
      }
      expect(c.lyrics.black, isFalse);
      expect(c.lyrics.showing, isFalse);
      handle.dispose();
    });
  });

  group('Library tabs', () {
    testWidgets('full names; a remembered tab; an empty state for each; '
        'search covers every kind', (t) async {
      final c = await openLyrics(t, running: false);
      final tabs = find.byKey(k('lyrics-tabs'));
      for (final name in [
        'Songs',
        'Bible verses',
        'Announcements',
        'Sermons',
        'All',
      ]) {
        expect(
          find.descendant(of: tabs, matching: find.text(name)),
          findsOneWidget,
        );
      }
      expectWhole(
        t,
        find.descendant(of: tabs, matching: find.byType(RichText)),
        '1366',
      );
      // All, to begin with: nothing is hidden from an existing library.
      for (final id in ['amazing', 'holy', 'well']) {
        expect(find.byKey(k('lyrics-item-$id')), findsOneWidget);
      }
      await tapTab(t, 'scripture');
      await settle(t);
      expect(find.byKey(k('lyrics-item-amazing')), findsNothing);
      expect(find.textContaining('No Bible verses saved yet'), findsOneWidget);
      expect(c.state.slidesTab, 'scripture');
      await tapTab(t, 'announcement');
      await settle(t);
      expect(find.textContaining('No announcements yet'), findsOneWidget);
      await tapTab(t, 'song');
      await settle(t);
      expect(find.byKey(k('lyrics-item-holy')), findsOneWidget);
      await c.lyrics.save(psalm());
      await settle(t);
      expect(find.byKey(k('lyrics-item-psalm')), findsNothing);
      await tapTab(t, 'scripture');
      await settle(t);
      expect(find.byKey(k('lyrics-item-psalm')), findsOneWidget);
      expect(find.byKey(k('lyrics-item-holy')), findsNothing);

      // A search finds songs from the Bible verses tab.
      await t.enterText(find.byKey(k('lyrics-search')), 'grace');
      await settle(t);
      expect(find.byKey(k('search-library-amazing')), findsOneWidget);
      expect(find.byKey(k('lyrics-tabs')), findsNothing);
      await t.enterText(find.byKey(k('lyrics-search')), '');
      await settle(t);

      // The tab comes back with the page, and stays on this device.
      await home(t).goToPage(0);
      await settle(t);
      await home(t).goToPage(lyricsPage);
      await settle(t);
      expect(find.byKey(k('lyrics-item-psalm')), findsOneWidget);
      expect(find.byKey(k('lyrics-item-amazing')), findsNothing);
      expect(AppState.fromJson(c.state.toJson()).slidesTab, 'scripture');
      expect(exportBackup(c.state, c.now), isNot(contains('slidesTab')));
    });

    testWidgets('an empty library says how to start on every tab', (t) async {
      final c = await openLyrics(t, running: false);
      for (final id in ['amazing', 'holy', 'well']) {
        await c.lyrics.delete(id);
      }
      await settle(t);
      for (final (tab, words) in [
        ('all', 'Nothing stored yet'),
        ('song', 'No songs yet'),
        ('scripture', 'No Bible verses saved yet'),
        ('announcement', 'No announcements yet'),
        ('sermon', 'No sermons yet'),
      ]) {
        await tapTab(t, tab);
        await settle(t);
        expect(
          find.descendant(
            of: find.byKey(k('lyrics-library-empty')),
            matching: find.textContaining(words),
          ),
          findsOneWidget,
          reason: tab,
        );
      }
    });

    testWidgets('tabs and the Add row fit a phone with large text, and on a '
        'phone the sheet searches every kind', (t) async {
      final c = await openLyrics(
        t,
        size: const Size(360, 780),
        desktop: false,
        textScale: 1.6,
        running: false,
      );
      // The Next box sits above the picker now, which at this size is
      // further down the page: scroll to it.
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
      // The plan is above the picker: bring it clear of the bar.
      await t.drag(find.byKey(k('lyrics-column-narrow')), const Offset(0, 120));
      await t.pump();
      await t.tap(find.byKey(k('lyrics-picker')));
      await settle(t);
      expect(t.takeException(), isNull);
      final tabs = find.byKey(k('lyrics-tabs'));
      expect(tabs, findsOneWidget);
      // They scroll sideways rather than squeeze or cut a name.
      expectWhole(
        t,
        find.descendant(of: tabs, matching: find.byType(RichText)),
        'phone ×1.6',
      );
      await t.ensureVisible(find.byKey(k('lyrics-tab-song')));
      await settle(t);
      await tapTab(t, 'song');
      await settle(t);
      expect(c.state.slidesTab, 'song');
      final add = find.byKey(k('lyrics-add-row'));
      await t.ensureVisible(add);
      expectWhole(
        t,
        find.descendant(of: add, matching: find.byType(RichText)),
        'Add row',
      );
      for (final b in ['lyrics-add-song', 'lyrics-add-announcement']) {
        expect(find.byKey(k(b)), findsOneWidget);
      }
      // King James passages are found in the search box.
      expect(find.byKey(k('lyrics-add-scripture')), findsNothing);
      // Searching in the sheet finds an announcement from the Songs tab.
      await c.lyrics.save(
        LyricItem(
          id: 'harvest',
          kind: 'announcement',
          title: 'Harvest lunch',
          words: 'All welcome',
        ),
      );
      await settle(t);
      expect(find.byKey(k('lyrics-item-harvest')), findsNothing);
      await t.enterText(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byKey(k('lyrics-search')),
        ),
        'harvest',
      );
      await settle(t);
      expect(find.byKey(k('lyrics-item-harvest')), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('the Add row is one row of whole words on a computer', (
      t,
    ) async {
      for (final size in const [Size(1366, 768), Size(1920, 1080)]) {
        await openLyrics(t, size: size, running: false);
        final add = find.byKey(k('lyrics-add-row'));
        // With + Picture (0.41) the four full words do not fit the Library's
        // width, so the shorter ones are used, as on a phone.
        for (final words in ['+ Song', '+ Announce', '+ Sermon', '+ Picture']) {
          expect(
            find.descendant(of: add, matching: find.text(words)),
            findsOneWidget,
            reason: '$size $words',
          );
        }
        expectWhole(
          t,
          find.descendant(of: add, matching: find.byType(RichText)),
          '$size',
        );
        // One row.
        final song = t.getRect(find.byKey(k('lyrics-add-song')));
        for (final other in const [
          'lyrics-add-announcement',
          'lyrics-add-sermon',
          'lyrics-add-picture',
        ]) {
          expect(
            t.getRect(find.byKey(k(other))).top,
            moreOrLessEquals(song.top),
          );
        }
        await t.pumpWidget(const SizedBox());
      }
    });
  });

  testWidgets('a repeat mark shows as written on the cards, the preview, '
      'the stage screens and web screens', (t) async {
    final c = await openLyrics(t, running: false);
    await c.lyrics.save(
      LyricItem(
        id: 'work',
        kind: 'song',
        title: 'God Will Work It Out',
        words: 'Chorus\nGod will work it out _(x2)_\nOne thing I know',
      ),
    );
    await settle(t);
    await t.tap(find.byKey(k('lyrics-item-work')));
    await settle(t);
    final card = find.byKey(k('lyrics-slide-0'));
    expect(
      find.descendant(
        of: card,
        matching: find.text('God will work it out (x2)\nOne thing I know'),
      ),
      findsOneWidget,
    );
    await t.tap(card);
    await settle(t);
    const shown = 'God will work it out (x2)\nOne thing I know';
    final preview = t.widget<LyricStage>(
      find.descendant(
        of: find.byKey(k('lyrics-preview')),
        matching: find.byType(LyricStage),
      ),
    );
    expect(preview.data['text'], shown);
    for (final target in LyricTarget.values) {
      expect(c.lyrics.field(target)!['text'], shown, reason: '$target');
    }
    expect(c.stageWindowSnapshot()['lyrics']['text'], shown);
    expect(webLyrics(c.lyrics.field(LyricTarget.web)!)['text'], shown);
    // The words themselves keep what was typed.
    expect(c.state.lyrics.byId('work')!.words, contains('_(x2)_'));
  });

  testWidgets('slide cards in a row are the same height, with even gaps, '
      'and the badge never covers the slide name', (t) async {
    final c = await openLyrics(t, running: false);
    await c.lyrics.save(
      LyricItem(
        id: 'work',
        kind: 'song',
        title: 'God Will Work It Out',
        words: [
          'Before I knew my name\nbefore I drew a breath\n'
              'He was making ways for me\nNow and every day\nin every step',
          'God will work it out',
          'Oh, yes, He will',
          'Pushing past the fear\nfighting to relief\nHe is making ways\n'
              'And He won’t let me down\nnever ever leave\nstill making ways',
          'One thing I know\nOne thing I’ve found',
          'Oh',
        ].join('\n\n'),
      ),
    );
    await settle(t);
    await t.tap(find.byKey(k('lyrics-item-work')));
    await settle(t);
    await t.tap(find.byKey(k('lyrics-slide-3')));
    await settle(t);
    final rects = [
      for (var i = 0; i < 6; i++) t.getRect(find.byKey(k('lyrics-slide-$i'))),
    ];
    // Group the cards by row.
    final rows = <double, List<Rect>>{};
    for (final r in rects) {
      rows.putIfAbsent(r.top, () => []).add(r);
    }
    expect(rows.length, greaterThan(1), reason: 'more than one row');
    for (final row in rows.values) {
      expect(
        row.map((r) => r.height).toSet().length,
        1,
        reason: 'cards in one row share a height: $row',
      );
    }
    final tops = rows.keys.toList()..sort();
    for (var i = 1; i < tops.length; i++) {
      final above = rows[tops[i - 1]]!.first;
      expect(tops[i] - above.bottom, 8, reason: 'gap between rows');
    }
    // On the live card the name and the badge sit side by side.
    final live = find.byKey(k('lyrics-slide-3'));
    final badge = t.getRect(find.byKey(k('lyrics-on-screens-badge')));
    final name = t.getRect(
      find.descendant(of: live, matching: find.text('SLIDE 4')),
    );
    expect(name.right, lessThanOrEqualTo(badge.left));
  });

  testWidgets('the keys are a quiet line under the slides, two at most', (
    t,
  ) async {
    await openLyrics(t);
    await t.tap(find.byKey(k('lyrics-item-amazing')));
    await settle(t);
    final tip = find.byKey(k('lyrics-tip'));
    // Today's plan is above the slides: the keys are a scroll down.
    await t.scrollUntilVisible(
      tip,
      200,
      scrollable: find
          .descendant(
            of: find.byKey(k('lyrics-column-slides')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    final slides = t.getRect(find.byKey(k('lyrics-slides')));
    expect(t.getRect(tip).top, greaterThan(slides.bottom));
    // Panic and Go back joined the line: where the column is narrow it
    // wraps to a second line (it was one line with four keys).
    expect(t.getSize(tip).height, lessThan(46));
    expect(find.textContaining('panic', findRichText: true), findsOneWidget);
    expect(find.byType(SlidesKeysLine), findsOneWidget);
  });

  group('screenshots', () {
    Future<AppController> page(
      WidgetTester t, {
      Size size = const Size(1366, 768),
      bool desktop = true,
      double scale = 1,
      String theme = 'royal_navy',
    }) async {
      final c = await openLyrics(
        t,
        size: size,
        desktop: desktop,
        textScale: scale,
        theme: theme,
      );
      c.lyrics.selectedId = 'amazing';
      c.lyrics.show('amazing', 1);
      await settle(t);
      return c;
    }

    testWidgets('1366 with Background and Look open', (t) async {
      await page(t);
      // Tapped where they are: ensureVisible would also scroll the page. The
      // rows are below the buttons and the Next box, so scroll the column.
      await t.drag(
        find.byKey(k('lyrics-column-screens')),
        const Offset(0, -150),
      );
      await settle(t);
      await t.tap(find.byKey(k('lyrics-look-header')));
      await settle(t);
      // The open Look (one line taller with its switch) is scrolled into
      // view: bring the strip back before choosing Background.
      await t.ensureVisible(find.byKey(k('lyrics-background-row-header')));
      await settle(t);
      await t.tap(find.byKey(k('lyrics-background-row-header')));
      await settle(t);
      await t.drag(
        find.byKey(k('lyrics-column-screens')),
        const Offset(0, -620),
      );
      await settle(t);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/slides-rows-open-1366.png'),
      );
    });

    testWidgets('a phone, the settings strip closed', (t) async {
      await page(t, size: const Size(360, 780), desktop: false);
      await t.ensureVisible(find.byKey(k('lyrics-look-header')));
      // The strip and what is above it, clear of the page's top bar.
      await t.drag(find.byKey(k('lyrics-column-narrow')), const Offset(0, 330));
      await settle(t);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/slides-rows-phone.png'),
      );
    });

    testWidgets('a phone with large text', (t) async {
      await page(t, size: const Size(360, 780), desktop: false, scale: 1.6);
      await t.ensureVisible(find.byKey(k('lyrics-look-header')));
      // The strip and what is above it, clear of the page's top bar.
      await t.drag(find.byKey(k('lyrics-column-narrow')), const Offset(0, 330));
      await settle(t);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/slides-phone-large-text.png'),
      );
    });

    testWidgets('a light theme at 1366', (t) async {
      await page(t, theme: 'warm_ivory');
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/slides-light-1366.png'),
      );
    });
  });
}
