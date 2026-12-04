import 'dart:async';
import 'dart:convert';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/lyrics_page.dart';
import 'package:church_service_timer/lyrics/picture_editor.dart';
import 'package:church_service_timer/lyrics/slide_editor.dart';
import 'package:church_service_timer/shared/finish_paint.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/pictures.dart';
import '../support/widget_setup.dart';
import 'library_page_test.dart' show openSheet;
import 'lyrics_page_test.dart';

// Pictures on the Slides page: the Pictures tab and + Picture, the
// picture's editor, Shape on the screens in the pane, the Standby picture
// and Picture with caption in the slide editor. See docs/LYRICS-DESIGN.md,
// "Pictures as slides".

ValueKey<String> k(String key) => ValueKey(key);

/// What the picker hands back for [bytes], as a computer's picker does.
Json picked(List<int> bytes, String name) => {
  'data': base64Encode(bytes),
  'name': name,
  'sourceWidth': 4000,
  'sourceHeight': 2667,
  'sourceBytes': 5400000,
};

/// The Slides page with the three test pictures in the Library.
Future<({AppController c, SlidePicture church, SlidePicture pastor})>
withPictures(
  WidgetTester t, {
  Size size = const Size(1366, 768),
  bool desktop = true,
  bool running = true,
  double textScale = 1,
}) async {
  final c = await openLyrics(
    t,
    size: size,
    desktop: desktop,
    running: running,
    textScale: textScale,
  );
  final p = (await t.runAsync(() async {
    final store = c.lyrics.pictures;
    return (
      church: await store.keep(churchPicture()),
      pastor: await store.keep(pastorPicture()),
      poster: await store.keep(posterPicture()),
    );
  }))!;
  for (final (id, title, pic) in [
    (
      'church',
      'Church front',
      p.church.copyWith(fit: 'fill', fx: .62, fy: .25),
    ),
    ('pastor', 'Pastor Samuel', p.pastor),
    ('poster', 'Youth camp poster', p.poster),
  ]) {
    await c.lyrics.save(
      LyricItem(id: id, kind: 'picture', title: title, picture: pic),
    );
  }
  await letPicturesDecode(t);
  return (c: c, church: p.church, pastor: p.pastor);
}

/// Lets a picture just picked be read and kept: its decoding and the
/// copies it makes run outside the test's clock.
Future<void> letPickingFinish(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
    await t.pump(const Duration(milliseconds: 50));
  }
  await settle(t);
  await letPicturesDecode(t);
}

/// Lets the picture work under way (decoding, copies made in another
/// isolate) run outside the test's clock until [done] is true: as long as
/// a busy machine takes, up to a minute, rather than a fixed time.
Future<void> letWorkFinish(WidgetTester t, bool Function() done) async {
  for (var i = 0; i < 240 && !done(); i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
    await t.pump(const Duration(milliseconds: 50));
  }
  await settle(t);
  await letPicturesDecode(t);
}

/// Brings [f] into view by its nearest scroll only (the pane's own on a
/// computer, where the page itself never scrolls), [at] from the top.
Future<void> bring(WidgetTester t, Finder f, {double at = .1}) async {
  final e = t.element(f);
  await Scrollable.of(e).position.ensureVisible(e.renderObject!, alignment: at);
  await t.pump();
}

Future<void> pictureTab(WidgetTester t) async {
  await t.tap(find.byKey(k('lyrics-tab-picture')));
  await settle(t);
}

/// Opens the editor of a picture of the Library over the Slides page.
Future<void> editPicture(WidgetTester t, AppController c, String id) async {
  unawaited(
    openLyricEditor(
      t.element(find.byType(LyricsPanel)),
      c,
      item: c.state.lyrics.byId(id),
    ),
  );
  await settle(t);
  await letPicturesDecode(t);
}

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BibleLibrary.load();
  });
  setUpAll(FinishTextures.instance.loadAll);
  tearDown(forgetTestPictures);

  group('the Library', () {
    for (final (size, name, desktop) in const [
      (Size(1366, 768), '1366', true),
      (Size(390, 844), 'phone', false),
    ]) {
      testWidgets('the Pictures tab at $name', (t) async {
        final p = await withPictures(t, size: size, desktop: desktop);
        if (desktop) {
          await pictureTab(t);
        } else {
          await openSheet(t);
          await pictureTab(t);
        }
        expect(find.text('Picture · upright (2:3)'), findsOneWidget);
        expect(find.text('Picture · square'), findsOneWidget);
        expect(find.textContaining('Picture · wide (3:2)'), findsOneWidget);
        expect(find.text('Amazing Grace'), findsNothing);
        expect(t.takeException(), isNull);
        expect(p.c.state.lyrics.items.length, 6);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/library-pictures-$name.png'),
        );
      });
    }

    testWidgets('+ Picture opens the file window; nothing opens when no '
        'file is chosen', (t) async {
      final c = await openLyrics(t, running: false);
      await t.tap(find.byKey(k('lyrics-add-picture')));
      await settle(t);
      expect(find.byType(PictureEditorPage), findsNothing);
      (c.port as FakePort).slidePicture = picked(
        pastorPicture(),
        'Pastor_Samuel',
      );
      await t.tap(find.byKey(k('lyrics-add-picture')));
      await letPickingFinish(t);
      expect(find.byType(PictureEditorPage), findsOneWidget);
      // The file's name, as words, to begin with.
      expect(
        t.widget<TextField>(find.byKey(k('picture-name'))).controller!.text,
        'Pastor Samuel',
      );
      expect(find.textContaining('Picture · upright (2:3)'), findsOneWidget);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(PictureEditorPage),
        matchesGoldenFile('../goldens/picture-editor-new-1366.png'),
      );
      await t.tap(find.byKey(k('picture-editor-save')));
      await settle(t);
      final item = c.state.lyrics.items.last;
      expect(item.kind, 'picture');
      expect(item.title, 'Pastor Samuel');
      expect(item.picture!.fit, 'fit');
      expect(find.byType(PictureEditorPage), findsNothing);
    });
  });

  group('the editor', () {
    testWidgets('Fill, and the point that stays in view, on a phone', (
      t,
    ) async {
      final p = await withPictures(
        t,
        size: const Size(390, 844),
        desktop: false,
      );
      await editPicture(t, p.c, 'church');
      expect(find.byKey(k('picture-pad')), findsOneWidget);
      await t.ensureVisible(find.byKey(k('picture-pad')));
      await t.pump();
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(PictureEditorPage),
        matchesGoldenFile('../goldens/picture-editor-fill-phone.png'),
      );
      // The arrow keys move the point.
      final pad = find.byKey(k('picture-pad'));
      await t.tap(pad);
      await t.pump();
      final before = t.widget<TextField>(find.byKey(k('picture-name')));
      expect(before, isNotNull);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.pump();
      await t.tap(find.byKey(k('picture-centre')));
      await t.pump();
      // Fit again: the sides choice comes back.
      await t.ensureVisible(find.byKey(k('picture-fit')));
      await t.tap(find.text('Fit').last);
      await t.pump();
      expect(find.byKey(k('picture-sides')), findsOneWidget);
      expect(find.byKey(k('picture-pad')), findsNothing);
      await t.tap(find.byKey(k('picture-editor-save')));
      await settle(t);
      final saved = p.c.state.lyrics.byId('church')!.picture!;
      expect(saved.fit, 'fit');
      expect(saved.fx, .5);
    });

    testWidgets('a tap on the small picture moves the point', (t) async {
      final p = await withPictures(t);
      await editPicture(t, p.c, 'church');
      // Under Crop and rotate: brought into view first.
      await bring(t, find.byKey(k('picture-pad')), at: .3);
      final pad = t.getRect(find.byKey(k('picture-pad')));
      await t.tapAt(pad.topLeft + Offset(pad.width * .2, pad.height * .8));
      await t.pump();
      await t.tap(find.byKey(k('picture-editor-save')));
      await settle(t);
      final saved = p.c.state.lyrics.byId('church')!.picture!;
      expect(saved.fx, closeTo(.2, .02));
      expect(saved.fy, closeTo(.8, .02));
    });

    testWidgets('Fit with the soft copy at 1366, and large text on a phone', (
      t,
    ) async {
      final p = await withPictures(t);
      await editPicture(t, p.c, 'pastor');
      expect(find.byKey(k('picture-sides')), findsOneWidget);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(PictureEditorPage),
        matchesGoldenFile('../goldens/picture-editor-fit-1366.png'),
      );
    });

    testWidgets('large text on a phone', (t) async {
      final p = await withPictures(
        t,
        size: const Size(390, 844),
        desktop: false,
        textScale: 1.6,
      );
      await editPicture(t, p.c, 'pastor');
      await t.ensureVisible(find.byKey(k('picture-sides')));
      await t.pump();
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(PictureEditorPage),
        matchesGoldenFile('../goldens/picture-editor-phone-1.6.png'),
      );
    });

    testWidgets('a heavy file is said to be, and can be made lighter', (
      t,
    ) async {
      final c = await openLyrics(t, running: false);
      (c.port as FakePort).slidePicture = picked(
        plainPicture(900, 700, png: true, noise: true),
        'Big poster',
      );
      await t.tap(find.byKey(k('lyrics-add-picture')));
      await letWorkFinish(
        t,
        () => find.byKey(k('picture-heavy')).evaluate().isNotEmpty,
      );
      expect(find.byKey(k('picture-heavy')), findsOneWidget);
      expect(find.text('Big poster is a heavy file'), findsOneWidget);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(PictureEditorPage),
        matchesGoldenFile('../goldens/picture-editor-heavy-1366.png'),
      );
      await t.tap(find.byKey(k('picture-lighter')));
      // Made lighter in another isolate: the note goes when it is done.
      await letWorkFinish(
        t,
        () => find.byKey(k('picture-heavy')).evaluate().isEmpty,
      );
      expect(find.byKey(k('picture-heavy')), findsNothing);
      await t.tap(find.byKey(k('picture-editor-save')));
      await settle(t);
      final saved = c.state.lyrics.items.last.picture!;
      final bytes = await c.port.loadPictureFile(slidePictureFile(saved.id));
      expect(bytes!.length, lessThan(slidePictureHeavyBytes));
    });
  });

  group('the pane', () {
    for (final (size, name, desktop) in const [
      (Size(1366, 768), '1366', true),
      (Size(390, 844), 'phone', false),
    ]) {
      testWidgets('a picture on the screens, Shape on the screens open, at '
          '$name', (t) async {
        final p = await withPictures(t, size: size, desktop: desktop);
        p.c.lyrics.show('church', 0);
        await settle(t);
        await letPicturesDecode(t);
        expect(find.text('Church front · Picture'), findsOneWidget);
        if (!desktop) await t.ensureVisible(find.byKey(k('lyrics-shape-open')));
        await t.tap(find.byKey(k('lyrics-shape-open')));
        await settle(t);
        expect(find.byKey(k('lyrics-shape-pad')), findsOneWidget);
        await letPicturesDecode(t);
        // On a computer the pane scrolls the section into view by itself;
        // on a phone the page scrolls.
        if (!desktop) {
          await bring(t, find.byKey(k('lyrics-shape-body')), at: 0);
          // Clear of the page's top bar.
          await t.drag(
            find.byKey(k('lyrics-column-narrow')),
            const Offset(0, 160),
          );
          await t.pump();
        }
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/picture-pane-shape-$name.png'),
        );
        // Fit here changes the item, and so every screen, at once.
        if (!desktop) {
          await bring(t, find.byKey(k('lyrics-shape-fit')), at: .3);
        }
        await t.tap(
          find.descendant(
            of: find.byKey(k('lyrics-shape-fit')),
            matching: find.text('Fit'),
          ),
        );
        await settle(t);
        expect(p.c.state.lyrics.byId('church')!.picture!.fit, 'fit');
        expect(p.c.lyrics.slide, isNotNull);
      });
    }
  });

  group('the Standby picture', () {
    for (final (size, name, desktop) in const [
      (Size(1366, 768), '1366', true),
      (Size(390, 844), 'phone', false),
    ]) {
      testWidgets('chosen once, at $name', (t) async {
        final p = await withPictures(t, size: size, desktop: desktop);
        p.c.lyrics.setPaneSection('standby');
        await settle(t);
        await bring(t, find.byKey(k('lyrics-standby-picture')));
        await t.tap(find.byKey(k('lyrics-standby-picture')));
        await settle(t);
        expect(find.text('Choose a file…'), findsOneWidget);
        (p.c.port as FakePort).slidePicture = picked(
          posterPicture(),
          'Youth camp poster',
        );
        await t.tap(find.byKey(k('lyrics-standby-picture-choose')));
        await letPickingFinish(t);
        final look = p.c.lyrics.look;
        expect(look.standby, 'picture');
        expect(look.standbyPicture, isNotNull);
        expect(look.standbyPictureName, 'Youth camp poster');
        p.c.lyrics.showStandby();
        await settle(t);
        await letPicturesDecode(t);
        // The pane's own scroll is down at the section; what the screens
        // are sent says it.
        expect(p.c.lyrics.standbyKind, 'picture');
        expect(
          p.c.lyrics.standbyField(LyricTarget.second)!['pic']['id'],
          look.standbyPicture!.id,
        );
        await bring(t, find.byKey(k('lyrics-standby-choices')), at: .02);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/standby-picture-section-$name.png'),
        );
      });
    }
  });

  group('Picture with caption in the slide editor', () {
    for (final (size, name, desktop) in const [
      (Size(1366, 768), '1366', true),
      (Size(390, 844), 'phone', false),
    ]) {
      testWidgets('a picture chosen, at $name', (t) async {
        final p = await withPictures(t, size: size, desktop: desktop);
        final item = LyricItem(
          id: 'hall',
          kind: 'sermon',
          title: 'Our new hall',
          deck: [
            DeckSlide(
              layout: 'picture',
              heading: 'Opened in May',
              picture: p.church,
            ),
          ],
        );
        await p.c.lyrics.save(item);
        unawaited(
          openLyricEditor(
            t.element(find.byType(LyricsPanel)),
            p.c,
            item: p.c.state.lyrics.byId('hall'),
          ),
        );
        await settle(t);
        await letPicturesDecode(t);
        if (!desktop) {
          await t.scrollUntilVisible(
            find.byKey(k('slide-picture-file')),
            300,
            scrollable: find
                .descendant(
                  of: find.byKey(k('slide-editor-narrow')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await letPicturesDecode(t);
        }
        expect(find.text('Change picture…'), findsOneWidget);
        expect(find.byKey(k('slide-picture-stand-in')), findsNothing);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(SlideEditorPage),
          matchesGoldenFile('../goldens/slide-editor-picture-$name.png'),
        );
      });
    }

    testWidgets('Choose a picture… on a slide with none', (t) async {
      final c = await openLyrics(t, running: false);
      await c.lyrics.save(
        LyricItem(
          id: 'hall',
          kind: 'sermon',
          title: 'Our new hall',
          deck: const [DeckSlide(layout: 'picture', heading: 'Opened in May')],
        ),
      );
      unawaited(
        openLyricEditor(
          t.element(find.byType(LyricsPanel)),
          c,
          item: c.state.lyrics.byId('hall'),
        ),
      );
      await settle(t);
      expect(find.byKey(k('slide-picture-stand-in')), findsOneWidget);
      (c.port as FakePort).slidePicture = picked(churchPicture(), 'Hall');
      await t.tap(find.byKey(k('slide-picture-choose')));
      await letPickingFinish(t);
      expect(find.byKey(k('slide-picture-stand-in')), findsNothing);
      await t.tap(find.byKey(k('slide-editor-save')));
      await settle(t);
      expect(c.state.lyrics.byId('hall')!.deck.single.picture, isNotNull);
      expect(c.state.lyrics.usesPictures, isTrue);
    });
  });
}
