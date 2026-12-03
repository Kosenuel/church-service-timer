import 'dart:async';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/lyrics_page.dart';
import 'package:church_service_timer/lyrics/slide_editor.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:church_service_timer/shared/finish_paint.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget_setup.dart';
import 'deck_stage_test.dart' as stage;
import 'lyrics_page_test.dart';

// The slide editor, for sermons and announcements. See
// docs/LYRICS-DESIGN.md, "Sermons and the slide editor".

/// The sermon of the approved mockup, with its Bible passage slides looked
/// up. Made once, outside any test's fake clock (see [main]).
Future<LyricItem> shepherd() async => _shepherd ??= await _makeShepherd();
LyricItem? _shepherd;

Future<LyricItem> _makeShepherd() async {
  final bible = await BibleLibrary.load();
  LyricItem passage(String ref) {
    final r = bible.read(ref);
    return LyricItem(
      id: 'p',
      kind: 'scripture',
      title: r.reference,
      version: r.version,
      verses: r.verses,
    );
  }

  final s = stage.sermon();
  return s.copyWith(
    deck: [
      s.deck[0],
      s.deck[1],
      DeckSlide.verse(passage('John 10:11')),
      s.deck[2],
      s.deck[3],
      const DeckSlide(
        layout: 'bullets',
        heading: '3. He leads us home',
        points: [
          'Beside still waters',
          'Through the darkest valley',
          'To a table prepared for us',
        ],
        reveal: true,
        look: DeckLook(across: 'left'),
      ),
      DeckSlide.verse(passage('Psalm 23:1-3')),
      s.deck[4],
    ],
  );
}

final youthCamp = LyricItem(
  id: 'camp',
  kind: 'announcement',
  title: 'Youth camp',
  tags: const ['youth', 'camp'],
  from: '2026-12-01',
  until: '2026-12-28',
  auto: true,
  loop: true,
  deckLook: const DeckLook(background: 'midnight'),
  deck: const [
    DeckSlide(
      layout: 'details',
      heading: 'Youth camp 2027',
      date: 'Friday 8 to Sunday 10 January',
      time: 'The bus leaves at 8 am',
      place: 'Kingdom Camp, Entebbe',
    ),
    DeckSlide(
      layout: 'bullets',
      heading: 'What to bring',
      points: [
        'Bible and notebook',
        'Sleeping bag and pillow',
        'A warm jacket for the evenings',
        'Water bottle',
        'The form, signed by a parent',
      ],
    ),
    DeckSlide(
      layout: 'text',
      heading: 'Sign up',
      text:
          'Sign up at the desk in the foyer after the service, by Sunday 28 December. The cost is 150,000 shillings. Help is there for any family who needs it, so please ask.',
    ),
  ],
);

/// Opens the editor for [item] over the Slides page.
Future<AppController> openEditor(
  WidgetTester t,
  LyricItem? item, {
  String kind = 'sermon',
  Size size = const Size(1366, 768),
  bool desktop = true,
  double textScale = 1,
}) async {
  final c = await openLyrics(
    t,
    size: size,
    desktop: desktop,
    running: false,
    textScale: textScale,
  );
  if (item != null) await c.lyrics.save(item);
  unawaited(
    openLyricEditor(
      t.element(find.byType(LyricsPanel)),
      c,
      item: item == null ? null : c.state.lyrics.byId(item.id),
      kind: kind,
    ),
  );
  await settle(t);
  return c;
}

/// Brings [f] into view in the editor's column that holds it (or the
/// phone's one scroll), building it first if it is not built yet.
Future<void> reveal(WidgetTester t, Finder f) async {
  for (var i = 0; i < 30 && f.evaluate().isEmpty; i++) {
    final scroll = t.state<ScrollableState>(
      find
          .descendant(
            of: find.byKey(const ValueKey('slide-editor-narrow')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    scroll.position.jumpTo(
      (scroll.position.pixels + 300).clamp(0, scroll.position.maxScrollExtent),
    );
    await t.pump();
  }
  final element = t.element(f);
  await Scrollable.of(
    element,
  ).position.ensureVisible(element.renderObject!, alignment: .5);
  await t.pump();
}

/// Chooses slide [i] in the strip with the keys: a click on the first,
/// then Down.
Future<void> chooseSlide(WidgetTester t, int i) async {
  await t.tap(find.byKey(const ValueKey('slide-thumb-tap-0')));
  await settle(t);
  for (var n = 0; n < i; n++) {
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
  }
  await settle(t);
}

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BibleLibrary.load();
    await shepherd();
  });
  setUpAll(FinishTextures.instance.loadAll);

  testWidgets('the editor of a sermon at 1366 x 768', (t) async {
    await openEditor(t, (await t.runAsync(shepherd))!);
    expect(find.byType(SlideEditorPage), findsOneWidget);
    expect(
      t.widget<Text>(find.byKey(const ValueKey('slide-strip-label'))).data,
      'SLIDES · 8 (+2 continued)',
    );
    expect(t.takeException(), isNull);
    await expectLater(
      find.byType(SlideEditorPage),
      matchesGoldenFile('../goldens/slide-editor-sermon-1366.png'),
    );
  });

  testWidgets('a continued slide shows in the strip and the form', (t) async {
    await openEditor(t, (await t.runAsync(shepherd))!);
    await chooseSlide(t, 3);
    expect(find.byKey(const ValueKey('slide-continued-note')), findsOneWidget);
    expect(find.text('Continues on the next slide from here'), findsWidgets);
    expect(find.byKey(const ValueKey('slide-part-1')), findsOneWidget);
    expect(t.takeException(), isNull);
    await expectLater(
      find.byType(SlideEditorPage),
      matchesGoldenFile('../goldens/slide-editor-continued-1366.png'),
    );
  });

  testWidgets('the editor of an announcement at 1366 x 768', (t) async {
    await openEditor(t, youthCamp, kind: 'announcement');
    expect(find.byKey(const ValueKey('slide-editor-auto')), findsOneWidget);
    expect(t.takeException(), isNull);
    await expectLater(
      find.byType(SlideEditorPage),
      matchesGoldenFile('../goldens/slide-editor-announcement-1366.png'),
    );
  });

  testWidgets('the editor on a phone', (t) async {
    await openEditor(
      t,
      (await t.runAsync(shepherd))!,
      size: const Size(360, 780),
      desktop: false,
    );
    expect(find.byKey(const ValueKey('slide-editor-narrow')), findsOneWidget);
    expect(t.takeException(), isNull);
    await expectLater(
      find.byType(SlideEditorPage),
      matchesGoldenFile('../goldens/slide-editor-phone.png'),
    );
  });

  for (final (name, size, scale, desktop) in [
    ('1920 x 1080', const Size(1920, 1080), 1.0, true),
    ('a phone at text 1.6', const Size(360, 780), 1.6, false),
    ('1366 x 768 at text 1.6', const Size(1366, 768), 1.6, true),
  ]) {
    testWidgets('nothing overflows on $name', (t) async {
      await openEditor(
        t,
        (await t.runAsync(shepherd))!,
        size: size,
        desktop: desktop,
        textScale: scale,
      );
      expect(t.takeException(), isNull);
      await chooseSlide(t, 3);
      expect(t.takeException(), isNull);
      await reveal(t, find.byKey(const ValueKey('slide-layout-verse')));
      await t.tap(find.byKey(const ValueKey('slide-layout-verse')));
      await settle(t);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('a new sermon starts with a Title slide and needs a title', (
    t,
  ) async {
    final c = await openEditor(t, null);
    expect(find.text('SLIDE 1 OF 1 · TITLE'), findsOneWidget);
    // Nothing to save yet: the button is grey until something is typed.
    await t.enterText(
      find.byKey(const ValueKey('slide-editor-speaker')),
      'Pastor Ruth',
    );
    await t.pump();
    await t.tap(find.byKey(const ValueKey('slide-editor-save')));
    await settle(t);
    expect(find.text('Enter the sermon title.'), findsWidgets);
    await t.enterText(
      find.byKey(const ValueKey('slide-editor-item-title')),
      'Living water',
    );
    await t.enterText(
      find.byKey(const ValueKey('slide-editor-speaker')),
      'Pastor Ruth',
    );
    await settle(t);
    await t.tap(find.byKey(const ValueKey('slide-fill-title')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('slide-editor-save')));
    await settle(t);
    final saved = c.state.lyrics.items.firstWhere((i) => i.kind == 'sermon');
    expect(saved.title, 'Living water');
    expect(saved.by, 'Pastor Ruth');
    expect(saved.deck.single.heading, 'Living water');
    expect(saved.deck.single.sub, 'Pastor Ruth');
    expect(find.byType(SlideEditorPage), findsNothing);
  });

  testWidgets('changing the layout keeps what was typed', (t) async {
    await openEditor(t, youthCamp, kind: 'announcement');
    await chooseSlide(t, 2);
    expect(find.text('SLIDE 3 OF 3 · TEXT'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('slide-layout-bullets')));
    await settle(t);
    // The words become points, a sentence each.
    expect(find.byKey(const ValueKey('slide-point-0')), findsOneWidget);
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('slide-point-1')))
          .controller!
          .text,
      'The cost is 150,000 shillings',
    );
    expect(find.byKey(const ValueKey('slide-form-kept')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('slide-layout-quote')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('slide-layout-text')));
    await settle(t);
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('slide-field-text')))
          .controller!
          .text,
      youthCamp.deck[2].text,
    );
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('slide-field-heading')))
          .controller!
          .text,
      'Sign up',
    );
  });

  testWidgets('a choice for this slide only, and Reset', (t) async {
    final c = await openEditor(t, youthCamp, kind: 'announcement');
    await reveal(t, find.byKey(const ValueKey('slide-look-across-left')));
    await t.tap(find.byKey(const ValueKey('slide-look-across-left')));
    await settle(t);
    expect(
      find.text('1 change for this slide only (marked with a dot)'),
      findsOneWidget,
    );
    // Every slide: the announcement's own look.
    await t.tap(find.text('Every slide (the announcement’s look)'));
    await settle(t);
    await reveal(t, find.byKey(const ValueKey('slide-look-heading-rose')));
    await t.tap(find.byKey(const ValueKey('slide-look-heading-rose')));
    await settle(t);
    await t.tap(find.text('This slide only'));
    await settle(t);
    await reveal(t, find.byKey(const ValueKey('slide-reset')));
    await t.tap(find.byKey(const ValueKey('slide-reset')));
    await settle(t);
    expect(
      find.text('This slide follows the announcement’s look'),
      findsOneWidget,
    );
    // Undo puts the choice back.
    await t.tap(find.byKey(const ValueKey('slide-editor-undo')));
    await settle(t);
    expect(
      find.text('1 change for this slide only (marked with a dot)'),
      findsOneWidget,
    );
    await t.tap(find.byKey(const ValueKey('slide-editor-save')));
    await settle(t);
    final saved = c.state.lyrics.byId('camp')!;
    expect(saved.deck[0].look.across, 'left');
    expect(saved.deckLook.heading, 'rose');
    expect(saved.slides.first.align, 'left');
    expect(saved.slides.last.deck!['ink'], 'rose');
  });

  testWidgets('the keys of the strip, and Undo', (t) async {
    final c = await openEditor(t, youthCamp, kind: 'announcement');
    await t.tap(find.byKey(const ValueKey('slide-thumb-tap-0')));
    await settle(t);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle(t);
    expect(find.text('SLIDE 2 OF 3 · BULLETS'), findsOneWidget);
    // Alt+Up moves the chosen slide.
    await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await settle(t);
    expect(find.text('SLIDE 1 OF 3 · BULLETS'), findsOneWidget);
    // Delete deletes it, with Undo.
    await t.sendKeyEvent(LogicalKeyboardKey.delete);
    await settle(t);
    expect(find.textContaining('Deleted slide 1 (Bullets)'), findsOneWidget);
    expect(find.text('SLIDE 1 OF 2 · TITLE AND DETAILS'), findsOneWidget);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle(t);
    expect(find.text('SLIDE 1 OF 3 · BULLETS'), findsOneWidget);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle(t);
    expect(find.text('SLIDE 2 OF 3 · BULLETS'), findsOneWidget);
    // Enter goes to the slide's words.
    await t.tap(find.byKey(const ValueKey('slide-thumb-tap-0')));
    await settle(t);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(t);
    final focused = FocusManager.instance.primaryFocus!.context!;
    expect(
      focused.findAncestorWidgetOfExactType<TextField>()?.key,
      const ValueKey('slide-field-heading'),
    );
    // Nothing was saved: the Library is as it was.
    expect(c.state.lyrics.byId('camp')!.deck.map((d) => d.layout), [
      'details',
      'bullets',
      'text',
    ]);
  });

  testWidgets('restore an earlier version, then save it', (t) async {
    final c = await openLyrics(t, running: false);
    await c.lyrics.save(youthCamp);
    await c.lyrics.save(youthCamp.copyWith(title: 'Youth camp 2027'));
    unawaited(
      openLyricEditor(
        t.element(find.byType(LyricsPanel)),
        c,
        item: c.state.lyrics.byId('camp'),
      ),
    );
    await settle(t);
    await t.tap(find.byKey(const ValueKey('slide-editor-menu')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('slide-editor-versions-open')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('slide-editor-restore-0')));
    await settle(t);
    expect(
      find.byKey(const ValueKey('lyrics-editor-restored')),
      findsOneWidget,
    );
    // Nothing changes until Save.
    expect(c.state.lyrics.byId('camp')!.title, 'Youth camp 2027');
    await t.tap(find.byKey(const ValueKey('slide-editor-save')));
    await settle(t);
    expect(c.state.lyrics.byId('camp')!.title, 'Youth camp');
    expect(c.state.lyricHistory.of('camp').first.title, 'Youth camp 2027');
  });

  testWidgets('copy and add a slide, and leaving asks first', (t) async {
    final c = await openEditor(t, youthCamp, kind: 'announcement');
    await t.tap(find.byKey(const ValueKey('slide-copy')));
    await settle(t);
    expect(find.text('SLIDE 2 OF 4 · TITLE AND DETAILS'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('slide-add')));
    await settle(t);
    expect(find.text('SLIDE 3 OF 5 · TEXT'), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await settle(t);
    expect(find.byKey(const ValueKey('slide-editor-leave')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('slide-editor-leave-discard')));
    await settle(t);
    expect(find.byType(SlideEditorPage), findsNothing);
    expect(c.state.lyrics.byId('camp')!.deck, hasLength(3));
  });

  testWidgets('preview as the screens will show it, step by step', (t) async {
    await openEditor(t, (await t.runAsync(shepherd))!);
    await chooseSlide(t, 1);
    await t.tap(find.byKey(const ValueKey('slide-play')));
    await settle(t);
    String where() =>
        t.widget<Text>(find.byKey(const ValueKey('slide-play-where'))).data!;
    expect(where(), 'heading only, points to come');
    await t.tap(find.byKey(const ValueKey('slide-play-next')));
    await settle(t);
    expect(where(), 'point 1 of 3');
    await t.tap(find.byKey(const ValueKey('slide-play-previous')));
    await settle(t);
    expect(where(), 'heading only, points to come');
    await t.tap(find.byKey(const ValueKey('slide-play-stop')));
    await settle(t);
    expect(find.byKey(const ValueKey('slide-play')), findsOneWidget);
  });

  testWidgets('a Bible passage slide is looked up as the search box does', (
    t,
  ) async {
    await openEditor(t, youthCamp, kind: 'announcement');
    await t.tap(find.byKey(const ValueKey('slide-layout-verse')));
    await settle(t);
    await t.enterText(find.byKey(const ValueKey('slide-field-ref')), 'jn 3 16');
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await t.pump(const Duration(milliseconds: 400));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await settle(t);
    expect(
      find.textContaining('Found in the King James Version: John 3:16'),
      findsOneWidget,
      reason: t
          .widget<Text>(
            find.descendant(
              of: find.byKey(const ValueKey('slide-passage-note')),
              matching: find.byType(Text),
            ),
          )
          .data,
    );
  });

  testWidgets('Picture with caption: a stand-in until a picture is chosen', (
    t,
  ) async {
    await openEditor(t, youthCamp, kind: 'announcement');
    await t.tap(find.byKey(const ValueKey('slide-layout-picture')));
    await settle(t);
    // Choosing it is live now (see picture_page_test.dart).
    final choose = t.widget<OutlinedButton>(
      find.byKey(const ValueKey('slide-picture-choose')),
    );
    expect(choose.onPressed, isNotNull);
    expect(find.text('Choose a picture…'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('slide-picture-stand-in')),
      findsOneWidget,
    );
  });

  testWidgets('saving during the service keeps the slide on the screens', (
    t,
  ) async {
    final c = await openEditor(t, youthCamp, kind: 'announcement');
    c.lyrics.show('camp', 2);
    await settle(t);
    await chooseSlide(t, 0);
    await t.enterText(
      find.byKey(const ValueKey('slide-field-heading')),
      'Youth camp 2027!',
    );
    await settle(t);
    // Typing never changes the screens.
    expect(c.lyrics.slide!.title, 'Sign up');
    await t.tap(find.byKey(const ValueKey('slide-editor-save')));
    await settle(t);
    expect(c.lyrics.index, 2);
    expect(c.lyrics.slide!.title, 'Sign up');
    expect(c.state.lyrics.byId('camp')!.slides.first.title, 'Youth camp 2027!');
    c.lyrics.clear();
    await settle(t);
  });

  group('the Slides page', () {
    testWidgets('a sermon in the plan, its row and the Sermon title standby', (
      t,
    ) async {
      final c = await openLyrics(t, running: false);
      await c.lyrics.save((await t.runAsync(shepherd))!);
      TodaysPlan.of(c).addLibrary(c.state.lyrics.byId('shepherd')!);
      await c.lyrics.setLook(c.lyrics.look.copyWith(standby: 'sermon'));
      c.lyrics.selectedId = 'shepherd';
      await settle(t);
      expect(find.text('Sermon · Pastor Samuel · 10 slides'), findsOneWidget);
      expect(
        c.lyrics.standbyField(LyricTarget.second),
        isNull,
        reason: 'nothing cleared yet',
      );
      c.lyrics.showStandby();
      await settle(t);
      expect(
        c.lyrics.standbyField(LyricTarget.second)!['sermon'],
        'The Good Shepherd · Pastor Samuel',
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/plan-sermon-row-1366.png'),
      );
    });

    testWidgets('the pane while an announcement moves on by itself', (t) async {
      final c = await openLyrics(t, running: false);
      await c.lyrics.save(youthCamp);
      c.lyrics.selectedId = 'camp';
      c.lyrics.show('camp', 0);
      await t.pump(const Duration(seconds: 3));
      await settle(t);
      expect(
        find.text('Next slide by itself in 5 s · starts again after the last'),
        findsOneWidget,
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/screens-now-auto-advance-1366.png'),
      );
      c.lyrics.clear();
      await settle(t);
    });

    testWidgets('paste the preacher’s references into a sermon', (t) async {
      final bible = BibleLibrary.peek('KJV')!;
      TodaysPlan.bibleLoader = (_) async => bible;
      addTearDown(() => TodaysPlan.bibleLoader = BibleLibrary.load);
      final c = await openLyrics(t, running: false);
      expect(find.byKey(const ValueKey('plan-paste')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('plan-paste')));
      await settle(t);
      expect(find.byKey(const ValueKey('plan-paste-field')), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('plan-paste-field')),
        'John 3:16; Ps 23:1-3',
      );
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await settle(t);
      await t.tap(find.byKey(const ValueKey('plan-paste-sermon')));
      await settle(t);
      await t.enterText(
        find.byKey(const ValueKey('library-name-field')),
        'Sunday readings',
      );
      await t.tap(find.byKey(const ValueKey('library-name-save')));
      await settle(t);
      final sermon = c.state.lyrics.items.firstWhere(
        (i) => i.title == 'Sunday readings',
      );
      expect(
        [for (final d in sermon.deck) d.passage!.title],
        ['John 3:16', 'Psalm 23:1-3'],
      );
      // Nothing was added to the plan.
      expect(TodaysPlan.of(c).items, isEmpty);
    });
  });
}
