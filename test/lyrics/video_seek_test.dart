import 'package:church_service_timer/app/lyrics_controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/lyric_stage.dart';
import 'package:church_service_timer/lyrics/video_stage.dart';
import 'package:church_service_timer/shared/finish_paint.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/pictures.dart';
import '../support/videos.dart';
import '../support/widget_setup.dart';
import 'lyrics_page_test.dart' show settle;
import 'picture_page_test.dart' show bring, k;
import 'video_page_test.dart' show withVideo;
import 'video_screens_test.dart' show open, addSunrise;

// The position slider in the screens pane: a drag sends the screens to a
// place once, when it is let go; the arrow keys step 5 seconds; the
// screens that play it seek their own players; a screen that opens after
// a seek starts where the host is. See docs/LYRICS-DESIGN.md, "Videos as
// slides", "Moving to a place".

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BibleLibrary.load();
  });
  setUpAll(FinishTextures.instance.loadAll);
  tearDown(forgetTestPictures);
  tearDown(forgetTestVideos);

  group('a place in the video', () {
    const ms = 24000;
    test('playing, it plays on from the place', () {
      final run = VideoRun.start(1000).seek(5000, ms, 12000, loop: false);
      expect(run.playing, isTrue);
      expect(run.position(5000, ms, loop: false), 12000);
      expect(run.position(7000, ms, loop: false), 14000);
    });

    test('paused, it stays still at the place', () {
      final paused = VideoRun.start(0).pause(3000, ms, loop: false);
      final run = paused.seek(9000, ms, 20000, loop: false);
      expect(run.playing, isFalse);
      expect(run.position(60000, ms, loop: false), 20000);
      // Play goes on from there.
      expect(
        run.play(61000, ms, loop: false).position(62000, ms, loop: false),
        21000,
      );
    });

    test('past the end is the end; before the start is the start', () {
      final run = VideoRun.start(0);
      final end = run.seek(1000, ms, 99000, loop: false);
      expect(end.position(1000, ms, loop: false), ms);
      expect(end.ended(1000, ms, loop: false), isTrue);
      expect(
        run.seek(1000, ms, -500, loop: false).position(1000, ms, loop: false),
        0,
      );
      // A loop goes round to its start.
      expect(
        run.seek(1000, ms, ms, loop: true).position(1000, ms, loop: true),
        0,
      );
      expect(
        run.seek(1000, ms, 30000, loop: true).position(1000, ms, loop: true),
        6000,
      );
    });

    test('ended, it stays still at the place, and Restart is as before', () {
      final ended = VideoRun.start(0);
      expect(ended.ended(30000, ms, loop: false), isTrue);
      final back = ended.seek(30000, ms, 8000, loop: false);
      expect(back.playing, isFalse);
      expect(back.position(40000, ms, loop: false), 8000);
      expect(back.restarts, 0);
      expect(back.restart(41000).restarts, 1);
    });
  });

  group('the host', () {
    test('a place goes to the screens that play it in vid, once', () async {
      final port = FakePort()..videos = '/v';
      final c = await open(port);
      await addSunrise(c);
      final l = c.lyrics..show('sun', 0);
      port.at = after(4);
      l.seekVideo(15000);
      final vid = l.field(LyricTarget.second)!['vid'] as Map;
      expect(vid['play'], isTrue);
      expect(vid['at'], 15000);
      expect(vid['t'], port.at.wall);
      expect(l.videoAt, 15000);
      port.at = after(6);
      expect(l.videoAt, 17000);
      // Paired phones and web screens are sent no video, as before.
      expect(l.field(LyricTarget.stage)!.containsKey('vid'), isFalse);
      expect(l.field(LyricTarget.web)!.containsKey('vid'), isFalse);
      // Past the end: its last frame, ended.
      l.seekVideo(90000);
      expect(l.videoEnded, isTrue);
      expect(l.videoAt, 24000);
    });

    test('with no video up, nothing happens', () async {
      final c = await open();
      await addSunrise(c);
      c.lyrics.seekVideo(5000);
      expect(c.lyrics.videoRun, isNull);
    });
  });

  group('the screens that play it', () {
    Widget screen(Json data) => MaterialApp(
      home: Center(
        child: SizedBox(
          width: 640,
          height: 360,
          child: StageVideoPlayback(
            enabled: true,
            child: LyricStage(data: data),
          ),
        ),
      ),
    );

    Future<LyricsController> playing(WidgetTester t) async {
      useFakePlayers();
      final c = (await t.runAsync(() async {
        final c = await open();
        await addSunrise(c);
        c.lyrics.videoClock = () => DateTime.now().millisecondsSinceEpoch;
        c.lyrics.show('sun', 0);
        return c;
      }))!;
      return c.lyrics;
    }

    Json slide(LyricsController l) => l.field(LyricTarget.second)!;

    testWidgets('moved while playing: the player seeks there and plays on; '
        'moved while paused: it seeks there and stays still', (t) async {
      final l = await playing(t);
      await t.pumpWidget(screen(slide(l)));
      await t.pump();
      await t.pump();
      final p = openedPlayers.single..calls.clear();
      l.seekVideo(12000);
      await t.pumpWidget(screen(slide(l)));
      await t.pump();
      expect(p.calls.first, startsWith('seek '));
      expect(int.parse(p.calls.first.split(' ').last), closeTo(12000, 300));
      expect(p.calls.last, 'play');
      p.calls.clear();
      l.pauseVideo();
      await t.pumpWidget(screen(slide(l)));
      await t.pump();
      p.calls.clear();
      l.seekVideo(3000);
      await t.pumpWidget(screen(slide(l)));
      await t.pump();
      expect(p.calls, ['pause', 'seek 3000']);
      expect(p.playing, isFalse);
      // Moved to its end: its last frame, still.
      p.calls.clear();
      l
        ..playVideo()
        ..seekVideo(24000);
      await t.pumpWidget(screen(slide(l)));
      await t.pump();
      expect(p.calls, ['pause', 'seek 23800']);
      // The same player all along.
      expect(openedPlayers, hasLength(1));
    });

    testWidgets('a screen that opens after a seek starts where the host is, '
        'however near the start', (t) async {
      final l = await playing(t);
      l
        ..pauseVideo()
        ..seekVideo(1000);
      await t.pumpWidget(screen(slide(l)));
      await t.pump();
      await t.pump();
      final p = openedPlayers.single;
      expect(p.calls, contains('seek 1000'));
      expect(p.calls, isNot(contains('play')));
      // Playing from a place: it opens there and plays.
      await t.pumpWidget(const SizedBox());
      openedPlayers.clear();
      l
        ..playVideo()
        ..seekVideo(600);
      await t.pumpWidget(screen(slide(l)));
      await t.pump();
      await t.pump();
      final q = openedPlayers.single;
      final seek = q.calls.firstWhere((s) => s.startsWith('seek'));
      expect(int.parse(seek.split(' ').last), inInclusiveRange(600, 1200));
      expect(q.calls.last, 'play');
    });
  });

  group('the slider in the pane', () {
    for (final (size, name, desktop) in const [
      (Size(1366, 768), '1366', true),
      (Size(390, 844), 'phone', false),
    ]) {
      testWidgets('dragged, the screens go there once, when it is let go, '
          'at $name', (t) async {
        final c = await withVideo(t, size: size, desktop: desktop);
        var clock = 1000000;
        final l = c.lyrics..videoClock = () => clock;
        l.show('sunrise', 0);
        await settle(t);
        await letPicturesDecode(t);
        if (!desktop) await bring(t, find.byKey(k('lyrics-video')), at: .35);
        final sent = l.field(LyricTarget.second)!['vid'] as Map;
        final track = t.getRect(find.byKey(k('lyrics-video-seek')));
        final g = await t.startGesture(Offset(track.left + 2, track.center.dy));
        await t.pump();
        await g.moveTo(Offset(track.left + track.width * .5, track.center.dy));
        await t.pump();
        // Held while it moves: nothing is sent to the screens.
        expect(l.field(LyricTarget.second)!['vid'], sent);
        expect(find.text('Jumps there when let go'), findsOneWidget);
        expect(find.text('0:12 of 0:24'), findsOneWidget);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/video-seek-dragging-$name.png'),
        );
        await g.up();
        await t.pump();
        await t.pump();
        expect(l.videoAt, closeTo(12000, 200));
        expect(l.videoPlaying, isTrue);
        expect(find.text('0:12 of 0:24'), findsOneWidget);
        // The readout and the knob follow once a second as it plays.
        clock += 2000;
        await t.pump(const Duration(seconds: 1));
        expect(find.textContaining('0:14 of 0:24'), findsOneWidget);
      });
    }

    testWidgets('the arrow keys step 5 seconds, each one sent', (t) async {
      final c = await withVideo(t);
      const clock = 1000000;
      final l = c.lyrics..videoClock = () => clock;
      l.show('sunrise', 0);
      await settle(t);
      l.pauseVideo();
      await t.pump();
      await t.tap(find.byKey(k('lyrics-video-seek')));
      await t.pump();
      final tapped = l.videoAt;
      expect(tapped, closeTo(12000, 600));
      // Reached with Tab, as a slider is (a click leaves the arrow keys to
      // the slides).
      t
          .widget<Slider>(find.byKey(k('lyrics-video-seek')))
          .focusNode!
          .requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump();
      expect(l.videoAt, tapped + 5000);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.pump();
      expect(l.videoAt, tapped - 5000);
      // Still paused: a step does not start it.
      expect(l.videoPlaying, isFalse);
      // Never past the end.
      for (var i = 0; i < 8; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      }
      await t.pump();
      expect(l.videoAt, 24000);
      expect(find.text('Ended · on its last frame'), findsOneWidget);
    });
  });
}
