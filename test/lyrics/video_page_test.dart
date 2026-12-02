import 'dart:async';
import 'dart:convert';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/lyrics_page.dart';
import 'package:church_service_timer/lyrics/picture_editor.dart';
import 'package:church_service_timer/lyrics/slide_editor.dart';
import 'package:church_service_timer/lyrics/slide_videos.dart';
import 'package:church_service_timer/shared/device_words.dart';
import 'package:church_service_timer/shared/finish_paint.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/pictures.dart';
import '../support/videos.dart';
import '../support/widget_setup.dart';
import 'library_page_test.dart' show openSheet;
import 'lyrics_page_test.dart';
import 'picture_page_test.dart'
    show bring, letPickingFinish, pictureTab, withPictures;

// Videos on the Slides page: + Picture taking a video, the check's
// warning, the editor's Repeat and Sound, Play, Pause, Restart and the
// time left in the pane, and the Standby video. See docs/LYRICS-DESIGN.md,
// "Videos as slides".

ValueKey<String> k(String key) => ValueKey(key);

/// The test's own clock for the video's playing, so the time left in a
/// screenshot is always the same.
int _clock = 0;

/// The Slides page with the test pictures and the Sunrise video in the
/// Library.
Future<AppController> withVideo(
  WidgetTester t, {
  Size size = const Size(1366, 768),
  bool desktop = true,
  bool here = true,
  double textScale = 1,
}) async {
  desktopWording = desktop;
  addTearDown(() => desktopWording = false);
  final p = await withPictures(
    t,
    size: size,
    desktop: desktop,
    textScale: textScale,
  );
  final c = p.c, port = c.port as FakePort;
  port.videos = r'C:\Users\Church\AppData\slide-videos';
  _clock = 1000000;
  c.lyrics.videoClock = () => _clock;
  final added = (await t.runAsync(() async {
    pickTestVideo(port, testMp4());
    return c.lyrics.videos.addPicked(port.slideMedia!);
  }))!;
  await c.lyrics.save(
    LyricItem(
      id: 'sunrise',
      kind: 'picture',
      title: 'Sunrise',
      picture: added.picture,
      video: added.video,
    ),
  );
  // A library restored from another device's backup: the first frame
  // only.
  if (!here) SlideVideoFiles.kept.clear();
  await settle(t);
  await letPicturesDecode(t);
  return c;
}

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BibleLibrary.load();
  });
  setUpAll(FinishTextures.instance.loadAll);
  tearDown(forgetTestPictures);
  tearDown(forgetTestVideos);

  group('adding a video', () {
    for (final (size, name, desktop) in const [
      (Size(1366, 768), '1366', true),
      (Size(390, 844), 'phone', false),
    ]) {
      testWidgets('+ Picture takes a video: checked, kept, and the editor '
          'opens with it, at $name', (t) async {
        desktopWording = desktop;
        addTearDown(() => desktopWording = false);
        final c = await openLyrics(
          t,
          size: size,
          desktop: desktop,
          running: false,
        );
        final port = c.port as FakePort..videos = '/videos';
        pickTestVideo(port, testMp4(), name: 'Sunrise_over_the_hills');
        if (!desktop) await openSheet(t);
        await t.tap(find.byKey(k('lyrics-add-picture')));
        await letPickingFinish(t);
        expect(find.byType(PictureEditorPage), findsOneWidget);
        expect(
          t.widget<TextField>(find.byKey(k('picture-name'))).controller!.text,
          'Sunrise over the hills',
        );
        expect(
          find.text(
            'Video · 0:24 · 1920 × 1080 · 30 frames a second · 3 KB · checked: plays smoothly here',
          ),
          findsOneWidget,
        );
        expect(find.byKey(k('video-heavy')), findsNothing);
        expect(find.byKey(k('video-play')), findsOneWidget);
        expect(find.text('New video · Sunrise over the hills'), findsOneWidget);
        if (!desktop) {
          await bring(t, find.byKey(k('picture-name')), at: 0);
        }
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(PictureEditorPage),
          matchesGoldenFile('../goldens/video-editor-new-$name.png'),
        );
        // Loop, chosen here, is saved with it; Sound stays off.
        if (!desktop) await t.ensureVisible(find.byKey(k('video-loop')));
        await t.tap(
          find.descendant(
            of: find.byKey(k('video-loop')),
            matching: find.text('Loop'),
          ),
        );
        await settle(t);
        await t.tap(find.byKey(k('picture-editor-save')));
        await settle(t);
        final item = c.state.lyrics.items.last;
        expect(item.kind, 'picture');
        expect(item.video!.loop, isTrue);
        expect(item.video!.sound, isFalse);
        expect(item.summary, 'Video · 0:24 · checked: plays smoothly');
        expect(find.byType(PictureEditorPage), findsNothing);
      });
    }

    testWidgets('a heavy video is said to be; Remove it adds nothing', (
      t,
    ) async {
      desktopWording = true;
      addTearDown(() => desktopWording = false);
      final c = await openLyrics(t, running: false);
      final port = c.port as FakePort..videos = '/videos';
      pickTestVideo(
        port,
        testMp4(width: 3840, height: 2160, fps: 60),
        name: 'Sunrise 4K',
      );
      await t.tap(find.byKey(k('lyrics-add-picture')));
      await letPickingFinish(t);
      expect(find.byKey(k('video-heavy')), findsOneWidget);
      expect(
        find.text('Sunrise 4K may stutter on this computer'),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(PictureEditorPage),
        matchesGoldenFile('../goldens/video-editor-heavy-1366.png'),
      );
      final before = c.state.lyrics.items.length;
      await t.tap(find.byKey(k('video-heavy-remove')));
      await settle(t);
      expect(find.byType(PictureEditorPage), findsNothing);
      expect(c.state.lyrics.items, hasLength(before));
    });

    testWidgets('a video of another kind is refused, in plain words', (
      t,
    ) async {
      final c = await openLyrics(t, running: false);
      final port = c.port as FakePort..videos = '/videos';
      pickTestVideo(port, testMp4(codec: 'hvc1'));
      await t.tap(find.byKey(k('lyrics-add-picture')));
      await letPickingFinish(t);
      expect(find.byType(PictureEditorPage), findsNothing);
      expect(find.textContaining('H.265 (HEVC)'), findsOneWidget);
      expect(find.byKey(k('video-adding')), findsNothing);
    });
  });

  group('the Library', () {
    testWidgets('a video\'s row, and one whose file is not here', (t) async {
      final c = await withVideo(t, here: false);
      await pictureTab(t);
      expect(
        find.text('Video · 0:24 · checked: plays smoothly'),
        findsOneWidget,
      );
      expect(find.text('File not here'), findsOneWidget);
      expect(c.lyrics.library.byId('sunrise')!.video, isNotNull);
    });
  });

  group('the pane', () {
    for (final (size, name, desktop) in const [
      (Size(1366, 768), '1366', true),
      (Size(390, 844), 'phone', false),
    ]) {
      testWidgets('a video on the screens: Play, Pause, Restart, the time '
          'left, and Shape and playing, at $name', (t) async {
        final c = await withVideo(t, size: size, desktop: desktop);
        final l = c.lyrics;
        l.show('sunrise', 0);
        await settle(t);
        _clock += 3000;
        await t.pump(const Duration(seconds: 1));
        await letPicturesDecode(t);
        expect(find.text('Sunrise · Video'), findsOneWidget);
        expect(find.text('no sound'), findsOneWidget);
        expect(find.text('Pause'), findsOneWidget);
        expect(find.text('0:03 of 0:24'), findsOneWidget);
        expect(find.text('0:21 left'), findsOneWidget);
        if (!desktop) {
          await bring(t, find.byKey(k('lyrics-video')), at: .35);
        }
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/video-pane-$name.png'),
        );
        // Pause holds it on every screen, Play goes on.
        await t.tap(find.byKey(k('lyrics-video-play')));
        await t.pump();
        expect(l.videoPlaying, isFalse);
        expect(l.field(LyricTarget.second)!['vid']['play'], isFalse);
        expect(find.text('Play'), findsOneWidget);
        _clock += 5000;
        await t.pump(const Duration(seconds: 1));
        expect(find.text('0:21 left'), findsOneWidget);
        await t.tap(find.byKey(k('lyrics-video-restart')));
        await t.pump();
        expect(l.videoAt, 0);
        expect(l.videoPlaying, isTrue);
        // Played once, it ends on its last frame.
        _clock += 30000;
        await t.pump(const Duration(seconds: 1));
        expect(find.text('Ended · on its last frame'), findsOneWidget);
        expect(find.text('Play'), findsOneWidget);
        // Shape and playing: Fit or Fill, Repeat and Sound.
        await t.tap(find.byKey(k('lyrics-shape-open')));
        await settle(t);
        expect(find.byKey(k('lyrics-shape-video-loop')), findsOneWidget);
        await letPicturesDecode(t);
        if (!desktop) {
          await bring(t, find.byKey(k('lyrics-shape-body')), at: 0);
          await t.drag(
            find.byKey(k('lyrics-column-narrow')),
            const Offset(0, 160),
          );
          await t.pump();
        }
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/video-pane-shape-$name.png'),
        );
        // Sound, here, is saved with the item.
        await bring(t, find.byKey(k('lyrics-shape-video-sound')), at: .3);
        await t.tap(
          find.descendant(
            of: find.byKey(k('lyrics-shape-video-sound')),
            matching: find.text('On'),
          ),
        );
        await settle(t);
        expect(c.state.lyrics.byId('sunrise')!.video!.sound, isTrue);
        expect(l.field(LyricTarget.second)!['vid']['sound'], isTrue);
        // Taken down, the controls go.
        l.clear();
        await settle(t);
        expect(find.byKey(k('lyrics-video')), findsNothing);
      });
    }

    testWidgets('large text on a phone', (t) async {
      final c = await withVideo(
        t,
        size: const Size(390, 844),
        desktop: false,
        textScale: 1.6,
      );
      c.lyrics.show('sunrise', 0);
      await settle(t);
      await letPicturesDecode(t);
      await bring(t, find.byKey(k('lyrics-video')), at: .3);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/video-pane-phone-1.6.png'),
      );
    });

    testWidgets('a video whose file is not here says so', (t) async {
      final c = await withVideo(t, here: false);
      c.lyrics.show('sunrise', 0);
      await settle(t);
      expect(find.byKey(k('lyrics-video-missing')), findsOneWidget);
      expect(c.lyrics.field(LyricTarget.second)!.containsKey('vid'), isFalse);
    });
  });

  group('the Standby video', () {
    for (final (size, name, desktop) in const [
      (Size(1366, 768), '1366', true),
      (Size(390, 844), 'phone', false),
    ]) {
      testWidgets('chosen once, at $name', (t) async {
        final c = await withVideo(t, size: size, desktop: desktop);
        final l = c.lyrics, port = c.port as FakePort;
        l.setPaneSection('standby');
        await settle(t);
        await bring(t, find.byKey(k('lyrics-standby-picture')));
        await t.tap(find.byKey(k('lyrics-standby-picture')));
        await settle(t);
        expect(find.text('Picture or video'), findsWidgets);
        expect(find.text('Choose a file…'), findsOneWidget);
        pickTestVideo(port, testMp4(), name: 'Sunrise');
        await t.tap(find.byKey(k('lyrics-standby-picture-choose')));
        await letPickingFinish(t);
        final look = l.look;
        expect(look.standby, 'picture');
        expect(look.standbyVideo, isNotNull);
        expect(look.standbyVideo!.loop, isTrue);
        expect(look.standbyPictureName, 'Sunrise');
        expect(find.text(' · video, 0:24'), findsNothing);
        expect(find.textContaining('video, 0:24'), findsOneWidget);
        expect(
          find.text(
            'A video Standby plays on a loop, with no sound, until a slide goes up. Kept on this device and used every Sunday until it is changed; a backup carries only its first frame.',
          ),
          findsOneWidget,
        );
        l.showStandby();
        await settle(t);
        await letPicturesDecode(t);
        expect(l.standbyField(LyricTarget.second)!['vid']['loop'], isTrue);
        await bring(t, find.byKey(k('lyrics-standby-choices')), at: .02);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/standby-video-section-$name.png'),
        );
        // A picture chosen after it takes its place, video and all.
        port.slideMedia = null;
        port.slidePicture = {
          'data': base64Encode(posterPicture()),
          'name': 'Poster',
        };
        await bring(t, find.byKey(k('lyrics-standby-picture-choose')), at: .3);
        await t.tap(find.byKey(k('lyrics-standby-picture-choose')));
        await letPickingFinish(t);
        expect(l.look.standbyVideo, isNull);
        expect(l.look.standbyPictureName, 'Poster');
      });
    }
  });

  group('the editor of a video', () {
    testWidgets('edits Loop and Sound, keeps the file', (t) async {
      final c = await withVideo(t);
      unawaited(
        openLyricEditor(
          t.element(find.byType(LyricsPanel)),
          c,
          item: c.state.lyrics.byId('sunrise'),
        ),
      );
      await settle(t);
      expect(find.text('Edit video · Sunrise'), findsOneWidget);
      expect(find.text('Change file…'), findsOneWidget);
      await t.tap(
        find.descendant(
          of: find.byKey(k('video-sound')),
          matching: find.text('On'),
        ),
      );
      await settle(t);
      await t.tap(find.byKey(k('picture-editor-save')));
      await settle(t);
      final v = c.state.lyrics.byId('sunrise')!.video!;
      expect(v.sound, isTrue);
      expect(SlideVideoFiles.has(v.id), isTrue);
    });
  });
}
