import 'dart:convert';

import 'package:church_service_timer/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

// Slides made in the slide editor (sermons, announcements of several
// slides): layouts, continued slides, points one at a time, the look for
// one slide, sets read as sermons, and what an older version of the app
// is told. See docs/LYRICS-DESIGN.md, "Sermons and the slide editor".

const epoch = Stamp(0, 1764460800000, 'boot');

LyricItem passage(String title, List<(int, int, String)> verses) => LyricItem(
  id: 'p',
  kind: 'scripture',
  title: title,
  version: 'KJV',
  verses: [for (final (c, v, t) in verses) LyricVerse(c, v, t)],
);

final john = passage('John 3:16-17', [
  (
    3,
    16,
    'For God so loved the world, that he gave his only begotten Son, that whosoever believeth in him should not perish, but have everlasting life.',
  ),
  (
    3,
    17,
    'For God sent not his Son into the world to condemn the world; but that the world through him might be saved.',
  ),
]);
final psalm = passage('Psalm 23:1', [
  (23, 1, 'The LORD is my shepherd; I shall not want.'),
]);

/// A set as 0.40 saved it.
Json setJson() => {
  'id': 'set1',
  'kind': 'set',
  'title': 'Sunday readings',
  'updated': 5,
  'tags': ['advent'],
  'archived': true,
  'passages': [
    (john.copyWith(id: 'p0').toJson()..remove('updated')),
    (psalm.copyWith(id: 'p1').toJson()..remove('updated')),
  ],
};

const longPoints = DeckSlide(
  layout: 'bullets',
  heading: '2. He lays down his life',
  points: [
    'Not a hired hand who runs when the wolf comes',
    'He stays when it costs him everything he has',
    'The cross was not an accident but a choice he made',
    'His life was given freely, for you and for me',
    'Because he gave it, we are never left alone',
  ],
);

const longText = DeckSlide(
  layout: 'text',
  heading: 'This week',
  text:
      'Read John 10 again, slowly. Each day, name one way the Shepherd has led you, and thank him for it. Write it down, so that next week you can look back and see the way you have come. Tell one other person what you found. Pray for the people who lead you, by name. Ask the Shepherd to show you one person who needs to hear his voice, and go to them this week. Thank him every morning that he knows your name.',
);

LyricItem sermonOf(List<DeckSlide> deck, {bool speaker = false}) => LyricItem(
  id: 's',
  kind: 'sermon',
  title: 'The Good Shepherd',
  by: 'Pastor Samuel',
  speakerOnSlides: speaker,
  deck: deck,
);

void main() {
  group('layouts', () {
    test('changing the layout never loses what was typed', () {
      const typed = DeckSlide(
        layout: 'details',
        heading: 'Youth camp',
        date: 'Friday 8 January',
        time: '8 am',
        place: 'Entebbe',
      );
      var s = typed;
      for (final to in [...deckLayouts.keys, 'details']) {
        s = s.withLayout(to);
        expect(s.layout, to);
        expect(s.heading, 'Youth camp');
        expect(s.date, 'Friday 8 January');
        expect(s.time, '8 am');
        expect(s.place, 'Entebbe');
      }
      // Fields this layout does not show are listed as kept.
      expect(s.withLayout('quote').keptFields, [
        'heading',
        'date',
        'time',
        'place',
      ]);
    });

    test('words become points a sentence each, and points words', () {
      const text = DeckSlide(
        layout: 'text',
        text: 'Bring a Bible. Bring a friend! Come early?',
      );
      final bullets = text.withLayout('bullets');
      expect(bullets.points, [
        'Bring a Bible',
        'Bring a friend!',
        'Come early?',
      ]);
      // The words are kept as they were.
      expect(bullets.text, text.text);
      const points = DeckSlide(layout: 'bullets', points: ['One', 'Two.']);
      expect(points.withLayout('text').text, 'One. Two.');
      expect(points.withLayout('quote').points, ['One', 'Two.']);
      // Points already there are not replaced by the words.
      expect(points.copyWith(text: 'A. B.').withLayout('bullets').points, [
        'One',
        'Two.',
      ]);
    });

    test('each layout puts readable words on an older screen', () {
      final item = sermonOf(const [
        DeckSlide(
          layout: 'title',
          heading: 'The Good Shepherd',
          sub: 'Pastor Samuel',
        ),
        DeckSlide(
          layout: 'details',
          heading: 'Camp',
          date: 'Friday',
          time: '8 am',
          place: 'Entebbe',
        ),
        DeckSlide(
          layout: 'bullets',
          heading: 'Bring',
          points: ['Bible', 'Pillow'],
        ),
        DeckSlide(
          layout: 'text',
          heading: 'Sign up',
          text: 'At the desk.',
          sub: 'By Sunday',
        ),
        DeckSlide(
          layout: 'quote',
          text: 'I am the good shepherd.',
          who: 'Jesus',
        ),
        DeckSlide(layout: 'picture', heading: 'Our new hall'),
      ]);
      final plain = [
        for (final s in item.slides) (s.kind, s.title, s.text, s.detail),
      ];
      expect(plain, [
        ('announcement', 'The Good Shepherd', 'Pastor Samuel', ''),
        ('announcement', 'Camp', 'Friday', '8 am · Entebbe'),
        ('announcement', 'Bring', '• Bible\n• Pillow', ''),
        ('announcement', 'Sign up', 'At the desk.', 'By Sunday'),
        ('announcement', '', '“I am the good shepherd.”', 'Jesus'),
        ('announcement', '', 'Our new hall', ''),
      ]);
      // A Picture with caption slide shows its caption only (choosing the
      // picture comes later).
      expect(item.slides.last.deck!['caption'], 'Our new hall');
    });
  });

  group('continued slides', () {
    test('points carry on between points, never cut', () {
      final parts = deckParts(longPoints, 'normal');
      expect(parts.length, greaterThan(1));
      expect(
        [for (final p in parts) ...p.points],
        [0, 1, 2, 3, 4],
        reason: 'every point once, in order, none cut',
      );
      // Smaller holds more on a slide than Larger.
      expect(
        deckParts(longPoints, 'smaller').length,
        lessThanOrEqualTo(deckParts(longPoints, 'larger').length),
      );
    });

    test('words carry on at the end of a sentence', () {
      final parts = deckParts(longText, 'normal');
      expect(parts.length, greaterThan(1));
      for (final p in parts) {
        expect(p.text, matches(RegExp(r'[.!?]$')), reason: p.text);
      }
      expect(
        parts.map((p) => p.text).join(' '),
        longText.text,
        reason: 'nothing lost or doubled',
      );
    });

    test('a sentence too long for a slide alone is cut between words', () {
      final s = DeckSlide(
        layout: 'text',
        text: List.filled(120, 'word').join(' '),
      );
      final parts = deckParts(s, 'larger');
      expect(parts.length, greaterThan(1));
      expect(parts.map((p) => p.text).join(' '), s.text);
    });

    test('every part fits the room at its size', () {
      for (final size in deckSizes.keys) {
        for (final s in [longPoints, longText]) {
          final parts = deckParts(s, size);
          for (final p in parts) {
            final h = deckPartHeight(
              s,
              DeckSizes.of(size),
              points: [for (final n in p.points) s.points[n]],
              text: p.text,
              first: p.first,
              last: p.last,
              part: p.index,
            );
            expect(h, lessThanOrEqualTo(deckRoomHeight + 1e-9));
          }
        }
      }
    });

    test('the continued slides are named, and the strip and the screens '
        'show the same split', () {
      final item = sermonOf([longPoints]);
      final groups = deckScreenGroups(item, 'fill');
      final parts = deckParts(longPoints, null);
      expect(groups.single.length, parts.length);
      for (var i = 0; i < parts.length; i++) {
        final s = groups.single[i];
        expect(s.deck!['points'], [
          for (final n in parts[i].points) longPoints.points[n],
        ]);
        expect(
          s.title,
          i == 0
              ? '2. He lays down his life'
              : '2. He lays down his life, continued',
        );
      }
      // What a screen is sent is the same split.
      final sent = jsonDecode(jsonEncode(item.slides.last.toJson())) as Json;
      expect((sent['deck'] as Json)['points'], [
        for (final n in parts.last.points) longPoints.points[n],
      ]);
    });

    test('the meter says how many lines it needs', () {
      final m = deckLinesMeter(longPoints, 'normal');
      expect(m.need, greaterThan(m.fit));
      final short = deckLinesMeter(
        const DeckSlide(layout: 'bullets', points: ['One']),
        'normal',
      );
      expect(short.need, lessThanOrEqualTo(short.fit));
    });
  });

  group('points one at a time', () {
    test('a step for the heading alone and one for each point', () {
      final item = sermonOf([
        const DeckSlide(
          layout: 'bullets',
          heading: 'He knows his sheep',
          points: ['By name', 'Not a number', 'Your story'],
          reveal: true,
        ),
      ]);
      final slides = item.slides;
      expect(slides, hasLength(4));
      expect([for (final s in slides) s.deck!['shown']], [0, 1, 2, null]);
      expect([for (final s in slides) s.step], [0, 1, 2, 3]);
      expect(slides.every((s) => s.steps == 4), isTrue);
      expect(slides[2].label, 'He knows his sheep · point 2 of 3');
      expect(slides[2].lead, 'Not a number');
      // Every step lays out all its points, so the heading never moves.
      expect(
        slides.every((s) => (s.deck!['points'] as List).length == 3),
        isTrue,
      );
      // It counts as one slide.
      expect(item.countFor('fill'), 1);
    });
  });

  group('the look for one slide', () {
    test(
      'a slide’s own choice wins over the item’s, and Reset puts it back',
      () {
        final item =
            sermonOf([
              const DeckSlide(
                layout: 'text',
                text: 'Hello.',
                look: DeckLook(background: 'midnight', across: 'right'),
              ),
              const DeckSlide(layout: 'text', text: 'Again.'),
            ]).copyWith(
              deckLook: const DeckLook(background: 'black', heading: 'rose'),
            );
        final slides = item.slides;
        expect(slides[0].bg, 'midnight');
        expect(slides[0].align, 'right');
        expect(slides[0].deck!['ink'], 'rose');
        expect(slides[1].bg, 'black');
        expect(slides[1].align, isNull);
        final reset = item.copyWith(
          deck: [
            item.deck[0].copyWith(look: const DeckLook()),
            item.deck[1],
          ],
        );
        expect(reset.slides[0].bg, 'black');
      },
    );

    test('an unknown choice reads as none', () {
      final l = DeckLook.fromJson({'background': 'neon', 'size': 'larger'});
      expect(l.background, isNull);
      expect(l.size, 'larger');
    });

    test('the speaker’s name is on every slide but the title slide', () {
      final item = sermonOf(const [
        DeckSlide(layout: 'title', heading: 'T'),
        DeckSlide(layout: 'text', text: 'Hello.'),
      ], speaker: true);
      expect(item.slides[0].corner, '');
      expect(item.slides[1].corner, 'Pastor Samuel');
      expect(sermonOf(item.deck).slides[1].corner, '');
    });
  });

  group('announcements saved before slides', () {
    final old = LyricItem(
      id: 'a',
      kind: 'announcement',
      title: 'Harvest lunch',
      words: 'Join us after the service for tea, coffee and cake.',
      detail: 'Sunday 30 November · 12:30',
      updated: 3,
    );

    test('load and show exactly as before', () {
      final read = LyricItem.fromJson(old.toJson());
      expect(read.deck, isEmpty);
      expect(jsonEncode(read.toJson()), jsonEncode(old.toJson()));
      final s = read.slides.single;
      expect(s.deck, isNull);
      expect(s.kind, '');
      expect(
        (s.title, s.text, s.detail),
        (
          'Harvest lunch',
          'Join us after the service for tea, coffee and cake.',
          'Sunday 30 November · 12:30',
        ),
      );
    });

    test('open in the editor as one Text slide and save back unchanged', () {
      final deck = deckOf(old);
      expect(deck.single.layout, 'text');
      expect(deck.single.heading, 'Harvest lunch');
      final saved = deckSettled(old.copyWith(deck: deck));
      expect(jsonEncode(saved.toJson()), jsonEncode(old.toJson()));
      expect(saved.usesSlides, isFalse);
    });

    test('anything of the slide editor keeps it as slides', () {
      for (final changed in [
        old.copyWith(deck: [...deckOf(old), ...deckOf(old)]),
        old.copyWith(deck: deckOf(old), auto: true),
        old.copyWith(
          deck: [deckOf(old).single.copyWith(heading: 'Another heading')],
        ),
        old.copyWith(
          deck: [
            deckOf(old).single.copyWith(look: const DeckLook(size: 'larger')),
          ],
        ),
      ]) {
        final saved = deckSettled(changed);
        expect(saved.deck, isNotEmpty);
        expect(saved.usesSlides, isTrue);
        expect(saved.words, isEmpty);
      }
    });
  });

  group('sets become sermons', () {
    test('a set reads as a sermon of Bible passage slides only', () {
      final item = LyricItem.fromJson(setJson());
      expect(item.kind, 'sermon');
      expect(item.title, 'Sunday readings');
      expect(item.tags, ['advent']);
      expect(item.archived, isTrue);
      expect(item.updated, 5);
      expect(item.deck.map((d) => d.layout), ['verse', 'verse']);
      expect(item.setShaped, isTrue);
    });

    test('its slides are exactly what the set showed', () {
      final item = LyricItem.fromJson(setJson());
      for (final mode in versesPerSlideChoices.keys) {
        // What 0.40 put on the screens: each passage's slides in turn, as
        // Bible slides.
        final before = [
          for (final p in [john, psalm]) ...p.slidesFor(mode),
        ];
        final now = item.slidesFor(mode);
        expect(
          [for (final s in now) jsonEncode(s.toJson())],
          [for (final s in before) jsonEncode(s.toJson())],
          reason: mode,
        );
        expect(now.every((s) => s.kind == 'scripture'), isTrue);
        expect(now.every((s) => s.bg == null && s.align == null), isTrue);
      }
    });

    test('it is saved as the set it was until it uses a sermon’s things', () {
      final item = LyricItem.fromJson(setJson());
      expect(jsonEncode(item.toJson()), jsonEncode(setJson()));
      expect(item.usesSlides, isFalse);
      expect(item.usesNewShape, isTrue);
      final more = item.copyWith(
        deck: [
          const DeckSlide(layout: 'title', heading: 'T'),
          ...item.deck,
        ],
      );
      expect(more.toJson()['kind'], 'sermon');
      expect(more.usesSlides, isTrue);
      expect(item.copyWith(by: 'Pastor Samuel').usesSlides, isTrue);
    });

    test('earlier versions of a set read as sermons too', () {
      final h = LyricHistory.tryRead({
        'set1': [setJson()],
      });
      expect(h.of('set1').single.kind, 'sermon');
    });
  });

  group('older versions of the app', () {
    AppState stateWith(LyricItem item) =>
        AppState.fresh(epoch)..lyrics = LyricsLibrary(items: [item]);

    test('a library of sets and songs is saved as before', () {
      final a = stateWith(LyricItem.fromJson(setJson()));
      expect(a.toJson()['version'], 20);
      expect((jsonDecode(exportBackup(a, epoch)) as Json)['schemaVersion'], 15);
      expect(
        (jsonDecode(exportLibraryFile(a.lyrics.items, 1))
            as Json)['schemaVersion'],
        1,
      );
    });

    for (final (what, item) in [
      ('a sermon', sermonOf(const [DeckSlide(layout: 'title', heading: 'T')])),
      (
        'an announcement of slides',
        LyricItem(
          id: 'a',
          kind: 'announcement',
          title: 'Camp',
          deck: const [
            DeckSlide(layout: 'bullets', points: ['One', 'Two']),
          ],
        ),
      ),
    ]) {
      test(
        '$what makes the saved state, a backup and a library file newer',
        () {
          final a = stateWith(item);
          final state = a.toJson();
          // 0.40 reads saved state up to 18 and this branch's main 19 and 20:
          // both refuse 21 and keep it rather than dropping what they cannot
          // read.
          expect(state['version'], 21);
          final back = AppState.fromJson(
            jsonDecode(jsonEncode(state)) as Json,
            now: epoch,
          );
          expect(back.lyrics.items.single.sameAs(item), isTrue);
          final raw = exportBackup(a, epoch);
          // Earlier versions read backup schemas up to 15 only.
          expect((jsonDecode(raw) as Json)['schemaVersion'], 16);
          expect(
            importBackup(raw, epoch).lyrics.items.single.sameAs(item),
            isTrue,
          );
          final file = exportLibraryFile([item], 1);
          expect((jsonDecode(file) as Json)['schemaVersion'], 2);
          expect(readLibraryFile(file).items.single.sameAs(item), isTrue);
        },
      );
    }

    test('a newer library file or backup is still refused', () {
      final file = jsonEncode({
        'type': libraryFileType,
        'schemaVersion': 6,
        'items': const [],
      });
      expect(() => readLibraryFile(file), throwsA(isA<RuleError>()));
      final a = AppState.fresh(epoch);
      final raw = jsonDecode(exportBackup(a, epoch)) as Json;
      // Far past any number a version built beside this one may take.
      raw['schemaVersion'] = 1000;
      expect(
        () => importBackup(jsonEncode(raw), epoch),
        throwsA(isA<RuleError>()),
      );
      final state = a.toJson()..['version'] = 1000;
      expect(
        () => AppState.fromJson(state, now: epoch),
        throwsA(isA<RuleError>()),
      );
    });
  });

  group('limits', () {
    test('a sermon needs a title and a slide, and a passage found', () {
      expect(() => sermonOf(const []).validate(), throwsA(isA<RuleError>()));
      expect(
        () => sermonOf(const [
          DeckSlide(layout: 'verse', ref: 'Hezekiah 4'),
        ]).validate(),
        throwsA(
          isA<RuleError>().having(
            (e) => e.message,
            'message',
            contains('was not found'),
          ),
        ),
      );
      expect(
        () => LyricItem(
          id: 'a',
          kind: 'announcement',
          title: 'A',
          seconds: 2,
          deck: const [DeckSlide(layout: 'text', text: 'x')],
        ).validate(),
        throwsA(isA<RuleError>()),
      );
    });
  });
}
