import 'dart:convert';
import 'dart:io';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/pairing/notice_band.dart';
import 'package:church_service_timer/pairing/stage_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/frame_meter.dart';
import '../support/widget_setup.dart';

/// The scrolling notice as a stage screen draws it: along the bottom over
/// whatever shows, above a cue band, with the words making room, the same
/// speed in screen widths on every screen, still with reduced motion, and
/// cheap to draw. See docs/SCREENS-PANEL-DESIGN.md, Notices.
const noticeText =
    'The owner of the car with plate UBA 123X, please come to the welcome desk.';

late Bible kjv;

const sizes = {
  '16:9': Size(960, 540),
  '4:3': Size(800, 600),
  'phone': Size(360, 780),
};

Future<AppController> open() async {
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
  return c;
}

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

/// What this computer's screen is sent, with a background that holds still.
Json slideSnapshot(
  AppController c, {
  bool notice = true,
  String speed = 'normal',
}) {
  final data = c.stageWindowSnapshot();
  data['lyrics'] = {...data['lyrics'] as Map, 'bg': 'ocean', 'motion': false}
    ..remove('picture');
  if (notice) {
    data['notice'] = {'id': '1', 'text': noticeText, 'speed': speed};
  }
  return data;
}

Future<void> show(
  WidgetTester t,
  Json data,
  Size size, {
  bool calm = false,
  bool stale = false,
  Duration run = Duration.zero,
}) async {
  setScreen(t, size);
  await t.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: MediaQuery(
        data: MediaQueryData(size: size, disableAnimations: calm),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: StageSurface(data: data, stale: stale),
        ),
      ),
    ),
  );
  await t.pump(const Duration(milliseconds: 400));
  // Part way along a pass, so a golden shows the words running.
  if (run > Duration.zero) await t.pump(run);
}

const midPass = Duration(seconds: 4);

Rect rectOf(WidgetTester t, String key) => t.getRect(find.byKey(ValueKey(key)));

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

  group('over a slide', () {
    for (final e in sizes.entries) {
      testWidgets('${e.key}: the band is on the bottom edge and the words '
          'make room', (t) async {
        final c = await open();
        c.lyrics.show('grace', 0);
        await show(t, slideSnapshot(c), e.value, run: midPass);
        final screen = Offset.zero & e.value;
        final band = rectOf(t, 'notice-band');
        expect(band.bottom, moreOrLessEquals(screen.bottom, epsilon: .5));
        expect(band.left, 0);
        expect(band.width, e.value.width);
        expect(
          band.height,
          moreOrLessEquals(noticeBandHeight(e.value.width, e.value.height)),
        );
        expect(find.text('NOTICE'), findsOneWidget);
        // The tab is at the left end of the band.
        expect(
          t.getRect(find.text('NOTICE')).left,
          lessThan(band.left + band.width / 2),
        );
        final words = rectOf(t, 'lyric-words');
        expect(words.bottom, lessThanOrEqualTo(band.top + .5));
        expect(overlap(words, band), isFalse);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile(
            '../goldens/notice-slide-${e.key.replaceAll(':', 'x')}.png',
          ),
        );
      });
    }

    testWidgets('without a notice there is no band and the words keep their '
        'room', (t) async {
      final c = await open();
      c.lyrics.show('grace', 0);
      await show(t, slideSnapshot(c, notice: false), sizes['16:9']!);
      expect(find.byKey(const ValueKey('notice-band')), findsNothing);
      final bare = rectOf(t, 'lyric-words');
      await show(t, slideSnapshot(c), sizes['16:9']!);
      expect(rectOf(t, 'lyric-words').height, lessThan(bare.height + .5));
      expect(rectOf(t, 'lyric-words').bottom, lessThanOrEqualTo(bare.bottom));
    });

    testWidgets('over Black the notice still shows', (t) async {
      final c = await open();
      c.lyrics.show('grace', 0);
      c.lyrics.toggleBlack();
      final data = slideSnapshot(c);
      expect(noticeShowsOnBlack, isTrue);
      await show(t, data, sizes['16:9']!);
      expect(find.byKey(const ValueKey('lyric-black')), findsOneWidget);
      expect(find.byKey(const ValueKey('notice-band')), findsOneWidget);
    });

    testWidgets('a screen that is not being kept up to date shows none', (
      t,
    ) async {
      final c = await open();
      c.lyrics.show('grace', 0);
      await show(t, slideSnapshot(c), sizes['16:9']!, stale: true);
      expect(find.byKey(const ValueKey('notice-band')), findsNothing);
    });

    testWidgets('a screen sent a notice by a host from before it shows the '
        'slide as ever', (t) async {
      final c = await open();
      c.lyrics.show('grace', 0);
      final data = slideSnapshot(c, notice: false);
      expect(data.containsKey('notice'), isFalse);
      await show(t, data, sizes['16:9']!);
      expect(find.byKey(const ValueKey('lyric-stage')), findsOneWidget);
      expect(find.byKey(const ValueKey('notice-band')), findsNothing);
    });
  });

  group('with a cue band', () {
    Future<Json> cued(AppController c) async {
      await c.screens.setCues('room', true);
      await c.act(
        'cue',
        value: const TextLayout('WRAP UP', screenPosition: 'bottom'),
      );
      return slideSnapshot(c);
    }

    for (final e in sizes.entries) {
      testWidgets('${e.key}: the notice runs just above the cue band; the '
          'band, the notice, the words and the Bible footer never overlap', (
        t,
      ) async {
        final c = await open();
        c.lyrics.showTransient(passage('John 3:16-17'));
        final data = await cued(c);
        await show(t, data, e.value, run: midPass);
        final screen = Offset.zero & e.value;
        final cue = rectOf(t, 'stage-banner');
        final notice = rectOf(t, 'notice-band');
        final words = rectOf(t, 'lyric-words');
        final footer = rectOf(t, 'lyric-footer');
        expect(cue.bottom, moreOrLessEquals(screen.bottom, epsilon: .5));
        expect(notice.bottom, moreOrLessEquals(cue.top, epsilon: 1));
        expect(
          notice.height,
          moreOrLessEquals(noticeBandHeight(e.value.width, e.value.height)),
        );
        expect(words.bottom, lessThanOrEqualTo(notice.top + .5));
        expect(footer.bottom, lessThanOrEqualTo(notice.top + .5));
        for (final (a, b) in [
          (cue, notice),
          (cue, words),
          (notice, words),
          (notice, footer),
          (cue, footer),
        ]) {
          expect(overlap(a, b), isFalse, reason: '$a $b');
        }
        expect(words.top, greaterThanOrEqualTo(0));
        expect(t.takeException(), isNull);
        if (e.key == '16:9') {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('../goldens/notice-slide-cue.png'),
          );
        }
      });
    }

    testWidgets('when the cue goes the notice drops back to the bottom and '
        'the words come down', (t) async {
      final c = await open();
      c.lyrics.show('grace', 0);
      final data = await cued(c);
      await show(t, data, sizes['16:9']!);
      final high = rectOf(t, 'notice-band');
      final words = rectOf(t, 'lyric-words');
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StageSurface(
              data: slideSnapshot(c)..remove('cue'),
              stale: false,
            ),
          ),
        ),
      );
      // Same screen, cue gone: the surface is rebuilt with the same key, so
      // the band slides away over 240 ms.
      await t.pump(const Duration(milliseconds: 400));
      final low = rectOf(t, 'notice-band');
      expect(low.top, greaterThan(high.top));
      expect(low.bottom, moreOrLessEquals(540, epsilon: 1));
      expect(rectOf(t, 'lyric-words').bottom, greaterThan(words.bottom));
      expect(t.takeException(), isNull);
    });

    testWidgets('a cue at the top leaves the bottom to the notice', (t) async {
      final c = await open();
      c.lyrics.show('grace', 0);
      await c.screens.setCues('room', true);
      await c.act(
        'cue',
        value: const TextLayout('WRAP UP', screenPosition: 'top'),
      );
      await show(t, slideSnapshot(c), sizes['16:9']!);
      final cue = rectOf(t, 'stage-banner');
      final notice = rectOf(t, 'notice-band');
      expect(cue.top, moreOrLessEquals(0, epsilon: .5));
      expect(notice.bottom, moreOrLessEquals(540, epsilon: .5));
      final words = rectOf(t, 'lyric-words');
      expect(words.top, greaterThanOrEqualTo(cue.bottom - .5));
      expect(words.bottom, lessThanOrEqualTo(notice.top + .5));
    });
  });

  group('over the other pictures', () {
    testWidgets('over standby', (t) async {
      final c = await open();
      await c.lyrics.setLook(c.lyrics.look.copyWith(standby: 'welcome'));
      c.lyrics.show('grace', 0);
      c.lyrics.clear();
      final data = c.stageWindowSnapshot();
      data['notice'] = {'id': '1', 'text': noticeText, 'speed': 'normal'};
      expect(data['standby'], isNotNull);
      await show(t, data, sizes['16:9']!, run: midPass);
      final notice = rectOf(t, 'notice-band');
      expect(notice.bottom, moreOrLessEquals(540, epsilon: .5));
      expect(
        t.getRect(find.byKey(const ValueKey('lyric-words'))).bottom,
        lessThanOrEqualTo(notice.top + .5),
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/notice-standby.png'),
      );
    });

    testWidgets('a timer-only screen with a full-screen cue: the cue fills '
        'the screen above the notice, which runs along the bottom under it', (
      t,
    ) async {
      final c = await open();
      await c.screens.move(thisScreenKey, 'stage');
      await c.screens.setShow('stage', 'timer');
      expect(c.screens.setup.byId('stage')!.cues, isTrue);
      final cued = await c.act(
        'cue',
        value: const TextLayout('STOP', effect: 'static'),
      );
      final data = c.stageWindowSnapshot();
      expect(
        data['cue'],
        isTrue,
        reason: '$cued ${c.error} ${data['stageLayout']}',
      );
      data['notice'] = {'id': '1', 'text': noticeText, 'speed': 'normal'};
      await show(t, data, sizes['16:9']!, run: midPass);
      final notice = rectOf(t, 'notice-band');
      expect(notice.bottom, moreOrLessEquals(540, epsilon: .5));
      final cue = t.getRect(find.text('STOP'));
      // The line box of big letters has room above and below the letters;
      // what must stay clear of the notice is the cue itself, so its middle
      // is well above the band.
      expect(cue.center.dy, lessThan(notice.top - cue.height * .25));
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/notice-timer-cue.png'),
      );
    });

    testWidgets('a coloured full-screen cue keeps its rule above the notice', (
      t,
    ) async {
      final c = await open();
      await c.screens.move(thisScreenKey, 'stage');
      await c.screens.setShow('stage', 'timer');
      await c.act('cue', value: const TextLayout('STOP', screenColor: 'red'));
      final data = c.stageWindowSnapshot();
      data['notice'] = {'id': '1', 'text': noticeText, 'speed': 'normal'};
      await show(t, data, sizes['16:9']!);
      final notice = rectOf(t, 'notice-band');
      expect(
        rectOf(t, 'stage-card-rule').bottom,
        moreOrLessEquals(notice.top, epsilon: .5),
      );
    });

    testWidgets('over the countdown', (t) async {
      final c = await open();
      await c.screens.setShow('room', 'timer');
      final data = c.stageWindowSnapshot();
      data['notice'] = {'id': '1', 'text': noticeText, 'speed': 'normal'};
      await show(t, data, sizes['16:9']!);
      final notice = rectOf(t, 'notice-band');
      expect(notice.bottom, moreOrLessEquals(540, epsilon: .5));
      expect(t.takeException(), isNull);
    });
  });

  group('with the live note', () {
    // Screens facing the stage: the live note's gold band across the top,
    // the notice along the bottom, the picture between them.
    Future<Json> facingStage(AppController c, String kind) async {
      await c.screens.setShow('room', kind);
      await c.screens.setCues('room', true);
      c.lyrics.show('grace', 0);
      c.lyrics.setLiveNote('5 more minutes');
      final data = c.stageWindowSnapshot();
      expect(data['liveNote'], isNotNull, reason: kind);
      data['notice'] = {'id': '1', 'text': noticeText, 'speed': 'normal'};
      return data;
    }

    for (final kind in const ['monitor', 'timer']) {
      testWidgets('$kind: the live note keeps the top and the notice the '
          'bottom, at the size it has without the note', (t) async {
        final c = await open();
        final data = await facingStage(c, kind);
        await show(t, data, sizes['16:9']!, run: midPass);
        final note = rectOf(t, 'live-note');
        final notice = rectOf(t, 'notice-band');
        expect(note.top, moreOrLessEquals(0, epsilon: .5));
        expect(notice.bottom, moreOrLessEquals(540, epsilon: .5));
        expect(notice.height, moreOrLessEquals(noticeBandHeight(960, 540)));
        expect(overlap(note, notice), isFalse);
        expect(t.takeException(), isNull);
        if (kind == 'monitor') {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('../goldens/notice-live-note-monitor.png'),
          );
        }
      });
    }

    testWidgets('the notice keeps running when a live note comes and goes', (
      t,
    ) async {
      final c = await open();
      final data = await facingStage(c, 'monitor');
      final without = {...data}..remove('liveNote');
      await show(t, without, sizes['16:9']!);
      final band = t.state(find.byType(NoticeBand));
      await show(t, data, sizes['16:9']!);
      expect(find.byKey(const ValueKey('live-note')), findsOneWidget);
      expect(t.state(find.byType(NoticeBand)), same(band));
      await show(t, without, sizes['16:9']!);
      expect(find.byKey(const ValueKey('live-note')), findsNothing);
      expect(t.state(find.byType(NoticeBand)), same(band));
    });

    testWidgets('the host sends both to a group facing the stage', (t) async {
      final c = await open();
      await c.screens.setShow('room', 'monitor');
      c.lyrics.show('grace', 0);
      c.lyrics.setLiveNote('5 more minutes');
      c.notice
        ..setText('Gate open')
        ..show();
      final data = c.stageWindowSnapshot();
      expect(data['liveNote'], isNotNull);
      expect((data['notice'] as Map)['text'], 'Gate open');
      c.notice.stop();
    });
  });

  group('the speed', () {
    testWidgets('a pass is the same share of the screen on every screen', (
      t,
    ) async {
      final c = await open();
      c.lyrics.show('grace', 0);
      for (final speed in noticeSpeeds.keys) {
        for (final e in sizes.entries) {
          await show(t, slideSnapshot(c, speed: speed), e.value);
          final band = rectOf(t, 'notice-band');
          final tab = noticeTabWidth(band.height);
          final font = noticeFontSize(band.height);
          final text = measureNoticeText(noticeText, font);
          final seconds =
              (e.value.width - tab + text) /
              (e.value.width * noticeScreensPerSecond[speed]!);
          expect(
            debugNoticeLastPass!.inMilliseconds / 1000,
            moreOrLessEquals(seconds, epsilon: .002),
            reason: '$speed ${e.key}',
          );
        }
      }
      expect(
        noticeScreensPerSecond['slow']!,
        lessThan(noticeScreensPerSecond['normal']!),
      );
      expect(
        noticeScreensPerSecond['normal']!,
        lessThan(noticeScreensPerSecond['fast']!),
      );
    });
  });

  group('reduced motion', () {
    testWidgets('it does not move: a few words at a time, still', (t) async {
      final c = await open();
      c.lyrics.show('grace', 0);
      await show(t, slideSnapshot(c), sizes['16:9']!, calm: true);
      expect(find.byKey(const ValueKey('notice-moving')), findsNothing);
      final still = find.byKey(const ValueKey('notice-still'));
      expect(still, findsOneWidget);
      final chunks = noticeChunks(noticeText);
      expect(chunks.length, greaterThan(1));
      String shown() => t.widget<Text>(still).data!;
      expect(shown(), chunks[0]);
      final where = t.getRect(still);
      // The next few words after a while, in the same place.
      await t.pump(const Duration(milliseconds: 2600));
      expect(shown(), chunks[1]);
      expect(t.getRect(still).center.dy, moreOrLessEquals(where.center.dy));
      await t.pump(const Duration(milliseconds: 2500));
      expect(shown(), chunks[2]);
      await t.pump(const Duration(milliseconds: 2500));
      expect(shown(), chunks[0], reason: 'round again');
      expect(t.takeException(), isNull);
    });

    testWidgets('golden: one piece, still', (t) async {
      final c = await open();
      c.lyrics.show('grace', 0);
      await show(t, slideSnapshot(c), sizes['16:9']!, calm: true);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/notice-reduced-motion.png'),
      );
    });
  });

  group('cheap to draw', () {
    testWidgets('frames during the scroll draw the band and nothing under '
        'it', (t) async {
      final c = await open();
      c.lyrics.show('grace', 0);
      await show(t, slideSnapshot(c), sizes['16:9']!);
      expect(find.byKey(const ValueKey('notice-moving')), findsOneWidget);
      final before = pictures(t);
      // A second of frames: the notice moves every one of them.
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      final after = pictures(t);
      expect(after.length, before.length, reason: 'no layer came or went');
      // Only the moving text's own layer was recorded again; the slide
      // underneath, the cue band and the band's chrome were not.
      expect(newPictures(before, after), 1);
      final cost = measureFrame(t);
      expect(cost.saveLayers, 0, reason: '$cost');
    });

    testWidgets('the text is laid out once, not on every frame', (t) async {
      final c = await open();
      c.lyrics.show('grace', 0);
      await show(t, slideSnapshot(c), sizes['16:9']!);
      final band = t.renderObject<RenderBox>(
        find.byKey(const ValueKey('notice-moving')),
      );
      final size = band.size;
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 50));
        expect(band.debugNeedsLayout, isFalse);
        expect(band.size, size);
      }
    });
  });

  group('the host really sends it', () {
    testWidgets('Show on the controller puts the band on the screen; Stop '
        'takes it off', (t) async {
      final c = await open();
      c.lyrics.show('grace', 0);
      c.notice.setText(noticeText);
      await c.notice.setTimes('until');
      expect(c.notice.show(), isTrue);
      try {
        await show(t, c.stageWindowSnapshot(), sizes['16:9']!);
        expect(find.byKey(const ValueKey('notice-band')), findsOneWidget);
        c.notice.stop();
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StageSurface(data: c.stageWindowSnapshot(), stale: false),
            ),
          ),
        );
        await t.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const ValueKey('notice-band')), findsNothing);
      } finally {
        c.notice.stop();
      }
    });
  });
}
