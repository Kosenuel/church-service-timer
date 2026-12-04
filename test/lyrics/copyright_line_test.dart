import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/lyric_stage.dart';
import 'package:church_service_timer/pairing/stage_surface.dart';
import 'package:church_service_timer/web_stage/web_page.dart';
import 'package:church_service_timer/web_stage/web_stage_server.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/widget_setup.dart';
import '../support/look_edit.dart';

// The copyright line under the first slide of a song: when it is sent, what
// each kind of screen is sent, and how it is drawn clear of the notice, the
// cue band and the bottom band. See docs/LYRICS-DESIGN.md, "Importing
// songs".

const noticeText = 'The owner of the car with plate UBA 123X, please come.';
const line =
    'Robert Robinson · Public Domain · CCLI Song # 108389 · CCLI Licence # 1234567';

const sizes = {
  '16:9': Size(960, 540),
  '4:3': Size(800, 600),
  'phone': Size(360, 780),
};

Future<AppController> open({
  bool show = true,
  String licence = '1234567',
  bool band = false,
}) async {
  final c = AppController(FakePort());
  await c.initialize(startTicker: false);
  addTearDown(c.dispose);
  await c.act(
    'load',
    value: Timeline('Sunday', const [
      Segment('Worship', 20),
      Segment('Sermon', 30),
    ], DisplaySettings()),
  );
  await c.act('start');
  await c.commit((d, _) {
    d.showCopyright = show;
    d.ccliLicence = licence;
  });
  await c.lyrics.save(
    LyricItem(
      id: 'fount',
      kind: 'song',
      title: 'Come Thou Fount',
      by: 'Robert Robinson',
      copyright: 'Public Domain',
      ccli: '108389',
      sections: const [
        LyricSection(
          'Verse 1',
          'Come, Thou Fount of every blessing,\nTune my heart to sing Thy grace;\nStreams of mercy, never ceasing,\nCall for songs of loudest praise.',
        ),
        LyricSection(
          'Verse 2',
          'Here I raise mine Ebenezer;\nHither by Thy help I’m come;\nAnd I hope, by Thy good pleasure,\nSafely to arrive at home.',
        ),
      ],
    ),
  );
  await c.lyrics.save(
    LyricItem(
      id: 'plain',
      kind: 'song',
      title: 'No details',
      words: 'Verse 1\nA line of words',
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
  if (band) {
    await c.lyrics.setLook(c.lyrics.look.edited(place: 'band'));
  }
  return c;
}

Json snapshot(AppController c, {bool notice = false}) {
  final data = c.stageWindowSnapshot();
  data['lyrics'] = {
    ...data['lyrics'] as Map,
    'bg': 'mountain_dusk',
    'motion': false,
  }..remove('picture');
  if (notice) {
    data['notice'] = {'id': '1', 'text': noticeText, 'speed': 'normal'};
  }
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

  test('every church starts with it off and no licence number', () async {
    final c = AppController(FakePort());
    await c.initialize(startTicker: false);
    expect(c.state.showCopyright, isFalse);
    expect(c.state.ccliLicence, isEmpty);
    expect(c.state.toJson().containsKey('showCopyright'), isFalse);
    expect(c.state.toJson().containsKey('ccliLicence'), isFalse);
    expect(c.state.toJson()['version'], 19);
  });

  group('when it is sent', () {
    test('the first slide of a song, with the switch on', () async {
      final c = await open();
      for (final target in LyricTarget.values) {
        c.lyrics.show('fount', 0);
        expect(c.lyrics.field(target)!['credit'], line, reason: '$target');
        c.lyrics.show('fount', 1);
        expect(c.lyrics.field(target)!, isNot(contains('credit')));
      }
      // The preview and the simulator get what the second screen does.
      c.lyrics.show('fount', 0);
      expect(c.lyrics.previewField()!['credit'], line);
    });

    test('never with the switch off (every church starts so)', () async {
      final c = await open(show: false);
      c.lyrics.show('fount', 0);
      for (final target in LyricTarget.values) {
        expect(c.lyrics.field(target)!, isNot(contains('credit')));
      }
    });

    test('not for a song with no details, an announcement, Black', () async {
      final c = await open();
      c.lyrics.show('plain', 0);
      expect(c.lyrics.field(LyricTarget.second)!, isNot(contains('credit')));
      c.lyrics.show('camp', 0);
      expect(c.lyrics.field(LyricTarget.second)!, isNot(contains('credit')));
      c.lyrics.show('fount', 0);
      c.lyrics.toggleBlack();
      expect(c.lyrics.field(LyricTarget.second)!, isNot(contains('credit')));
    });

    test('without a licence number it has the song\'s own details', () async {
      final c = await open(licence: '');
      c.lyrics.show('fount', 0);
      expect(
        c.lyrics.field(LyricTarget.second)!['credit'],
        'Robert Robinson · Public Domain · CCLI Song # 108389',
      );
    });

    test('web screens are sent it checked; old ones never see it', () async {
      final c = await open();
      c.lyrics.show('fount', 0);
      final web = webLyrics(c.lyrics.field(LyricTarget.web)!);
      expect(web['credit'], line);
      final long = webLyrics({
        ...c.lyrics.field(LyricTarget.web)!,
        'credit': 'x' * 400,
      });
      expect((long['credit'] as String).length, 240);
      final odd = webLyrics({...c.lyrics.field(LyricTarget.web)!, 'credit': 7});
      expect(odd, isNot(contains('credit')));
      expect(
        webLyrics({
          ...c.lyrics.field(LyricTarget.web)!,
          'kind': 'announcement',
        }),
        isNot(contains('credit')),
      );
      // A host from before it sends none, and nothing is drawn.
      final old = {...c.lyrics.field(LyricTarget.web)!}..remove('credit');
      expect(webLyrics(old), isNot(contains('credit')));
    });

    test('the web page draws it, over the band and clear of the words', () {
      const page = webStagePage;
      expect(page, contains('id="lyrCredit"'));
      expect(page, contains('l.credit'));
      expect(page, contains('crUnder'));
      expect(page, contains("Math.max(11, cu * .016)"));
      expect(page, contains("parseFloat(\$('lyrBand').dataset.top"));
    });
  });

  group('drawn on a screen', () {
    for (final e in sizes.entries) {
      testWidgets('${e.key}: small print along the bottom, the words clear '
          'of it', (t) async {
        final c = await open();
        c.lyrics.show('fount', 0);
        await show(t, snapshot(c), e.value);
        final screen = Offset.zero & e.value;
        final credit = rectOf(t, 'lyric-credit');
        final words = rectOf(t, 'lyric-words');
        expect(credit.bottom, lessThan(screen.bottom));
        expect(credit.bottom, greaterThan(screen.bottom - e.value.height * .1));
        expect(credit.left, greaterThanOrEqualTo(0));
        expect(credit.right, lessThanOrEqualTo(e.value.width));
        expect(overlap(credit, words), isFalse);
        expect(words.bottom, lessThanOrEqualTo(credit.top + .5));
        // Small, and never too small to read.
        final size = t
            .widget<Text>(find.byKey(const ValueKey('lyric-credit')))
            .style!
            .fontSize!;
        final u = e.value.width < e.value.height * 16 / 9
            ? e.value.width
            : e.value.height * 16 / 9;
        expect(size, greaterThanOrEqualTo(creditSmallest));
        expect(
          size,
          moreOrLessEquals(u * creditSize > 11 ? u * creditSize : 11),
        );
        expect(
          size,
          lessThanOrEqualTo(
            creditSmallest > u * .02 ? creditSmallest : u * .02,
          ),
        );
        expect(find.text(line), findsOneWidget);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile(
            '../goldens/copyright-line-${e.key.replaceAll(':', 'x')}.png',
          ),
        );
      });
    }

    testWidgets('not on the second slide, nor with the switch off', (t) async {
      final c = await open();
      c.lyrics.show('fount', 1);
      await show(t, snapshot(c), sizes['16:9']!);
      expect(has('lyric-credit'), isFalse);
      final off = await open(show: false);
      off.lyrics.show('fount', 0);
      await show(t, snapshot(off), sizes['16:9']!);
      expect(has('lyric-credit'), isFalse);
      expect(has('lyric-words'), isTrue);
    });

    testWidgets('a screen of an older version, sent none, draws the slide as '
        'before', (t) async {
      final c = await open();
      c.lyrics.show('fount', 0);
      final data = snapshot(c);
      (data['lyrics'] as Map).remove('credit');
      await show(t, data, sizes['16:9']!);
      expect(has('lyric-credit'), isFalse);
      expect(has('lyric-words'), isTrue);
    });

    testWidgets('an odd credit field is read safely', (t) async {
      final c = await open();
      c.lyrics.show('fount', 0);
      for (final odd in [
        7,
        '',
        '   ',
        null,
        ['a'],
      ]) {
        final data = snapshot(c);
        (data['lyrics'] as Map)['credit'] = odd;
        await show(t, data, sizes['16:9']!);
        expect(has('lyric-credit'), isFalse);
        expect(t.takeException(), isNull);
      }
    });

    testWidgets('a long line keeps its CCLI numbers: the copyright is the '
        'part shortened', (t) async {
      final c = await open();
      await c.lyrics.save(
        c.lyrics.library
            .byId('fount')!
            .copyWith(
              copyright:
                  '© 1999 Integrity’s Hosanna! Music, Capitol CMG Publishing, Sixsteps Music, Worship Together Music, ThankYou Music and Said And Done Music, all rights reserved, international copyright secured',
            ),
      );
      c.lyrics.show('fount', 0);
      final text = c.lyrics.field(LyricTarget.second)!['credit'] as String;
      expect(text.length, lessThanOrEqualTo(creditLimit));
      expect(text, contains('…'));
      expect(text, endsWith('CCLI Song # 108389 · CCLI Licence # 1234567'));
      await show(t, snapshot(c), sizes['phone']!);
      final credit = rectOf(t, 'lyric-credit');
      expect(credit.bottom, lessThan(sizes['phone']!.height));
      expect(t.takeException(), isNull);
    });
  });

  group('with a notice, a cue and the bottom band', () {
    Future<Json> cued(AppController c) async {
      await c.screens.setCues('room', true);
      await c.act(
        'cue',
        value: const TextLayout('WRAP UP', screenPosition: 'bottom'),
      );
      return snapshot(c, notice: true);
    }

    for (final e in sizes.entries) {
      testWidgets('${e.key}: the line above the notice and the cue, the words '
          'above the line', (t) async {
        final c = await open();
        c.lyrics.show('fount', 0);
        await show(t, await cued(c), e.value, run: const Duration(seconds: 4));
        final cue = rectOf(t, 'stage-banner');
        final notice = rectOf(t, 'notice-band');
        final credit = rectOf(t, 'lyric-credit');
        final words = rectOf(t, 'lyric-words');
        expect(cue.bottom, moreOrLessEquals(e.value.height, epsilon: .5));
        expect(notice.bottom, moreOrLessEquals(cue.top, epsilon: 1));
        expect(credit.bottom, lessThanOrEqualTo(notice.top + .5));
        for (final r in [cue, notice, words]) {
          expect(overlap(credit, r), isFalse, reason: '$r');
        }
        expect(t.takeException(), isNull);
        if (e.key == '16:9') {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('../goldens/copyright-line-notice-cue-16x9.png'),
          );
        }
      });

      testWidgets('${e.key}, in the bottom band: the line just above the '
          'band, clear of it', (t) async {
        final c = await open(band: true);
        c.lyrics.show('fount', 0);
        await show(t, await cued(c), e.value, run: const Duration(seconds: 4));
        final cue = rectOf(t, 'stage-banner');
        final notice = rectOf(t, 'notice-band');
        final band = rectOf(t, 'lyric-band');
        final credit = rectOf(t, 'lyric-credit');
        expect(band.bottom, moreOrLessEquals(notice.top, epsilon: 1));
        expect(credit.bottom, lessThanOrEqualTo(band.top + .5));
        for (final r in [cue, notice, band]) {
          expect(overlap(credit, r), isFalse, reason: '$r');
        }
        expect(t.takeException(), isNull);
        if (e.key == '16:9') {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('../goldens/copyright-line-band-16x9.png'),
          );
        }
      });
    }

    testWidgets('a notice alone: the line above it', (t) async {
      final c = await open();
      c.lyrics.show('fount', 0);
      await show(t, snapshot(c, notice: true), sizes['16:9']!);
      expect(
        rectOf(t, 'lyric-credit').bottom,
        lessThanOrEqualTo(rectOf(t, 'notice-band').top + .5),
      );
    });
  });

  group('the other screens', () {
    testWidgets('the stage as the panel, Live and the simulator draw it', (
      t,
    ) async {
      final c = await open();
      c.lyrics.show('fount', 0);
      setScreen(t, const Size(960, 540));
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LyricStage(
              data: {
                ...c.lyrics.previewField()!,
                'bg': 'mountain_dusk',
                'motion': false,
              },
            ),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text(line), findsOneWidget);
    });

    test(
      'a saved state and a backup carry the switch and the licence',
      () async {
        final c = await open();
        expect(c.state.toJson()['showCopyright'], true);
        expect(c.state.toJson()['ccliLicence'], '1234567');
        final back = importBackup(exportBackup(c.state, c.now), c.now);
        expect(back.showCopyright, isTrue);
        expect(back.ccliLicence, '1234567');
        expect(back.lyrics.byId('fount')!.ccli, '108389');
      },
    );
  });
}
