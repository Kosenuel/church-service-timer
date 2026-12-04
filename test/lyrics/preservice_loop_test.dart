import 'dart:convert';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/slide_videos.dart';
import 'package:church_service_timer/web_stage/web_stage_server.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/versions.dart';

// The pre-service loop: when it runs, the order the screens play, the
// countdown, Start and Stop, a slide sent over it, Panic and Black, a
// restart, items deleted from the Library, the groups, what each kind of
// screen is sent, and the saved versions. One Sunday morning as the
// approved mockup draws it: a 10:30 start, the loop by itself from 10:00,
// the last 2 minutes only the countdown, Starting soon past 10:30 until
// Start is pressed. See docs/LYRICS-DESIGN.md, "The pre-service loop".

const video = SlideVideo(
  id: 'v0123456789abcdef',
  ms: 24000,
  width: 1920,
  height: 1080,
);
const picture = SlidePicture(id: 'p0123456789abcdef', width: 1200, height: 800);
const frame = SlidePicture(id: 'pfedcba9876543210', width: 1920, height: 1080);

final library = [
  LyricItem(
    id: 'welcome',
    kind: 'announcement',
    title: 'Welcome to Grace Chapel',
    words: 'We are glad you are here.',
  ),
  LyricItem(
    id: 'camp',
    kind: 'announcement',
    title: 'Youth camp',
    deck: const [
      DeckSlide(layout: 'title', heading: 'Youth camp'),
      DeckSlide(
        layout: 'bullets',
        heading: 'Bring',
        points: ['A Bible', 'A warm jumper'],
        reveal: true,
      ),
      DeckSlide(layout: 'text', heading: 'Sign up', text: 'At the desk.'),
    ],
  ),
  LyricItem(
    id: 'front',
    kind: 'picture',
    title: 'Church front',
    picture: picture,
  ),
  LyricItem(id: 'carols', kind: 'announcement', title: 'Carol service'),
  LyricItem(
    id: 'sunrise',
    kind: 'picture',
    title: 'Sunrise',
    picture: frame,
    video: video,
  ),
  LyricItem(id: 'prayer', kind: 'announcement', title: 'Prayer requests'),
  LyricItem(
    id: 'amazing',
    kind: 'song',
    title: 'Amazing Grace',
    words: 'Verse 1\nAmazing grace\n\nVerse 2\nTwas grace',
  ),
];

/// The mockup's loop: Welcome 10 s, Youth camp (3 slides) 8 s, Church
/// front 8 s, a countdown slide, Carol service 10 s, Sunrise (a video)
/// and Prayer requests 8 s.
final mockLoop = PreServiceLoop(
  on: true,
  entries: [
    for (final (id, s) in [
      ('welcome', 10),
      ('camp', 8),
      ('front', 8),
      ('carols', 10),
      ('sunrise', 8),
      ('prayer', 8),
    ])
      LoopEntry(id, seconds: s, title: id),
  ],
);

/// 10:00 on the test's morning, as wall time: the clock starts at 09:20.
final morning = start.wall;
int clock(int h, int m, [int s = 0]) =>
    morning + ((h - 9) * 3600 + (m - 20) * 60 + s) * 1000;

/// Moves the test's clock (wall and monotonic together) to [wall], as
/// the host's tick reads it, and lets the loop follow.
void setClock(AppController c, int wall) {
  final port = c.port as FakePort;
  port.at = Stamp(start.mono + wall - start.wall, wall, start.boot);
  c.now = port.at;
  c.lyrics.loop.check();
}

Future<AppController> open({
  PreServiceLoop? loop,
  bool schedule = true,
  FakePort? port,
}) async {
  final p = port ?? FakePort();
  final c = AppController(p);
  await c.initialize(startTicker: false);
  addTearDown(c.dispose);
  await c.commit((draft, _) {
    draft.churchName = 'Grace Chapel';
    draft.lyrics = draft.lyrics.savedAll(library).withLoop(loop ?? mockLoop);
  });
  if (schedule) {
    await c.act('load', value: timeline());
    await c.act('schedule', value: clock(10, 30));
  }
  return c;
}

/// Waits for a save under way (putting a slide up notes it as used).
Future<void> settled(AppController c) async {
  for (var i = 0; i < 50 && c.busy; i++) {
    await (c.pendingWrite ??
        Future<void>.delayed(const Duration(milliseconds: 20)));
  }
}

/// The end of a test on the test's clock: the save under way finished, and
/// the one clock stopped.
Future<void> done(WidgetTester t, AppController c) async {
  await t.runAsync(() => settled(c));
  c.lyrics.dispose();
}

/// What the screens of Church Auditorium (a group showing Slides) get.
Json? room(AppController c, [LyricTarget kind = LyricTarget.stage]) {
  final data = c.screens.decorate(<String, dynamic>{}, 'web:x', kind);
  return data['lyrics'] as Json?;
}

/// The loop's step on the screens, as the operator reads it.
String now(AppController c) => c.lyrics.loop.statusLine;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the order the screens play', () {
    test('every slide of an announcement, the picture, the video, a '
        'countdown slide after every 3 items and at the end', () async {
      final c = await open();
      final l = c.lyrics.loop;
      final steps = l.steps;
      expect(
        [for (final s in steps) l.titleOf(s)],
        [
          'Welcome to Grace Chapel',
          'Youth camp · slide 1 of 3',
          'Youth camp · slide 2 of 3',
          'Youth camp · slide 3 of 3',
          'Church front',
          'Countdown',
          'Carol service',
          'Sunrise',
          'Prayer requests',
          'Countdown',
        ],
      );
      expect(
        [for (final s in steps) s.seconds],
        [
          10, 8, 8, 8, 8, 8, 10, 8, 8, 8, //
        ],
      );
      // The points shown one at a time are shown whole.
      final bring = c.lyrics.slidesOf(c.lyrics.library.byId('camp')!);
      expect(bring[steps[2].slide].deck!['shown'], isNull);
      // Videos are off until tried: Sunrise shows its first frame for its
      // own seconds.
      expect(steps[7].video, isFalse);
      expect(l.roundSeconds, 10 + 24 + 8 + 8 + 10 + 8 + 8 + 8);
      expect(loopLength(l.roundSeconds), '1 min 24 s');
    });

    test('with no start time there is nothing to count down to: no '
        'countdown slides, no corner', () async {
      final c = await open(schedule: false);
      await c.lyrics.loop.start();
      expect(c.lyrics.loop.running, isTrue);
      expect(c.lyrics.loop.steps.where((s) => s.countdown), isEmpty);
      final f = room(c)!;
      expect(f.containsKey('chip'), isFalse);
      // The builder still counts them in a round.
      expect(
        c.lyrics.loop.stepsWith(countdowns: true).where((s) => s.countdown),
        hasLength(2),
      );
      await settled(c);
    });

    test('loopClock and loopLength say the time as the screens do', () {
      expect(loopClock(17 * 60000 + 59000), '17:59');
      expect(loopClock(120000), '2:00');
      expect(loopClock(500), '0:01');
      expect(loopClock(3900000), '1:05:00');
      expect(loopLength(45), '45 s');
      expect(loopLength(720), '12 min');
    });
  });

  group('one Sunday morning', () {
    testWidgets('before, by itself at 10:00, items and countdown slides in '
        'turn, the last minutes, Starting soon, and Start', (t) async {
      final c = (await t.runAsync(open))!;
      final l = c.lyrics.loop;
      setClock(c, clock(9, 50));
      expect(l.running, isFalse, reason: 'before 10:00');
      expect(room(c), isNull, reason: 'the screens show what they did');
      // 10:00, 30 minutes before: it starts by itself.
      setClock(c, clock(10, 0));
      expect(l.running, isTrue);
      expect(l.showing, isTrue);
      expect(now(c), 'Standby · Loop · Welcome to Grace Chapel');
      expect(l.positionLine, '1 of 10');
      var f = room(c)!;
      expect(f['kind'], 'announcement');
      expect(f['title'], 'Welcome to Grace Chapel');
      expect(f['chip'], 'Starts in 30:00');
      expect(l.left, 10);
      // Each moves on by itself, the clock counting once a second.
      Future<void> wait(int seconds) async {
        for (var i = 0; i < seconds; i++) {
          setClock(c, c.now.wall + 1000);
          await t.pump(const Duration(seconds: 1));
        }
      }

      await wait(9);
      expect(l.left, 1);
      expect(room(c)!['chip'], 'Starts in 29:51');
      await wait(1);
      expect(now(c), 'Standby · Loop · Youth camp · slide 1 of 3');
      expect(l.left, 8);
      await wait(8);
      expect(now(c), 'Standby · Loop · Youth camp · slide 2 of 3');
      await wait(16);
      expect(now(c), 'Standby · Loop · Church front');
      expect(room(c)!['pic'], isA<Map>());
      await wait(8);
      expect(now(c), 'Standby · Loop · Countdown');
      f = room(c)!;
      expect(f['count'], {'v': 1, 'time': '29:18', 'church': 'Grace Chapel'});
      expect(f['title'], 'The service starts in');
      expect(f['text'], '29:18');
      expect(f['detail'], 'Grace Chapel');
      expect(f.containsKey('chip'), isFalse, reason: 'it is the countdown');
      await wait(8);
      expect(now(c), 'Standby · Loop · Carol service');
      await wait(10 + 8 + 8 + 8);
      expect(now(c), 'Standby · Loop · Welcome to Grace Chapel');
      expect(l.position, 0, reason: 'round again');
      // 10:28: the last 2 minutes, only the countdown.
      setClock(c, clock(10, 28));
      expect(l.countOnly, isTrue);
      expect(now(c), 'Standby · Loop · Countdown');
      expect(l.positionLine, '', reason: 'the Next box says it');
      f = room(c)!;
      expect((f['count'] as Map)['time'], '2:00');
      expect(l.left, isNull, reason: 'nothing moves on');
      // Next by hand does nothing now.
      c.lyrics.next();
      expect(l.countOnly, isTrue);
      await wait(60);
      expect((room(c)!['count'] as Map)['time'], '1:00');
      // 10:30 and not started: Starting soon, never the service by itself.
      setClock(c, clock(10, 30, 1));
      f = room(c)!;
      expect(f['count'], {'v': 1, 'church': 'Grace Chapel'});
      expect(f['text'], 'Starting soon');
      expect(f['title'], isNull);
      expect(now(c), 'Standby · Loop · Starting soon');
      expect(c.state.session.phase, 'ready');
      await wait(5);
      expect(c.state.session.phase, 'ready');
      // Start on Live: the loop ends at once.
      await t.runAsync(() => c.act('start'));
      expect(l.running, isFalse);
      expect(room(c), isNull);
      expect(l.endedAt, isNotNull);
      expect(c.lyrics.standingBy, isTrue, reason: 'the service Standby');
      await done(t, c);
    });

    testWidgets('without the last minutes, the items go on past the start '
        'time with Starting soon in the corner', (t) async {
      final c = (await t.runAsync(
        () => open(loop: mockLoop.copyWith(last: false)),
      ))!;
      setClock(c, clock(10, 31));
      expect(c.lyrics.loop.countOnly, isFalse);
      expect(room(c)!['chip'], 'Starting soon');
      expect(room(c)!['title'], 'Welcome to Grace Chapel');
      await done(t, c);
    });

    test('a start time left from last week does not start it', () async {
      final c = await open();
      setClock(c, clock(10, 30) + loopStaleMs);
      expect(c.lyrics.loop.running, isFalse);
    });

    test('a loop set to start only when pressed waits for the press', () async {
      final c = await open(loop: mockLoop.copyWith(auto: false));
      setClock(c, clock(10, 15));
      expect(c.lyrics.loop.running, isFalse);
      expect(c.lyrics.loop.armed, isTrue);
      await c.lyrics.loop.start();
      expect(c.lyrics.loop.running, isTrue);
      expect(c.lyrics.loop.showing, isTrue);
    });
  });

  group('Start the loop and Stop', () {
    test('Start runs it at any time; Stop ends it and it does not start '
        'by itself again for that start time', () async {
      final c = await open();
      final l = c.lyrics.loop;
      setClock(c, clock(9, 30));
      expect(l.running, isFalse);
      await l.start();
      expect(l.running, isTrue);
      expect(c.state.loopRun!.started, isTrue);
      await l.stop();
      expect(l.running, isFalse);
      setClock(c, clock(10, 5));
      expect(l.running, isFalse, reason: 'stopped for this start time');
      expect(l.stopped, isTrue);
      // A different start time starts it by itself again.
      await c.act('schedule', value: clock(10, 35));
      setClock(c, clock(10, 6));
      expect(l.running, isTrue);
    });

    test('Start the loop with a slide up clears it', () async {
      final c = await open();
      c.lyrics.show('amazing', 0);
      await settled(c);
      await c.lyrics.loop.start();
      expect(c.lyrics.slide, isNull);
      expect(c.lyrics.loop.showing, isTrue);
      await settled(c);
    });

    test('Start on Live forgets the press, so the loop does not come back '
        'after the service', () async {
      final c = await open();
      await c.lyrics.loop.start();
      expect(c.state.loopRun, isNotNull);
      await c.act('start');
      expect(c.state.loopRun, isNull);
      expect(c.lyrics.loop.running, isFalse);
    });
  });

  group('over the loop', () {
    testWidgets('a slide sent takes over; Clear brings the loop back where '
        'it was', (t) async {
      final c = (await t.runAsync(open))!;
      final l = c.lyrics.loop;
      setClock(c, clock(10, 0));
      c.lyrics.next();
      c.lyrics.next();
      expect(now(c), 'Standby · Loop · Youth camp · slide 2 of 3');
      c.lyrics.show('amazing', 0);
      expect(l.showing, isFalse);
      expect(room(c)!['key'], startsWith('amazing:'));
      await t.pump(const Duration(seconds: 30));
      c.lyrics.clear();
      expect(l.showing, isTrue);
      expect(now(c), 'Standby · Loop · Youth camp · slide 2 of 3');
      expect(l.left, 8, reason: 'counted afresh');
      await done(t, c);
    });

    testWidgets('Next and Previous step the loop by hand', (t) async {
      final c = (await t.runAsync(open))!;
      setClock(c, clock(10, 0));
      await t.pump(const Duration(seconds: 4));
      c.lyrics.next();
      expect(now(c), 'Standby · Loop · Youth camp · slide 1 of 3');
      expect(c.lyrics.loop.left, 8, reason: 'a step by hand counts afresh');
      c.lyrics.previous();
      c.lyrics.previous();
      expect(now(c), 'Standby · Loop · Countdown', reason: 'round the end');
      expect(c.lyrics.slide, isNull, reason: 'nothing was put up');
      await done(t, c);
    });

    test(
      'Panic and Black cover it; Clear and Black again bring it back',
      () async {
        final c = await open();
        final l = c.lyrics.loop;
        setClock(c, clock(10, 0));
        c.lyrics.next();
        c.lyrics.panic();
        expect(l.showing, isFalse);
        expect(c.lyrics.panicking, isTrue);
        expect(room(c), isNull);
        c.lyrics.clear();
        expect(l.showing, isTrue);
        expect(now(c), 'Standby · Loop · Youth camp · slide 1 of 3');
        c.lyrics.toggleBlack();
        expect(room(c)!['black'], isTrue);
        expect(l.showing, isFalse);
        c.lyrics.toggleBlack();
        expect(l.showing, isTrue);
        // Go back from the slide put up returns to the loop.
        c.lyrics.show('amazing', 1);
        c.lyrics.goBack();
        expect(l.showing, isTrue);
        await settled(c);
      },
    );
  });

  group('restarts and the clock', () {
    test('restarted before the service, it resumes by itself; Start the '
        'loop pressed is kept', () async {
      final port = FakePort();
      final c = await open(port: port, loop: mockLoop.copyWith(auto: false));
      setClock(c, clock(10, 10));
      await c.lyrics.loop.start();
      c.lyrics.next();
      final saved = port.data!;
      expect((jsonDecode(saved) as Json)['loopRun'], isA<Map>());
      // The app starts again.
      final again = AppController(port..data = saved);
      await again.initialize(startTicker: false);
      addTearDown(again.dispose);
      expect(again.lyrics.loop.running, isTrue);
      expect(again.lyrics.loop.showing, isTrue);
      expect(again.lyrics.loop.position, 0, reason: 'from its first item');
    });

    test('the computer\'s clock set back or forward: the loop follows the '
        'start time and goes on', () async {
      final c = await open();
      final l = c.lyrics.loop;
      setClock(c, clock(10, 10));
      expect(l.running, isTrue);
      setClock(c, clock(9, 40));
      expect(l.running, isFalse, reason: 'before 10:00 again');
      setClock(c, clock(10, 29));
      expect(l.countOnly, isTrue);
      setClock(c, clock(10, 15));
      expect(l.showing, isTrue);
      expect(l.countOnly, isFalse);
    });

    test('Start pressed long ago (no service followed) is not held', () {
      const run = LoopRun(started: true, at: 0);
      expect(
        loopRuns(
          mockLoop.copyWith(auto: false),
          before: true,
          startsAt: null,
          now: loopStartedMs + 1,
          run: run,
        ),
        isFalse,
      );
      expect(
        loopRuns(
          mockLoop.copyWith(auto: false),
          before: true,
          startsAt: null,
          now: 1000,
          run: run,
        ),
        isTrue,
      );
    });
  });

  group('the Library changes', () {
    test('a deleted item drops out quietly and is noted; an empty loop '
        'falls back to the Standby of the service', () async {
      final c = await open(
        loop: mockLoop.copyWith(
          entries: const [
            LoopEntry('welcome', title: 'Welcome to Grace Chapel'),
            LoopEntry('carols', title: 'Carol service'),
          ],
          every: false,
        ),
      );
      final l = c.lyrics.loop;
      setClock(c, clock(10, 1));
      l.step(1);
      expect(now(c), 'Standby · Loop · Carol service');
      await c.lyrics.delete('carols');
      expect(l.missing.single.title, 'Carol service');
      expect(l.steps, hasLength(1));
      expect(now(c), 'Standby · Loop · Welcome to Grace Chapel');
      await c.lyrics.delete('welcome');
      expect(l.running, isFalse, reason: 'nothing left to play');
      expect(room(c), isNull);
      expect(c.lyrics.standingBy, isTrue);
      await l.tidy();
      expect(l.config.entries, isEmpty);
      expect(l.missing, isEmpty);
    });

    test('a change to the loop keeps the step showing', () async {
      final c = await open();
      final l = c.lyrics.loop;
      setClock(c, clock(10, 0));
      l.step(4);
      expect(now(c), 'Standby · Loop · Church front');
      final e = [...l.config.entries];
      final first = e.removeAt(0);
      await l.setConfig(l.config.copyWith(entries: [...e, first]));
      expect(now(c), 'Standby · Loop · Church front');
      expect(l.position, 3);
    });
  });

  group('groups', () {
    test('every group showing Slides, but one left out; Slides and timer '
        'keeps its countdown', () async {
      final c = await open();
      setClock(c, clock(10, 0));
      final setup = c.screens.setup;
      final roomGroup = c.screens.groupOf('web:x');
      expect(roomGroup.show, 'slides');
      Json decorate(String key) =>
          c.screens.decorate(<String, dynamic>{}, key, LyricTarget.stage);
      expect(decorate('web:x')['lyrics'], isA<Map>());
      // Left out: what it shows without the loop.
      await c.lyrics.loop.setConfig(
        c.lyrics.loop.config.copyWith(leftOut: {roomGroup.id}),
      );
      expect(decorate('web:x')['lyrics'], isNull);
      // Slides and timer keeps its countdown: no slide, no words.
      await c.lyrics.loop.setConfig(
        c.lyrics.loop.config.copyWith(leftOut: const {}),
      );
      await c.screens.setShow(roomGroup.id, 'monitor');
      final d = decorate('web:x');
      expect(d['lyrics'], isNull);
      expect(d['confidence'], isNull);
      expect(d['standby'], isNull);
      // A group showing the countdown is not touched.
      await c.screens.setShow(roomGroup.id, 'timer');
      expect(decorate('web:x')['lyrics'], isNull);
      expect(setup.groups, isNotEmpty);
    });
  });

  group('what each kind of screen gets', () {
    test('the second screen plays a video only with Play videos in the '
        'loop on and its file here; paired and web screens get the first '
        'frame', () async {
      final c = await open(
        loop: mockLoop.copyWith(
          entries: const [LoopEntry('sunrise', seconds: 6)],
          every: false,
        ),
      );
      // Its file is on this device.
      SlideVideoFiles.folder = '/data/slide-videos';
      SlideVideoFiles.kept.add(slideVideoFile(video.id));
      addTearDown(() {
        SlideVideoFiles.folder = null;
        SlideVideoFiles.kept.clear();
      });
      final l = c.lyrics.loop;
      setClock(c, clock(10, 0));
      var second = l.field(LyricTarget.second)!;
      expect(second.containsKey('vid'), isFalse, reason: 'videos are off');
      expect(second['pic'], isA<Map>());
      expect(l.steps.single.seconds, 6);
      await l.setConfig(l.config.copyWith(videos: true));
      expect(l.steps.single.seconds, 24, reason: 'to its end');
      expect(l.steps.single.video, isTrue);
      second = l.field(LyricTarget.second)!;
      final vid = second['vid'] as Map;
      expect(vid['id'], video.id);
      expect(vid.containsKey('sound'), isFalse);
      expect(vid.containsKey('loop'), isFalse, reason: 'plays once');
      final paired = l.field(LyricTarget.stage)!;
      expect(paired.containsKey('vid'), isFalse);
      expect(paired['pic'], isA<Map>());
      // The pane's preview and Next box draw the first frame.
      expect(c.lyrics.previewLoop()!.containsKey('vid'), isFalse);
    });

    test(
      'a web screen gets the countdown slide checked, and the corner',
      () async {
        final c = await open();
        setClock(c, clock(10, 0));
        final item = webLyrics(room(c, LyricTarget.web)!);
        expect(item['chip'], 'Starts in 30:00');
        setClock(c, clock(10, 29));
        final count = webLyrics(room(c, LyricTarget.web)!);
        expect(count['count'], {'time': '1:00', 'church': 'Grace Chapel'});
        expect(count['text'], '1:00');
        expect(count['title'], 'The service starts in');
        setClock(c, clock(10, 31));
        final soon = webLyrics(room(c, LyricTarget.web)!);
        expect(soon['count'], {'church': 'Grace Chapel'});
        expect(soon['text'], 'Starting soon');
        // Anything else in the corner is not passed on.
        expect(
          webLyrics({...room(c, LyricTarget.web)!, 'chip': '<b>'}),
          isNot(contains('chip')),
        );
      },
    );

    test('a screen of an older version draws the countdown slide as an '
        'announcement: the line, the time and the name', () async {
      final c = await open();
      setClock(c, clock(10, 29));
      final f = room(c)!;
      // What an older screen reads: kind, title, text and detail.
      expect(f['kind'], 'announcement');
      expect(
        [f['title'], f['text'], f['detail']],
        ['The service starts in', '1:00', 'Grace Chapel'],
      );
    });
  });

  group('a look for each kind, and crops', () {
    /// Songs and Bible passages looking plainly different.
    const songs = KindLook(background: 'midnight', dim: 30, size: 's');
    const bible = KindLook(background: 'aurora', dim: 80, size: 'l');

    test('its slides are drawn with the look the one resolver gives them: '
        'the Songs look, the countdown slide too', () async {
      final c = await open(
        loop: mockLoop.copyWith(
          entries: const [LoopEntry('welcome', seconds: 10)],
        ),
      );
      await c.lyrics.setLook(
        const LyricsLook(songs: songs, bible: bible, perKind: true),
      );
      final l = c.lyrics.loop;
      setClock(c, clock(10, 0));
      final f = room(c)!;
      expect(f['title'], 'Welcome to Grace Chapel');
      final welcome = c.state.lyrics.byId('welcome')!;
      final look = c.lyrics.look.forSlide(
        welcome,
        c.lyrics.slidesOf(welcome).first,
      );
      expect(look, songs);
      expect([f['bg'], f['dim'], f['size']], ['midnight', 30, 's']);
      // The Songs look is shown on the pane's tag, as for Standby.
      expect(c.lyrics.lookOnScreens, LookKind.songs);
      // The countdown slide, which has no item, takes the Songs look too.
      setClock(c, clock(10, 29));
      expect(l.countOnly, isTrue);
      final count = room(c)!;
      expect(count['count'], isA<Map>());
      expect([count['bg'], count['dim'], count['size']], ['midnight', 30, 's']);
      expect(c.lyrics.lookOnScreens, LookKind.songs);
    });

    test('a turned picture is sent to paired and web screens as the part '
        'that shows, and has no look on the pane', () async {
      final turned = picture.copyWith(turn: 1);
      final c = await open(
        loop: mockLoop.copyWith(
          entries: const [LoopEntry('front', seconds: 8)],
        ),
      );
      await c.lyrics.save(
        c.state.lyrics.byId('front')!.copyWith(picture: turned),
      );
      await c.lyrics.setLook(
        const LyricsLook(songs: songs, bible: bible, perKind: true),
      );
      setClock(c, clock(10, 0));
      final l = c.lyrics.loop;
      expect(l.field(LyricTarget.stage)!['pic'], turned.shownJson());
      expect(l.field(LyricTarget.web)!['pic'], turned.shownJson());
      // This computer's second screen turns it as it draws it.
      expect((l.field(LyricTarget.second)!['pic'] as Map)['turn'], 1);
      expect(c.lyrics.lookOnScreens, isNull);
      expect(c.lyrics.noLookOnScreens, isTrue);
    });
  });

  group('saved state and backups', () {
    test('marked 29 and 24 only while Before the service is A loop', () async {
      final c = await open();
      expect(c.state.toJson()['version'], 29);
      final raw = exportBackup(c.state, c.now);
      expect((jsonDecode(raw) as Map)['schemaVersion'], 24);
      expect((jsonDecode(raw) as Map)['data'].containsKey('loopRun'), isFalse);
      final restored = importBackup(raw, c.now);
      expect(restored.lyrics.loop.on, isTrue);
      expect(restored.lyrics.loop.entries.map((e) => e.id), [
        'welcome',
        'camp',
        'front',
        'carols',
        'sunrise',
        'prayer',
      ]);
      // Same as during: nothing is marked, the list is kept.
      await c.lyrics.loop.setConfig(c.lyrics.loop.config.copyWith(on: false));
      expect(c.state.toJson()['version'], lessThan(27));
      expect(
        (jsonDecode(exportBackup(c.state, c.now)) as Map)['schemaVersion'],
        lessThan(22),
      );
      expect(
        AppState.fromJson(c.state.toJson()).lyrics.loop.entries,
        hasLength(6),
      );
    });

    test('the versions of the features built beside it are read too; '
        'anything newer is refused', () async {
      final c = await open();
      final json = c.state.toJson();
      for (final v in [27, 28, 29, 30]) {
        expect(
          AppState.fromJson({...json, 'version': v}).lyrics.loop.on,
          isTrue,
        );
      }
      final backup = jsonDecode(exportBackup(c.state, c.now)) as Json;
      for (final v in [22, 23, 24, 25]) {
        expect(
          importBackup(
            jsonEncode({...backup, 'schemaVersion': v}),
            c.now,
          ).lyrics.loop.on,
          isTrue,
        );
      }
      expect(
        () => AppState.fromJson({...json, 'version': newerState}),
        throwsA(isA<RuleError>()),
      );
      expect(
        () => importBackup(
          jsonEncode({...backup, 'schemaVersion': newerBackup}),
          c.now,
        ),
        throwsA(isA<RuleError>()),
      );
    });

    test('a saved loop with odd values reads as the defaults', () {
      final loop = PreServiceLoop.fromJson({
        'on': 'yes',
        'items': [
          {'id': 'a', 's': 900},
          {'id': 'a'},
          {'s': 3},
          'junk',
        ],
        'everyN': 12,
        'autoMinutes': 7,
        'leftOut': [1, 'g1'],
      });
      expect(loop.on, isFalse);
      expect(loop.entries.single.seconds, loopSecondsMost);
      expect(loop.everyN, 3);
      expect(loop.autoMinutes, 30);
      expect(loop.leftOut, {'g1'});
      expect(const PreServiceLoop().isDefault, isTrue);
      expect(LyricsLibrary.fromJson({}).loop.isDefault, isTrue);
    });
  });
}
