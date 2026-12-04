import 'dart:convert';
import 'dart:io';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/lyric_stage.dart';
import 'package:church_service_timer/pairing/confidence_monitor.dart';
import 'package:church_service_timer/pairing/stage_surface.dart';
import 'package:church_service_timer/web_stage/web_stage_server.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/widget_setup.dart';
import '../support/look_edit.dart';

late Bible kjv;

LyricItem passage(String reference, {String id = 'p'}) {
  final r = kjv.read(reference);
  return LyricItem(
    id: id,
    kind: 'scripture',
    title: r.reference,
    version: r.version,
    verses: r.verses,
  );
}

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
  return c;
}

/// The `lyrics` field as the second screen gets it, with a background that
/// does not move so a golden is steady.
Json fieldOf(AppController c, {String bg = 'ocean'}) =>
    {...c.lyrics.field(LyricTarget.second)!, 'bg': bg, 'motion': false}
      ..remove('picture');

Json picture(Json lyrics) => {
  'stageSharing': true,
  'displayIsTimer': true,
  'displayText': '12:34',
  'remaining': '12:34',
  'phase': 'active',
  'lyrics': lyrics,
};

Future<void> show(WidgetTester t, Json data, Size size) async {
  setScreen(t, size);
  await t.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: Colors.black,
        body: StageSurface(data: data, stale: false),
      ),
    ),
  );
  await t.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() {
    kjv = Bible.parse(
      utf8.decode(
        gzip.decode(File('assets/bible/kjv.txt.gz').readAsBytesSync()),
      ),
    );
  });

  group('a slide of several verses', () {
    testWidgets('two verses at 16:9: raised numbers, the footer in two parts', (
      t,
    ) async {
      final c = await open();
      c.lyrics.showTransient(passage('John 3:16-17'));
      await show(t, picture(fieldOf(c)), const Size(960, 540));
      expect(find.byKey(const ValueKey('lyric-footer')), findsOneWidget);
      expect(find.text('John 3:16-17 · KJV'), findsOneWidget);
      expect(find.text('verses 16-17'), findsOneWidget);
      // One on each side of the same line.
      final left = t.getRect(find.text('John 3:16-17 · KJV'));
      final right = t.getRect(find.text('verses 16-17'));
      expect(right.top, moreOrLessEquals(left.top, epsilon: 2));
      expect(right.left, greaterThan(left.right));
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(StageSurface),
        matchesGoldenFile('../goldens/scripture-stage-two-verses.png'),
      );
    });

    testWidgets('four verses at 16:9', (t) async {
      final c = await open();
      c.lyrics.showTransient(passage('Matthew 6:9-13'));
      expect(c.lyrics.slide!.shown, 'verses 9-12');
      await show(t, picture(fieldOf(c)), const Size(960, 540));
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(StageSurface),
        matchesGoldenFile('../goldens/scripture-stage-four-verses.png'),
      );
    });

    testWidgets('four verses on an upright phone stage screen', (t) async {
      final c = await open();
      c.lyrics.showTransient(passage('Matthew 6:9-13'));
      await show(t, picture(fieldOf(c)), const Size(360, 780));
      expect(find.text('verses 9-12'), findsOneWidget);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(StageSurface),
        matchesGoldenFile('../goldens/scripture-stage-four-phone.png'),
      );
    });

    testWidgets('the words half of Slides and timer shows the same verses', (
      t,
    ) async {
      final c = await open();
      await c.screens.setShow('stage', 'monitor');
      await c.screens.move(thisScreenKey, 'stage');
      c.lyrics.showTransient(passage('Matthew 6:9-13'));
      final data = c.stageWindowSnapshot();
      expect(data['confidence']['text'], startsWith('⁹ After this manner'));
      setScreen(t, const Size(1280, 720));
      await t.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            backgroundColor: Colors.black,
            body: StageSurface(data: data, stale: false),
          ),
        ),
      );
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(ConfidenceMonitor), findsOneWidget);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/scripture-stage-monitor.png'),
      );
    });

    testWidgets('a cue band over it: the words make room, none is cut', (
      t,
    ) async {
      final c = await open();
      await c.screens.setCues('room', true);
      await c.act(
        'cue',
        value: const TextLayout('WRAP UP', screenPosition: 'bottom'),
      );
      c.lyrics.showTransient(passage('Matthew 6:9-13'));
      final data = c.stageWindowSnapshot();
      data['lyrics'] = {
        ...data['lyrics'] as Map,
        'bg': 'ocean',
        'motion': false,
      }..remove('picture');
      await show(t, data, const Size(960, 540));
      expect(find.byKey(const ValueKey('slide-cue')), findsOneWidget);
      final words = t.getRect(find.byKey(const ValueKey('lyric-words')));
      final band = t.getRect(find.text('WRAP UP'));
      expect(words.bottom, lessThanOrEqualTo(band.top + 1));
      expect(words.top, greaterThanOrEqualTo(0));
      // Clear of the countdown chip in the corner.
      final chip = t.getRect(find.byKey(const ValueKey('lyric-chip')));
      if (words.right > chip.left)
        expect(words.top, greaterThanOrEqualTo(chip.bottom));
      expect(find.text('verses 9-12'), findsOneWidget);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/scripture-stage-cue-band.png'),
      );
    });
  });

  group('beyond the passage', () {
    testWidgets('the screen says what was asked and what is showing', (
      t,
    ) async {
      final c = await open();
      c.lyrics.showTransient(passage('Zechariah 1:9-10', id: 'z'), 0);
      // Slides of one verse each: 9, 10, then on.
      c.lyrics.next();
      c.lyrics.next();
      expect(c.lyrics.beyond, isTrue);
      expect(c.lyrics.slide!.text, startsWith('And they answered the angel'));
      await show(t, picture(fieldOf(c)), const Size(960, 540));
      expect(find.text('Zechariah 1:9-10 · KJV'), findsOneWidget);
      expect(find.text('verse 11'), findsOneWidget);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(StageSurface),
        matchesGoldenFile('../goldens/scripture-stage-beyond.png'),
      );
    });
  });

  group('an older screen', () {
    testWidgets('given only the reference, shows the right words and line', (
      t,
    ) async {
      final c = await open();
      c.lyrics.showTransient(passage('John 3:16-18'));
      final sent = {...fieldOf(c)}
        ..remove('passage')
        ..remove('shown')
        ..remove('beyond');
      await show(t, picture(sent), const Size(960, 540));
      expect(find.byKey(const ValueKey('lyric-footer')), findsNothing);
      expect(find.text('John 3:16-17 · KJV'), findsOneWidget);
      expect(find.textContaining('16', findRichText: true), findsWidgets);
      // The words are the same as a new screen shows.
      expect(sent['text'], c.lyrics.slide!.text);
      expect(t.takeException(), isNull);
    });

    test(
      'the fields are optional, and a host that has them sends the old ones',
      () async {
        final c = await open();
        c.lyrics.showTransient(passage('John 3:16-18'));
        final field = c.lyrics.field(LyricTarget.stage)!;
        for (final key in ['label', 'text', 'reference', 'kind', 'key']) {
          expect(field[key], isNotNull, reason: key);
        }
        expect(field['reference'], 'John 3:16-17 · KJV');
        expect(field['passage'], 'John 3:16-18 · KJV');
        expect(field['shown'], 'verses 16-17');
        // The blocks an older screen builds from the same field.
        final old = {...field}
          ..remove('passage')
          ..remove('shown');
        expect(lyricBlocks(old).last.text, 'John 3:16-17 · KJV');
        expect(lyricBlocks(old).last.aside, isNull);
        expect(lyricBlocks(field).last.text, 'John 3:16-18 · KJV');
        expect(lyricBlocks(field).last.aside, 'verses 16-17');
      },
    );

    test(
      'web screens are sent the new fields, and an old host sends none',
      () async {
        final c = await open();
        c.lyrics.showTransient(passage('John 3:16-18'));
        final web = webLyrics(c.lyrics.field(LyricTarget.web)!);
        expect(web['passage'], 'John 3:16-18 · KJV');
        expect(web['shown'], 'verses 16-17');
        expect(web['reference'], 'John 3:16-17 · KJV');
        expect(web.containsKey('beyond'), isFalse);
        c.lyrics.next();
        c.lyrics.next();
        final out = webLyrics(c.lyrics.field(LyricTarget.web)!);
        expect(out['beyond'], isTrue);
        final fromOld = webLyrics({
          'key': 'k',
          'kind': 'scripture',
          'text': 'Words',
          'reference': 'John 3:16 · KJV',
        });
        expect(fromOld.containsKey('passage'), isFalse);
        expect(fromOld.containsKey('shown'), isFalse);
      },
    );
  });

  group('never clipped', () {
    for (final (name, size) in [
      ('16:9', const Size(1920, 1080)),
      ('4:3', const Size(1024, 768)),
      ('21:9', const Size(1920, 823)),
      ('upright phone', const Size(360, 780)),
      ('narrow strip', const Size(900, 200)),
    ]) {
      testWidgets('long verses, three at once, $name', (t) async {
        final c = await open();
        await c.lyrics.setLook(c.lyrics.look.edited(versesPerSlide: '3'));
        // Three of the longest verses a chapter has on one slide.
        c.lyrics.showTransient(passage('Esther 8:8-10'));
        expect(c.lyrics.slide!.shown, 'verses 8-10');
        await show(t, picture(fieldOf(c)), size);
        expect(t.takeException(), isNull);
        final stage = t.getRect(find.byKey(const ValueKey('lyric-stage')));
        final words = t.getRect(find.byKey(const ValueKey('lyric-words')));
        expect(words.left, greaterThanOrEqualTo(stage.left - .5), reason: name);
        expect(words.right, lessThanOrEqualTo(stage.right + .5), reason: name);
        expect(words.top, greaterThanOrEqualTo(stage.top - .5), reason: name);
        expect(
          words.bottom,
          lessThanOrEqualTo(stage.bottom + .5),
          reason: name,
        );
        expect(find.text('verses 8-10'), findsOneWidget);
      });
    }

    test(
      'a slide the budget allows is set at the smallest text size or more',
      () {
        // Fill slides of whole chapters, on the 16:9 screen the budget is for.
        const screen = Size(1920, 1080);
        final room = lyricRoom(screen), most = lyricMostSize(screen, 's');
        var checked = 0;
        for (final book in ['Psalms', 'Luke', 'Isaiah', 'Romans']) {
          final b = kjv.books.indexOf(book);
          for (var ch = 1; ch <= kjv.text[b].length && ch <= 40; ch++) {
            final item = passage('${singularBook(book)} $ch');
            for (final s in item.slides) {
              // A verse of one or two lines is held to its own size rule.
              if (budgetLines(s.text) < 3) continue;
              final fit = fitLyricBlocks(
                lyricBlocks({'kind': 'scripture', ...s.toJson()}),
                room,
                most: most,
                lineHeight: 1.22,
              );
              expect(
                fit.size,
                greaterThanOrEqualTo(most * .995),
                reason: '${s.label}: ${s.text}',
              );
              checked++;
            }
          }
        }
        expect(checked, greaterThan(300));
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );
  });
}
