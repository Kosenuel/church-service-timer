import 'dart:convert';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/app/lyrics_controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:church_service_timer/pairing/pairing.dart';
import 'package:church_service_timer/pairing/stage_surface.dart';
import 'package:church_service_timer/web_stage/web_stage_server.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/widget_setup.dart';

// Sermons and announcements of slides on the screens: points shown one at
// a time, moving on by itself, the Sermon title standby from the plan, and
// what a paired screen or a web screen of an older version gets. See
// docs/LYRICS-DESIGN.md, "Sermons and the slide editor".

class _Wire implements PairWire {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

final sermon = LyricItem(
  id: 'shepherd',
  kind: 'sermon',
  title: 'The Good Shepherd',
  by: 'Pastor Samuel',
  speakerOnSlides: true,
  deck: const [
    DeckSlide(
      layout: 'title',
      heading: 'The Good Shepherd',
      sub: 'Pastor Samuel',
    ),
    DeckSlide(
      layout: 'bullets',
      heading: 'He knows his sheep',
      points: ['By name', 'Not a number', 'Your story'],
      reveal: true,
    ),
    DeckSlide(
      layout: 'quote',
      text: 'I am the good shepherd.',
      who: 'Jesus, John 10:14',
    ),
  ],
);

LyricItem camp({bool loop = false, bool auto = true}) => LyricItem(
  id: 'camp',
  kind: 'announcement',
  title: 'Youth camp',
  auto: auto,
  loop: loop,
  seconds: 5,
  deck: const [
    DeckSlide(layout: 'title', heading: 'Youth camp 2027'),
    DeckSlide(layout: 'bullets', heading: 'Bring', points: ['A Bible']),
    DeckSlide(layout: 'text', heading: 'Sign up', text: 'At the desk.'),
  ],
);

Future<AppController> open() async {
  final c = AppController(FakePort());
  await c.initialize(startTicker: false);
  addTearDown(c.dispose);
  await c.lyrics.save(sermon);
  await c.lyrics.save(camp());
  await c.lyrics.save(
    LyricItem(
      id: 'amazing',
      kind: 'song',
      title: 'Amazing Grace',
      words: 'Verse 1\nAmazing grace\n\nVerse 2\nTwas grace',
    ),
  );
  return c;
}

/// Waits for the save a slide put up started (it notes the item as used).
Future<void> settled(AppController c) async {
  for (var i = 0; i < 50 && c.busy; i++) {
    await (c.pendingWrite ??
        Future<void>.delayed(const Duration(milliseconds: 20)));
  }
}

void main() {
  setUpAll(loadAppFonts);

  group('points one at a time', () {
    test('Next shows the next point and Previous hides one', () async {
      final c = await open();
      final l = c.lyrics;
      l.show('shepherd', 0);
      l.next();
      expect(l.slide!.deck!['shown'], 0, reason: 'the heading alone');
      expect(
        l.statusLine,
        'The Good Shepherd · He knows his sheep · points to come',
      );
      l.next();
      expect(l.slide!.deck!['shown'], 1);
      expect(
        l.statusLine,
        'The Good Shepherd · He knows his sheep · point 1 of 3',
      );
      l.next();
      l.next();
      expect(l.slide!.deck!['shown'], isNull, reason: 'all shown');
      l.previous();
      expect(l.slide!.deck!['shown'], 2);
      // Every step keeps the same heading and points, so nothing moves.
      expect(l.slide!.deck!['points'], [
        'By name',
        'Not a number',
        'Your story',
      ]);
      // Go back undoes a step as it undoes a slide.
      l.goBack();
      expect(l.slide!.deck!['shown'], isNull);
      l.goBack();
      expect(l.slide!.deck!['shown'], 2);
      await settled(c);
    });

    test(
      'the Next box, the marks and Slides and timer know the steps',
      () async {
        final c = await open();
        final l = c.lyrics;
        l.show('shepherd', 2);
        final next = l.upNext(null)!;
        expect(next.slide.label, 'He knows his sheep · point 2 of 3');
        // Slides and timer gets the point that appears next.
        await c.screens.setShow('room', 'monitor');
        final monitor = l.confidenceField()!;
        expect((monitor['next'] as Json)['line'], 'Not a number');
        expect(monitor.containsKey('deck'), isFalse);
        // One mark a slide: the four steps of the points are one.
        final slides = l.slidesOf(l.item!);
        expect(LyricsController.slideStarts(slides), [0, 1, 5]);
        expect(LyricsController.slideStart(slides, 3), 1);
        await settled(c);
      },
    );
  });

  group('moving on by itself', () {
    testWidgets('counts down, moves on, restarts on Next, stops on Clear', (
      t,
    ) async {
      final c = (await t.runAsync(open))!;
      final l = c.lyrics;
      l.show('camp', 0);
      expect(l.autoLeft, 5);
      await t.pump(const Duration(seconds: 2));
      expect(l.autoLeft, 3);
      expect(l.index, 0);
      await t.pump(const Duration(seconds: 3));
      expect(l.index, 1, reason: 'moved on by itself');
      expect(l.autoLeft, 5, reason: 'and counts again');
      await t.pump(const Duration(seconds: 3));
      // A Next by hand is never followed at once by one by itself.
      l.next();
      expect(l.index, 2);
      expect(l.autoLeft, isNull, reason: 'the last slide, no start again');
      await t.pump(const Duration(seconds: 10));
      expect(l.index, 2);
      l.show('camp', 0);
      await t.pump(const Duration(seconds: 1));
      expect(l.autoLeft, 4);
      l.clear();
      expect(l.autoLeft, isNull);
      await t.pump(const Duration(seconds: 10));
      expect(l.slide, isNull);
      await t.runAsync(() => settled(c));
    });

    testWidgets('starts again after the last; Black and Panic stop it', (
      t,
    ) async {
      final c = (await t.runAsync(open))!;
      await t.runAsync(() => c.lyrics.save(camp(loop: true)));
      final l = c.lyrics;
      l.show('camp', 2);
      expect(l.autoLeft, 5);
      expect(l.upNext(null)!.slide.label, 'Youth camp 2027');
      await t.pump(const Duration(seconds: 5));
      expect(l.index, 0, reason: 'started again');
      l.toggleBlack();
      expect(l.autoLeft, isNull);
      await t.pump(const Duration(seconds: 6));
      expect(l.index, 0);
      l.toggleBlack();
      expect(l.autoLeft, 5);
      l.panic();
      expect(l.autoLeft, isNull);
      // Another item stops it too.
      l.show('camp', 1);
      l.show('amazing', 0);
      expect(l.autoLeft, isNull);
      await t.runAsync(() => settled(c));
    });

    test('an announcement that does not move on has no count', () async {
      final c = await open();
      await c.lyrics.save(camp(auto: false));
      c.lyrics.show('camp', 0);
      expect(c.lyrics.autoLeft, isNull);
      await settled(c);
    });
  });

  group('the Sermon title standby', () {
    test(
      'takes its line from the sermon in the plan, else what was typed',
      () async {
        final c = await open();
        final l = c.lyrics;
        await l.setLook(l.look.copyWith(standby: 'sermon'));
        l.setSermonTitle('Typed title');
        l.showStandby();
        expect(l.standbyField(LyricTarget.second)!['sermon'], 'Typed title');
        TodaysPlan.of(c).addLibrary(c.state.lyrics.byId('shepherd')!);
        expect(
          l.standbyField(LyricTarget.second)!['sermon'],
          'The Good Shepherd · Pastor Samuel',
        );
        // Panic's Sermon title follows the same rule.
        l.setSermonTitle('');
        expect(l.panicShown('sermon'), 'sermon');
        await settled(c);
      },
    );
  });

  group('what screens get', () {
    test(
      'a paired screen gets the layout, and readable words without it',
      () async {
        final c = await open();
        await c.screens.setShow('stage', 'slides');
        await c.screens.move('pair:phone', 'stage');
        await c.lyrics.setLook(c.lyrics.look.copyWith(toStage: true));
        c.lyrics.show('shepherd', 1 + 3);
        final peer = PairPeer('phone', 'Pulpit phone', 'stage', _Wire());
        final sent =
            jsonDecode(
                  jsonEncode(
                    c.decoratePairedSnapshot(peer, c.pairedSnapshot(false)),
                  ),
                )
                as Json;
        final lyrics = sent['lyrics'] as Json;
        expect(lyrics['kind'], 'announcement');
        // What an older screen draws: the heading and the points as lines.
        expect(lyrics['title'], 'He knows his sheep');
        expect(lyrics['text'], '• By name\n• Not a number\n• Your story');
        expect((lyrics['deck'] as Json)['layout'], 'bullets');
        expect(lyrics['corner'], 'Pastor Samuel');
        await settled(c);
      },
    );

    test('the web page gets the layout, checked', () async {
      final c = await open();
      c.lyrics.show('shepherd', 2);
      final web = webLyrics(c.lyrics.field(LyricTarget.web)!);
      expect(web['kind'], 'announcement');
      expect(web['text'], '• By name');
      final deck = web['deck'] as Json;
      expect(deck['layout'], 'bullets');
      expect(deck['shown'], 1);
      expect(deck['points'], ['By name', 'Not a number', 'Your story']);
      expect(web['corner'], 'Pastor Samuel');
      // Anything odd is left out or put right.
      final odd = webDeck({
        'layout': 'banner',
        'points': [1, 'Two', 'x' * 500],
        'size': 'huge',
        'ink': 'red',
        'upDown': 'sideways',
        'shown': -3,
      });
      expect(odd['layout'], 'text');
      expect(odd['points'], ['Two', 'x' * deckPointLength]);
      expect(odd['size'], 'normal');
      expect(odd['ink'], 'gold');
      expect(odd['upDown'], 'middle');
      expect(odd.containsKey('shown'), isFalse);
      await settled(c);
    });

    testWidgets('an older screen draws an old snapshot as before, and a new '
        'snapshot without what it does not know', (t) async {
      // A screen of this version given a field from a host of 0.40 (no
      // `deck`) draws it as an announcement, as it always did.
      const old = {
        'v': 1,
        'key': 'a:0:false',
        'kind': 'announcement',
        'label': 'Announcement',
        'title': 'Harvest lunch',
        'text': 'Join us after the service.',
        'bg': 'midnight',
        'dim': 70,
        'size': 'm',
        'align': 'center',
        'motion': false,
      };
      setScreen(t, const Size(960, 540));
      Future<void> draw(Json lyrics) async {
        await t.pumpWidget(
          MaterialApp(
            home: StageSurface(
              data: {'stageSharing': true, 'phase': 'active', 'lyrics': lyrics},
              stale: false,
            ),
          ),
        );
        await t.pump(const Duration(milliseconds: 400));
      }

      await draw(old);
      expect(find.byKey(const ValueKey('deck-words')), findsNothing);
      expect(find.text('Harvest lunch'), findsOneWidget);
      // A new host's slide without its `deck` part, as a screen that does
      // not know it reads it: the words, readable.
      final c = (await t.runAsync(open))!;
      c.lyrics.show('shepherd', 4);
      final field = c.lyrics.field(LyricTarget.second)!..remove('deck');
      await draw(field);
      expect(find.text('He knows his sheep'), findsOneWidget);
      // Each typed line is drawn as a line of its own.
      expect(find.text('• By name'), findsOneWidget);
      expect(find.text('• Your story'), findsOneWidget);
      await t.runAsync(() => settled(c));
    });
  });

  group('the Library', () {
    test('a sermon keeps earlier versions, duplicates and archives', () async {
      final c = await open();
      final before = c.state.lyrics.byId('shepherd')!;
      await c.lyrics.save(before.copyWith(by: 'Pastor Ruth'));
      final versions = c.state.lyricHistory.of('shepherd');
      expect(versions.single.by, 'Pastor Samuel');
      expect(versions.single.kind, 'sermon');
      expect(versions.single.deck, hasLength(3));
      await c.lyrics.changeLibrary(
        (now) => now.savedAll([
          before.copyWith(id: 'copy', title: 'The Good Shepherd (copy)'),
          c.state.lyrics.byId('shepherd')!.copyWith(archived: true),
        ]),
      );
      expect(c.state.lyrics.byId('copy')!.deck, hasLength(3));
      expect(
        libraryView(
          c.state.lyrics,
          const LibraryQuery(kind: 'sermon', today: '2026-11-30'),
        ).map((i) => i.id),
        ['copy'],
        reason: 'the archived one is out of the list',
      );
      expect(
        libraryView(
          c.state.lyrics,
          const LibraryQuery(today: '2026-11-30', text: 'not a number'),
        ).map((i) => i.id),
        ['copy'],
        reason: 'a search finds a sermon by the words on its slides',
      );
      await settled(c);
    });
  });
}
