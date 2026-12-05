import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/widget_setup.dart';
import 'lyrics_page_test.dart' show openLyrics, settle;
import 'standby_test.dart' show logoPng;
import '../support/look_edit.dart';

// The "On the screens now" pane: state pill, slide marks, status line,
// Next box, buttons, Panic's choice and the strip of settings.
// See docs/LYRICS-DESIGN.md, "The Slides page".

ValueKey<String> k(String key) => ValueKey(key);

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

/// A song of [n] short verses, for a bar with many marks.
LyricItem longSong(int n) => LyricItem(
  id: 'long',
  kind: 'song',
  title: 'The Long Song',
  words: [
    for (var i = 1; i <= n; i++) 'Verse $i\nLine of verse $i',
  ].join('\n\n'),
);

String stateWord(WidgetTester t) =>
    t.widget<Text>(find.byKey(k('lyrics-state-text'))).data!;

/// Whether a strip button looks lit: its fill is not clear.
bool lit(WidgetTester t, String key) {
  final b = t.widget<TextButton>(find.byKey(k(key)));
  final fill = b.style?.backgroundColor?.resolve({});
  return fill != null && fill.a > 0;
}

/// The mark (by position) that is drawn lit: the taller one.
List<int> litMarks(WidgetTester t) {
  final out = <int>[];
  for (final e in find.byKey(k('lyrics-marks')).evaluate()) {
    var m = 0;
    while (true) {
      final mark = find.descendant(
        of: find.byWidget(e.widget),
        matching: find.byKey(k('lyrics-mark-$m')),
      );
      if (mark.evaluate().isEmpty) break;
      final box = find.descendant(of: mark, matching: find.byType(Container));
      if (t.getSize(box.first).height == 8) out.add(m);
      m++;
    }
  }
  return out;
}

int markCount(WidgetTester t) {
  var m = 0;
  while (find.byKey(k('lyrics-mark-$m')).evaluate().isNotEmpty) {
    m++;
  }
  return m;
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
    bool running = true,
    bool show = true,
  }) async {
    final c = await openLyrics(
      t,
      size: size,
      desktop: desktop,
      textScale: scale,
      theme: theme,
      running: running,
    );
    await t.runAsync(() async {
      await c.commit((draft, _) {
        draft.churchName = 'Grace Chapel Kampala';
        if (logo) draft.churchLogo = logoPng();
      });
    });
    c.lyrics.selectedId = 'amazing';
    if (show) c.lyrics.show('amazing', 1);
    await settle(t);
    return c;
  }

  Future<void> golden(WidgetTester t, String name) async {
    expect(t.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../goldens/$name.png'),
    );
  }

  group('the state pill', () {
    testWidgets('says LIVE, STANDBY, BLACK and STANDBY on Panic', (t) async {
      final c = await page(t, logo: true);
      expect(stateWord(t), 'LIVE');
      c.lyrics.clear();
      await settle(t);
      expect(stateWord(t), 'STANDBY');
      c.lyrics.show('amazing', 0);
      c.lyrics.toggleBlack();
      await settle(t);
      expect(stateWord(t), 'BLACK');
      c.lyrics.toggleBlack();
      c.lyrics.panic();
      await settle(t);
      expect(stateWord(t), 'STANDBY');
      expect(t.takeException(), isNull);
    });

    testWidgets('colours come from the theme, in the light theme too', (
      t,
    ) async {
      for (final theme in ['midnight_lime', 'warm_ivory']) {
        final c = await page(t, theme: theme);
        final palette = appPalettes.firstWhere((p) => p.id == theme);
        Color wordColor() =>
            t.widget<Text>(find.byKey(k('lyrics-state-text'))).style!.color!;
        expect(wordColor(), palette.error, reason: '$theme live');
        c.lyrics.clear();
        await settle(t);
        expect(wordColor(), palette.warning, reason: '$theme standby');
        c.lyrics.toggleBlack();
        await settle(t);
        expect(wordColor(), palette.muted, reason: '$theme black');
        await t.pumpWidget(const SizedBox());
      }
    });

    testWidgets('the picture is outlined only while LIVE', (t) async {
      final c = await page(t);
      Color outline() =>
          ((t.widget<Container>(
                    find.byKey(k('lyrics-preview-frame')),
                  )).decoration!
                  as BoxDecoration)
              .border!
              .top
              .color;
      expect(outline().a, greaterThan(0));
      c.lyrics.clear();
      await settle(t);
      expect(outline().a, 0);
    });

    testWidgets('the screens button names where slides go, and opens Screens', (
      t,
    ) async {
      await page(t);
      expect(
        find.descendant(
          of: find.byKey(k('lyrics-where')),
          matching: find.byType(Text),
        ),
        findsOneWidget,
      );
      expect(
        t
            .widget<Text>(
              find.descendant(
                of: find.byKey(k('lyrics-where')),
                matching: find.byType(Text),
              ),
            )
            .data,
        isNotEmpty,
      );
      expect(find.byKey(k('lyrics-groups')), findsNothing);
      await t.tap(find.byKey(k('lyrics-where')));
      await settle(t);
      expect(find.byKey(k('lyrics-groups')), findsOneWidget);
    });
  });

  group('the slide marks', () {
    testWidgets('one for each slide, the showing one lit; tap goes there', (
      t,
    ) async {
      final c = await page(t);
      final slides = c.lyrics.slidesOf(c.lyrics.item!);
      expect(markCount(t), slides.length);
      expect(litMarks(t), [1]);
      await t.tap(find.byKey(k('lyrics-mark-2')));
      await settle(t);
      expect(c.lyrics.index, 2);
      expect(litMarks(t), [2]);
      // Each names its slide, for the tooltip and a screen reader.
      final handle = t.ensureSemantics();
      expect(find.bySemanticsLabel('Go to ${slides[3].label}'), findsOneWidget);
      handle.dispose();
      expect(
        t
            .widgetList<Tooltip>(find.byType(Tooltip))
            .where((x) => x.message == slides[0].label),
        isNotEmpty,
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('with nothing showing they are the chosen item, none lit', (
      t,
    ) async {
      final c = await page(t, show: false);
      expect(
        markCount(t),
        c.lyrics.slidesOf(c.lyrics.library.byId('amazing')!).length,
      );
      expect(litMarks(t), isEmpty);
      await t.tap(find.byKey(k('lyrics-mark-0')));
      await settle(t);
      expect(c.lyrics.index, 0);
      expect(litMarks(t), [0]);
    });

    testWidgets('past the end of a passage no mark is lit', (t) async {
      final c = await page(t, show: false);
      await t.runAsync(() => c.lyrics.save(psalm()));
      await t.runAsync(
        () => c.lyrics.setLook(c.lyrics.look.edited(versesPerSlide: '1')),
      );
      c.lyrics.selectedId = 'psalm';
      c.lyrics.show('psalm', 2);
      await settle(t);
      expect(litMarks(t), [2]);
      c.lyrics.next(selected: 'psalm');
      await settle(t);
      expect(c.lyrics.beyond, isTrue);
      expect(markCount(t), 3);
      expect(litMarks(t), isEmpty);
    });

    testWidgets('more than 24 slides are grouped to 24 marks', (t) async {
      final c = await page(t, show: false);
      await t.runAsync(() => c.lyrics.save(longSong(50)));
      c.lyrics.selectedId = 'long';
      c.lyrics.show('long', 30);
      await settle(t);
      expect(markCount(t), 17, reason: '50 slides, three to a mark');
      // Slide 31 (index 30) is in the eleventh group (indices 30 to 32).
      expect(litMarks(t), [10]);
      expect(
        t
            .widgetList<Tooltip>(find.byType(Tooltip))
            .where((x) => x.message == 'Slides 31 to 33'),
        isNotEmpty,
      );
      await t.tap(find.byKey(k('lyrics-mark-3')));
      await settle(t);
      expect(c.lyrics.index, 9, reason: 'the first slide of the group');
      expect(t.takeException(), isNull);
    });

    testWidgets('exactly 24 slides keep a mark each', (t) async {
      final c = await page(t, show: false);
      await t.runAsync(() => c.lyrics.save(longSong(24)));
      c.lyrics.selectedId = 'long';
      await settle(t);
      expect(markCount(t), 24);
    });
  });

  group('the status line', () {
    testWidgets('title and part at the left, "2 of 4" at the right', (t) async {
      final c = await page(t);
      expect(
        t.widget<Text>(find.byKey(k('lyrics-status'))).data,
        'Amazing Grace · Verse 2',
      );
      expect(t.widget<Text>(find.byKey(k('lyrics-position'))).data, '2 of 4');
      expect(
        t.getRect(find.byKey(k('lyrics-status'))).right,
        lessThan(t.getRect(find.byKey(k('lyrics-position'))).left),
      );
      c.lyrics.clear();
      await settle(t);
      expect(find.byKey(k('lyrics-position')), findsNothing);
    });

    testWidgets('past a passage a "Beyond the passage" tag replaces the '
        'note', (t) async {
      final c = await page(t, show: false);
      await t.runAsync(() => c.lyrics.save(psalm()));
      await t.runAsync(
        () => c.lyrics.setLook(c.lyrics.look.edited(versesPerSlide: '1')),
      );
      c.lyrics.selectedId = 'psalm';
      c.lyrics.show('psalm', 2);
      await settle(t);
      expect(find.byKey(k('lyrics-beyond')), findsNothing);
      c.lyrics.next(selected: 'psalm');
      await settle(t);
      expect(c.lyrics.beyond, isTrue);
      expect(find.byKey(k('lyrics-beyond')), findsOneWidget);
      expect(find.text('Beyond the passage'), findsOneWidget);
      // The two-line gold note is gone; its sentence is the tag's tooltip.
      expect(find.textContaining('Next and Previous carry on'), findsNothing);
      final tip = t.widget<Tooltip>(
        find.ancestor(
          of: find.byKey(k('lyrics-beyond')),
          matching: find.byType(Tooltip),
        ),
      );
      expect(tip.message, contains('Next and Previous carry on one verse'));
      // On the same line as the title.
      expect(
        t.getRect(find.byKey(k('lyrics-beyond'))).center.dy,
        moreOrLessEquals(
          t.getRect(find.byKey(k('lyrics-status'))).center.dy,
          epsilon: 6,
        ),
      );
      c.lyrics.previous(selected: 'psalm');
      await settle(t);
      expect(find.byKey(k('lyrics-beyond')), findsNothing);
    });
  });

  group('the Next box', () {
    testWidgets('keeps its small picture, a NEXT label and the title', (
      t,
    ) async {
      await page(t);
      final box = find.byKey(k('lyrics-next-box'));
      expect(
        find.descendant(of: box, matching: find.text('NEXT')),
        findsOneWidget,
      );
      expect(
        t.widget<Text>(find.byKey(k('lyrics-next-title'))).data,
        'Verse 3',
      );
      expect(
        find.descendant(of: box, matching: find.byKey(k('lyric-stage'))),
        findsOneWidget,
      );
    });

    testWidgets('says what Next starts, and when nothing comes after', (
      t,
    ) async {
      final c = await page(t, show: false);
      expect(
        t.widget<Text>(find.byKey(k('lyrics-next-title'))).data,
        'Amazing Grace',
      );
      expect(
        t.widget<Text>(find.byKey(k('lyrics-next-detail'))).data,
        'Starts with Verse 1',
      );
      c.lyrics.show('amazing', 3);
      await settle(t);
      expect(
        t.widget<Text>(find.byKey(k('lyrics-next-empty'))).data,
        startsWith('Nothing comes after this'),
      );
    });
  });

  group('the buttons', () {
    testWidgets('Next is the big one, Previous beside it about 1 : 2.2', (
      t,
    ) async {
      await page(t);
      final prev = t.getRect(find.byKey(k('lyrics-previous')));
      final next = t.getRect(find.byKey(k('lyrics-next')));
      expect(next.height, moreOrLessEquals(prev.height));
      expect(next.width / prev.width, moreOrLessEquals(2.2, epsilon: .1));
      expect(next.left, greaterThan(prev.right));
      final strip = t.getRect(find.byKey(k('lyrics-safety')));
      expect(strip.top, greaterThan(next.bottom));
      final cells = [
        for (final b in ['clear', 'black', 'panic', 'back'])
          t.getRect(find.byKey(k('lyrics-$b'))),
      ];
      for (final r in cells) {
        expect(r.width, moreOrLessEquals(cells.first.width, epsilon: 1));
      }
    });

    testWidgets('show their keys on a computer', (t) async {
      await page(t);
      final strip = find.byKey(k('lyrics-safety'));
      for (final key in ['Esc', 'B', 'P', 'Backspace']) {
        expect(
          find.descendant(of: strip, matching: find.text(key)),
          findsOneWidget,
          reason: key,
        );
      }
      expect(
        find.descendant(
          of: find.byKey(k('lyrics-transport')),
          matching: find.text('Space'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the one in force stays lit; Go back waits for a way back', (
      t,
    ) async {
      final c = await page(t, logo: true);
      expect(lit(t, 'lyrics-clear'), isFalse);
      expect(lit(t, 'lyrics-black'), isFalse);
      expect(lit(t, 'lyrics-panic'), isFalse);
      expect(
        t.widget<TextButton>(find.byKey(k('lyrics-back'))).onPressed,
        isNotNull,
        reason: 'showing a slide put one change behind it',
      );
      await t.tap(find.byKey(k('lyrics-black')));
      await settle(t);
      expect(lit(t, 'lyrics-black'), isTrue);
      expect(lit(t, 'lyrics-clear'), isFalse);
      await t.tap(find.byKey(k('lyrics-black')));
      await t.tap(find.byKey(k('lyrics-clear')));
      await settle(t);
      expect(lit(t, 'lyrics-clear'), isTrue);
      expect(lit(t, 'lyrics-black'), isFalse);
      await t.tap(find.byKey(k('lyrics-panic')));
      await settle(t);
      expect(lit(t, 'lyrics-panic'), isTrue);
      expect(lit(t, 'lyrics-clear'), isFalse);
      // A screen reader hears the state too.
      final handle = t.ensureSemantics();
      expect(
        t.getSemantics(find.byKey(k('lyrics-panic'))),
        isSemantics(isToggled: true, hasToggledState: true),
      );
      handle.dispose();
      c.lyrics.show('amazing', 0);
      await settle(t);
      expect(lit(t, 'lyrics-panic'), isFalse);
    });

    testWidgets('Go back is off with nothing to go back to', (t) async {
      final c = await page(t, show: false);
      expect(
        t.widget<TextButton>(find.byKey(k('lyrics-back'))).onPressed,
        isNull,
      );
      c.lyrics.show('amazing', 0);
      await settle(t);
      expect(
        t.widget<TextButton>(find.byKey(k('lyrics-back'))).onPressed,
        isNotNull,
      );
    });

    testWidgets('the keys still work, and not while typing', (t) async {
      final c = await page(t, logo: true);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await settle(t);
      expect(c.lyrics.index, 2);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await settle(t);
      expect(c.lyrics.index, 1);
      await t.sendKeyEvent(LogicalKeyboardKey.keyB);
      await settle(t);
      expect(c.lyrics.black, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.keyB);
      await t.sendKeyEvent(LogicalKeyboardKey.keyP);
      await settle(t);
      expect(c.lyrics.panicking, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.backspace);
      await settle(t);
      expect(c.lyrics.panicking, isFalse);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      expect(c.lyrics.standingBy, isTrue);
      // Typed into the sermon title box: none of them fires.
      c.lyrics.show('amazing', 1);
      await settle(t);
      await t.tap(find.byKey(k('lyrics-standby-header')));
      await settle(t);
      await t.tap(find.byKey(k('lyrics-sermon-title')));
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.keyP);
      await t.sendKeyEvent(LogicalKeyboardKey.keyB);
      await t.pump();
      expect(c.lyrics.panicking, isFalse);
      expect(c.lyrics.black, isFalse);
    });
  });

  group('Panic can be held to choose what it shows', () {
    Future<void> hold(WidgetTester t, String key) async {
      final g = await t.startGesture(t.getCenter(find.byKey(k(key))));
      await t.pump(const Duration(milliseconds: 700));
      await g.up();
      await t.pump();
    }

    testWidgets('a short press still shows the panic screen', (t) async {
      final c = await page(t, logo: true);
      await t.tap(find.byKey(k('lyrics-panic')));
      await settle(t);
      expect(c.lyrics.panicking, isTrue);
      expect(c.lyrics.standbyKind, 'logo');
      expect(find.byKey(k('lyrics-panic-chooser')), findsNothing);
    });

    testWidgets('holding opens the chooser and does not fire Panic', (t) async {
      final c = await page(t, logo: true);
      await hold(t, 'lyrics-panic');
      await settle(t);
      expect(find.byKey(k('lyrics-panic-chooser')), findsOneWidget);
      for (final name in [
        'Automatic',
        'Logo',
        'Sermon title',
        'Welcome',
        'Clock',
        'Black',
      ]) {
        expect(
          find.descendant(
            of: find.byKey(k('lyrics-panic-choice-choices')),
            matching: find.text(name),
          ),
          findsOneWidget,
          reason: name,
        );
      }
      expect(c.lyrics.panicking, isFalse);
      expect(c.lyrics.index, 1, reason: 'the slide is still on the screens');
    });

    testWidgets('a right-click opens it too', (t) async {
      final c = await page(t, logo: true);
      final g = await t.startGesture(
        t.getCenter(find.byKey(k('lyrics-panic'))),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await g.up();
      await settle(t);
      expect(find.byKey(k('lyrics-panic-chooser')), findsOneWidget);
      expect(c.lyrics.panicking, isFalse);
    });

    testWidgets('choosing changes only what Panic will do', (t) async {
      final c = await page(t, logo: true);
      await hold(t, 'lyrics-panic');
      await settle(t);
      await t.tap(find.byKey(k('lyrics-panic-choice-clock')));
      await settle(t);
      expect(c.lyrics.look.panic, 'clock');
      expect(c.lyrics.panicking, isFalse);
      expect(c.lyrics.index, 1);
      expect(
        t.widget<Text>(find.byKey(k('lyrics-panic-note'))).data,
        startsWith('Panic will show Clock'),
      );
      await t.tap(find.byKey(k('lyrics-panic-done')));
      await settle(t);
      expect(find.byKey(k('lyrics-panic-chooser')), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.keyP);
      await settle(t);
      expect(c.lyrics.standbyKind, 'clock');
    });

    testWidgets('Esc closes the chooser before it clears anything', (t) async {
      final c = await page(t);
      await hold(t, 'lyrics-panic');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      expect(find.byKey(k('lyrics-panic-chooser')), findsNothing);
      expect(c.lyrics.showing, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      expect(c.lyrics.showing, isFalse);
    });

    testWidgets('the Panic button says it can be held', (t) async {
      await page(t);
      final tip = t.widget<Tooltip>(
        find.ancestor(
          of: find.byKey(k('lyrics-panic')),
          matching: find.byType(Tooltip),
        ),
      );
      expect(tip.message, contains('hold'));
    });

    testWidgets('on a phone, holding it in the bar opens the choice', (
      t,
    ) async {
      final c = await page(t, size: const Size(360, 780), desktop: false);
      await hold(t, 'lyrics-panic');
      await settle(t);
      expect(find.byKey(k('lyrics-panic-chooser')), findsOneWidget);
      expect(c.lyrics.panicking, isFalse);
      await t.tap(find.byKey(k('lyrics-panic-choice-black')));
      await settle(t);
      expect(c.lyrics.look.panic, 'black');
      await t.tap(find.byKey(k('lyrics-panic-done')));
      await settle(t);
      expect(find.byKey(k('lyrics-panic-chooser')), findsNothing);
      expect(c.lyrics.index, 1);
    });

    testWidgets('the Standby section has the same choice', (t) async {
      final c = await page(t);
      await t.tap(find.byKey(k('lyrics-standby-header')));
      await settle(t);
      await t.ensureVisible(find.byKey(k('lyrics-standby-panic-welcome')));
      await t.tap(find.byKey(k('lyrics-standby-panic-welcome')));
      await settle(t);
      expect(c.lyrics.look.panic, 'welcome');
      expect(t.takeException(), isNull);
    });
  });

  group('what each Panic choice shows', () {
    Future<AppController> choose(
      String choice, {
      bool logo = false,
      String sermon = '',
    }) async {
      final c = AppController(FakePort());
      await c.initialize(startTicker: false);
      addTearDown(c.dispose);
      await c.commit((draft, _) {
        draft.churchName = 'Grace Chapel';
        if (logo) draft.churchLogo = logoPng();
      });
      c.lyrics.setSermonTitle(sermon);
      await c.lyrics.setLook(c.lyrics.look.copyWith(panic: choice));
      return c;
    }

    test('Automatic is the order it always was', () async {
      var c = await choose('auto', logo: true, sermon: 'Hope');
      expect(c.lyrics.panicKind, 'logo');
      c = await choose('auto', sermon: 'Hope');
      expect(c.lyrics.panicKind, 'sermon');
      c = await choose('auto');
      expect(c.lyrics.panicKind, 'welcome');
    });

    test('each choice shows its own screen', () async {
      for (final (choice, kind) in [
        ('logo', 'logo'),
        ('sermon', 'sermon'),
        ('welcome', 'welcome'),
        ('clock', 'clock'),
      ]) {
        final c = await choose(choice, logo: true, sermon: 'Hope');
        c.lyrics.panic();
        expect(c.lyrics.panicking, isTrue, reason: choice);
        expect(c.lyrics.standbyKind, kind, reason: choice);
        expect(c.lyrics.standbyField(LyricTarget.second)!['kind'], kind);
      }
      final clock = await choose('clock');
      clock.lyrics.panic();
      expect(
        clock.lyrics.standbyField(LyricTarget.stage)!['clock'],
        matches(RegExp(r'^\d{1,2}:\d\d( [AP]M)?$')),
      );
    });

    test('Black puts the screens to black through the Black path', () async {
      final c = await choose('black');
      await c.lyrics.save(
        LyricItem(id: 's', kind: 'song', title: 'S', words: 'Words'),
      );
      c.lyrics.show('s', 0);
      c.lyrics.panic();
      expect(c.lyrics.black, isTrue);
      expect(c.lyrics.panicking, isTrue);
      expect(c.lyrics.slide, isNull);
      // What every screen is sent is what the Black button sends.
      expect(c.lyrics.field(LyricTarget.second)!['black'], isTrue);
      expect(c.lyrics.field(LyricTarget.stage)!['black'], isTrue);
      expect(c.lyrics.standbyField(LyricTarget.second), isNull);
      // Black again brings back a slide-less screen; Go back, the slide.
      c.lyrics.toggleBlack();
      expect(c.lyrics.black, isFalse);
      expect(c.lyrics.panicking, isFalse);
      c.lyrics.goBack();
      c.lyrics.goBack();
      expect(c.lyrics.slide, isNotNull);
    });

    test(
      'a choice that cannot be shown falls back as Automatic does',
      () async {
        var c = await choose('logo');
        expect(c.lyrics.panicKind, 'welcome', reason: 'no logo, no title');
        expect(c.lyrics.panicAvailable('logo'), isFalse);
        c = await choose('logo', sermon: 'Hope');
        expect(c.lyrics.panicKind, 'sermon');
        c = await choose('sermon');
        expect(c.lyrics.panicKind, 'welcome', reason: 'no title typed');
        c = await choose('sermon', logo: true);
        expect(c.lyrics.panicKind, 'logo');
        expect(c.lyrics.panicAvailable('sermon'), isFalse);
        expect(c.lyrics.panicAvailable('clock'), isTrue);
        expect(c.lyrics.panicAvailable('black'), isTrue);
        c.lyrics.panic();
        expect(c.lyrics.standbyKind, isNot('sermon'));
      },
    );

    testWidgets("the chooser's note says the fallback", (t) async {
      final c = await page(t);
      await t.runAsync(
        () => c.lyrics.setLook(c.lyrics.look.copyWith(panic: 'logo')),
      );
      c.lyrics.setPaneSection('panic');
      await settle(t);
      final note = t.widget<Text>(find.byKey(k('lyrics-panic-note'))).data!;
      expect(note, contains('no logo is set'));
      expect(note, contains('Panic shows Welcome instead'));
    });

    test('the Command palette entry and the P key use the choice', () async {
      final c = await choose('clock');
      c.lyrics.panic();
      expect(c.lyrics.standbyKind, 'clock');
    });
  });

  group('the choice is kept', () {
    test('it is saved, and backed up with the Standby choice', () async {
      final c = AppController(FakePort());
      await c.initialize(startTicker: false);
      addTearDown(c.dispose);
      // Like the rest of the look, it is in a backup that has stored songs.
      await c.lyrics.save(
        LyricItem(id: 's', kind: 'song', title: 'S', words: 'Words'),
      );
      expect(c.lyrics.look.panic, 'auto');
      expect(c.lyrics.look.toJson(), isNot(contains('panic')));
      await c.lyrics.setLook(c.lyrics.look.copyWith(panic: 'clock'));
      expect(LyricsLook.fromJson(c.lyrics.look.toJson()).panic, 'clock');
      expect(AppState.fromJson(c.state.toJson()).lyrics.look.panic, 'clock');
      final backup = exportBackup(c.state, c.now);
      expect(backup, contains('"panic": "clock"'));
      await c.lyrics.setLook(c.lyrics.look.copyWith(panic: 'auto'));
      expect(await c.restoreBackup(importBackup(backup, c.now)), isTrue);
      expect(c.lyrics.look.panic, 'clock');
      // A backup, or saved state, from before it reads as Automatic.
      final old = backup.replaceAll('"panic": "clock",', '');
      expect(old, isNot(contains('"panic"')));
      expect(await c.restoreBackup(importBackup(old, c.now)), isTrue);
      expect(c.lyrics.look.panic, 'auto');
      expect(LyricsLook.fromJson({'panic': 'nonsense'}).panic, 'auto');
      expect(LyricsLook.fromJson({'panic': 4}).panic, 'auto');
      expect(LyricsLook.fromJson(null).panic, 'auto');
    });

    test('screens that know nothing of it get the same snapshots', () {
      // No new field is added: Clock goes as the Clock standby already
      // does, and Black as Black does. A snapshot without a standby field,
      // as an older host sends, is left exactly as it is.
      final old = <String, dynamic>{
        'outputMode': 'Timer',
        'displayText': '12:00',
        'lyrics': {'v': 1, 'key': 'a', 'kind': 'song', 'text': 'Words'},
      };
      expect(stageResolveStandby(old), same(old));
      expect(stageStandby(old), isNull);
      final withClock = {
        ...old,
        'standby': {'kind': 'clock', 'clock': '10:42'},
      }..remove('lyrics');
      expect(stageResolveStandby(withClock)['clockFace'], isTrue);
      expect(stageResolveStandby(withClock)['displayText'], '10:42');
    });
  });

  group('the strip of settings', () {
    testWidgets('four cells with their name and value; one opens at a time', (
      t,
    ) async {
      final c = await page(t);
      for (final (key, name) in [
        ('lyrics-screens-row', 'SCREENS'),
        ('lyrics-background-row', 'BACKGROUND'),
        ('lyrics-look', 'LOOK'),
        ('lyrics-standby', 'STANDBY'),
      ]) {
        expect(
          find.descendant(of: find.byKey(k(key)), matching: find.text(name)),
          findsOneWidget,
          reason: key,
        );
        expect(find.byKey(k('$key-body')), findsNothing);
      }
      await t.tap(find.byKey(k('lyrics-look-header')));
      await settle(t);
      expect(find.byKey(k('lyrics-look-body')), findsOneWidget);
      // The open Look is scrolled into view: the strip may be above it.
      await t.ensureVisible(find.byKey(k('lyrics-standby-header')));
      await settle(t);
      await t.tap(find.byKey(k('lyrics-standby-header')));
      await settle(t);
      expect(find.byKey(k('lyrics-look-body')), findsNothing);
      expect(find.byKey(k('lyrics-standby-body')), findsOneWidget);
      expect(find.byKey(k('lyrics-standby-controls')), findsOneWidget);
      // Again closes it. (The section is tall: its header has scrolled up.)
      await t.ensureVisible(find.byKey(k('lyrics-standby-header')));
      await t.pump();
      await t.tap(find.byKey(k('lyrics-standby-header')));
      await settle(t);
      expect(find.byKey(k('lyrics-standby-body')), findsNothing);
      // Esc closes it, and the slide stays.
      await t.tap(find.byKey(k('lyrics-background-row-header')));
      await settle(t);
      expect(find.byKey(k('lyrics-background-row-body')), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      expect(find.byKey(k('lyrics-background-row-body')), findsNothing);
      expect(c.lyrics.showing, isTrue);
      expect(t.takeException(), isNull);
    });

    testWidgets('the cells show the current values, cut with an ellipsis', (
      t,
    ) async {
      final c = await page(t);
      await t.runAsync(
        () => c.lyrics.setLook(c.lyrics.look.copyWith(standby: 'welcome')),
      );
      await settle(t);
      expect(
        find.descendant(
          of: find.byKey(k('lyrics-standby')),
          matching: find.text('Welcome'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(k('lyrics-look')),
          matching: find.textContaining('Medium'),
        ),
        findsOneWidget,
      );
    });
  });

  group('fit', () {
    testWidgets('1366 x 768 with a service running: all of it in view with '
        'no scrolling, sections closed', (t) async {
      await page(t);
      final scroll = t.state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(k('lyrics-column-screens')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(scroll.position.maxScrollExtent, 0);
      for (final key in [
        'lyrics-preview',
        'lyrics-marks',
        'lyrics-status',
        'lyrics-next-box',
        'lyrics-next',
        'lyrics-safety',
        'lyrics-standby-header',
      ]) {
        expect(
          t.getRect(find.byKey(k(key))).bottom,
          lessThanOrEqualTo(768),
          reason: key,
        );
      }
    });

    testWidgets('1366 x 768 not running, past a passage, panic: still fits', (
      t,
    ) async {
      final c = await page(t, show: false);
      await t.runAsync(() => c.lyrics.save(psalm()));
      c.lyrics.selectedId = 'psalm';
      c.lyrics.show('psalm', 0);
      c.lyrics.next(selected: 'psalm');
      await settle(t);
      expect(c.lyrics.beyond, isTrue);
      final scroll = t.state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(k('lyrics-column-screens')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(scroll.position.maxScrollExtent, 0);
    });

    testWidgets('nothing overflows at any size or text scale, sections open', (
      t,
    ) async {
      for (final (size, desktop) in const [
        (Size(360, 780), false),
        (Size(780, 360), false),
        (Size(1024, 768), true),
        (Size(1366, 768), true),
        (Size(1920, 1080), true),
      ]) {
        for (final scale in [1.0, 1.6]) {
          final c = await page(t, size: size, desktop: desktop, scale: scale);
          final why = '$size ×$scale';
          expect(t.takeException(), isNull, reason: why);
          for (final section in [
            'screens',
            'background',
            'look',
            'standby',
            'panic',
          ]) {
            c.lyrics.setPaneSection(section);
            await settle(t);
            expect(t.takeException(), isNull, reason: '$why $section');
          }
          c.lyrics.setPaneSection(null);
          c.lyrics.panic();
          await settle(t);
          expect(t.takeException(), isNull, reason: '$why panic');
          c.lyrics.toggleBlack();
          await settle(t);
          expect(t.takeException(), isNull, reason: '$why black');
          await t.pumpWidget(const SizedBox());
        }
      }
    });
  });

  group('screenshots', () {
    testWidgets('1366 x 768 LIVE with a song, a service running', (t) async {
      await page(t, logo: true);
      await golden(t, 'screens-now-live-1366');
    });

    testWidgets('1366 x 768 beyond a passage', (t) async {
      final c = await page(t, show: false);
      await t.runAsync(() => c.lyrics.save(psalm()));
      await t.runAsync(
        () => c.lyrics.setLook(c.lyrics.look.edited(versesPerSlide: '1')),
      );
      c.lyrics.selectedId = 'psalm';
      c.lyrics.show('psalm', 2);
      c.lyrics.next(selected: 'psalm');
      await settle(t);
      await golden(t, 'screens-now-beyond-1366');
    });

    testWidgets('1366 x 768 cleared: STANDBY', (t) async {
      final c = await page(t, logo: true);
      await t.runAsync(
        () => c.lyrics.setLook(c.lyrics.look.copyWith(standby: 'welcome')),
      );
      c.lyrics.clear();
      await settle(t);
      await golden(t, 'screens-now-cleared-1366');
    });

    testWidgets('1366 x 768 black', (t) async {
      final c = await page(t);
      c.lyrics.toggleBlack();
      await settle(t);
      await golden(t, 'screens-now-black-1366');
    });

    testWidgets('1366 x 768 the Panic chooser open', (t) async {
      final c = await page(t, logo: true);
      await t.runAsync(
        () => c.lyrics.setLook(c.lyrics.look.copyWith(panic: 'sermon')),
      );
      c.lyrics.setPaneSection('panic');
      await settle(t);
      await golden(t, 'screens-now-panic-chooser-1366');
    });

    testWidgets('1366 x 768 panic showing', (t) async {
      final c = await page(t, logo: true);
      c.lyrics.panic();
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await settle(t);
      await golden(t, 'screens-now-panic-1366');
    });

    testWidgets('1366 x 768 a settings section open', (t) async {
      final c = await page(t);
      c.lyrics.setPaneSection('look');
      await settle(t);
      await golden(t, 'screens-now-look-open-1366');
    });

    testWidgets('phone upright', (t) async {
      await page(t, size: const Size(360, 780), desktop: false);
      await golden(t, 'screens-now-phone');
    });

    testWidgets('phone scrolled to the marks, Next box and settings', (
      t,
    ) async {
      await page(t, size: const Size(360, 780), desktop: false);
      await t.drag(
        find.byKey(k('lyrics-column-narrow')),
        const Offset(0, -330),
      );
      await settle(t);
      expect(find.byKey(k('lyrics-settings-strip')), findsOneWidget);
      await golden(t, 'screens-now-phone-strip');
    });

    testWidgets('phone at text scale 1.6', (t) async {
      await page(t, size: const Size(360, 780), desktop: false, scale: 1.6);
      await golden(t, 'screens-now-phone-1.6');
    });

    testWidgets('phone on its side', (t) async {
      await page(t, size: const Size(780, 360), desktop: false);
      await golden(t, 'screens-now-phone-landscape');
    });

    testWidgets('the light theme at 1366 x 768', (t) async {
      await page(t, theme: 'warm_ivory');
      await golden(t, 'screens-now-light-1366');
    });

    testWidgets('1920 x 1080', (t) async {
      await page(t, size: const Size(1920, 1080), logo: true);
      await golden(t, 'screens-now-live-1920');
    });
  });
}
