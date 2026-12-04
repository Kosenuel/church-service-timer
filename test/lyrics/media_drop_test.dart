import 'dart:convert';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/media_drop.dart';
import 'package:church_service_timer/main.dart';
import 'package:church_service_timer/lyrics/picture_editor.dart';
import 'package:church_service_timer/shared/finish_paint.dart';
import 'package:church_service_timer/shared/window_drops.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/pictures.dart';
import '../support/videos.dart';
import '../support/widget_setup.dart';
import 'picture_page_test.dart'
    show withPictures, editPicture, k, letPickingFinish;
import 'lyrics_page_test.dart' show openLyrics, settle;

// Pictures and videos dropped on the window (a computer): the highlight
// while they are dragged over the Slides page, one file opening its
// editor as + Picture does, several added at once with one message, what
// is refused, a file dropped on an open picture editor, and a drop on
// another page. See docs/LYRICS-DESIGN.md, "Dropping files on the window
// (0.41)".

const church = r'C:\Users\Ruth\Pictures\Church_front.jpg';
const pastor = r'C:\Users\Ruth\Pictures\Pastor Samuel.png';
const poster = r'C:\Users\Ruth\Pictures\Youth camp.webp';
const huge = r'C:\Users\Ruth\Pictures\Panorama.jpg';
const notes = r'C:\Users\Ruth\Documents\Notes.docx';
const folder = 'C:\\Users\\Ruth\\Pictures\\Easter\\';
const sunrise = r'C:\Users\Ruth\Videos\Sunrise.mp4';

Json _picture(List<int> bytes, String name) => {
  'data': base64Encode(bytes),
  'name': name,
  'sourceWidth': 4000,
  'sourceHeight': 2667,
  'sourceBytes': 5400000,
};

/// The files on the test computer that can be dropped, as reading each
/// hands it back.
void _files(FakePort port) {
  port.dropped
    ..[church] = _picture(churchPicture(), 'Church_front')
    ..[pastor] = _picture(pastorPicture(), 'Pastor Samuel')
    ..[poster] = _picture(posterPicture(), 'Youth camp')
    ..[huge] = RuleError('Choose a picture no larger than 30 MB.');
}

FakePort _port(AppController c) => c.port as FakePort;

/// Files dragged over the window, as the runner says it.
Future<void> dragOver(
  WidgetTester t,
  AppController c,
  List<String>? paths,
) async {
  _port(c).dragHandler!(paths);
  await t.pump();
}

/// Files dropped on the window, as the runner says it: the drag ends too.
Future<void> dropOn(WidgetTester t, AppController c, List<String> paths) async {
  _port(c).dragHandler!(null);
  _port(c).dropHandler!(paths);
  await letPickingFinish(t);
}

String _summary(WidgetTester t) => t
    .widget<Text>(
      find.descendant(
        of: find.byKey(k('media-drop-summary')),
        matching: find.byType(Text),
      ),
    )
    .data!;

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BibleLibrary.load();
  });
  setUpAll(FinishTextures.instance.loadAll);
  tearDown(forgetTestPictures);
  tearDown(forgetTestVideos);
  tearDown(() => WindowDrops.over.value = null);

  group('what is dragged, in words', () {
    test('pictures, videos and the rest', () {
      final s = sortDroppedFiles([church, pastor, sunrise, notes, folder, '']);
      expect(s.pictures, [church, pastor]);
      expect(s.videos, [sunrise]);
      expect(s.others, [notes, folder, '']);
      expect(slideMediaKind('A.JPEG'), 'picture');
      expect(slideMediaKind('clip.M4V'), 'video');
      expect(slideMediaKind('clip.mov'), isNull);
      expect(slideMediaKind('noending'), isNull);
      expect(droppedFileName(folder), 'Easter');
      expect(droppedFileName('/home/ruth/a b.png'), 'a b.png');
    });

    test('the Slides page says what a drop would do', () {
      expect(
        slidesDropWords([church]).title,
        'Drop to add this picture to the Library',
      );
      expect(
        slidesDropWords([church]).detail,
        'Its editor opens, as with + Picture.',
      );
      expect(
        slidesDropWords([sunrise]).title,
        'Drop to add this video to the Library',
      );
      final mixed = slidesDropWords([church, pastor, sunrise, notes]);
      expect(mixed.ok, isTrue);
      expect(mixed.title, 'Drop to add 2 pictures and 1 video to the Library');
      expect(
        mixed.detail,
        '1 file is not a picture or a video and will be left out.',
      );
      final none = slidesDropWords([notes, folder]);
      expect(none.ok, isFalse);
      expect(none.title, 'Only pictures and videos can be added here');
      expect(slidesDropWords([church], locked: true).ok, isFalse);
    });
  });

  group('on the Slides page', () {
    for (final (size, name) in const [
      (Size(1366, 768), '1366'),
      (Size(390, 844), 'phone'),
    ]) {
      testWidgets('files dragged over it are highlighted, at $name', (t) async {
        final c = await openLyrics(t, size: size, running: false);
        await dragOver(t, c, [church, pastor, sunrise, notes]);
        expect(find.byKey(k('slides-drop-highlight')), findsOneWidget);
        expect(
          find.text('Drop to add 2 pictures and 1 video to the Library'),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/media-drop-slides-$name.png'),
        );
        // They leave the window: the page is as it was.
        await dragOver(t, c, null);
        expect(find.byKey(k('slides-drop-highlight')), findsNothing);
      });
    }

    testWidgets('files it cannot take are refused while dragged', (t) async {
      final c = await openLyrics(t, running: false);
      await dragOver(t, c, [notes, folder]);
      expect(
        find.text('Only pictures and videos can be added here'),
        findsOneWidget,
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/media-drop-slides-refused-1366.png'),
      );
      await dropOn(t, c, [notes, folder]);
      expect(
        _summary(t),
        'These are not pictures or videos. The Library takes JPEG, PNG and WebP pictures, and MP4 videos.',
      );
      expect(c.state.lyrics.items.where((i) => i.kind == 'picture'), isEmpty);
    });

    testWidgets('one picture opens its editor, as + Picture does', (t) async {
      final c = await openLyrics(t, running: false);
      _files(_port(c));
      await dropOn(t, c, [church]);
      expect(find.byType(PictureEditorPage), findsOneWidget);
      expect(
        t.widget<TextField>(find.byKey(k('picture-name'))).controller!.text,
        'Church front',
      );
      // Nothing is in the Library until Save.
      expect(c.state.lyrics.items.where((i) => i.kind == 'picture'), isEmpty);
      await t.tap(find.byKey(k('picture-editor-save')));
      await settle(t);
      final item = c.state.lyrics.items.singleWhere((i) => i.kind == 'picture');
      expect(item.title, 'Church front');
      expect(c.lyrics.selectedId, item.id);
    });

    testWidgets('several are added at once; one message says what was not '
        'added, and why', (t) async {
      final c = await openLyrics(t, running: false);
      _files(_port(c));
      await dropOn(t, c, [church, notes, pastor, huge, folder, poster]);
      expect(find.byType(PictureEditorPage), findsNothing);
      expect(find.byKey(k('media-drop-adding')), findsNothing);
      final added = c.state.lyrics.items.where((i) => i.kind == 'picture');
      expect(added.map((i) => i.title), [
        'Church front',
        'Pastor Samuel',
        'Youth camp',
      ]);
      for (final i in added) {
        expect(i.picture!.fit, 'fit');
        expect(() => i.validate(), returnsNormally);
      }
      expect(
        _summary(t),
        'Added 3 pictures to the Library. 3 were not added: Notes.docx is not '
        'a picture or a video; Easter is a folder; Panorama.jpg: Choose a '
        'picture no larger than 30 MB.',
      );
      // The Pictures tab shows them, the last chosen.
      expect(c.lyrics.selectedId, added.last.id);
    });

    testWidgets('a video among them is checked as + Picture checks it', (
      t,
    ) async {
      final c = await openLyrics(t, running: false);
      final port = _port(c)..videos = '/videos';
      _files(port);
      pickTestVideo(port, testMp4(fps: 60), path: sunrise);
      port.dropped[sunrise] = port.slideMedia!;
      final refused = testMp4(codec: 'hvc1');
      port.videoBytes[r'C:\Old.mp4'] = refused;
      port.dropped[r'C:\Old.mp4'] = {
        'video': r'C:\Old.mp4',
        'name': 'Old',
        'sourceBytes': refused.length,
      };
      await dropOn(t, c, [church, sunrise, r'C:\Old.mp4']);
      final added = c.state.lyrics.items.where((i) => i.kind == 'picture');
      expect(added.map((i) => i.title), ['Church front', 'Sunrise']);
      expect(added.last.video!.heavy, isTrue);
      final words = _summary(t);
      expect(
        words,
        startsWith(
          'Added 1 picture and 1 video to the Library. '
          '1 was not added: Old.mp4: ',
        ),
      );
      expect(
        words,
        endsWith(
          'Sunrise may stutter on this computer: open it to keep it or remove it.',
        ),
      );
    });

    testWidgets('nothing is added while the controls are locked', (t) async {
      final c = await openLyrics(t, running: false);
      _files(_port(c));
      t.state<HomeState>(find.byType(Home)).lockControls();
      await settle(t);
      expect(t.widget<LyricsPanel>(find.byType(LyricsPanel)).locked, isTrue);
      await dragOver(t, c, [church]);
      expect(find.text('Controls are locked'), findsOneWidget);
      await dropOn(t, c, [church]);
      expect(find.byType(PictureEditorPage), findsNothing);
    });
  });

  group('on a picture editor', () {
    testWidgets('a picture dropped on it replaces its file, as Change '
        'picture… does', (t) async {
      final p = await withPictures(t);
      _files(_port(p.c));
      await editPicture(t, p.c, 'pastor');
      await dragOver(t, p.c, [poster]);
      expect(find.byKey(k('picture-editor-drop-highlight')), findsOneWidget);
      expect(find.text('Drop to use this picture instead'), findsOneWidget);
      // The Slides page under it does not take it.
      expect(find.byKey(k('slides-drop-highlight')), findsNothing);
      await dropOn(t, p.c, [poster]);
      await t.tap(find.byKey(k('picture-editor-save')));
      await settle(t);
      final saved = p.c.state.lyrics.byId('pastor')!;
      expect(saved.title, 'Pastor Samuel');
      expect(saved.picture!.shape, 'square');
    });

    testWidgets('only the first of several is used; other kinds are refused', (
      t,
    ) async {
      final p = await withPictures(t);
      _files(_port(p.c));
      await editPicture(t, p.c, 'pastor');
      await dropOn(t, p.c, [notes]);
      expect(
        find.text(
          'Only a picture or a video can be used here: JPEG, PNG and WebP pictures, and MP4 videos.',
        ),
        findsOneWidget,
      );
      await dragOver(t, p.c, [notes, poster, church]);
      expect(
        find.text('Only one file is used: Youth camp.webp.'),
        findsOneWidget,
      );
      await dropOn(t, p.c, [notes, poster, church]);
      await t.tap(find.byKey(k('picture-editor-save')));
      await settle(t);
      expect(p.c.state.lyrics.byId('pastor')!.picture!.shape, 'square');
    });
  });

  testWidgets('on another page, pictures are sent to the Slides page', (
    t,
  ) async {
    final c = await openLyrics(t, running: false);
    _files(_port(c));
    final home = t.state<HomeState>(find.byType(Home));
    await home.goToPage(0);
    await settle(t);
    expect(find.byType(LyricsPanel), findsNothing);
    await dragOver(t, c, [church]);
    expect(find.byKey(k('slides-drop-highlight')), findsNothing);
    _port(c).dropHandler!([church]);
    await t.pump();
    expect(
      find.text(
        'Pictures and videos go on the Slides page: open it, then drop them there.',
      ),
      findsOneWidget,
    );
  });
}
