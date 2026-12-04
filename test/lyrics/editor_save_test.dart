import 'dart:async';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/lyric_editors.dart';
import 'package:church_service_timer/lyrics/picture_editor.dart';
import 'package:church_service_timer/lyrics/slide_editor.dart';
import 'package:church_service_timer/main.dart';
import 'package:church_service_timer/shared/finish_paint.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/pictures.dart';
import '../support/widget_setup.dart';
import 'lyrics_page_test.dart';
import 'picture_page_test.dart' show withPictures, editPicture;
import 'slide_editor_test.dart' show openEditor, youthCamp;

// The Save button in the top bar of the song, slide and picture editors and
// of the program, warning, church profile and appearance pages: grey until
// something changes, Ctrl+S, and the question when leaving with changes.
// See docs/LYRICS-DESIGN.md, "The Save button".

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

HomeState home(WidgetTester t) =>
    t.state<HomeState>(find.byType(Home, skipOffstage: false));

/// The program editor, opened as Programs opens it: [index] of the saved
/// programs, or null for a new one.
Future<AppController> openProgram(
  WidgetTester t, {
  int? index = 0,
  Size size = const Size(1366, 768),
  bool desktop = true,
  String finish = 'flat',
  Size? crop,
}) async {
  final c = await openLyrics(
    t,
    running: false,
    size: size,
    desktop: desktop,
    finish: finish,
    crop: crop,
  );
  unawaited(home(t).editTemplate(index: index));
  await settle(t);
  expect(find.byType(TemplateEditor), findsOneWidget);
  return c;
}

/// The warning at [index], opened from Settings › Warnings & alerts.
Future<AppController> openWarning(
  WidgetTester t, {
  int index = 0,
  Size size = const Size(1366, 768),
  bool desktop = true,
  String finish = 'flat',
  Size? crop,
}) async {
  final c = await openLyrics(
    t,
    running: false,
    size: size,
    desktop: desktop,
    finish: finish,
    crop: crop,
  );
  final h = home(t);
  unawaited(h.openSettingsDetail('Warnings & alerts', h.warningsSettings));
  await settle(t);
  final card = find.byKey(ValueKey('warning-rule-$index'));
  await t.ensureVisible(card);
  await settle(t);
  await t.tap(card);
  await settle(t);
  expect(find.byType(WarningEditor), findsOneWidget);
  return c;
}

Future<AppController> openProfile(
  WidgetTester t, {
  Size size = const Size(1366, 768),
  bool desktop = true,
  String finish = 'flat',
  Size? crop,
}) async {
  final c = await openLyrics(
    t,
    running: false,
    size: size,
    desktop: desktop,
    finish: finish,
    crop: crop,
  );
  unawaited(
    t
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => ChurchProfilePage(controller: c),
          ),
        ),
  );
  await settle(t);
  expect(find.byType(ChurchProfilePage), findsOneWidget);
  return c;
}

Future<AppController> openAppearance(
  WidgetTester t, {
  Size size = const Size(1366, 768),
  bool desktop = true,
  String finish = 'flat',
  Size? crop,
}) async {
  final c = await openLyrics(
    t,
    running: false,
    size: size,
    desktop: desktop,
    finish: finish,
    crop: crop,
  );
  unawaited(home(t).openAppearance());
  await settle(t);
  expect(find.byType(AppearancePage), findsOneWidget);
  return c;
}

/// Turns the warning on or off, whatever it was.
Future<void> tapEnabled(WidgetTester t) async {
  final toggle = find.byKey(const ValueKey('warning-enabled'));
  await t.ensureVisible(toggle);
  await t.pump();
  await t.tap(toggle);
  await t.pump();
}

/// Sets the density on the Appearance page, as its Layout choices do, with
/// no theme change: a theme switching under a computer-sized window trips a
/// semantics assertion in Flutter (it does at HEAD, with no change of ours).
Future<void> setDensity(WidgetTester t, String density) async {
  final dynamic page = t.state(find.byType(AppearancePage));
  page.show(page.appearance.copyWith(density: density), page.selected);
  await t.pump();
}

/// Chooses a theme on the Appearance page.
Future<void> chooseTheme(WidgetTester t, String id) async {
  final tile = find.byKey(ValueKey('theme-$id'));
  await t.ensureVisible(tile);
  await settle(t);
  await t.tap(tile);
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

  group('the program editor', () {
    final nameField = find.widgetWithText(TextField, 'Program name');
    const save = 'program-editor-save';

    testWidgets('grey when clean, bright when changed, grey again when put '
        'back', (t) async {
      final c = await openProgram(t);
      final name = c.state.templates.first.name;
      expect(canSave(t, save), isFalse);
      expect(find.text('Saved'), findsOneWidget);
      // A click in the box is not a change.
      await t.tap(nameField);
      await t.pump();
      expect(canSave(t, save), isFalse);
      await t.enterText(nameField, '${name}x');
      await t.pump();
      expect(canSave(t, save), isTrue);
      expect(find.text('Unsaved changes'), findsOneWidget);
      await t.enterText(nameField, name);
      await t.pump();
      expect(canSave(t, save), isFalse);
      // Taking a segment away is a change; there is no Save-less way back
      // from it but the leave question.
      await t.tap(find.byTooltip('Remove segment').first);
      await t.pump();
      expect(canSave(t, save), isTrue);
    });

    testWidgets('a new program is grey until anything is typed', (t) async {
      await openProgram(t, index: null);
      expect(find.text('New program'), findsOneWidget);
      expect(canSave(t, save), isFalse);
      expect(find.text('Not saved yet'), findsOneWidget);
      await t.enterText(nameField, 'Youth night');
      await t.pump();
      expect(canSave(t, save), isTrue);
    });

    testWidgets('Ctrl+S saves from the name box and closes', (t) async {
      final c = await openProgram(t);
      await ctrlS(t);
      expect(find.byType(TemplateEditor), findsOneWidget, reason: 'clean');
      await t.enterText(nameField, 'Renamed service');
      await t.pump();
      await ctrlS(t);
      expect(find.byType(TemplateEditor), findsNothing);
      expect(c.state.templates.first.name, 'Renamed service');
    });

    testWidgets('leaving asks: keep editing, discard (and the draft goes), '
        'save', (t) async {
      final c = await openProgram(t);
      final name = c.state.templates.first.name;
      await t.tap(find.byType(BackButton));
      await settle(t);
      expect(find.byKey(k('program-editor-leave')), findsNothing);
      expect(find.byType(TemplateEditor), findsNothing);

      unawaited(home(t).editTemplate(index: 0));
      await settle(t);
      await t.enterText(nameField, 'Half done');
      await t.pump();
      await t.tap(find.byType(BackButton));
      await settle(t);
      expect(find.byKey(k('program-editor-leave')), findsOneWidget);
      expect(find.text('Save the changes to this program?'), findsOneWidget);
      await t.tap(find.byKey(k('program-editor-leave-keep')));
      await settle(t);
      expect(find.byType(TemplateEditor), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await settle(t);
      await t.tap(find.byKey(k('program-editor-leave-discard')));
      await settle(t);
      expect(find.byType(TemplateEditor), findsNothing);
      expect(c.state.templates.first.name, name);
      expect(c.state.editDrafts, isEmpty, reason: 'the draft goes with it');

      unawaited(home(t).editTemplate(index: 0));
      await settle(t);
      await t.enterText(nameField, 'Saved by the question');
      await t.pump();
      await t.tap(find.byType(BackButton));
      await settle(t);
      await t.tap(find.byKey(k('program-editor-leave-save')));
      await settle(t);
      expect(find.byType(TemplateEditor), findsNothing);
      expect(c.state.templates.first.name, 'Saved by the question');
    });

    testWidgets('a name another program has stays in the editor with the '
        'problem', (t) async {
      final c = await openProgram(t);
      final other = c.state.templates[1].name;
      await t.enterText(nameField, other);
      await t.pump();
      await t.tap(find.byKey(k(save)));
      await settle(t);
      expect(find.byType(TemplateEditor), findsOneWidget);
      expect(
        find.text('A program with this name already exists.'),
        findsOneWidget,
      );
      expect(canSave(t, save), isTrue);
    });

    testWidgets('a save that fails stays in the editor with the problem', (
      t,
    ) async {
      final c = await openProgram(t);
      final name = c.state.templates.first.name;
      await t.enterText(nameField, 'Will not stick');
      await t.pump();
      (c.port as FakePort).fail = true;
      await t.tap(find.byKey(k(save)));
      await settle(t);
      expect(find.byType(TemplateEditor), findsOneWidget);
      expect(c.error, isNotNull);
      expect(find.text(c.error!), findsOneWidget);
      expect(c.state.templates.first.name, name);
      // Once the disk works, the same Save goes through.
      (c.port as FakePort).fail = false;
      await t.tap(find.byKey(k(save)));
      await settle(t);
      expect(find.byType(TemplateEditor), findsNothing);
      expect(c.state.templates.first.name, 'Will not stick');
    });

    testWidgets('on a phone it is the grey tick', (t) async {
      await openProgram(t, size: const Size(360, 780), desktop: false);
      expect(canSave(t, save), isFalse);
      expect(find.text('Save'), findsNothing);
      await t.enterText(nameField, 'Another');
      await t.pump();
      expect(canSave(t, save), isTrue);
      expect(find.bySemanticsLabel('Unsaved changes'), findsOneWidget);
    });
  });

  group('the warning editor', () {
    const save = 'warning-save';

    testWidgets('grey when clean, bright when changed, grey again when put '
        'back', (t) async {
      await openWarning(t);
      expect(canSave(t, save), isFalse);
      expect(find.text('Saved'), findsOneWidget);
      await tapEnabled(t);
      expect(canSave(t, save), isTrue);
      expect(find.text('Unsaved changes'), findsOneWidget);
      await tapEnabled(t);
      expect(canSave(t, save), isFalse);
    });

    testWidgets('Ctrl+S saves and closes, and does nothing while clean', (
      t,
    ) async {
      final c = await openWarning(t);
      await ctrlS(t);
      expect(find.byType(WarningEditor), findsOneWidget);
      await tapEnabled(t);
      await ctrlS(t);
      expect(find.byType(WarningEditor), findsNothing);
      expect(c.state.defaults.warnings.first.enabled, isFalse);
    });

    testWidgets('leaving asks: keep editing, discard, save', (t) async {
      final c = await openWarning(t);
      await t.tap(find.byType(BackButton));
      await settle(t);
      expect(find.byKey(k('warning-editor-leave')), findsNothing);
      expect(find.byType(WarningEditor), findsNothing);

      await t.tap(find.byKey(k('warning-rule-0')));
      await settle(t);
      await tapEnabled(t);
      await t.tap(find.byType(BackButton));
      await settle(t);
      expect(find.byKey(k('warning-editor-leave')), findsOneWidget);
      expect(find.text('Save the changes to this warning?'), findsOneWidget);
      await t.tap(find.byKey(k('warning-editor-leave-keep')));
      await settle(t);
      expect(find.byType(WarningEditor), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await settle(t);
      await t.tap(find.byKey(k('warning-editor-leave-discard')));
      await settle(t);
      expect(find.byType(WarningEditor), findsNothing);
      expect(c.state.defaults.warnings.first.enabled, isTrue);

      await t.tap(find.byKey(k('warning-rule-0')));
      await settle(t);
      await tapEnabled(t);
      await t.tap(find.byType(BackButton));
      await settle(t);
      await t.tap(find.byKey(k('warning-editor-leave-save')));
      await settle(t);
      expect(find.byType(WarningEditor), findsNothing);
      expect(c.state.defaults.warnings.first.enabled, isFalse);
    });

    testWidgets('a save that fails stays in the editor with the problem', (
      t,
    ) async {
      final c = await openWarning(t);
      await tapEnabled(t);
      (c.port as FakePort).fail = true;
      await t.tap(find.byKey(k(save)));
      await settle(t);
      // The settings page tells why in its own box; close it.
      for (final ok in ['OK', 'Close', 'Dismiss']) {
        final button = find.widgetWithText(TextButton, ok);
        if (button.evaluate().isNotEmpty) {
          await t.tap(button.last);
          await settle(t);
          break;
        }
      }
      expect(find.byType(WarningEditor), findsOneWidget);
      expect(find.byKey(k('warning-error')), findsOneWidget);
      expect(c.state.defaults.warnings.first.enabled, isTrue);
    });

    testWidgets('a new warning can be saved as it is, and says "Not saved '
        'yet" while it clashes', (t) async {
      final c = await openLyrics(t, running: false);
      final h = home(t);
      unawaited(h.openSettingsDetail('Warnings & alerts', h.warningsSettings));
      await settle(t);
      await t.tap(find.text('Add'));
      await settle(t);
      final used = c.state.defaults.warnings.any((w) => w.seconds == 60);
      expect(canSave(t, save), !used);
      expect(find.text('New warning'), findsOneWidget);
    });

    testWidgets('on a phone it is the grey tick', (t) async {
      await openWarning(t, size: const Size(360, 780), desktop: false);
      expect(canSave(t, save), isFalse);
      expect(find.text('Save'), findsNothing);
      await tapEnabled(t);
      expect(canSave(t, save), isTrue);
      expect(find.bySemanticsLabel('Unsaved changes'), findsOneWidget);
    });
  });

  group('the church profile', () {
    const save = 'save-church-profile';
    final nameField = find.byType(TextField).first;

    testWidgets('grey when clean, bright when changed, grey again when put '
        'back', (t) async {
      await openProfile(t);
      expect(canSave(t, save), isFalse);
      expect(find.text('Saved'), findsOneWidget);
      await t.tap(nameField);
      await t.pump();
      expect(canSave(t, save), isFalse);
      await t.enterText(nameField, 'Hope Chapel');
      await t.pump();
      expect(canSave(t, save), isTrue);
      expect(find.text('Unsaved changes'), findsOneWidget);
      await t.enterText(nameField, '');
      await t.pump();
      expect(canSave(t, save), isFalse);
    });

    testWidgets('Ctrl+S saves and closes', (t) async {
      final c = await openProfile(t);
      await ctrlS(t);
      expect(find.byType(ChurchProfilePage), findsOneWidget);
      await t.enterText(nameField, 'Hope Chapel');
      await t.pump();
      await ctrlS(t);
      expect(find.byType(ChurchProfilePage), findsNothing);
      expect(c.state.churchName, 'Hope Chapel');
    });

    testWidgets('leaving asks: keep editing, discard, save', (t) async {
      final c = await openProfile(t);
      await t.enterText(nameField, 'Hope Chapel');
      await t.pump();
      await t.tap(find.byType(BackButton));
      await settle(t);
      expect(find.byKey(k('church-profile-leave')), findsOneWidget);
      expect(
        find.text('Save the changes to this church profile?'),
        findsOneWidget,
      );
      await t.tap(find.byKey(k('church-profile-leave-keep')));
      await settle(t);
      expect(find.byType(ChurchProfilePage), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await settle(t);
      await t.tap(find.byKey(k('church-profile-leave-discard')));
      await settle(t);
      expect(find.byType(ChurchProfilePage), findsNothing);
      expect(c.state.churchName, '');
      Navigator.of(t.element(find.byType(Home))).push(
        MaterialPageRoute<void>(
          builder: (_) => ChurchProfilePage(controller: c),
        ),
      );
      await settle(t);
      await t.enterText(nameField, 'Hope Chapel');
      await t.pump();
      await t.tap(find.byType(BackButton));
      await settle(t);
      await t.tap(find.byKey(k('church-profile-leave-save')));
      await settle(t);
      expect(find.byType(ChurchProfilePage), findsNothing);
      expect(c.state.churchName, 'Hope Chapel');
    });

    testWidgets('a save that fails stays in the editor with the problem', (
      t,
    ) async {
      final c = await openProfile(t);
      await t.enterText(nameField, 'Hope Chapel');
      await t.pump();
      (c.port as FakePort).fail = true;
      await t.tap(find.byKey(k(save)));
      await settle(t);
      expect(find.byType(ChurchProfilePage), findsOneWidget);
      expect(find.byKey(k('profile-save-error')), findsOneWidget);
      expect(c.state.churchName, '');
      expect(canSave(t, save), isTrue);
    });

    testWidgets('on a phone it is the grey tick', (t) async {
      await openProfile(t, size: const Size(360, 780), desktop: false);
      expect(canSave(t, save), isFalse);
      expect(find.text('Save church profile'), findsNothing);
      await t.enterText(nameField, 'Hope Chapel');
      await t.pump();
      expect(canSave(t, save), isTrue);
    });
  });

  group('the appearance page', () {
    const save = 'appearance-save';

    testWidgets('grey when clean, bright when changed, grey again when put '
        'back', (t) async {
      final c = await openAppearance(t);
      final density = c.state.appearance.density;
      expect(canSave(t, save), isFalse);
      expect(find.text('Saved'), findsOneWidget);
      await setDensity(t, 'comfortable');
      expect(canSave(t, save), isTrue);
      expect(find.text('Unsaved changes'), findsOneWidget);
      await setDensity(t, density);
      expect(canSave(t, save), isFalse);
    });

    testWidgets('a theme chosen and chosen back is no change', (t) async {
      final c = await openAppearance(
        t,
        size: const Size(360, 780),
        desktop: false,
      );
      final theme = c.state.themeId;
      await chooseTheme(t, 'paper_ink');
      expect(canSave(t, save), isTrue);
      await chooseTheme(t, theme);
      expect(canSave(t, save), isFalse);
    });

    testWidgets('Ctrl+S saves and closes', (t) async {
      final c = await openAppearance(t);
      await ctrlS(t);
      expect(find.byType(AppearancePage), findsOneWidget);
      await setDensity(t, 'comfortable');
      await ctrlS(t);
      expect(find.byType(AppearancePage), findsNothing);
      expect(c.state.appearance.density, 'comfortable');
    });

    testWidgets('leaving asks: keep editing, discard (the preview goes), '
        'save', (t) async {
      final c = await openAppearance(t);
      final before = c.state.appearance;
      await setDensity(t, 'comfortable');
      await t.tap(find.byType(BackButton));
      await settle(t);
      expect(find.byKey(k('appearance-leave')), findsOneWidget);
      expect(find.text('Save the changes to the appearance?'), findsOneWidget);
      await t.tap(find.byKey(k('appearance-leave-keep')));
      await settle(t);
      expect(find.byType(AppearancePage), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await settle(t);
      await t.tap(find.byKey(k('appearance-leave-discard')));
      await settle(t);
      expect(find.byType(AppearancePage), findsNothing);
      expect(c.state.appearance, before);
      expect(c.appearanceSelection.value, before);

      unawaited(home(t).openAppearance());
      await settle(t);
      await setDensity(t, 'comfortable');
      await t.tap(find.byType(BackButton));
      await settle(t);
      await t.tap(find.byKey(k('appearance-leave-save')));
      await settle(t);
      expect(find.byType(AppearancePage), findsNothing);
      expect(c.state.appearance.density, 'comfortable');
    });

    testWidgets('a save that fails stays in the editor with the problem', (
      t,
    ) async {
      final c = await openAppearance(t);
      final before = c.state.appearance;
      await setDensity(t, 'comfortable');
      (c.port as FakePort).fail = true;
      await t.tap(find.byKey(k(save)));
      await settle(t);
      expect(find.byType(AppearancePage), findsOneWidget);
      expect(find.byKey(k('appearance-error')), findsOneWidget);
      expect(c.state.appearance, before);
      expect(canSave(t, save), isTrue);
    });

    testWidgets('on a phone it is the grey tick', (t) async {
      await openAppearance(t, size: const Size(360, 780), desktop: false);
      expect(canSave(t, save), isFalse);
      await chooseTheme(t, 'paper_ink');
      expect(canSave(t, save), isTrue);
    });
  });

  group('the top bar', () {
    // Every full-page editor with a Save button: how to open it in a
    // finish, and one change that makes it bright.
    Future<void> song(WidgetTester t, String finish, Size size) async {
      final c = await openLyrics(
        t,
        finish: finish,
        running: false,
        size: size,
        desktop: size.width > 600,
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

    Future<void> slide(WidgetTester t, String finish, Size size) async {
      final c = await openLyrics(
        t,
        finish: finish,
        running: false,
        size: size,
        desktop: size.width > 600,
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
    }

    final editors =
        <
          (
            String,
            Future<void> Function(WidgetTester, String, Size),
            Future<void> Function(WidgetTester),
          )
        >[
          (
            'lyrics-editor-save',
            song,
            (t) => t.enterText(find.byKey(k('lyrics-editor-by')), 'R. Heber'),
          ),
          (
            'slide-editor-save',
            slide,
            (t) => t.enterText(find.byKey(k('slide-editor-item-title')), 'C'),
          ),
          (
            'program-editor-save',
            (t, f, size) async => openProgram(
              t,
              finish: f,
              size: size,
              desktop: size.width > 600,
            ),
            (t) => t.enterText(find.byType(TextField).first, 'Renamed'),
          ),
          (
            'warning-save',
            (t, f, size) async => openWarning(
              t,
              finish: f,
              size: size,
              desktop: size.width > 600,
            ),
            tapEnabled,
          ),
          (
            'save-church-profile',
            (t, f, size) async => openProfile(
              t,
              finish: f,
              size: size,
              desktop: size.width > 600,
            ),
            (t) => t.enterText(find.byType(TextField).first, 'Hope Chapel'),
          ),
          (
            'appearance-save',
            (t, f, size) async => openAppearance(
              t,
              finish: f,
              size: size,
              desktop: size.width > 600,
            ),
            (t) => setDensity(t, 'comfortable'),
          ),
        ];

    testWidgets('Save is 36 high, level with the bar, 16 from its edge, and '
        'every editor starts its title at the same place', (t) async {
      final titleLeft = <String, double>{};
      for (final finish in ['flat', 'cashmere', 'glass', 'plastic', 'walnut']) {
        for (final (key, open, change) in editors) {
          await open(t, finish, const Size(1366, 768));
          final bar = t.getRect(find.byType(AppBar));
          await change(t);
          await t.pump();
          final save = t.getRect(find.byKey(k(key)));
          final why = '$finish $key';
          expect(save.height, moreOrLessEquals(36, epsilon: .5), reason: why);
          expect(
            save.center.dy,
            moreOrLessEquals(bar.center.dy, epsilon: 1),
            reason: why,
          );
          expect(bar.right - save.right, moreOrLessEquals(16), reason: why);
          final back = t.getRect(find.byType(BackButton));
          expect(
            save.center.dy,
            moreOrLessEquals(back.center.dy, epsilon: 1),
            reason: why,
          );
          // The dot and "Unsaved changes" stand 12 left of the button.
          final note = t.getRect(find.text('Unsaved changes'));
          expect(save.left - note.right, moreOrLessEquals(12), reason: why);
          if (finish == 'flat') {
            final title = find.descendant(
              of: find.byType(AppBar),
              matching: find.byType(Text),
            );
            titleLeft[key] = t.getRect(title.first).left;
          }
          Navigator.of(t.element(find.byType(AppBar))).pop();
          await settle(t);
          await t.pumpWidget(const SizedBox());
        }
      }
      expect(titleLeft.values.toSet(), hasLength(1), reason: '$titleLeft');
    });

    testWidgets('on a phone the tick is level with the bar, 16 from its '
        'edge, and every title starts at the same place', (t) async {
      final titleLeft = <String, double>{};
      for (final (key, open, change) in editors) {
        await open(t, 'flat', const Size(360, 780));
        await change(t);
        await t.pump();
        final bar = t.getRect(find.byType(AppBar));
        final save = t.getRect(find.byKey(k(key)));
        expect(
          save.center.dy,
          moreOrLessEquals(bar.center.dy, epsilon: 1),
          reason: key,
        );
        expect(bar.right - save.right, moreOrLessEquals(16), reason: key);
        final title = find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(Text),
        );
        titleLeft[key] = t.getRect(title.first).left;
        await t.pumpWidget(const SizedBox());
      }
      expect(titleLeft.values.toSet(), hasLength(1), reason: '$titleLeft');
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

    // The pages outside Slides: the same bar, clean and with something
    // unsaved.
    for (final (size, name, desktop) in const [
      (Size(1366, 768), '1366', true),
      (Size(390, 844), 'phone', false),
    ]) {
      Future<void> shots(
        WidgetTester t,
        String editor,
        Future<void> Function() change,
      ) async {
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/editor-save-$editor-clean-$name.png'),
        );
        await change();
        // Long enough for a box's label to finish moving up.
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/editor-save-$editor-unsaved-$name.png'),
        );
      }

      testWidgets('the program editor, $name', (t) async {
        await openProgram(t, size: size, desktop: desktop);
        await shots(
          t,
          'program',
          () => t.enterText(
            find.widgetWithText(TextField, 'Program name'),
            'Sunday Service 2',
          ),
        );
      });

      testWidgets('the warning editor, $name', (t) async {
        await openWarning(t, size: size, desktop: desktop);
        await shots(t, 'warning', () => tapEnabled(t));
      });

      testWidgets('church profile, $name', (t) async {
        await openProfile(t, size: size, desktop: desktop);
        await shots(
          t,
          'profile',
          () => t.enterText(find.byType(TextField).first, 'Hope Chapel'),
        );
      });

      testWidgets('the appearance page, $name', (t) async {
        await openAppearance(t, size: size, desktop: desktop);
        await shots(t, 'appearance', () => setDensity(t, 'comfortable'));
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
