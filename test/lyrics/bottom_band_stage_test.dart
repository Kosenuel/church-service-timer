import 'dart:convert';
import 'dart:io';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/pairing/stage_surface.dart';
import 'package:church_service_timer/web_stage/web_page.dart';
import 'package:church_service_timer/web_stage/web_stage_server.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/widget_setup.dart';
import '../support/look_edit.dart';

/// The bottom band as a stage screen draws it, and what each kind of screen
/// is sent. See docs/LYRICS-DESIGN.md, "The bottom band (0.41)".
late Bible kjv;

const noticeText = 'The owner of the car with plate UBA 123X, please come.';

const sizes = {
  '16:9': Size(960, 540),
  '4:3': Size(800, 600),
  'phone': Size(360, 780),
};

LyricItem passage(String reference) {
  final r = kjv.read(reference);
  return LyricItem(
    id: 'p',
    kind: 'scripture',
    title: r.reference,
    version: r.version,
    verses: r.verses,
  );
}

Future<AppController> open({
  String height = 'third',
  int lines = 3,
  bool green = false,
  int opacity = 75,
}) async {
  final c = AppController(FakePort());
  await c.initialize(startTicker: false);
  addTearDown(c.dispose);
  BibleLibrary.adopt(kjv);
  await c.act(
    'load',
    value: Timeline('Sunday', const [
      Segment('Worship', 20),
      Segment('Sermon', 30),
    ], DisplaySettings()),
  );
  await c.act('start');
  await c.lyrics.save(
    LyricItem(
      id: 'grace',
      kind: 'song',
      title: 'Amazing Grace',
      words:
          'Verse 1\n’Twas grace that taught my heart to fear,\nAnd grace my fears relieved;\nHow precious did that grace appear\nThe hour I first believed.',
    ),
  );
  await c.lyrics.save(
    LyricItem(
      id: 'camp',
      kind: 'announcement',
      title: 'Picnic',
      words: 'Bring a chair and a dish.',
    ),
  );
  await c.lyrics.save(
    LyricItem(
      id: 'sermon',
      kind: 'sermon',
      title: 'The Good Shepherd',
      by: 'Pastor Samuel',
      deck: [
        const DeckSlide(layout: 'title', heading: 'The Good Shepherd'),
        DeckSlide.verse(passage('John 10:11')),
        const DeckSlide(
          layout: 'text',
          heading: 'Sign up',
          text: 'At the desk.',
        ),
      ],
    ),
  );
  await c.lyrics.setLook(
    c.lyrics.look.edited(
      place: 'band',
      bandHeight: height,
      bandLines: lines,
      bandOnGreen: green,
      bandOpacity: opacity,
    ),
  );
  return c;
}

/// What this computer's screen is sent, with a background that holds still.
Json snapshot(AppController c, {bool notice = false}) {
  final data = c.stageWindowSnapshot();
  data['lyrics'] = {
    ...data['lyrics'] as Map,
    'bg': 'mountain_dusk',
    'motion': false,
  }..remove('picture');
  if (notice)
    data['notice'] = {'id': '1', 'text': noticeText, 'speed': 'normal'};
  return data;
}

Future<void> show(
  WidgetTester t,
  Json data,
  Size size, {
  Duration run = Duration.zero,
}) async {
  setScreen(t, size);
  await t.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: MediaQuery(
        data: MediaQueryData(size: size),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: StageSurface(data: data, stale: false),
        ),
      ),
    ),
  );
  await t.pump(const Duration(milliseconds: 400));
  // Part way along a pass of the notice, so a golden shows it running.
  if (run > Duration.zero) await t.pump(run);
}

Rect rectOf(WidgetTester t, String key) => t.getRect(find.byKey(ValueKey(key)));
bool has(String key) => find.byKey(ValueKey(key)).evaluate().isNotEmpty;

bool overlap(Rect a, Rect b) =>
    a.left < b.right - .5 &&
    b.left < a.right - .5 &&
    a.top < b.bottom - .5 &&
    b.top < a.bottom - .5;

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() {
    kjv = Bible.parse(
      utf8.decode(
        gzip.decode(File('assets/bible/kjv.txt.gz').readAsBytesSync()),
      ),
    );
  });

  group('on the screen', () {
    for (final (height, lines) in [('third', 3), ('quarter', 2)]) {
      for (final e in sizes.entries) {
        testWidgets('${e.key}, a $height band: along the bottom edge, the '
            'words and the reference inside it', (t) async {
          final c = await open(height: height, lines: lines);
          c.lyrics.showTransient(passage('John 3:16-18'));
          await show(t, snapshot(c), e.value);
          final screen = Offset.zero & e.value;
          final band = rectOf(t, 'lyric-band');
          final fr = height == 'third' ? 1 / 3 : 1 / 4;
          expect(band.bottom, moreOrLessEquals(screen.bottom, epsilon: .5));
          expect(band.left, 0);
          expect(band.width, e.value.width);
          expect(band.height, moreOrLessEquals(fr * e.value.height));
          final words = rectOf(t, 'lyric-band-words');
          final ref = rectOf(t, 'lyric-band-ref');
          for (final r in [words, ref]) {
            expect(r.top, greaterThanOrEqualTo(band.top - .5));
            expect(r.bottom, lessThanOrEqualTo(band.bottom + .5));
            expect(r.left, greaterThanOrEqualTo(0));
            expect(r.right, lessThanOrEqualTo(e.value.width + .5));
          }
          expect(overlap(words, ref), isFalse);
          // The reference is at the left, with the part showing.
          expect(find.text('John 3:16-18'), findsOneWidget);
          expect(find.textContaining('KJV · verse 16'), findsOneWidget);
          // Not across the screen.
          expect(has('lyric-words'), isFalse);
          // The words are the same size on every screen of one 16:9 width.
          final u = e.value.width < e.value.height * 16 / 9
              ? e.value.width
              : e.value.height * 16 / 9;
          final text = t.widget<Text>(
            find.byKey(const ValueKey('lyric-band-words')),
          );
          expect(
            text.textSpan!.style!.fontSize,
            moreOrLessEquals(BandShape.of(height, lines).fontSize * u),
          );
          expect(t.takeException(), isNull);
        });
      }
    }

    testWidgets('the panel is dark at the chosen opacity', (t) async {
      final c = await open(opacity: 40);
      c.lyrics.show('grace', 0);
      await show(t, snapshot(c), sizes['16:9']!);
      final panel = t.widget<ColoredBox>(
        find.byKey(const ValueKey('lyric-band-panel')),
      );
      expect(panel.color.a, closeTo(.4, .01));
      // Opacity 0: no panel at all, only the words.
      final clear = await open(opacity: 0);
      clear.lyrics.show('grace', 0);
      await show(t, snapshot(clear), sizes['16:9']!);
      expect(has('lyric-band-panel'), isFalse);
      expect(has('lyric-band-words'), isTrue);
    });

    testWidgets('a song shows its title and the part at the left', (t) async {
      final c = await open();
      c.lyrics.show('grace', 0);
      await show(t, snapshot(c), sizes['16:9']!);
      expect(find.text('Amazing Grace'), findsOneWidget);
      // Four lines are more than a band of three holds: the verse is two slides.
      expect(find.text('Verse 1 (1)'), findsOneWidget);
      expect(find.textContaining('taught my heart'), findsOneWidget);
    });

    testWidgets('a screen sent no band (an older host) draws the words '
        'across the screen, as before', (t) async {
      final c = await open();
      c.lyrics.showTransient(passage('John 3:16'));
      final data = snapshot(c);
      (data['lyrics'] as Map).remove('band');
      await show(t, data, sizes['16:9']!);
      expect(has('lyric-words'), isTrue);
      expect(has('lyric-band'), isFalse);
      expect(t.takeException(), isNull);
    });

    testWidgets('an odd band field is read safely', (t) async {
      final c = await open();
      c.lyrics.show('grace', 0);
      final data = snapshot(c);
      data['lyrics'] = {
        ...data['lyrics'] as Map,
        'band': {'h': 'half', 'lines': 9, 'op': 'dark', 'ref': 5},
      };
      await show(t, data, sizes['16:9']!);
      expect(has('lyric-band'), isTrue);
      expect(t.takeException(), isNull);
    });
  });

  group('what each screen is sent', () {
    test(
      'verse words get a band; an announcement and a sermon slide do not',
      () async {
        final c = await open();
        c.lyrics.show('grace', 0);
        expect(c.lyrics.field(LyricTarget.second)!['band'], isA<Map>());
        c.lyrics.showTransient(passage('John 3:16'));
        final band = c.lyrics.field(LyricTarget.second)!['band'] as Map;
        expect(band['h'], 'third');
        expect(band['lines'], 3);
        expect(band['op'], 75);
        expect(band['ref'], 'John 3:16');
        expect(band['sub'], startsWith('KJV · verse 16'));
        c.lyrics.show('camp', 0);
        expect(c.lyrics.field(LyricTarget.second)!, isNot(contains('band')));
        // A sermon: the title and the text slide stay full screen, its Bible
        // passage slide is verse words and goes in the band.
        c.lyrics.show('sermon', 0);
        expect(c.lyrics.field(LyricTarget.second)!, isNot(contains('band')));
        final slides = c.lyrics.slidesOf(c.lyrics.library.byId('sermon')!);
        final verse = slides.indexWhere((s) => s.kind == 'scripture');
        expect(verse, greaterThan(0));
        c.lyrics.show('sermon', verse);
        expect(c.lyrics.field(LyricTarget.second)!['band'], isA<Map>());
        c.lyrics.show('sermon', slides.length - 1);
        expect(c.lyrics.field(LyricTarget.second)!, isNot(contains('band')));
      },
    );

    test('full screen sends no band at all', () async {
      final c = await open();
      await c.lyrics.setLook(c.lyrics.look.edited(place: 'full'));
      c.lyrics.showTransient(passage('John 3:16'));
      for (final target in LyricTarget.values) {
        expect(c.lyrics.field(target)!, isNot(contains('band')));
        expect(c.lyrics.field(target)!, isNot(contains('blackGreen')));
      }
    });

    test('green goes to this computer\'s second screen only', () async {
      final c = await open(green: true);
      c.lyrics.showTransient(passage('John 3:16'));
      expect(
        (c.lyrics.field(LyricTarget.second)!['band'] as Map)['green'],
        true,
      );
      for (final target in [LyricTarget.web, LyricTarget.stage]) {
        final band = c.lyrics.field(target)!['band'] as Map;
        expect(band, isNot(contains('green')));
      }
      // No countdown chip over the green.
      expect(c.lyrics.field(LyricTarget.second)!, isNot(contains('chip')));
      expect(c.lyrics.field(LyricTarget.web)!, contains('chip'));
    });

    test(
      'web screens are sent the band checked, and old ones ignore it',
      () async {
        final c = await open();
        c.lyrics.showTransient(passage('John 3:16'));
        final web = webLyrics(c.lyrics.field(LyricTarget.web)!);
        expect(web['band'], {
          'h': 'third',
          'lines': 3,
          'op': 75,
          'ref': 'John 3:16',
          'sub': (c.lyrics.field(LyricTarget.web)!['band'] as Map)['sub'],
        });
        // Odd values are made safe; an announcement has none.
        final odd = webLyrics({
          ...c.lyrics.field(LyricTarget.web)!,
          'band': {'h': 'half', 'lines': 9, 'op': 400, 'ref': 3},
        });
        expect(odd['band'], {
          'h': 'third',
          'lines': 3,
          'op': 100,
          'ref': '',
          'sub': '',
        });
        final full = webLyrics({
          ...c.lyrics.field(LyricTarget.web)!,
          'kind': 'announcement',
        });
        expect(full, isNot(contains('band')));
      },
    );

    test('the page draws the band and moves it above a bottom cue', () {
      const page = webStagePage;
      expect(page, contains('function lyBand('));
      expect(page, contains("cueEdge === 'bottom' ? full * .2"));
      expect(page, contains('JSON.stringify(l.band'));
      expect(page, contains('id="lyrBand"'));
    });

    test('changing the band keeps the part of the song on the screens', () async {
      final c = await open();
      await c.lyrics.save(
        LyricItem(
          id: 'long',
          kind: 'song',
          title: 'Long',
          words:
              'Verse 1\nOne\nTwo\nThree\nFour\nFive\nSix\n\nChorus\nA\nB\n\nVerse 2\nSeven\nEight',
        ),
      );
      await c.lyrics.setLook(c.lyrics.look.edited(place: 'full'));
      final item = c.lyrics.library.byId('long')!;
      expect(c.lyrics.slidesOf(item).map((s) => s.label), [
        'Verse 1',
        'Chorus',
        'Verse 2',
      ]);
      c.lyrics.show('long', 2);
      expect(c.lyrics.slide!.label, 'Verse 2');
      await c.lyrics.setLook(c.lyrics.look.edited(place: 'band'));
      expect(c.lyrics.slidesOf(item).map((s) => s.label), [
        'Verse 1 (1)',
        'Verse 1 (2)',
        'Chorus',
        'Verse 2',
      ]);
      expect(c.lyrics.slide!.label, 'Verse 2');
      await c.lyrics.setLook(c.lyrics.look.edited(place: 'full'));
      expect(c.lyrics.slide!.label, 'Verse 2');
      // In the second part of a split slide, back to full screen: the slide
      // that holds it.
      await c.lyrics.setLook(c.lyrics.look.edited(place: 'band'));
      c.lyrics.show('long', 1);
      expect(c.lyrics.slide!.label, 'Verse 1 (2)');
      await c.lyrics.setLook(c.lyrics.look.edited(place: 'full'));
      expect(c.lyrics.slide!.label, 'Verse 1');
    });

    test('a passage keeps its verse when the band changes', () async {
      final c = await open();
      c.lyrics.showTransient(passage('John 3:16-18'));
      c.lyrics.next();
      final at = c.lyrics.anchor;
      await c.lyrics.setLook(c.lyrics.look.edited(place: 'full'));
      expect(c.lyrics.slide, isNotNull);
      await c.lyrics.setLook(c.lyrics.look.edited(place: 'band'));
      expect(c.lyrics.slide, isNotNull);
      expect(at, isNotNull);
    });
  });

  group('plain green, for a video mixer', () {
    testWidgets('the words on plain green, no background, no panel', (t) async {
      final c = await open(green: true);
      c.lyrics.showTransient(passage('John 3:16-18'));
      await show(t, snapshot(c), sizes['16:9']!);
      final green = t.widget<ColoredBox>(
        find.byKey(const ValueKey('lyric-green')),
      );
      expect(green.color, const Color(bandGreen));
      expect(green.color, const Color(0xff00b140));
      expect(
        t.getRect(find.byKey(const ValueKey('lyric-green'))),
        Offset.zero & sizes['16:9']!,
      );
      expect(has('lyric-band-panel'), isFalse);
      expect(find.byType(ColoredBox), findsWidgets);
      expect(has('lyric-band-words'), isTrue);
      expect(has('lyric-chip'), isFalse);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/band-green-16x9.png'),
      );
    });

    testWidgets('Black is plain green too, so the camera shows alone', (
      t,
    ) async {
      final c = await open(green: true);
      c.lyrics.showTransient(passage('John 3:16'));
      c.lyrics.toggleBlack();
      await show(t, snapshot(c), sizes['16:9']!);
      expect(has('lyric-green'), isTrue);
      expect(has('lyric-band'), isFalse);
    });

    testWidgets('without green, Black is black', (t) async {
      final c = await open();
      c.lyrics.showTransient(passage('John 3:16'));
      c.lyrics.toggleBlack();
      await show(t, snapshot(c), sizes['16:9']!);
      expect(has('lyric-black'), isTrue);
    });
  });

  group('with a cue and a notice', () {
    Future<Json> cued(AppController c) async {
      await c.screens.setCues('room', true);
      await c.act(
        'cue',
        value: const TextLayout('WRAP UP', screenPosition: 'bottom'),
      );
      return snapshot(c, notice: true);
    }

    for (final e in sizes.entries) {
      testWidgets('${e.key}: cue on the bottom edge, the notice above it, the '
          'band above both and never covered', (t) async {
        final c = await open();
        c.lyrics.showTransient(passage('John 3:16-18'));
        await show(t, await cued(c), e.value, run: const Duration(seconds: 4));
        final screen = Offset.zero & e.value;
        final cue = rectOf(t, 'stage-banner');
        final notice = rectOf(t, 'notice-band');
        final band = rectOf(t, 'lyric-band');
        final words = rectOf(t, 'lyric-band-words');
        expect(cue.bottom, moreOrLessEquals(screen.bottom, epsilon: .5));
        expect(notice.bottom, moreOrLessEquals(cue.top, epsilon: 1));
        expect(band.bottom, moreOrLessEquals(notice.top, epsilon: 1));
        // The band keeps its height: it is lifted, not squeezed.
        expect(band.height, moreOrLessEquals(e.value.height / 3));
        for (final (a, b) in [(cue, notice), (cue, band), (notice, band)]) {
          expect(overlap(a, b), isFalse, reason: '$a $b');
        }
        expect(words.bottom, lessThanOrEqualTo(notice.top + .5));
        expect(band.top, greaterThanOrEqualTo(0));
        expect(t.takeException(), isNull);
        if (e.key == '16:9') {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('../goldens/band-notice-cue-16x9.png'),
          );
        }
      });
    }

    testWidgets('a notice alone: the band sits just above it, then comes '
        'down when it goes', (t) async {
      final c = await open();
      c.lyrics.showTransient(passage('John 3:16'));
      await show(t, snapshot(c, notice: true), sizes['16:9']!);
      final notice = rectOf(t, 'notice-band');
      expect(
        rectOf(t, 'lyric-band').bottom,
        moreOrLessEquals(notice.top, epsilon: 1),
      );
      await show(t, snapshot(c), sizes['16:9']!);
      expect(
        rectOf(t, 'lyric-band').bottom,
        moreOrLessEquals(540, epsilon: .5),
      );
    });

    testWidgets('a cue along the top leaves the bottom to the band', (t) async {
      final c = await open();
      await c.screens.setCues('room', true);
      await c.act(
        'cue',
        value: const TextLayout('WRAP UP', screenPosition: 'top'),
      );
      c.lyrics.showTransient(passage('John 3:16'));
      await show(t, snapshot(c), sizes['16:9']!);
      expect(
        rectOf(t, 'lyric-band').bottom,
        moreOrLessEquals(540, epsilon: .5),
      );
      expect(
        overlap(rectOf(t, 'stage-banner'), rectOf(t, 'lyric-band')),
        isFalse,
      );
    });

    testWidgets('over green the cue and the notice are still drawn, above '
        'the band', (t) async {
      final c = await open(green: true);
      c.lyrics.showTransient(passage('John 3:16'));
      await show(t, await cued(c), sizes['16:9']!);
      expect(has('lyric-green'), isTrue);
      expect(
        rectOf(t, 'lyric-band').bottom,
        moreOrLessEquals(rectOf(t, 'notice-band').top, epsilon: 1),
      );
    });
  });

  group('goldens', () {
    for (final (height, lines, name) in [
      ('third', 3, 'third'),
      ('quarter', 2, 'quarter'),
    ]) {
      for (final (shape, size) in [
        ('16x9', const Size(960, 540)),
        ('4x3', const Size(800, 600)),
        ('phone', const Size(360, 780)),
      ]) {
        testWidgets('a $name band, $shape', (t) async {
          final c = await open(height: height, lines: lines);
          c.lyrics.showTransient(passage('John 3:16-18'));
          await show(t, snapshot(c), size);
          expect(t.takeException(), isNull);
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('../goldens/band-$name-$shape.png'),
          );
        });
      }
    }

    testWidgets('a song in a quarter band over Mountain dusk', (t) async {
      final c = await open(height: 'quarter', lines: 2);
      c.lyrics.show('grace', 0);
      final data = snapshot(c);
      await show(t, data, sizes['16:9']!);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/band-song-quarter-16x9.png'),
      );
    });
  });
}
