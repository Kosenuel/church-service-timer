import 'dart:async';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/lyrics_page.dart';
import 'package:church_service_timer/lyrics/slide_editor.dart';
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

  // Keep the keys import used even before the keyboard tests below.
  test('keys', () => expect(LogicalKeyboardKey.delete, isNotNull));
}
