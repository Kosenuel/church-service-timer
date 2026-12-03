import 'dart:async';

import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/lyric_editors.dart';
import 'package:church_service_timer/lyrics/lyrics_page.dart';
import 'package:church_service_timer/lyrics/picture_editor.dart';
import 'package:church_service_timer/lyrics/slide_editor.dart';
import 'package:church_service_timer/shared/finish_paint.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/pictures.dart';
import '../support/widget_setup.dart';
import 'lyrics_page_test.dart';
import 'picture_page_test.dart' show withPictures, editPicture;
import 'slide_editor_test.dart' show openEditor, youthCamp;

// The Save button in the top bar of the song, slide and picture editors:
// grey until something changes, Ctrl+S, and the question when leaving with
// changes. See docs/LYRICS-DESIGN.md, "The Save button".

ValueKey<String> k(String key) => ValueKey(key);

/// Whether the Save button of [key] can be pressed.
bool canSave(WidgetTester t, String key) {
  final button = find.byKey(k(key));
  final widget = t.widget(button);
  return switch (widget) {
    FilledButton(:final onPressed) => onPressed != null,
    OutlinedButton(:final onPressed) => onPressed != null,
    IconButton(:final onPressed) => onPressed != null,
    _ => throw StateError('$key is a ${widget.runtimeType}'),
  };
}

Future<void> ctrlS(WidgetTester t) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyEvent(LogicalKeyboardKey.keyS);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await settle(t);
}

Future<void> openSong(WidgetTester t, {Size? size, bool desktop = true}) async {
  final c = await openLyrics(
    t,
    running: false,
    size: size ?? const Size(1366, 768),
    desktop: desktop,
  );
  unawaited(
    openLyricEditor(
      t.element(find.byType(LyricsPanel)),
      c,
      item: c.state.lyrics.byId('holy'),
    ),
  );
  await settle(t);
}

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BibleLibrary.load();
  });
  setUpAll(FinishTextures.instance.loadAll);
  tearDown(forgetTestPictures);

  group('the song editor', () {
    testWidgets('Save is grey while nothing has changed, then bright', (
      t,
    ) async {
      await openSong(t);
      expect(canSave(t, 'lyrics-editor-save'), isFalse);
      expect(find.text('Saved'), findsOneWidget);
      expect(find.text('Unsaved changes'), findsNothing);
      await t.enterText(
        find.byKey(k('lyrics-editor-title')),
        'Holy, Holy, Holy!',
      );
      await t.pump();
      expect(canSave(t, 'lyrics-editor-save'), isTrue);
      expect(find.text('Unsaved changes'), findsOneWidget);
      // Typing it back is no change.
      await t.enterText(
        find.byKey(k('lyrics-editor-title')),
        'Holy, Holy, Holy',
      );
      await t.pump();
      expect(canSave(t, 'lyrics-editor-save'), isFalse);
    });

    testWidgets('a click in a box is not a change', (t) async {
      await openSong(t);
      await t.tap(find.byKey(k('lyrics-editor-title')));
      await t.pump();
      expect(canSave(t, 'lyrics-editor-save'), isFalse);
    });

    testWidgets('a new song can be saved once it has its words', (t) async {
      final c = await openLyrics(t, running: false);
      await t.tap(find.byKey(k('lyrics-add-song')));
      await settle(t);
      expect(canSave(t, 'lyrics-editor-save'), isFalse);
      expect(find.text('Not saved yet'), findsOneWidget);
      await t.enterText(find.byKey(k('lyrics-editor-title')), 'Be Thou');
      await t.pump();
      // Typed in, if not yet whole: Save shows what is missing.
      expect(canSave(t, 'lyrics-editor-save'), isTrue);
      await t.enterText(
        find.byKey(k('lyrics-editor-words')),
        'Be Thou my vision,\nO Lord of my heart',
      );
      await t.pump();
      expect(find.text('Unsaved changes'), findsOneWidget);
      await t.tap(find.byKey(k('lyrics-editor-save')));
      await settle(t);
      expect(c.state.lyrics.items.any((i) => i.title == 'Be Thou'), isTrue);
    });

    testWidgets('Ctrl+S saves, and does nothing while clean', (t) async {
      final c = await openLyrics(t, running: false);
      unawaited(
        openLyricEditor(
          t.element(find.byType(LyricsPanel)),
          c,
          item: c.state.lyrics.byId('holy'),
        ),
      );
      await settle(t);
      await ctrlS(t);
      expect(find.byType(LyricEditorPage), findsOneWidget);
      await t.enterText(find.byKey(k('lyrics-editor-by')), 'R. Heber');
      await t.pump();
      await ctrlS(t);
      expect(find.byType(LyricEditorPage), findsNothing);
      expect(c.state.lyrics.byId('holy')!.by, 'R. Heber');
    });

    testWidgets('leaving with changes asks: keep editing, discard, save', (
      t,
    ) async {
      await openSong(t);
      await t.tap(find.byType(BackButton));
      await settle(t);
      expect(find.byKey(k('lyrics-editor-leave')), findsNothing);
      expect(find.byType(LyricEditorPage), findsNothing);

      await openSong(t);
      await t.enterText(find.byKey(k('lyrics-editor-by')), 'R. Heber');
      await t.pump();
      await t.tap(find.byType(BackButton));
      await settle(t);
      expect(find.byKey(k('lyrics-editor-leave')), findsOneWidget);
      await t.tap(find.byKey(k('lyrics-editor-leave-keep')));
      await settle(t);
      expect(find.byType(LyricEditorPage), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await settle(t);
      await t.tap(find.byKey(k('lyrics-editor-leave-discard')));
      await settle(t);
      expect(find.byType(LyricEditorPage), findsNothing);
    });

    testWidgets('Save in the question saves and leaves', (t) async {
      final c = await openLyrics(t, running: false);
      unawaited(
        openLyricEditor(
          t.element(find.byType(LyricsPanel)),
          c,
          item: c.state.lyrics.byId('holy'),
        ),
      );
      await settle(t);
      await t.enterText(find.byKey(k('lyrics-editor-by')), 'R. Heber');
      await t.pump();
      await t.tap(find.byType(BackButton));
      await settle(t);
      await t.tap(find.byKey(k('lyrics-editor-leave-save')));
      await settle(t);
      expect(find.byType(LyricEditorPage), findsNothing);
      expect(c.state.lyrics.byId('holy')!.by, 'R. Heber');
    });

    testWidgets('on a phone Save is the grey tick until something changes', (
      t,
    ) async {
      await openSong(t, size: const Size(360, 780), desktop: false);
      expect(find.byType(IconButton), findsWidgets);
      expect(canSave(t, 'lyrics-editor-save'), isFalse);
      expect(find.text('Save'), findsNothing);
      await t.enterText(find.byKey(k('lyrics-editor-by')), 'R. Heber');
      await t.pump();
      expect(canSave(t, 'lyrics-editor-save'), isTrue);
      expect(find.bySemanticsLabel('Unsaved changes'), findsOneWidget);
    });
  });

  group('the slide editor', () {
    testWidgets('grey when clean, bright when changed, Ctrl+S, leaving asks', (
      t,
    ) async {
      final c = await openEditor(t, youthCamp, kind: 'announcement');
      expect(canSave(t, 'slide-editor-save'), isFalse);
      // A click in the title is not a change.
      await t.tap(find.byKey(k('slide-editor-item-title')));
      await t.pump();
      expect(canSave(t, 'slide-editor-save'), isFalse);
      await t.enterText(find.byKey(k('slide-editor-item-title')), 'Camp');
      await t.pump();
      expect(canSave(t, 'slide-editor-save'), isTrue);
      expect(find.text('Unsaved changes'), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await settle(t);
      expect(find.byKey(k('slide-editor-leave')), findsOneWidget);
      await t.tap(find.byKey(k('slide-editor-leave-keep')));
      await settle(t);
      expect(find.byType(SlideEditorPage), findsOneWidget);
      await ctrlS(t);
      expect(find.byType(SlideEditorPage), findsNothing);
      expect(c.state.lyrics.byId('camp')!.title, 'Camp');
    });

    testWidgets('Ctrl+S saves from the title box too, and Undo to the start '
        'makes it grey again', (t) async {
      final c = await openEditor(t, youthCamp, kind: 'announcement');
      await t.tap(find.byKey(k('slide-copy')));
      await settle(t);
      expect(canSave(t, 'slide-editor-save'), isTrue);
      await t.tap(find.byKey(k('slide-editor-undo')));
      await settle(t);
      expect(canSave(t, 'slide-editor-save'), isFalse);
      await t.tap(find.byKey(k('slide-copy')));
      await settle(t);
      await t.tap(find.byKey(k('slide-editor-item-title')));
      await ctrlS(t);
      expect(find.byType(SlideEditorPage), findsNothing);
      expect(c.state.lyrics.byId('camp')!.deck, hasLength(4));
    });

    testWidgets('a new sermon is grey until it has a title', (t) async {
      await openEditor(t, null, kind: 'sermon');
      expect(canSave(t, 'slide-editor-save'), isFalse);
      expect(find.text('Not saved yet'), findsOneWidget);
      await t.enterText(find.byKey(k('slide-editor-item-title')), 'Grace');
      await t.pump();
      expect(canSave(t, 'slide-editor-save'), isTrue);
    });

    testWidgets('Save in the question saves, Discard leaves as it was', (
      t,
    ) async {
      final c = await openEditor(t, youthCamp, kind: 'announcement');
      await t.enterText(find.byKey(k('slide-editor-item-title')), 'Camp');
      await t.pump();
      await t.tap(find.byType(BackButton));
      await settle(t);
      await t.tap(find.byKey(k('slide-editor-leave-save')));
      await settle(t);
      expect(find.byType(SlideEditorPage), findsNothing);
      expect(c.state.lyrics.byId('camp')!.title, 'Camp');
    });

    testWidgets('on a phone it is the grey tick', (t) async {
      await openEditor(
        t,
        youthCamp,
        kind: 'announcement',
        size: const Size(360, 780),
        desktop: false,
      );
      expect(canSave(t, 'slide-editor-save'), isFalse);
      await t.enterText(find.byKey(k('slide-editor-item-title')), 'Camp');
      await t.pump();
      expect(canSave(t, 'slide-editor-save'), isTrue);
    });
  });

  group('the picture editor', () {
    testWidgets('grey when clean, bright when renamed, Ctrl+S, leaving asks', (
      t,
    ) async {
      final p = await withPictures(t, running: false);
      await editPicture(t, p.c, 'church');
      expect(canSave(t, 'picture-editor-save'), isFalse);
      await t.enterText(find.byKey(k('picture-name')), 'Church');
      await t.pump();
      expect(canSave(t, 'picture-editor-save'), isTrue);
      await t.tap(find.byType(BackButton));
      await settle(t);
      expect(find.byKey(k('picture-editor-leave')), findsOneWidget);
      await t.tap(find.byKey(k('picture-editor-leave-keep')));
      await settle(t);
      expect(find.byType(PictureEditorPage), findsOneWidget);
      await ctrlS(t);
      expect(find.byType(PictureEditorPage), findsNothing);
      expect(p.c.state.lyrics.byId('church')!.title, 'Church');
    });

    testWidgets('changing the shape counts, and putting it back does not', (
      t,
    ) async {
      final p = await withPictures(t, running: false);
      await editPicture(t, p.c, 'pastor');
      await t.tap(find.text('Fill').last);
      await t.pump();
      expect(canSave(t, 'picture-editor-save'), isTrue);
      await t.tap(find.text('Fit').last);
      await t.pump();
      expect(canSave(t, 'picture-editor-save'), isFalse);
    });

    testWidgets('Discard leaves it as it was', (t) async {
      final p = await withPictures(t, running: false);
      await editPicture(t, p.c, 'church');
      await t.enterText(find.byKey(k('picture-name')), 'Church');
      await t.pump();
      await t.tap(find.byType(BackButton));
      await settle(t);
      await t.tap(find.byKey(k('picture-editor-leave-discard')));
      await settle(t);
      expect(find.byType(PictureEditorPage), findsNothing);
      expect(p.c.state.lyrics.byId('church')!.title, 'Church front');
    });

    testWidgets('on a phone it is the grey tick', (t) async {
      final p = await withPictures(
        t,
        size: const Size(390, 844),
        desktop: false,
        running: false,
      );
      await editPicture(t, p.c, 'church');
      expect(canSave(t, 'picture-editor-save'), isFalse);
      await t.enterText(find.byKey(k('picture-name')), 'Church');
      await t.pump();
      expect(canSave(t, 'picture-editor-save'), isTrue);
    });
  });

  group('the top bar', () {
    testWidgets('Save is 36 high, level with the bar, and the three editors '
        'start their titles at the same place', (t) async {
      final titleLeft = <double>[];
      for (final finish in ['flat', 'cashmere', 'glass', 'plastic', 'walnut']) {
        final c = await openLyrics(t, finish: finish, running: false);
        await c.lyrics.save(youthCamp);
        for (final (key, item) in [
          ('lyrics-editor-save', 'holy'),
          ('slide-editor-save', 'camp'),
        ]) {
          unawaited(
            openLyricEditor(
              t.element(find.byType(LyricsPanel)),
              c,
              item: c.state.lyrics.byId(item),
            ),
          );
          await settle(t);
          final bar = t.getRect(find.byType(AppBar));
          if (key == 'lyrics-editor-save') {
            await t.enterText(find.byKey(k('lyrics-editor-by')), 'R. Heber');
          } else {
            await t.enterText(find.byKey(k('slide-editor-item-title')), 'C');
          }
          await t.pump();
          final save = t.getRect(find.byKey(k(key)));
          final why = '$finish $key';
          expect(save.height, moreOrLessEquals(36, epsilon: .5), reason: why);
          expect(save.center.dy, moreOrLessEquals(bar.center.dy, epsilon: 1));
          expect(bar.right - save.right, moreOrLessEquals(16), reason: why);
          final back = t.getRect(find.byType(BackButton));
          expect(save.center.dy, moreOrLessEquals(back.center.dy, epsilon: 1));
          if (finish == 'flat') {
            final title = find.descendant(
              of: find.byType(AppBar),
              matching: find.byType(Text),
            );
            titleLeft.add(t.getRect(title.first).left);
          }
          Navigator.of(t.element(find.byType(AppBar))).pop();
          await settle(t);
        }
        await t.pumpWidget(const SizedBox());
      }
      expect(titleLeft.toSet(), hasLength(1), reason: '$titleLeft');
    });
  });

  group('goldens', () {
    // The top bar clean and with something unsaved, at 1366 and on a phone.
    for (final (size, name, desktop) in const [
      (Size(1366, 768), '1366', true),
      (Size(390, 844), 'phone', false),
    ]) {
      testWidgets('the song editor, $name', (t) async {
        await openSong(t, size: size, desktop: desktop);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/editor-save-song-clean-$name.png'),
        );
        await t.enterText(find.byKey(k('lyrics-editor-by')), 'R. Heber');
        await t.pump();
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/editor-save-song-unsaved-$name.png'),
        );
      });

      testWidgets('the slide editor, $name', (t) async {
        await openEditor(
          t,
          youthCamp,
          kind: 'announcement',
          size: size,
          desktop: desktop,
        );
        await t.enterText(find.byKey(k('slide-editor-item-title')), 'Camp');
        await t.pump();
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/editor-save-slide-unsaved-$name.png'),
        );
      });

      testWidgets('the picture editor, $name', (t) async {
        final p = await withPictures(
          t,
          size: size,
          desktop: desktop,
          running: false,
        );
        await editPicture(t, p.c, 'church');
        await t.enterText(find.byKey(k('picture-name')), 'Church');
        await t.pump();
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/editor-save-picture-unsaved-$name.png'),
        );
      });
    }

    testWidgets('a long title and large text keep the bar whole', (t) async {
      final long = youthCamp.copyWith(
        title: 'Youth camp 2027 at Kingdom Camp in Entebbe: sign up now',
      );
      await openEditor(
        t,
        long,
        kind: 'announcement',
        size: const Size(390, 844),
        desktop: false,
        textScale: 1.6,
      );
      await t.enterText(find.byKey(k('slide-editor-item-title')), 'Camp 2027');
      await t.pump();
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/editor-save-slide-phone-1.6.png'),
      );
    });

    // Every finish paints its own buttons: the bar must look right on each.
    for (final finish in ['flat', 'cashmere', 'glass', 'plastic', 'walnut']) {
      testWidgets('the slide editor bar in $finish', (t) async {
        final c = await openLyrics(
          t,
          finish: finish,
          running: false,
          crop: const Size(1366, 150),
        );
        await c.lyrics.save(youthCamp);
        unawaited(
          openLyricEditor(
            t.element(find.byType(LyricsPanel)),
            c,
            item: c.state.lyrics.byId('camp'),
          ),
        );
        await settle(t);
        await expectLater(
          find.byKey(k('crop')),
          matchesGoldenFile('../goldens/finish/editor-save-$finish-clean.png'),
        );
        await t.enterText(find.byKey(k('slide-editor-item-title')), 'Camp');
        await t.pump();
        expect(t.takeException(), isNull);
        await expectLater(
          find.byKey(k('crop')),
          matchesGoldenFile('../goldens/finish/editor-save-$finish.png'),
        );
      });
    }
  });
}
