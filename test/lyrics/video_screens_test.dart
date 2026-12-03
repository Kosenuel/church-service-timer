import 'dart:convert';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/lyric_stage.dart';
import 'package:church_service_timer/lyrics/slide_videos.dart';
import 'package:church_service_timer/lyrics/video_stage.dart';
import 'package:church_service_timer/pairing/pairing.dart';
import 'package:church_service_timer/web_stage/web_stage_server.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/pictures.dart';
import '../support/videos.dart';

// Videos on every kind of screen: adding one (the check, the copy and the
// first frame), what this computer's second screen, host full screen,
// paired phones and web screens are sent, Play, Pause and Restart kept in
// step, one video at a time, the Standby video, and what a restore on
// another device shows. See docs/LYRICS-DESIGN.md, "Videos as slides".

/// A pairing link that keeps what it is sent.
class _Wire implements PairWire {
  final got = <Json>[];
  @override
  bool closed = false;
  @override
  Future<void> send(Json body) async => got.add(body);
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<AppController> open([FakePort? port]) async {
  final p = port ?? (FakePort()..videos = '/data/slide-videos');
  final c = AppController(p);
  await c.initialize(startTicker: false);
  // The video's clock is the test's, except where a screen plays it, which
  // counts by the computer's own.
  c.lyrics.videoClock = () => p.at.wall;
  addTearDown(c.dispose);
  await c.commit((draft, _) => draft.churchName = 'Grace Chapel Kampala');
  return c;
}

/// Adds the test video as a picture of the Library called Sunrise.
Future<AddedVideo> addSunrise(AppController c, {bool loop = false}) async {
  final port = c.port as FakePort;
  pickTestVideo(port, testMp4());
  final added = await c.lyrics.videos.addPicked(port.slideMedia!);
  await c.lyrics.save(
    LyricItem(
      id: 'sun',
      kind: 'picture',
      title: 'Sunrise',
      picture: added.picture,
      video: added.video.copyWith(loop: loop),
    ),
  );
  return added;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(forgetTestPictures);
  tearDown(forgetTestVideos);

  group('adding a video', () {
    test('it is checked, copied once, and its first frame kept as a '
        'picture', () async {
      final c = await open();
      final port = c.port as FakePort;
      final added = await addSunrise(c);
      expect(slideVideoIdValid(added.video.id), isTrue);
      expect(added.name, 'Sunrise');
      expect(added.heavy, isFalse);
      expect(added.video.ms, 24000);
      expect((added.video.width, added.video.height), (1920, 1080));
      expect(added.video.loop, isFalse);
      expect(added.video.sound, isFalse);
      // The first frame is a picture like any other, with its soft copy.
      expect(added.picture.width, 1200);
      expect(
        await port.loadPictureFile(slidePictureSoftFile(added.picture.id)),
        isNotNull,
      );
      expect(await port.videoFiles(), [slideVideoFile(added.video.id)]);
      expect(SlideVideoFiles.has(added.video.id), isTrue);
      expect(
        c.lyrics.videos.path(added.video.id),
        endsWith('${added.video.id}.mp4'),
      );
      // The same file again is the same video, kept once.
      final again = await c.lyrics.videos.addPicked(port.slideMedia!);
      expect(again.video.id, added.video.id);
      expect(await port.videoFiles(), hasLength(1));
    });

    test('a heavy video is taken with a warning; one of another kind is '
        'refused and nothing is kept', () async {
      final c = await open();
      final port = c.port as FakePort;
      pickTestVideo(port, testMp4(width: 3840, height: 2160, fps: 60));
      final heavy = await c.lyrics.videos.addPicked(port.slideMedia!);
      expect(heavy.heavy, isTrue);
      expect(heavy.video.heavy, isTrue);
      expect(heavy.check.heavy, ['4K', '60 frames a second']);
      pickTestVideo(port, testMp4(codec: 'hvc1'), path: '/v/hevc.mp4');
      await expectLater(
        c.lyrics.videos.addPicked(port.slideMedia!),
        throwsA(
          isA<RuleError>().having(
            (e) => e.message,
            'message',
            contains('H.265'),
          ),
        ),
      );
      expect(await port.videoFiles(), [slideVideoFile(heavy.video.id)]);
    });

    test('a video this device cannot decode is refused', () async {
      final c = await open();
      final port = c.port as FakePort;
      pickTestVideo(port, testMp4());
      port.videoFrame = null;
      await expectLater(
        c.lyrics.videos.addPicked(port.slideMedia!),
        throwsA(isA<RuleError>()),
      );
      expect(await port.videoFiles(), isEmpty);
    });

    test('a video filmed upright gets an upright first frame', () async {
      final c = await open();
      final port = c.port as FakePort;
      // The decoder hands back the frame as filmed, on its side.
      pickTestVideo(port, testMp4(rotation: 90), frame: churchPicture());
      final added = await c.lyrics.videos.addPicked(port.slideMedia!);
      expect(port.frameRotation, 90);
      expect((added.video.width, added.video.height), (1080, 1920));
      expect(added.picture.width, lessThan(added.picture.height));
      // A decoder that turned it already: kept as it is.
      pickTestVideo(
        port,
        testMp4(rotation: 270),
        path: '/v/b.mp4',
        frame: pastorPicture(),
      );
      final turned = await c.lyrics.videos.addPicked(port.slideMedia!);
      expect((turned.picture.width, turned.picture.height), (800, 1200));
    });

    test('a video nothing plays any more is removed at the next start; '
        'earlier versions keep theirs', () async {
      final c = await open();
      final port = c.port as FakePort;
      final kept = await addSunrise(c);
      pickTestVideo(port, testMp4(fps: 25), path: '/v/old.mp4');
      final unused = await c.lyrics.videos.addPicked(port.slideMedia!);
      await c.lyrics.videos.load(
        keep: {...c.lyrics.library.videoIds, ...c.state.lyricHistory.videoIds},
      );
      expect(await port.videoFiles(), [slideVideoFile(kept.video.id)]);
      expect(SlideVideoFiles.has(unused.video.id), isFalse);
    });
  });

  group('what each kind of screen is sent', () {
    test('only this computer\'s screens play it; phones and web screens get '
        'its first frame as a picture, older ones its name', () async {
      final c = await open();
      final added = await addSunrise(c);
      c.lyrics.show('sun', 0);
      final second = c.lyrics.field(LyricTarget.second)!;
      expect(second['pic']['id'], added.picture.id);
      expect(second['vid'], {
        'id': added.video.id,
        'path': '/data/slide-videos/${added.video.id}.mp4',
        'ms': 24000,
        'play': true,
        'at': 0,
        't': (c.port as FakePort).at.wall,
        'n': 0,
      });
      // The second screen's own picture, as the stage window is fed it.
      expect(c.stageWindowSnapshot()['lyrics']['vid']['id'], added.video.id);
      for (final target in [LyricTarget.web, LyricTarget.stage]) {
        final f = c.lyrics.field(target)!;
        expect(f.containsKey('vid'), isFalse, reason: '$target');
        expect(f['pic']['id'], added.picture.id);
        // What a screen of an older version draws.
        expect(f['kind'], 'announcement');
        expect(f['title'], 'Sunrise');
      }
      // The web page is never told about the video, and may fetch its
      // first frame.
      final web = webLyrics(c.lyrics.field(LyricTarget.web)!);
      expect(web.containsKey('vid'), isFalse);
      expect(web['pic']['id'], added.picture.id);
      expect(c.lyrics.library.pictureIds, contains(added.picture.id));
      // A paired phone that keeps pictures is sent the first frame.
      final data = {'lyrics': c.lyrics.field(LyricTarget.stage)};
      expect(snapshotPictureIds(data), {added.picture.id});
      final wire = _Wire();
      await c.pairing.sendPictures(
        PairPeer('a', 'Pulpit phone', 'stage', wire)
          ..features = {picturesFeature},
        data,
      );
      expect(wire.got.single['id'], added.picture.id);
      expect(jsonEncode(wire.got).contains(added.video.id), isFalse);
      // The status line and the pane.
      expect(c.lyrics.statusLine, 'Sunrise · Video');
      expect(c.lyrics.shownVideo, added.video);
      // Black hides it, and stops it on the screens.
      c.lyrics.toggleBlack();
      expect(c.lyrics.field(LyricTarget.second)!.containsKey('vid'), isFalse);
      expect(c.lyrics.shownVideo, isNull);
    });

    test('a library restored on another device shows the first frame, '
        'still', () async {
      final c = await open();
      final added = await addSunrise(c);
      final raw = exportBackupWithPictures(
        c.state,
        c.now,
        pictures: await c.lyrics.pictures.base64For(c.state.lyrics.pictureIds),
      );
      // The backup carries the first frame, and not the video.
      expect(raw.backup.length, lessThan(400000));
      forgetTestVideos();
      forgetTestPictures();
      final other = await open(FakePort()..videos = '/other/slide-videos');
      await other.act('end');
      expect(
        await other.restoreBackup(importBackup(raw.backup, other.now)),
        isTrue,
      );
      final item = other.lyrics.library.byId('sun')!;
      expect(item.video, added.video);
      expect(SlideVideoFiles.has(added.video.id), isFalse);
      other.lyrics.show('sun', 0);
      final second = other.lyrics.field(LyricTarget.second)!;
      expect(second.containsKey('vid'), isFalse);
      expect(second['pic']['id'], added.picture.id);
      expect(
        await other.port.loadPictureFile(slidePictureFile(added.picture.id)),
        isNotNull,
      );
    });
  });

  group('Play, Pause and Restart', () {
    test('a video put up plays from the start; Pause holds it on every '
        'screen; Play goes on', () async {
      final port = FakePort()..videos = '/v';
      final c = await open(port);
      await addSunrise(c);
      c.lyrics.show('sun', 0);
      expect(c.lyrics.videoPlaying, isTrue);
      port.at = after(10);
      expect(c.lyrics.videoAt, 10000);
      c.lyrics.pauseVideo();
      expect(c.lyrics.videoPlaying, isFalse);
      final paused = c.lyrics.field(LyricTarget.second)!['vid'] as Map;
      expect(paused['play'], isFalse);
      expect(paused['at'], 10000);
      port.at = after(40);
      expect(c.lyrics.videoAt, 10000);
      c.lyrics.playVideo();
      port.at = after(42);
      expect(c.lyrics.videoAt, 12000);
      expect(c.lyrics.field(LyricTarget.second)!['vid']['play'], isTrue);
    });

    test(
      'played once it ends on its last frame; Play starts it again',
      () async {
        final port = FakePort()..videos = '/v';
        final c = await open(port);
        await addSunrise(c);
        c.lyrics.show('sun', 0);
        port.at = after(60);
        expect(c.lyrics.videoEnded, isTrue);
        expect(c.lyrics.videoAt, 24000);
        expect(c.lyrics.videoPlaying, isFalse);
        // The slide stays up: the screens keep its last frame.
        expect(c.lyrics.slide, isNotNull);
        c.lyrics.toggleVideo();
        expect(c.lyrics.videoEnded, isFalse);
        expect(c.lyrics.videoAt, 0);
        expect(c.lyrics.field(LyricTarget.second)!['vid']['n'], 1);
      },
    );

    test('a loop goes round; turning Loop off keeps the place', () async {
      final port = FakePort()..videos = '/v';
      final c = await open(port);
      final added = await addSunrise(c, loop: true);
      c.lyrics.show('sun', 0);
      expect(c.lyrics.field(LyricTarget.second)!['vid']['loop'], isTrue);
      port.at = after(30);
      expect(c.lyrics.videoAt, 6000);
      expect(c.lyrics.videoEnded, isFalse);
      await c.lyrics.setShownVideo(added.video.copyWith(loop: false));
      expect(c.lyrics.library.byId('sun')!.video!.loop, isFalse);
      expect(c.lyrics.videoAt, 6000);
      port.at = after(40);
      expect(c.lyrics.videoAt, 16000);
      // Sound, saved with the item, reaches the screens at once.
      await c.lyrics.setShownVideo(c.lyrics.shownVideo!.copyWith(sound: true));
      expect(c.lyrics.field(LyricTarget.second)!['vid']['sound'], isTrue);
      expect(c.lyrics.videoAt, 16000);
    });

    test('Restart, and a video put up again after Clear, start from the '
        'beginning', () async {
      final port = FakePort()..videos = '/v';
      final c = await open(port);
      await addSunrise(c);
      c.lyrics.show('sun', 0);
      port.at = after(5);
      c.lyrics.restartVideo();
      expect(c.lyrics.videoAt, 0);
      expect(c.lyrics.field(LyricTarget.second)!['vid']['n'], 1);
      c.lyrics.clear();
      expect(c.lyrics.shownVideo, isNull);
      port.at = after(9);
      c.lyrics.show('sun', 0);
      expect(c.lyrics.videoAt, 0);
      expect(c.lyrics.field(LyricTarget.second)!['vid']['n'], 0);
    });
  });

  group('the Standby video', () {
    test('plays on a loop with no sound on this computer\'s screens; '
        'Panic shows it too', () async {
      final c = await open();
      final added = await addSunrise(c);
      await c.lyrics.setLook(
        c.lyrics.look.copyWith(
          standby: 'picture',
          panic: 'picture',
          standbyPicture: added.picture,
          standbyPictureName: 'Sunrise',
          standbyVideo: added.video.copyWith(sound: true),
        ),
      );
      c.lyrics.showStandby();
      final second = c.lyrics.standbyField(LyricTarget.second)!;
      expect(second['kind'], 'welcome');
      expect(second['pic']['id'], added.picture.id);
      expect(second['vid']['loop'], isTrue);
      expect(second['vid'].containsKey('sound'), isFalse);
      for (final t in [LyricTarget.web, LyricTarget.stage]) {
        expect(c.lyrics.standbyField(t)!.containsKey('vid'), isFalse);
        expect(c.lyrics.standbyField(t)!['pic']['id'], added.picture.id);
      }
      // It is no slide: Play and Pause are for a video slide.
      expect(c.lyrics.shownVideo, isNull);
      c.lyrics.show('sun', 0);
      c.lyrics.panic();
      expect(c.lyrics.standbyKind, 'picture');
      expect(c.lyrics.standbyField(LyricTarget.second)!['vid'], isNotNull);
      // As a slide on the screens that draw standby screens.
      final slide = standbyAsSlide(c.lyrics.standbyField(LyricTarget.second)!);
      expect(slide['vid']['id'], added.video.id);
    });
  });

  group('the screens that play', () {
    Json slideOf(AppController c) => c.lyrics.field(LyricTarget.second)!;

    Widget screen(Json data, {bool plays = true}) => MaterialApp(
      home: Center(
        child: SizedBox(
          width: 640,
          height: 360,
          child: StageVideoPlayback(
            enabled: plays,
            child: LyricStage(data: data),
          ),
        ),
      ),
    );

    testWidgets('only a screen that plays opens a player; every other shows '
        'the first frame', (t) async {
      useFakePlayers();
      final c = (await t.runAsync(() async {
        final c = await open();
        await addSunrise(c);
        // The host and the screen count by one clock, held still so a
        // busy machine does not move it.
        c.lyrics.videoClock = StageVideo.clock = () => 1764460800000;
        c.lyrics.show('sun', 0);
        return c;
      }))!;
      await t.pumpWidget(screen(slideOf(c), plays: false));
      await letPicturesDecode(t);
      expect(openedPlayers, isEmpty);
      expect(find.byKey(const ValueKey('fake-video')), findsNothing);
      await t.pumpWidget(screen(slideOf(c)));
      await t.pump();
      await t.pump();
      expect(openedPlayers, hasLength(1));
      expect(find.byKey(const ValueKey('fake-video')), findsOneWidget);
      final p = openedPlayers.single;
      expect(p.path, endsWith('.mp4'));
      expect(p.calls, ['open', 'loop false', 'volume 0.0', 'play']);
      await t.pumpWidget(const SizedBox());
      expect(p.disposed, isTrue);
      expect(StageVideo.holder.value, isNull);
    });

    testWidgets('Pause, Play, Restart, Loop and Sound follow the host', (
      t,
    ) async {
      useFakePlayers();
      final port = FakePort()..videos = '/v';
      final c = (await t.runAsync(() async {
        final c = await open(port);
        await addSunrise(c);
        // The host and the screen count by one clock, held still so a
        // busy machine does not move it.
        c.lyrics.videoClock = StageVideo.clock = () => 1764460800000;
        c.lyrics.show('sun', 0);
        return c;
      }))!;
      await t.pumpWidget(screen(slideOf(c)));
      await t.pump();
      await t.pump();
      final p = openedPlayers.single..calls.clear();
      c.lyrics.pauseVideo();
      await t.pumpWidget(screen(slideOf(c)));
      await t.pump();
      expect(p.calls.first, 'pause');
      expect(p.playing, isFalse);
      p.calls.clear();
      c.lyrics.playVideo();
      await t.pumpWidget(screen(slideOf(c)));
      await t.pump();
      expect(p.calls.last, 'play');
      p.calls.clear();
      c.lyrics.restartVideo();
      await t.pumpWidget(screen(slideOf(c)));
      await t.pump();
      expect(p.calls, ['seek 0', 'play']);
      p.calls.clear();
      await t.runAsync(
        () => c.lyrics.setShownVideo(
          c.lyrics.shownVideo!.copyWith(loop: true, sound: true),
        ),
      );
      await t.pumpWidget(screen(slideOf(c)));
      await t.pump();
      expect(p.calls, containsAll(['loop true', 'volume 1.0']));
      // The same player all along: nothing started again.
      expect(openedPlayers, hasLength(1));
      // A snapshot that changes nothing of the video asks nothing.
      p.calls.clear();
      await t.pumpWidget(screen({...slideOf(c), 'chip': '12:00'}));
      await t.pump();
      expect(p.calls, isEmpty);
    });

    testWidgets('one video at a time: a second waits, showing its first '
        'frame, until the first lets go', (t) async {
      useFakePlayers();
      final c = (await t.runAsync(() async {
        final c = await open();
        await addSunrise(c);
        // The host and the screen count by one clock, held still so a
        // busy machine does not move it.
        c.lyrics.videoClock = StageVideo.clock = () => 1764460800000;
        c.lyrics.show('sun', 0);
        return c;
      }))!;
      final data = slideOf(c);
      Widget two({required bool first}) => MaterialApp(
        home: StageVideoPlayback(
          enabled: true,
          child: Column(
            children: [
              if (first)
                SizedBox(
                  key: const ValueKey('box-a'),
                  width: 320,
                  height: 180,
                  child: LyricStage(key: const ValueKey('a'), data: data),
                ),
              SizedBox(
                key: const ValueKey('box-b'),
                width: 320,
                height: 180,
                child: LyricStage(key: const ValueKey('b'), data: data),
              ),
            ],
          ),
        ),
      );
      await t.pumpWidget(two(first: true));
      await t.pump();
      await t.pump();
      expect(openedPlayers, hasLength(1));
      expect(find.byKey(const ValueKey('fake-video')), findsOneWidget);
      await t.pumpWidget(two(first: false));
      await t.pump();
      await t.pump();
      expect(openedPlayers, hasLength(2));
      expect(openedPlayers.first.disposed, isTrue);
      expect(find.byKey(const ValueKey('fake-video')), findsOneWidget);
    });

    testWidgets('a screen opened during the video starts where the host is; '
        'one that cannot play keeps the first frame', (t) async {
      useFakePlayers();
      // The host and the screen count by one clock, held still here, so
      // how long the test takes on a busy machine does not move it.
      const now = 1764460800000;
      StageVideo.clock = () => now;
      final c = (await t.runAsync(() async {
        final c = await open();
        await addSunrise(c);
        c.lyrics.videoClock = () => now;
        c.lyrics.show('sun', 0);
        return c;
      }))!;
      final data = {
        ...slideOf(c),
        'vid': {...slideOf(c)['vid'] as Map, 't': now - 8000},
      };
      await t.pumpWidget(screen(data));
      await t.pump();
      await t.pump();
      final seek = openedPlayers.single.calls.firstWhere(
        (s) => s.startsWith('seek'),
      );
      expect(seek, 'seek 8000');
      // Ended before the screen opened: its last frame, not playing.
      await t.pumpWidget(const SizedBox());
      openedPlayers.clear();
      await t.pumpWidget(
        screen({
          ...data,
          'vid': {...data['vid'] as Map, 't': now - 60000},
        }),
      );
      await t.pump();
      await t.pump();
      expect(openedPlayers.single.calls, contains('seek 23800'));
      expect(openedPlayers.single.calls, isNot(contains('play')));
      // A player that cannot open the file: the first frame stays.
      await t.pumpWidget(const SizedBox());
      useFakePlayers(opens: false);
      await t.pumpWidget(screen(slideOf(c)));
      await t.pump();
      await t.pump();
      expect(openedPlayers.single.disposed, isTrue);
      expect(find.byKey(const ValueKey('fake-video')), findsNothing);
      expect(StageVideo.holder.value, isNull);
    });
  });
}
