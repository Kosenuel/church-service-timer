import 'dart:convert';
import 'dart:typed_data';

import 'package:church_service_timer/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/videos.dart';
import '../support/versions.dart';

// Videos as slides and as the Standby screen in the data: the MP4 check
// (on tiny files made here), a video's id and how it is saved, where it is
// in its playing, the items and slides that play one, and what an older
// version of the app is told. See docs/LYRICS-DESIGN.md, "Videos as
// slides".

const epoch = Stamp(0, 1764460800000, 'boot');

Future<Mp4Info> info(Uint8List bytes) => readMp4(BytesMp4Source(bytes));

final poster = SlidePicture(
  id: slidePictureId(Uint8List.fromList([1, 2, 3])),
  width: 1920,
  height: 1080,
);
const sunrise = SlideVideo(
  id: 'v0123456789abcdef',
  ms: 24000,
  width: 1920,
  height: 1080,
  fps: 30,
);
final item = LyricItem(
  id: 'sun',
  kind: 'picture',
  title: 'Sunrise',
  picture: poster,
  video: sunrise,
);
final song = LyricItem(
  id: 'gif',
  kind: 'song',
  title: 'Great Is Thy Faithfulness',
  words: 'Great is Thy faithfulness',
);

void main() {
  group('the MP4 check', () {
    test(
      'an ordinary 1080p, 30 frames a second H.264 MP4 plays smoothly',
      () async {
        final i = await info(testMp4());
        expect(i.mp4, isTrue);
        expect(i.codec, 'avc1');
        expect(i.profile, 100);
        expect((i.width, i.height), (1920, 1080));
        expect(i.fps, 30);
        expect(i.ms, 24000);
        expect(i.audio, isTrue);
        final check = mp4Check(i);
        expect(check.ok, isTrue);
        expect(check.smooth, isTrue);
      },
    );

    test('the table of contents is found at the end, and after a large '
        'box', () async {
      final i = await info(testMp4(moovLast: true, largeMdat: true));
      expect(i.mp4, isTrue);
      expect(i.ms, 24000);
      expect(mp4Check(i).smooth, isTrue);
      // An older camera's file with no ftyp box still reads.
      expect((await info(testMp4(ftyp: false))).h264, isTrue);
    });

    test('29.97 frames a second, as cameras film, is smooth', () async {
      final i = await info(testMp4(fps: 29.97));
      expect(i.fps, closeTo(29.97, .01));
      expect(mp4Check(i).smooth, isTrue);
    });

    test('4K or 60 frames a second is taken with a warning', () async {
      final four = mp4Check(
        await info(testMp4(width: 3840, height: 2160, fps: 60)),
      );
      expect(four.ok, isTrue);
      expect(four.smooth, isFalse);
      expect(four.heavy, ['4K', '60 frames a second']);
      expect(mp4Check(await info(testMp4(fps: 50))).heavy, [
        '50 frames a second',
      ]);
      expect(mp4Check(await info(testMp4(width: 2560, height: 1440))).heavy, [
        '1440p',
      ]);
    });

    test('a video filmed upright is upright, and not too large', () async {
      final i = await info(testMp4(rotation: 90));
      expect(i.rotation, 90);
      expect((i.width, i.height), (1080, 1920));
      expect(mp4Check(i).smooth, isTrue);
      expect((await info(testMp4(rotation: 270))).rotation, 270);
      expect((await info(testMp4(rotation: 180))).rotation, 180);
    });

    test('H.265, AV1 and other kinds are refused, saying what to do', () async {
      for (final (codec, name) in [
        ('hvc1', 'H.265 (HEVC)'),
        ('hev1', 'H.265 (HEVC)'),
        ('av01', 'AV1'),
        ('vp09', 'VP9'),
        ('mp4v', 'MPEG-4 Part 2'),
      ]) {
        final check = mp4Check(await info(testMp4(codec: codec)));
        expect(check.ok, isFalse, reason: codec);
        expect(check.refused, contains(name));
        expect(check.refused, contains('H.264'));
      }
      final ten = mp4Check(await info(testMp4(profile: 110)));
      expect(ten.refused, contains('High 10'));
      final drm = mp4Check(await info(testMp4(codec: 'encv')));
      expect(drm.refused, contains('protected'));
    });

    test('what is not an MP4 video is refused', () async {
      final png = Uint8List.fromList(
        [0x89, 0x50, 0x4e, 0x47, 0, 0, 0, 13] + List.filled(200, 7),
      );
      expect(mp4Check(await info(png)).refused, contains('not an MP4'));
      expect(mp4Check(await info(Uint8List(0))).ok, isFalse);
      // A table of contents cut short.
      final whole = testMp4(moovLast: true);
      expect(
        mp4Check(
          await info(Uint8List.sublistView(whole, 0, whole.length - 40)),
        ).ok,
        isFalse,
      );
      // Sound only.
      expect(
        mp4Check(await info(testMp4(video: false))).refused,
        contains('only sound'),
      );
      // Saved for streaming, with no length.
      expect(
        mp4Check(await info(testMp4(seconds: 0))).refused,
        contains('how long'),
      );
    });

    test('a video\'s id: the same file is one id, another file another', () {
      final a = testMp4(), b = testMp4(fps: 25);
      String id(Uint8List f) => slideVideoId(
        f.length,
        Uint8List.sublistView(f, 0, f.length.clamp(0, slideVideoIdSample)),
        Uint8List.sublistView(
          f,
          (f.length - slideVideoIdSample).clamp(0, f.length),
        ),
      );
      expect(slideVideoIdValid(id(a)), isTrue);
      expect(id(a), id(Uint8List.fromList(a)));
      expect(id(a), isNot(id(b)));
      expect(slideVideoIdValid('p0123456789abcdef'), isFalse);
      expect(slideVideoIdValid('../v0123456789abc'), isFalse);
      expect(slideVideoFile(id(a)), '${id(a)}.mp4');
    });

    test('lengths and sizes in words', () {
      expect(slideVideoTime(24000), '0:24');
      expect(slideVideoTime(245000), '4:05');
      expect(slideVideoTime(3729000), '1:02:09');
      expect(slideVideoSize(3840, 2160), '4K');
      expect(slideVideoSize(1080, 1920), '1080 × 1920');
    });
  });

  group('a video', () {
    test('each choice is left out at its default, and read back', () {
      expect(sunrise.toJson(), {
        'id': sunrise.id,
        'ms': 24000,
        'w': 1920,
        'h': 1080,
        'fps': 30.0,
      });
      final chosen = sunrise.copyWith(loop: true, sound: true);
      expect(chosen.toJson()['loop'], isTrue);
      expect(chosen.toJson()['sound'], isTrue);
      expect(SlideVideo.tryRead(chosen.toJson()), chosen);
      expect(
        SlideVideo.tryRead(jsonDecode(jsonEncode(sunrise.toJson()))),
        sunrise,
      );
    });

    test('what is not a video is not read as one', () {
      expect(SlideVideo.tryRead(null), isNull);
      expect(
        SlideVideo.tryRead({'id': 'nope', 'ms': 1, 'w': 1, 'h': 1}),
        isNull,
      );
      expect(SlideVideo.tryRead({...sunrise.toJson(), 'ms': 0}), isNull);
      expect(SlideVideo.tryRead({...sunrise.toJson(), 'w': 99999}), isNull);
    });

    test('what the Library row says of the check', () {
      expect(item.summary, 'Video · 0:24 · checked: plays smoothly');
      const heavy = SlideVideo(
        id: 'v0123456789abcdef',
        ms: 61000,
        width: 3840,
        height: 2160,
        fps: 60,
        heavy: true,
      );
      expect(
        item.copyWith(video: heavy).summary,
        'Video · 1:01 · 4K, 60 frames a second · may stutter here',
      );
    });
  });

  group('where it is in its playing', () {
    const ms = 24000;
    test('played once, it stays on its last frame', () {
      final run = VideoRun.start(1000);
      expect(run.position(1000, ms, loop: false), 0);
      expect(run.position(11000, ms, loop: false), 10000);
      expect(run.ended(11000, ms, loop: false), isFalse);
      expect(run.position(99000, ms, loop: false), ms);
      expect(run.ended(99000, ms, loop: false), isTrue);
      // Play after the end starts it again.
      final again = run.play(99000, ms, loop: false);
      expect(again.restarts, 1);
      expect(again.position(99000, ms, loop: false), 0);
    });

    test('a loop goes round again and never ends', () {
      final run = VideoRun.start(0);
      expect(run.position(30000, ms, loop: true), 6000);
      expect(run.ended(300000, ms, loop: true), isFalse);
    });

    test('Pause holds the place, Play goes on from it', () {
      final paused = VideoRun.start(0).pause(5000, ms, loop: false);
      expect(paused.playing, isFalse);
      expect(paused.position(60000, ms, loop: false), 5000);
      final again = paused.play(60000, ms, loop: false);
      expect(again.restarts, 0);
      expect(again.position(62000, ms, loop: false), 7000);
      // Pausing twice, or playing what plays, changes nothing.
      expect(paused.pause(70000, ms, loop: false), paused);
      expect(again.play(63000, ms, loop: false), again);
    });

    test('Restart is from the beginning, and every screen is told', () {
      final run = VideoRun.start(0).restart(9000);
      expect(run.restarts, 1);
      expect(run.position(9500, ms, loop: false), 500);
    });

    test('turning Loop off keeps the place in this round', () {
      final run = VideoRun.start(0);
      // Round two, 6 s in, then Play once from there.
      final once = run.rebase(30000, ms, loop: true);
      expect(once.position(30000, ms, loop: false), 6000);
      expect(once.ended(40000, ms, loop: false), isFalse);
    });

    test('a screen that plays it is sent only the changes', () {
      final run = VideoRun.start(5000).pause(8000, ms, loop: false);
      expect(run.toJson(), {'play': false, 'at': 3000, 't': 8000, 'n': 0});
      final vid = stageVid({
        'id': sunrise.id,
        'path': '/v/a.mp4',
        'ms': ms,
        'play': true,
        'at': 1000,
        't': 50,
        'n': 2,
      })!;
      expect(vid.play, isTrue);
      expect(vid.loop, isFalse);
      expect(vid.sound, isFalse);
      expect(vid.n, 2);
      // No file, no video: the screen shows the first frame.
      expect(stageVid({'id': sunrise.id, 'ms': ms}), isNull);
      expect(stageVid({'id': 'x', 'path': '/a', 'ms': ms}), isNull);
    });
  });

  group('a video of the Library', () {
    test('one slide: its first frame as a picture, and the video', () {
      final slides = item.slides;
      expect(slides, hasLength(1));
      final s = slides.single;
      expect(s.label, 'Video');
      expect(s.kind, 'announcement');
      expect(s.title, 'Sunrise');
      expect(s.pic, poster);
      expect(s.vid, sunrise);
      // The video is never in what every screen is sent: only the screens
      // that play it are told (see the controller's tests).
      expect(s.toJson().containsKey('vid'), isFalse);
      expect(s.toJson()['pic'], poster.toJson());
    });

    test('is saved and read back; only a picture item can be a video', () {
      final back = LyricItem.fromJson(
        jsonDecode(jsonEncode(item.toJson())) as Json,
      );
      expect(back.video, sunrise);
      expect(back.picture, poster);
      expect(back.sameAs(item), isTrue);
      expect(
        () => LyricItem(
          id: 'x',
          kind: 'announcement',
          title: 'x',
          video: sunrise,
        ).validate(),
        throwsA(isA<RuleError>()),
      );
      // Its first frame is its picture, which a backup carries.
      expect(item.pictureIds, [poster.id]);
      expect(item.copyWith(clearVideo: true).video, isNull);
    });

    test('the Standby video is saved with its first frame only', () {
      final look = LyricsLook(
        standby: 'picture',
        standbyPicture: poster,
        standbyVideo: sunrise.copyWith(loop: true),
      );
      final back = LyricsLook.fromJson(
        jsonDecode(jsonEncode(look.toJson())) as Json,
      );
      expect(back.standbyVideo, sunrise.copyWith(loop: true));
      // A video with no first frame is no video.
      final lost = LyricsLook.fromJson({
        ...look.toJson()..remove('standbyPicture'),
      });
      expect(lost.standbyVideo, isNull);
      expect(look.copyWith(clearStandbyPicture: true).standbyVideo, isNull);
      expect(standbyChoices['picture'], 'Picture or video');
      expect(panicChoices['picture'], 'Picture or video');
    });

    test('a standby screen as a slide keeps the video beside its picture', () {
      final slide = standbyAsSlide({
        'kind': 'welcome',
        'church': 'Grace Chapel',
        'pic': poster.toJson(),
        'vid': {'id': sunrise.id, 'path': '/a.mp4', 'ms': 24000},
      });
      expect(slide['pic'], poster.toJson());
      expect(slide['vid'], isA<Map>());
      // Never a video without its picture.
      expect(
        standbyAsSlide({
          'kind': 'welcome',
          'vid': {'id': sunrise.id},
        }).containsKey('vid'),
        isFalse,
      );
    });

    test('the printed plan says it is a video', () {
      expect(planSheetLine(item, item.slides), 'Video · 0:24');
    });
  });

  group('older versions of the app', () {
    final pictureOnly = item.copyWith(clearVideo: true);

    test('pictures without videos stay as they were', () {
      final a = AppState.fresh(epoch)
        ..lyrics = LyricsLibrary(items: [song, pictureOnly]);
      expect(a.lyrics.usesVideos, isFalse);
      expect(a.toJson()['version'], 23);
      expect((jsonDecode(exportBackup(a, epoch)) as Json)['schemaVersion'], 18);
      expect(
        (jsonDecode(exportLibraryFile([pictureOnly], 1))
            as Json)['schemaVersion'],
        4,
      );
    });

    final uses = {
      'a video of the Library': LyricsLibrary(items: [song, item]),
      'the Standby video': LyricsLibrary(
        items: [song],
        look: LyricsLook(standbyPicture: poster, standbyVideo: sunrise),
      ),
    };
    for (final e in uses.entries) {
      test('${e.key} makes the saved state and a backup newer', () {
        final a = AppState.fresh(epoch)..lyrics = e.value;
        // The notices' version reads saved state up to 24 and backups up
        // to 19: each refuses these and keeps what it has.
        expect(a.toJson()['version'], 25);
        final raw = exportBackup(a, epoch);
        expect((jsonDecode(raw) as Json)['schemaVersion'], 20);
        final back = AppState.fromJson(
          jsonDecode(jsonEncode(a.toJson())) as Json,
          now: epoch,
        );
        expect(back.lyrics.usesVideos, isTrue);
        expect(importBackup(raw, epoch).lyrics.usesVideos, isTrue);
      });
    }

    test('notices and a video together: the video\'s version, and the '
        'notices travel too', () {
      final a = AppState.fresh(epoch)
        ..lyrics = LyricsLibrary(items: [item])
        ..notices = NoticeSettings(speed: 'fast');
      expect(a.usesNotices, isTrue);
      expect(a.toJson()['version'], 25);
      final raw = exportBackup(a, epoch);
      expect((jsonDecode(raw) as Json)['schemaVersion'], 20);
      final back = importBackup(raw, epoch);
      expect(back.notices.speed, 'fast');
      expect(back.lyrics.usesVideos, isTrue);
      final saved = AppState.fromJson(
        jsonDecode(jsonEncode(a.toJson())) as Json,
        now: epoch,
      );
      expect(saved.notices.speed, 'fast');
      expect(saved.lyrics.byId('sun')!.video, sunrise);
      // Notices alone stay at theirs.
      final notices = AppState.fresh(epoch)
        ..notices = NoticeSettings(speed: 'fast');
      expect(notices.toJson()['version'], 24);
    });

    test('a backup carries the first frame, never the video', () {
      final a = AppState.fresh(epoch)..lyrics = LyricsLibrary(items: [item]);
      final frame = base64Encode([9, 9, 9]);
      final raw = exportBackup(a, epoch, pictures: {poster.id: frame});
      final data = (jsonDecode(raw) as Json)['data'] as Json;
      expect((data['pictures'] as Json).keys, [poster.id]);
      expect(a.lyrics.videoIds, {sunrise.id});
      expect(a.lyrics.pictureIds, {poster.id});
      // What a restore on another device has: the item and its video's
      // name and choices, and the first frame.
      final restored = importBackup(raw, epoch);
      expect(restored.lyrics.byId('sun')!.video, sunrise);
      expect(restored.restoredPictures.keys, [poster.id]);
    });

    test('a library file of a video is newer, and carries its first frame', () {
      final file = exportLibraryFile(
        [song, item],
        1,
        pictures: {
          poster.id: base64Encode([1, 2, 3]),
        },
      );
      final j = jsonDecode(file) as Json;
      expect(j['schemaVersion'], 5);
      expect((j['pictures'] as Json).keys, [poster.id]);
      expect(readLibraryFile(file).items.last.video, sunrise);
      // A file from a newer version still is refused.
      expect(
        () => readLibraryFile(
          jsonEncode({...j, 'schemaVersion': newerLibraryFile}),
        ),
        throwsA(isA<RuleError>()),
      );
    });

    test('a newer backup or saved state is refused', () {
      final a = AppState.fresh(epoch)..lyrics = LyricsLibrary(items: [item]);
      final raw = jsonDecode(exportBackup(a, epoch)) as Json;
      // Far past any number a version built beside this one may take.
      expect(
        () => importBackup(
          jsonEncode({...raw, 'schemaVersion': newerBackup}),
          epoch,
        ),
        throwsA(isA<RuleError>()),
      );
      expect(
        () => AppState.fromJson({
          ...a.toJson(),
          'version': newerState,
        }, now: epoch),
        throwsA(isA<RuleError>()),
      );
    });

    test('earlier versions keep their videos', () {
      final history = const LyricHistory().recorded(item);
      expect(history.videoIds, {sunrise.id});
    });
  });
}
