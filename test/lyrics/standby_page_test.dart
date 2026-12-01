import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/live/command_palette.dart';
import 'package:church_service_timer/main.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/lyric_stage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget_setup.dart';
import 'lyrics_page_test.dart' show openLyrics, settle;
import 'standby_test.dart' show logoPng;

// The Slides page's Standby row, Panic, Go back and the Next box.

ValueKey<String> k(String key) => ValueKey(key);

/// Scrolls the screens column (or the phone's one column) until [key] is
/// built and in view: its rows are in a lazy list.
Future<void> reveal(WidgetTester t, String key) async {
  final column = find.byKey(k('lyrics-column-screens')).evaluate().isNotEmpty
      ? find.byKey(k('lyrics-column-screens'))
      : find.byKey(k('lyrics-column-narrow'));
  await t.scrollUntilVisible(
    find.byKey(k(key)),
    200,
    scrollable: find
        .descendant(of: column, matching: find.byType(Scrollable))
        .first,
  );
  await t.ensureVisible(find.byKey(k(key)));
  await t.pump();
}

Future<void> openRow(WidgetTester t, String row) async {
  await reveal(t, '$row-header');
  await t.ensureVisible(find.byKey(k('$row-header')));
  await t.tap(find.byKey(k('$row-header')));
  await settle(t);
}

String? textOf(WidgetTester t, String key) =>
    t.widget<Text>(find.byKey(k(key))).data;

/// Waits for the save a slide put up started (it notes the song as used).
Future<void> settled(AppController c) async {
  for (var i = 0; i < 50 && c.busy; i++) {
    await (c.pendingWrite ??
        Future<void>.delayed(const Duration(milliseconds: 20)));
  }
}

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BibleLibrary.load();
  });

  Future<AppController> page(
    WidgetTester t, {
    Size size = const Size(1366, 768),
    bool desktop = true,
    double scale = 1,
    bool logo = false,
    String theme = 'royal_navy',
  }) async {
    final c = await openLyrics(
      t,
      size: size,
      desktop: desktop,
      textScale: scale,
      theme: theme,
    );
    await t.runAsync(() async {
      await c.commit((draft, _) {
        draft.churchName = 'Grace Chapel Kampala';
        if (logo) draft.churchLogo = logoPng();
      });
    });
    c.lyrics.selectedId = 'amazing';
    c.lyrics.show('amazing', 1);
    await settle(t);
    return c;
  }

  group('the Standby row', () {
    testWidgets('is closed to begin with and says what is chosen', (t) async {
      final c = await page(t);
      await reveal(t, 'lyrics-standby');
      expect(find.byKey(k('lyrics-standby')), findsOneWidget);
      expect(find.byKey(k('lyrics-standby-controls')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(k('lyrics-standby')),
          matching: find.text('Countdown'),
        ),
        findsOneWidget,
      );
      expect(c.lyrics.look.standby, 'countdown');
      expect(t.takeException(), isNull);
    });

    testWidgets('lists the five screens; Logo waits for a logo and says '
        'where to add one', (t) async {
      final c = await page(t);
      await openRow(t, 'lyrics-standby');
      for (final name in [
        'Logo',
        'Welcome',
        'Clock',
        'Countdown',
        'Sermon title',
      ]) {
        expect(
          find.descendant(
            of: find.byKey(k('lyrics-standby-choices')),
            matching: find.text(name),
          ),
          findsOneWidget,
          reason: name,
        );
      }
      final logo = t.widget<ChoiceChip>(find.byKey(k('lyrics-standby-logo')));
      expect(logo.onSelected, isNull, reason: 'no logo to show');
      expect(find.byKey(k('lyrics-standby-logo-hint')), findsOneWidget);
      expect(find.textContaining('Church profile'), findsWidgets);
      await t.tap(find.byKey(k('lyrics-standby-welcome')));
      await settle(t);
      expect(c.lyrics.look.standby, 'welcome');
      expect(t.takeException(), isNull);
    });

    testWidgets('with a logo, Logo can be chosen and the hint goes', (t) async {
      final c = await page(t, logo: true);
      await openRow(t, 'lyrics-standby');
      expect(find.byKey(k('lyrics-standby-logo-hint')), findsNothing);
      await t.tap(find.byKey(k('lyrics-standby-logo')));
      await settle(t);
      expect(c.lyrics.look.standby, 'logo');
    });

    testWidgets('the sermon title is typed here, and the page keys do not '
        'fire while typing', (t) async {
      final c = await page(t);
      await openRow(t, 'lyrics-standby');
      await t.tap(find.byKey(k('lyrics-sermon-title')));
      await t.pump();
      await t.enterText(find.byKey(k('lyrics-sermon-title')), 'Pray');
      await t.pump();
      expect(c.lyrics.sermonTitle, 'Pray');
      // A letter P, and Backspace, typed into the box: no panic, no go back.
      await t.sendKeyEvent(LogicalKeyboardKey.keyP);
      await t.sendKeyEvent(LogicalKeyboardKey.backspace);
      await t.pump();
      expect(c.lyrics.panicking, isFalse);
      expect(c.lyrics.showing, isTrue, reason: 'the slide stayed up');
      expect(t.takeException(), isNull);
    });
  });

  group('Panic and Go back', () {
    testWidgets('are in the strip of four, under Previous and Next', (t) async {
      await page(t);
      final row = find.byKey(k('lyrics-safety'));
      expect(row, findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.text('Backspace')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('P')),
        findsOneWidget,
      );
      // Under Previous and Next, the same width.
      final four = t.getRect(find.byKey(k('lyrics-transport')));
      final two = t.getRect(row);
      expect(two.top, greaterThan(four.bottom));
      expect(two.left, moreOrLessEquals(four.left));
      expect(two.right, moreOrLessEquals(four.right));
    });

    testWidgets('P puts the safe screen up, Backspace brings the slide '
        'back', (t) async {
      final c = await page(t, logo: true);
      await t.sendKeyEvent(LogicalKeyboardKey.keyP);
      await settle(t);
      expect(c.lyrics.panicking, isTrue);
      expect(c.lyrics.standbyKind, 'logo');
      expect(find.byKey(k('lyrics-status')), findsOneWidget);
      expect(
        (t.widget<Text>(find.byKey(k('lyrics-status')))).data,
        'Panic · Logo',
      );
      await t.sendKeyEvent(LogicalKeyboardKey.backspace);
      await settle(t);
      expect(c.lyrics.panicking, isFalse);
      expect(c.lyrics.index, 1);
      expect(t.takeException(), isNull);
    });

    testWidgets('the buttons do the same; Go back is off with nothing to go '
        'back to', (t) async {
      final c = await openLyrics(t);
      c.lyrics.selectedId = 'amazing';
      await settle(t);
      TextButton button(String key) => t.widget<TextButton>(find.byKey(k(key)));
      expect(button('lyrics-back').onPressed, isNull);
      expect(button('lyrics-panic').onPressed, isNotNull);
      await t.tap(find.byKey(k('lyrics-panic')));
      await settle(t);
      expect(c.lyrics.panicking, isTrue);
      expect(button('lyrics-back').onPressed, isNotNull);
      await t.tap(find.byKey(k('lyrics-back')));
      await settle(t);
      expect(c.lyrics.panicking, isFalse);
      expect(button('lyrics-back').onPressed, isNull);
    });

    testWidgets('Clear after a panic shows the chosen standby, and Esc '
        'works while panicking', (t) async {
      final c = await page(t);
      await t.runAsync(
        () => c.lyrics.setLook(c.lyrics.look.copyWith(standby: 'clock')),
      );
      await t.sendKeyEvent(LogicalKeyboardKey.keyP);
      await settle(t);
      expect(c.lyrics.standbyKind, 'welcome');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      expect(c.lyrics.panicking, isFalse);
      expect(c.lyrics.standbyKind, 'clock');
      expect(c.lyrics.standingBy, isTrue);
    });
  });

  group('Commands', () {
    testWidgets('list Panic always and Go back when there is a way back, with '
        'their keys on this page', (t) async {
      final c = await openLyrics(t);
      final home = t.state<HomeState>(find.byType(Home));
      var commands = {for (final e in home.paletteCommands()) e.id: e};
      expect(commands['slides-panic']!.keys, 'P');
      expect(commands.containsKey('slides-go-back'), isFalse);
      c.lyrics.selectedId = 'amazing';
      c.lyrics.show('amazing', 0);
      await settle(t);
      commands = {for (final e in home.paletteCommands()) e.id: e};
      expect(commands['slides-go-back']!.keys, 'Backspace');
      await commands['slides-panic']!.run();
      expect(c.lyrics.panicking, isTrue);
      await home.goToPage(0);
      await settle(t);
      commands = {for (final e in home.paletteCommands()) e.id: e};
      expect(
        commands['slides-panic']!.keys,
        isNull,
        reason: 'keys are Slides only',
      );
    });
  });

  group('the Next box', () {
    testWidgets('shows what Next will put up, by its name', (t) async {
      final c = await page(t);
      expect(find.byKey(k('lyrics-next-box')), findsOneWidget);
      expect(textOf(t, 'lyrics-next-title'), 'Verse 3');
      expect(textOf(t, 'lyrics-next-detail'), 'Amazing Grace');
      expect(
        find.descendant(
          of: find.byKey(k('lyrics-next-box')),
          matching: find.byType(LyricStage),
        ),
        findsOneWidget,
      );
      await t.tap(find.byKey(k('lyrics-next')));
      await settle(t);
      expect(c.lyrics.index, 2);
      expect(textOf(t, 'lyrics-next-title'), 'Verse 4');
      await t.tap(find.byKey(k('lyrics-next')));
      await settle(t);
      expect(c.lyrics.index, 3, reason: 'the last of four');
      expect(find.byKey(k('lyrics-next-title')), findsNothing);
      expect(find.byKey(k('lyrics-next-empty')), findsOneWidget);
      expect(
        textOf(t, 'lyrics-next-empty'),
        'Nothing comes after this. Next will not change the screens.',
      );
    });

    testWidgets('with nothing up, shows what Next would start; with nothing '
        'chosen, says so', (t) async {
      final c = await openLyrics(t);
      expect(
        textOf(t, 'lyrics-next-empty'),
        startsWith('Nothing is chosen yet.'),
      );
      await t.tap(find.byKey(k('lyrics-item-holy')));
      await settle(t);
      expect(c.lyrics.selectedId, 'holy');
      expect(textOf(t, 'lyrics-next-title'), 'Holy, Holy, Holy');
      expect(textOf(t, 'lyrics-next-detail'), 'Starts with Verse 1');
    });

    testWidgets('includes the verse beyond a Bible passage', (t) async {
      final c = await page(t);
      final r = BibleLibrary.peek('KJV')!.read('Zechariah 1:9-10');
      c.lyrics.showTransient(
        LyricItem(
          id: 'p',
          kind: 'scripture',
          title: r.reference,
          version: r.version,
          verses: r.verses,
        ),
        1,
      );
      await settle(t);
      expect(
        textOf(t, 'lyrics-next-detail'),
        'After the passage you asked for',
      );
      expect(t.takeException(), isNull);
    });
  });

  group('screenshots', () {
    testWidgets('1366 high enough for it all: the Standby row, the Next box '
        'and panic showing', (t) async {
      final c = await page(t, size: const Size(1366, 900), logo: true);
      await t.runAsync(
        () => c.lyrics.setLook(c.lyrics.look.copyWith(standby: 'welcome')),
      );
      await t.tap(find.byKey(k('lyrics-panic')));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await settle(t);
      expect(c.lyrics.panicking, isTrue);
      expect(find.byKey(k('lyrics-standby')), findsOneWidget);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/standby-page-1366x900.png'),
      );
    });

    testWidgets('1366 with the Standby row open', (t) async {
      final c = await page(t, logo: true);
      await t.runAsync(
        () => c.lyrics.setLook(c.lyrics.look.copyWith(standby: 'welcome')),
      );
      await t.drag(
        find.byKey(k('lyrics-column-screens')),
        const Offset(0, -200),
      );
      await settle(t);
      await t.tap(find.byKey(k('lyrics-standby-header')));
      await settle(t);
      await t.enterText(
        find.byKey(k('lyrics-sermon-title')),
        'Walking to and fro: Zechariah 1',
      );
      await t.pump();
      await t.drag(
        find.byKey(k('lyrics-column-screens')),
        const Offset(0, -700),
      );
      await settle(t);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/standby-row-1366.png'),
      );
    });

    testWidgets('1366 at the top: panic showing, the Next box, the buttons', (
      t,
    ) async {
      final c = await page(t, logo: true);
      await t.tap(find.byKey(k('lyrics-panic')));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await settle(t);
      expect(c.lyrics.panicking, isTrue);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/standby-controls-1366.png'),
      );
    });

    testWidgets('a phone, the Standby row open and Panic showing', (t) async {
      final c = await page(
        t,
        size: const Size(360, 780),
        desktop: false,
        logo: true,
      );
      await reveal(t, 'lyrics-standby-header');
      // Clear of the page's top bar, as a person scrolls it.
      await t.drag(find.byKey(k('lyrics-column-narrow')), const Offset(0, 200));
      await settle(t);
      await t.tap(find.byKey(k('lyrics-standby-header')));
      await settle(t);
      await t.ensureVisible(find.byKey(k('lyrics-standby-try')));
      // The section, clear of the page's top bar.
      await t.drag(find.byKey(k('lyrics-column-narrow')), const Offset(0, 420));
      // Let the church logo in the bar above decode, as the other shots do.
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await settle(t);
      expect(c.lyrics.panicking, isFalse);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/standby-page-phone-row.png'),
      );
    });

    testWidgets('a phone on its side: all six buttons in one row', (t) async {
      final c = await page(
        t,
        size: const Size(780, 360),
        desktop: false,
        logo: true,
      );
      expect(
        t.getRect(find.byKey(k('lyrics-transport'))).center.dy,
        moreOrLessEquals(
          t.getRect(find.byKey(k('lyrics-safety'))).center.dy,
          epsilon: 8,
        ),
      );
      await t.tap(find.byKey(k('lyrics-panic')));
      await settle(t);
      expect(c.lyrics.panicking, isTrue);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/standby-page-phone-landscape.png'),
      );
    });

    testWidgets('a phone at the top: Next box, preview on panic, the bar', (
      t,
    ) async {
      final c = await page(
        t,
        size: const Size(360, 780),
        desktop: false,
        logo: true,
      );
      await t.tap(find.byKey(k('lyrics-panic')));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await settle(t);
      expect(c.lyrics.panicking, isTrue);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/standby-page-phone-panic.png'),
      );
    });
  });

  group('every size', () {
    testWidgets('nothing overflows with the new rows, at text scale 1 and '
        '1.6', (t) async {
      for (final (size, desktop) in const [
        (Size(360, 780), false),
        (Size(780, 360), false),
        (Size(1024, 768), true),
        (Size(1366, 768), true),
        (Size(1920, 1080), true),
      ]) {
        for (final scale in [1.0, 1.6]) {
          final c = await page(t, size: size, desktop: desktop, scale: scale);
          await t.runAsync(
            () => c.lyrics.setLook(c.lyrics.look.copyWith(standby: 'welcome')),
          );
          final why = '$size ×$scale';
          expect(t.takeException(), isNull, reason: why);
          c.lyrics.panic();
          await settle(t);
          expect(t.takeException(), isNull, reason: '$why panicking');
          // The Standby row opened.
          await reveal(t, 'lyrics-standby-header');
          await t.tap(find.byKey(k('lyrics-standby-header')));
          await settle(t);
          expect(t.takeException(), isNull, reason: '$why open');
          await t.pumpWidget(const SizedBox());
          // `settled` is for tests that wait on saves.
          await settled(c);
        }
      }
    });
  });
}
