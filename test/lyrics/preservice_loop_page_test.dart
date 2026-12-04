import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/loop_stage.dart';
import 'package:church_service_timer/pairing/stage_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/look_edit.dart';
import '../support/pictures.dart';
import '../support/widget_setup.dart';
import 'lyrics_page_test.dart' show openLyrics, settle;
import 'standby_page_test.dart' show k;

// The pre-service loop on the Slides page: Standby's two lines, the loop's
// list and its choices, the row menu, the pane while it runs (an item, a
// countdown slide, the last minutes, Starting soon), Start the loop and
// Stop, and the countdown slide as the stage screens draw it. Screenshots
// at 1366 x 768 and on a phone (text 1.0 and 1.6), checked against the
// approved mockup. See docs/LYRICS-DESIGN.md, "The pre-service loop".

/// 10:30 today, the start time set on Live.
final startTime = DateTime(2026, 12, 6, 10, 30).millisecondsSinceEpoch;
int at(int h, int m, [int s = 0]) =>
    startTime + ((h - 10) * 3600 + (m - 30) * 60 + s) * 1000;

void setClock(AppController c, int wall) {
  final port = c.port as FakePort;
  port.at = Stamp(start.mono + wall - startTime, wall, start.boot);
  c.now = port.at;
  c.lyrics.loop.check();
}

/// The Slides page with the mockup's library and loop, a 10:30 start set
/// on Live, and the clock at [clock].
Future<AppController> openLoop(
  WidgetTester t, {
  Size size = const Size(1366, 768),
  bool desktop = true,
  double scale = 1,
  int? clock,
  bool on = true,
}) async {
  final c = await openLyrics(
    t,
    size: size,
    desktop: desktop,
    running: false,
    textScale: scale,
  );
  await t.runAsync(() async {
    final pics = await keepTestPictures(c.port);
    setClock(c, at(9, 40));
    await c.commit((draft, _) {
      draft.churchName = 'Grace Chapel Kampala';
      draft.lyrics = draft.lyrics
          .savedAll([
            LyricItem(
              id: 'welcome',
              kind: 'announcement',
              title: 'Welcome to Grace Chapel',
              words:
                  'We are glad you are here.\nFind a seat, and say hello to someone new.',
            ),
            LyricItem(
              id: 'camp',
              kind: 'announcement',
              title: 'Youth camp',
              deck: const [
                DeckSlide(
                  layout: 'title',
                  heading: 'Youth camp',
                  sub: 'Friday 12 to Sunday 14 December',
                ),
                DeckSlide(
                  layout: 'text',
                  heading: 'Youth camp',
                  text: 'Ages 12 to 18. Bring a Bible and a warm jumper.',
                ),
                DeckSlide(
                  layout: 'text',
                  heading: 'Youth camp',
                  text: 'Sign up at the welcome desk by Sunday 7 December.',
                ),
              ],
            ),
            LyricItem(
              id: 'front',
              kind: 'picture',
              title: 'Church front',
              picture: pics.church,
            ),
            LyricItem(
              id: 'carols',
              kind: 'announcement',
              title: 'Carol service',
              words: 'Saturday 20 December · 6 pm',
              detail: 'Candles, carols and mince pies. Bring a friend.',
            ),
            LyricItem(
              id: 'sunrise',
              kind: 'picture',
              title: 'Sunrise',
              picture: pics.poster,
              video: const SlideVideo(
                id: 'v0123456789abcdef',
                ms: 24000,
                width: 1920,
                height: 1080,
              ),
            ),
            LyricItem(
              id: 'prayer',
              kind: 'announcement',
              title: 'Prayer requests',
              words:
                  'Fill in a card at the door,\nor speak to the prayer team after the service.',
            ),
            LyricItem(
              id: 'offering',
              kind: 'announcement',
              title: 'Giving',
              words: 'Give online, by mobile money, or at the door.',
            ),
          ])
          .withLoop(
            PreServiceLoop(
              on: on,
              entries: [
                for (final (id, s, title) in [
                  ('welcome', 10, 'Welcome to Grace Chapel'),
                  ('camp', 8, 'Youth camp'),
                  ('front', 8, 'Church front'),
                  ('carols', 10, 'Carol service'),
                  ('sunrise', 8, 'Sunrise'),
                  ('prayer', 8, 'Prayer requests'),
                ])
                  LoopEntry(id, seconds: s, title: title),
              ],
            ),
          );
    });
    await c.act(
      'load',
      value: Timeline('Sunday Service', const [
        Segment('Call to worship', 5),
        Segment('Sermon', 30),
      ], DisplaySettings()),
    );
    await c.act('schedule', value: startTime);
    // Still backgrounds, so the screenshots are steady.
    await c.lyrics.setLook(c.lyrics.look.copyWith(motion: 'still'));
    if (clock != null) setClock(c, clock);
  });
  await letPicturesDecode(t);
  await settle(t);
  return c;
}

/// The scrolling column of the pane (or the phone's one column).
Finder _column() {
  final screens = find.byKey(k('lyrics-column-screens'));
  final column = screens.evaluate().isNotEmpty
      ? screens
      : find.byKey(k('lyrics-column-narrow'));
  return find.descendant(of: column, matching: find.byType(Scrollable)).first;
}

/// Scrolls only the pane's column until [key] is in view, [alignment] down
/// it (0 at the top): the window itself never moves.
Future<void> reveal(WidgetTester t, String key, {double alignment = .5}) async {
  // Only the column moves (a drag could scroll the window under it too).
  final scroll = t.state<ScrollableState>(_column());
  for (var i = 0; i < 40 && find.byKey(k(key)).evaluate().isEmpty; i++) {
    final p = scroll.position;
    p.jumpTo(i == 0 ? 0 : (p.pixels + 300).clamp(0, p.maxScrollExtent));
    await t.pump();
  }
  // The column's own viewport: a list inside it (the loop's) has its own.
  final viewport =
      t.renderObject(
            find
                .descendant(of: _column(), matching: find.byType(Viewport))
                .first,
          )
          as RenderAbstractViewport;
  final to = viewport
      .getOffsetToReveal(t.renderObject(find.byKey(k(key))), alignment)
      .offset;
  scroll.position.jumpTo(
    to.clamp(scroll.position.minScrollExtent, scroll.position.maxScrollExtent),
  );
  await t.pump();
}

/// Opens the Standby section of the pane's strip.
Future<void> openRow(WidgetTester t, String row) async {
  await reveal(t, '$row-header');
  await t.tap(find.byKey(k('$row-header')));
  await settle(t);
}

/// The end of a test: the one clock stopped, the window empty.
Future<void> done(WidgetTester t, AppController c) async {
  c.lyrics.dispose();
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 2));
  forgetTestPictures();
}

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BibleLibrary.load();
  });

  group('Standby: before and during the service', () {
    testWidgets('two lines; A loop opens the loop\'s list, Same as during '
        'folds it away', (t) async {
      final c = await openLoop(t, on: false);
      await openRow(t, 'lyrics-standby');
      expect(find.byKey(k('lyrics-standby-before')), findsOneWidget);
      expect(find.byKey(k('loop-builder')), findsNothing);
      expect(find.byKey(k('lyrics-standby-choices')), findsOneWidget);
      await t.tap(find.byKey(k('loop-on')));
      await settle(t);
      expect(c.lyrics.loop.config.on, isTrue);
      expect(find.byKey(k('loop-builder')), findsOneWidget);
      // During the service folds to one line with Change.
      expect(find.byKey(k('lyrics-standby-choices')), findsNothing);
      expect(find.byKey(k('lyrics-standby-during')), findsOneWidget);
      await t.tap(find.byKey(k('lyrics-standby-change')));
      await settle(t);
      expect(find.byKey(k('lyrics-standby-choices')), findsOneWidget);
      expect(t.takeException(), isNull);
      await done(t, c);
    });

    testWidgets('the Standby cell says the loop and its end', (t) async {
      final c = await openLoop(t);
      await reveal(t, 'lyrics-standby');
      expect(
        find.descendant(
          of: find.byKey(k('lyrics-standby')),
          matching: find.text('Loop until 10:30'),
        ),
        findsOneWidget,
      );
      await done(t, c);
    });
  });

  group('the loop\'s list', () {
    testWidgets('seconds, the row menu, Add from the Library, the round', (
      t,
    ) async {
      final c = await openLoop(t);
      final l = c.lyrics.loop;
      await openRow(t, 'lyrics-standby');
      await reveal(t, 'loop-rows');
      expect(find.text('Youth camp'), findsWidgets);
      expect(
        t.widget<Text>(find.byKey(k('loop-detail-camp'))).data,
        'Announcement · 3 slides, 8 s each',
      );
      expect(
        t.widget<Text>(find.byKey(k('loop-detail-sunrise'))).data,
        'Video · its first frame, still',
      );
      expect(
        t.widget<Text>(find.byKey(k('loop-round'))).data,
        'One round takes 1 min 24 s, then it starts again.',
      );
      await reveal(t, 'loop-more-camp');
      await t.tap(find.byKey(k('loop-more-camp')));
      await settle(t);
      expect(l.config.entries[1].seconds, 9);
      // Move up from the row's menu.
      await t.tap(find.byKey(k('loop-menu-front')));
      await settle(t);
      await t.tap(find.byKey(k('loop-move-up')));
      await settle(t);
      expect(l.config.entries.map((e) => e.id).take(3), [
        'welcome',
        'front',
        'camp',
      ]);
      // Take out of the loop.
      await reveal(t, 'loop-menu-prayer');
      await t.tap(find.byKey(k('loop-menu-prayer')));
      await settle(t);
      await t.tap(find.byKey(k('loop-take-out')));
      await settle(t);
      expect(l.config.entries.map((e) => e.id), isNot(contains('prayer')));
      // Add from the Library: what is not in it yet.
      await reveal(t, 'loop-add');
      await t.tap(find.byKey(k('loop-add')));
      await settle(t);
      expect(find.byKey(k('loop-add-prayer')), findsOneWidget);
      expect(find.byKey(k('loop-add-offering')), findsOneWidget);
      expect(find.byKey(k('loop-add-welcome')), findsNothing);
      await t.tap(find.byKey(k('loop-add-offering')));
      await settle(t);
      expect(l.config.entries.last.id, 'offering');
      expect(t.takeException(), isNull);
      await done(t, c);
    });

    testWidgets('the countdown, when it starts, videos and the groups', (
      t,
    ) async {
      final c = await openLoop(t);
      final l = c.lyrics.loop;
      await openRow(t, 'lyrics-standby');
      await reveal(t, 'loop-corner');
      await t.tap(find.byKey(k('loop-corner')));
      await settle(t);
      expect(l.config.corner, isFalse);
      await reveal(t, 'loop-manual');
      await t.tap(find.byKey(k('loop-manual')));
      await settle(t);
      expect(l.config.auto, isFalse);
      await reveal(t, 'loop-videos');
      await t.tap(find.byKey(k('loop-videos')));
      await settle(t);
      expect(l.config.videos, isTrue);
      final room = c.screens.setup.groups.firstWhere((g) => g.show == 'slides');
      await reveal(t, 'loop-group-${room.id}');
      await t.tap(find.byKey(k('loop-group-${room.id}')));
      await settle(t);
      expect(l.config.leftOut, {room.id});
      expect(t.takeException(), isNull);
      await done(t, c);
    });

    testWidgets('a deleted item is noted, and OK tidies the list', (t) async {
      final c = await openLoop(t);
      await t.runAsync(() => c.lyrics.delete('carols'));
      await openRow(t, 'lyrics-standby');
      await reveal(t, 'loop-missing');
      expect(
        find.textContaining('“Carol service” was deleted from the Library'),
        findsOneWidget,
      );
      await t.tap(find.byKey(k('loop-missing-ok')));
      await settle(t);
      expect(c.lyrics.loop.missing, isEmpty);
      expect(find.byKey(k('loop-missing')), findsNothing);
      await done(t, c);
    });
  });

  group('the pane while it runs', () {
    testWidgets('STANDBY, the marks, the status, the Next box and the bar; '
        'Next steps the loop; Stop and Start the loop', (t) async {
      final c = await openLoop(t, clock: at(10, 12));
      final l = c.lyrics.loop;
      expect(l.showing, isTrue);
      expect(
        t.widget<Text>(find.byKey(k('lyrics-state-text'))).data,
        'STANDBY',
      );
      expect(
        find.text('Standby · Loop · Welcome to Grace Chapel'),
        findsOneWidget,
      );
      expect(find.text('1 of 10'), findsOneWidget);
      expect(find.byKey(k('loop-bar')), findsOneWidget);
      expect(
        t.widget<Text>(find.byKey(k('lyrics-next-title'))).data,
        'Youth camp · slide 1 of 3',
      );
      expect(
        t.widget<Text>(find.byKey(k('lyrics-next-detail'))).data,
        startsWith('By itself in '),
      );
      await t.tap(find.byKey(k('lyrics-next')));
      await settle(t);
      expect(l.statusLine, 'Standby · Loop · Youth camp · slide 1 of 3');
      await t.tap(find.byKey(k('loop-stop')));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await settle(t);
      expect(l.running, isFalse);
      expect(find.byKey(k('loop-start')), findsOneWidget);
      await t.tap(find.byKey(k('loop-start')));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await settle(t);
      expect(l.running, isTrue);
      expect(t.takeException(), isNull);
      await done(t, c);
    });

    testWidgets('after Start on Live, the pane says the loop ended', (t) async {
      final c = await openLoop(t, clock: at(10, 31));
      await t.runAsync(() => c.act('start'));
      await settle(t);
      expect(find.byKey(k('loop-ended')), findsOneWidget);
      expect(find.byKey(k('loop-bar')), findsNothing);
      await done(t, c);
    });
  });

  group('screenshots, 1366 x 768', () {
    testWidgets('Standby with the two lines and the loop\'s list', (t) async {
      final c = await openLoop(t, clock: at(10, 12));
      await openRow(t, 'lyrics-standby');
      await reveal(t, 'loop-rows');
      await t.drag(
        find.byKey(k('lyrics-column-screens')),
        const Offset(0, -40),
      );
      await settle(t);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/loop-builder-1366.png'),
      );
      await done(t, c);
    });

    testWidgets('the loop\'s choices', (t) async {
      final c = await openLoop(t, clock: at(10, 12));
      await openRow(t, 'lyrics-standby');
      await reveal(t, 'loop-group-${c.screens.setup.groups.last.id}');
      await settle(t);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/loop-builder-choices-1366.png'),
      );
      await done(t, c);
    });

    testWidgets('the row menu', (t) async {
      final c = await openLoop(t, clock: at(10, 12));
      await openRow(t, 'lyrics-standby');
      await reveal(t, 'loop-menu-front');
      await t.tap(find.byKey(k('loop-menu-front')));
      await settle(t);
      expect(find.text('Take out of the loop'), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/loop-row-menu-1366.png'),
      );
      await done(t, c);
    });

    for (final (name, clock, steps) in [
      ('item', at(10, 12), 1),
      ('countdown', at(10, 12), 5),
      ('last-minutes', at(10, 28, 30), 0),
      ('starting-soon', at(10, 31), 0),
    ]) {
      testWidgets('the pane: $name', (t) async {
        final c = await openLoop(t, clock: clock);
        for (var i = 0; i < steps; i++) {
          c.lyrics.next();
        }
        await settle(t);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/loop-pane-$name-1366.png'),
        );
        await done(t, c);
      });
    }
  });

  group('screenshots, phone', () {
    for (final scale in [1.0, 1.6]) {
      final tag = scale == 1 ? '' : '-1.6';
      testWidgets('the pane while it runs, text $scale', (t) async {
        final c = await openLoop(
          t,
          size: const Size(360, 780),
          desktop: false,
          scale: scale,
          clock: at(10, 12),
        );
        c.lyrics.next();
        await settle(t);
        await reveal(t, 'loop-bar');
        await settle(t);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/loop-pane-phone$tag.png'),
        );
        await done(t, c);
      });

      testWidgets('the loop\'s list, text $scale', (t) async {
        final c = await openLoop(
          t,
          size: const Size(360, 780),
          desktop: false,
          scale: scale,
          clock: at(10, 12),
        );
        await openRow(t, 'lyrics-standby');
        await reveal(t, 'lyrics-standby-before', alignment: 0);
        await settle(t);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/loop-builder-phone$tag.png'),
        );
        await done(t, c);
      });
    }
  });

  group('the countdown slide on the stage screens', () {
    for (final (shape, size) in const [
      ('16x9', Size(960, 540)),
      ('4x3', Size(800, 600)),
      ('phone', Size(360, 780)),
    ]) {
      for (final (name, clock) in [
        ('countdown', at(10, 21, 59)),
        ('starting-soon', at(10, 31)),
      ]) {
        testWidgets('$name on a $shape screen', (t) async {
          final c = (await t.runAsync(() async {
            final c = AppController(FakePort());
            await c.initialize(startTicker: false);
            await c.commit((draft, _) {
              draft.churchName = 'Grace Chapel Kampala';
              draft.lyrics = draft.lyrics
                  .saved(
                    LyricItem(
                      id: 'welcome',
                      kind: 'announcement',
                      title: 'Welcome',
                    ),
                  )
                  .withLoop(
                    const PreServiceLoop(
                      on: true,
                      entries: [LoopEntry('welcome')],
                      last: true,
                      lastMinutes: 10,
                    ),
                  );
            });
            setClock(c, at(9, 40));
            await c.act(
              'load',
              value: Timeline('Sunday', const [
                Segment('Welcome', 5),
              ], DisplaySettings()),
            );
            await c.act('schedule', value: startTime);
            await c.lyrics.setLook(
              c.lyrics.look.edited(background: 'midnight', motion: 'still'),
            );
            return c;
          }))!;
          // In the last 10 minutes: only the countdown.
          setClock(c, clock);
          setScreen(t, size);
          await t.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              home: Scaffold(
                backgroundColor: Colors.black,
                body: StageSurface(
                  data: {...c.stageWindowSnapshot(), 'stageSharing': true},
                  stale: false,
                ),
              ),
            ),
          );
          await t.pump(const Duration(milliseconds: 600));
          expect(find.byType(LoopCountWords), findsOneWidget);
          expect(t.takeException(), isNull);
          await expectLater(
            find.byType(StageSurface),
            matchesGoldenFile('../goldens/loop-$name-stage-$shape.png'),
          );
          c.lyrics.dispose();
          await t.pumpWidget(const SizedBox());
          c.dispose();
        });
      }
    }
  });
}
