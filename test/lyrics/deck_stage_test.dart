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

  testWidgets('an announcement saved before slides looks exactly as before', (
    t,
  ) async {
    // The same words as the 0.40 golden of an announcement, from a saved
    // item read by this version: the picture must not change by a pixel.
    final old = LyricItem.fromJson({
      'id': 'harvest',
      'kind': 'announcement',
      'title': 'Harvest lunch',
      'words':
          'Join us after the service for tea, coffee and cake in the church hall. Everyone is welcome.',
      'detail': 'Sunday 30 November · 12:30 · Church hall',
      'updated': 1,
    });
    final s = old.slides.single;
    expect(s.deck, isNull);
    await show(
      t,
      picture({
        'v': 1,
        'key': 'k:midnight',
        'kind': 'announcement',
        ...s.toJson(),
        'bg': 'midnight',
        'dim': 70,
        'size': 'm',
        'align': 'left',
        'motion': false,
      }),
    );
    await expectLater(
      find.byType(StageSurface),
      matchesGoldenFile('../goldens/lyrics-announcement.png'),
    );
  });

  testWidgets('points one at a time, mid-way: the heading stays put', (
    t,
  ) async {
    final steps = sermon().slides
        .where((s) => s.deck?['layout'] == 'bullets' && s.steps > 1)
        .toList();
    expect(steps, hasLength(4));
    Offset headingAt() =>
        t.getTopLeft(find.text('1. He knows his sheep', findRichText: true));
    await show(t, picture(field(steps[0])));
    final first = headingAt();
    await show(t, picture(field(steps[2])));
    expect(headingAt(), first, reason: 'the heading never moves');
    await expectLater(
      find.byType(StageSurface),
      matchesGoldenFile('../goldens/deck-points-one-at-a-time.png'),
    );
    await show(t, picture(field(steps[3])));
    expect(headingAt(), first);
  });

  for (final (name, size) in [
    ('4x3', Size(800, 600)),
    ('upright-phone', Size(390, 844)),
  ]) {
    testWidgets('a bullets slide on a $name screen', (t) async {
      final s = slides.firstWhere(
        (s) => s.deck?['layout'] == 'bullets' && s.deck?['shown'] == null,
      );
      await show(t, picture(field(s)), size: size);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(StageSurface),
        matchesGoldenFile('../goldens/deck-bullets-$name.png'),
      );
    });
  }

  group('the floor', () {
    // Words of every length, at every size, on every shape of screen: each
    // continued slide the host cuts fits its screen without the last guard
    // shrinking it, so nothing is drawn under Smaller.
    final words =
        'Grace and peace to you from God our Father and the Lord Jesus Christ, who gave himself for our sins. Blessed be the God and Father of our Lord, who has blessed us in the heavenly places with every spiritual blessing. Walk worthy of the calling with which you were called, with all lowliness and gentleness, with longsuffering, bearing with one another in love.'
            .split(' ');
    List<DeckSlide> cases(String size) => [
      for (var n = 4; n < words.length; n += 9)
        DeckSlide(
          layout: 'text',
          heading: n.isEven ? 'A heading of a few words' : '',
          text: words.take(n).join(' '),
          look: DeckLook(size: size),
        ),
      for (var n = 1; n < 12; n += 2)
        DeckSlide(
          layout: 'bullets',
          heading: 'Points',
          points: [
            for (var i = 0; i < n; i++)
              words.skip(i * 5).take(4 + (i * 7) % 15).join(' '),
          ],
          look: DeckLook(size: size),
        ),
      DeckSlide(
        layout: 'quote',
        text: words.take(60).join(' '),
        who: 'Ephesians 1 and 4',
        look: DeckLook(size: size),
      ),
    ];
    for (final (name, screen) in [
      ('16:9', Size(1280, 720)),
      ('4:3', Size(1024, 768)),
      ('an upright phone', Size(390, 844)),
    ]) {
      testWidgets('is never undercut on $name', (t) async {
        for (final size in deckSizes.keys) {
          final item = LyricItem(
            id: 'x',
            kind: 'sermon',
            title: 'x',
            deck: cases(size),
          );
          for (final s in item.slides) {
            await show(t, picture(field(s)), size: screen);
            final room = lyricRoomOf(screen);
            final drawn = t.getSize(find.byKey(const ValueKey('deck-words')));
            expect(
              drawn.height,
              lessThanOrEqualTo(room.height + .5),
              reason: '$size ${s.label}: ${s.text}',
            );
            final basis = math.min(screen.width, screen.height * 16 / 9);
            final least = smallestWords(t);
            expect(least.isFinite, isTrue, reason: 'the words were found');
            expect(
              least,
              greaterThanOrEqualTo(deckFloor * basis - .01),
              reason: '$size ${s.label}',
            );
          }
        }
      });
    }
  });
}

/// The room the words have on a screen of [size], as the stage leaves it.
Size lyricRoomOf(Size size) {
  final padX = size.width * .07,
      padY = math.min(size.width * .06, size.height * .1);
  return Size(size.width - padX * 2, size.height - padY * 2);
}

/// The smallest size of the running words (the points or the text, not the
/// small lines) drawn now.
double smallestWords(WidgetTester t) {
  var least = double.infinity;
  for (final r in t.widgetList<RichText>(
    find.descendant(
      of: find.byKey(const ValueKey('deck-body')),
      matching: find.byType(RichText),
    ),
  )) {
    void walk(InlineSpan span, double? size) {
      final s = span.style?.fontSize ?? size;
      if (span is TextSpan) {
        if ((span.text ?? '').trim().length > 3 && s != null) {
          least = math.min(least, s);
        }
        for (final c in span.children ?? const <InlineSpan>[]) {
          walk(c, s);
        }
      }
    }

    walk(r.text, null);
  }
  return least;
}
