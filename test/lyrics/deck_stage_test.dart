import 'dart:math' as math;

import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/pairing/stage_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget_setup.dart';

// Slides made in the slide editor on the screens: each layout as every
// screen draws it, the floor the words never go under, and points shown
// one at a time. See docs/LYRICS-DESIGN.md, "Sermons and the slide editor".

/// The sermon from the approved mockup.
LyricItem sermon({
  DeckLook look = const DeckLook(),
  bool speaker = true,
}) => LyricItem(
  id: 'shepherd',
  kind: 'sermon',
  title: 'The Good Shepherd',
  by: 'Pastor Samuel',
  detail: '7 December · Advent series',
  speakerOnSlides: speaker,
  deckLook: look,
  deck: const [
    DeckSlide(
      layout: 'title',
      heading: 'The Good Shepherd',
      sub: 'Pastor Samuel · 7 December',
    ),
    DeckSlide(
      layout: 'bullets',
      heading: '1. He knows his sheep',
      points: [
        'He calls each one by name',
        'No one is a number to him',
        'He knows your story, your fears and your hopes',
      ],
      reveal: true,
    ),
    DeckSlide(
      layout: 'bullets',
      heading: '2. He lays down his life',
      points: [
        'Not a hired hand who runs when the wolf comes',
        'He stays when it costs him everything he has',
        'The cross was not an accident but a choice he made',
        'His life was given freely, for you and for me',
        'Because he gave it, we are never left alone',
      ],
    ),
    DeckSlide(
      layout: 'quote',
      text: 'I am the good shepherd, and know my sheep, and am known of mine.',
      who: 'Jesus, John 10:14',
    ),
    DeckSlide(
      layout: 'text',
      heading: 'This week',
      text:
          'Read John 10 again, slowly. Each day, name one way the Shepherd has led you, and thank him for it.',
      look: DeckLook(background: 'midnight'),
    ),
    DeckSlide(
      layout: 'details',
      heading: 'Youth camp 2027',
      date: 'Friday 8 to Sunday 10 January',
      time: 'The bus leaves at 8 am',
      place: 'Kingdom Camp, Entebbe',
    ),
    DeckSlide(layout: 'picture', heading: 'Our new hall, opened in May'),
  ],
);

/// The picture field a screen is sent for [s], as the host makes it.
Json field(LyricSlide s, {String key = 'shepherd:0:false'}) => {
  'v': 1,
  'key': key,
  'kind': s.kind,
  ...s.toJson(),
  'bg': s.bg ?? 'mountain_dusk',
  'dim': 40,
  'size': 'm',
  'align': s.align ?? 'center',
  'motion': false,
  'shadow': true,
};

Json picture(Json lyrics) => {
  'stageSharing': true,
  'displayIsTimer': true,
  'displayText': '12:34',
  'remaining': '12:34',
  'phase': 'active',
  'lyrics': lyrics,
};

Future<void> show(
  WidgetTester t,
  Json data, {
  Size size = const Size(960, 540),
}) async {
  setScreen(t, size);
  await t.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: Colors.black,
        body: StageSurface(data: data, stale: false),
      ),
    ),
  );
  await t.pump(const Duration(milliseconds: 400));
}

/// The size of the words drawn now: the smallest of the points or the
/// running words on the stage (the heading and the small lines are other
/// sizes).
double wordsSize(WidgetTester t, String text) {
  final rich = t
      .widgetList<RichText>(find.byType(RichText))
      .where((r) => r.text.toPlainText().startsWith(text));
  return rich
      .map((r) => (r.text as TextSpan).style?.fontSize ?? 0)
      .reduce(math.min);
}

void main() {
  setUpAll(loadAppFonts);

  final slides = sermon().slides;
  LyricSlide first(String layout) =>
      slides.firstWhere((s) => s.deck?['layout'] == layout);

  for (final layout in [
    'title',
    'details',
    'bullets',
    'text',
    'quote',
    'picture',
  ]) {
    testWidgets('a $layout slide on a 16:9 screen', (t) async {
      final s = layout == 'bullets'
          ? slides.firstWhere(
              (s) => s.deck?['layout'] == 'bullets' && s.deck?['shown'] == null,
            )
          : first(layout);
      await show(t, picture(field(s)));
      expect(find.byKey(const ValueKey('deck-words')), findsOneWidget);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(StageSurface),
        matchesGoldenFile('../goldens/deck-$layout-16x9.png'),
      );
    });
  }
}
