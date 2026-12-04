import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/picture_crop.dart';
import 'package:church_service_timer/lyrics/picture_editor.dart';
import 'package:church_service_timer/shared/finish_paint.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/pictures.dart';
import '../support/widget_setup.dart';
import 'lyrics_page_test.dart' show settle;
import 'picture_page_test.dart'
    show withPictures, editPicture, k, bring, letPickingFinish;

// Rotate and crop in the picture editor: the box, its corners and edges,
// the shapes, the arrow keys, Reset, and what is saved. See
// docs/LYRICS-DESIGN.md, "Rotate and crop (0.41)".

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BibleLibrary.load();
  });
  setUpAll(FinishTextures.instance.loadAll);
  tearDown(forgetTestPictures);

  /// Drags the crop box's [from] point (a fraction of the box) by [by].
  Future<void> drag(WidgetTester t, Offset from, Offset by) async {
    final box = t.getRect(find.byKey(k('picture-crop-box')));
    final at = box.topLeft + Offset(box.width * from.dx, box.height * from.dy);
    final g = await t.startGesture(at, kind: PointerDeviceKind.mouse);
    await t.pump();
    // In steps, as a hand moves.
    for (var i = 1; i <= 4; i++) {
      await g.moveBy(by / 4);
      await t.pump();
    }
    await g.up();
    await t.pump();
  }

  for (final (size, name, desktop) in const [
    (Size(1366, 768), '1366', true),
    (Size(390, 844), 'phone', false),
  ]) {
    testWidgets('crop and rotate in the editor at $name', (t) async {
      final p = await withPictures(t, size: size, desktop: desktop);
      await editPicture(t, p.c, 'pastor');
      await bring(t, find.byKey(k('picture-crop')));
      // Screen 16:9 of an upright picture: the widest band across it.
      await t.tap(find.byKey(k('picture-crop-screen')));
      await t.pump();
      var now = t
          .widget<PictureCropControls>(find.byType(PictureCropControls))
          .picture;
      expect(now.crop.width, 1);
      expect(now.aspect, closeTo(16 / 9, .01));
      // Rotated right, the band is held to 16:9 the new way up.
      await t.tap(find.byKey(k('picture-rotate-right')));
      await t.pump();
      now = t
          .widget<PictureCropControls>(find.byType(PictureCropControls))
          .picture;
      expect(now.turn, 1);
      expect(now.aspect, closeTo(16 / 9, .01));
      await t.runAsync(() => p.c.lyrics.pictures.softPreview(now));
      await t.pump();
      await letPicturesDecode(t);
      await bring(t, find.byKey(k('picture-crop')));
      // The Rotate and Crop rows read as one group: as tall as each other,
      // ending at the same edge; each turn has its own arrow and words.
      final left = t.getRect(find.byKey(k('picture-rotate-left')));
      final right = t.getRect(find.byKey(k('picture-rotate-right')));
      final shapes = t.getRect(find.byKey(k('picture-crop-shape')));
      expect(left.height, closeTo(shapes.height, 1));
      expect(right.right, closeTo(shapes.right, 1));
      expect(find.byIcon(Icons.rotate_90_degrees_ccw), findsOneWidget);
      expect(find.byIcon(Icons.rotate_90_degrees_cw), findsOneWidget);
      expect(find.byTooltip('Turn a quarter left'), findsOneWidget);
      expect(find.byTooltip('Turn a quarter right'), findsOneWidget);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(PictureEditorPage),
        matchesGoldenFile('../goldens/picture-crop-$name.png'),
      );
    });
  }

  testWidgets('a corner dragged, the arrow keys, Save, and Reset', (t) async {
    final p = await withPictures(t);
    await editPicture(t, p.c, 'church');
    await bring(t, find.byKey(k('picture-crop')));
    // The bottom-right corner pulled in to the middle: held while it
    // moves, handed over when it is let go.
    await drag(t, const Offset(.995, .995), const Offset(-150, -80));
    var now = t
        .widget<PictureCropControls>(find.byType(PictureCropControls))
        .picture;
    expect(now.crop.left, 0);
    expect(now.crop.top, 0);
    expect(now.crop.width, lessThan(.7));
    expect(now.crop.height, lessThan(.75));
    final dragged = now.crop;
    // Dragged past the picture's edge, the box stops at it.
    await drag(t, const Offset(.2, .2), const Offset(2000, 2000));
    now = t
        .widget<PictureCropControls>(find.byType(PictureCropControls))
        .picture;
    expect(now.crop.left + now.crop.width, closeTo(1, 1e-3));
    expect(now.crop.top + now.crop.height, closeTo(1, 1e-3));
    expect(now.crop.width, dragged.width);
    // The arrow keys move it a hundredth of the picture.
    await t.tap(find.byKey(k('picture-crop-box')));
    await t.pump();
    final before = now.crop.left;
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    now = t
        .widget<PictureCropControls>(find.byType(PictureCropControls))
        .picture;
    expect(now.crop.left, closeTo(before - .01, 1e-3));
    await t.tap(find.byKey(k('picture-editor-save')));
    // The copy is made outside the test's clock.
    await letPickingFinish(t);
    final saved = p.c.state.lyrics.byId('church')!.picture!;
    expect(saved.crop, now.crop);
    // The copy of the part that shows was made before the screens were
    // sent it.
    expect(
      await p.c.port.loadPictureFile(slidePictureSoftFile(saved.shownId)),
      isNotNull,
    );
    // Reset brings the whole picture back.
    await editPicture(t, p.c, 'church');
    await bring(t, find.byKey(k('picture-crop-reset')));
    await t.tap(find.byKey(k('picture-crop-reset')));
    await t.pump();
    await t.tap(find.byKey(k('picture-editor-save')));
    await settle(t);
    expect(p.c.state.lyrics.byId('church')!.picture!.cropped, isFalse);
  });

  testWidgets('a video is not rotated or cropped', (t) async {
    final p = await withPictures(t);
    final v = p.c.state.lyrics.byId('church')!;
    await p.c.lyrics.save(
      v.copyWith(
        video: SlideVideo(
          id: slideVideoId(1, Uint8List(1), Uint8List(1)),
          ms: 24000,
          width: 1200,
          height: 800,
        ),
      ),
    );
    await editPicture(t, p.c, 'church');
    expect(find.byKey(k('picture-crop')), findsNothing);
  });
}
