import 'dart:convert';

import 'package:church_service_timer/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

import 'feature_cases.dart' show epoch;

// Managing the Slides Library: song sections and the order of play, the
// split of pasted words, tags, archived items, announcements' dates, sets,
// earlier versions, the library file, and how older versions of the app
// are kept from losing any of it. See docs/LYRICS-DESIGN.md.

LyricItem song(
  String id,
  String title, {
  String words = 'A line',
  List<String> tags = const [],
  bool archived = false,
  int updated = 0,
}) => LyricItem(
  id: id,
  kind: 'song',
  title: title,
  words: words,
  tags: tags,
  archived: archived,
  updated: updated,
);

LyricItem notice(String id, {String from = '', String until = ''}) => LyricItem(
  id: id,
  kind: 'announcement',
  title: 'Notice $id',
  words: 'Words',
  from: from,
  until: until,
);

/// A set as 0.40 kept one: since 0.41 a sermon of Bible passage slides,
/// saved as the set it was.
LyricItem setOf(String id, String title, List<LyricItem> passages) =>
    LyricItem(
      id: id,
      kind: 'sermon',
      title: title,
      deck: [
        for (var i = 0; i < passages.length; i++)
          DeckSlide.verse(passages[i].copyWith(id: 'p$i')),
      ],
    );

const john = [
  LyricVerse(3, 16, 'For God so loved the world'),
  LyricVerse(3, 17, 'For God sent not his Son'),
];
const romans = [LyricVerse(8, 28, 'And we know that all things work')];

LyricItem passage(String title, List<LyricVerse> verses) => LyricItem(
  id: 'x',
  kind: 'scripture',
  title: title,
  version: 'KJV',
  verses: verses,
);

void main() {
  group('a song in sections', () {
    final sections = const [
      LyricSection('Verse 1', 'Great is Thy faithfulness\nO God my Father'),
      LyricSection('Chorus', 'Great is Thy faithfulness!\nMorning by morning'),
      LyricSection('Verse 2', 'Summer and winter\nAnd springtime'),
    ];

    test('plays its sections in the order of play, the chorus typed once', () {
      final s = LyricItem(
        id: 's',
        kind: 'song',
        title: 'Great Is Thy Faithfulness',
        sections: sections,
        order: const ['Verse 1', 'Chorus', 'Verse 2', 'Chorus'],
      );
      s.validate();
      expect(
        [for (final x in s.slides) x.label],
        ['Verse 1', 'Chorus', 'Verse 2', 'Chorus'],
      );
      expect(s.slides[3].text, s.slides[1].text);
    });

    test('with no order, plays them as listed', () {
      final s = LyricItem(
        id: 's',
        kind: 'song',
        title: 'T',
        sections: sections,
      );
      expect(
        [for (final x in s.slides) x.label],
        ['Verse 1', 'Chorus', 'Verse 2'],
      );
    });

    test('most lines on a slide shares a long section evenly', () {
      final six = LyricItem(
        id: 's',
        kind: 'song',
        title: 'T',
        sections: const [LyricSection('Verse 1', '1\n2\n3\n4\n5\n6')],
        linesPerSlide: 4,
      );
      expect([for (final x in six.slides) x.text], ['1\n2\n3', '4\n5\n6']);
      expect(six.slides.every((x) => x.label == 'Verse 1'), isTrue);
      final seven = six.copyWith(
        sections: const [LyricSection('Verse 1', '1\n2\n3\n4\n5\n6\n7')],
        linesPerSlide: 3,
      );
      expect(
        [for (final x in seven.slides) x.text.split('\n').length],
        [3, 2, 2],
      );
    });

    test('a song saved as words keeps exactly the slides it had', () {
      const words =
          'Verse 1\nA\nB\nC\nD\nE\n\nChorus\nF\nG\n\nH\nI\n\nChorus\n\nVerse 2';
      final old = LyricItem(
        id: 'o',
        kind: 'song',
        title: 'Old',
        words: words,
        linesPerSlide: 4,
      );
      // As 0.39 cut it: four lines then the rest, unnamed blocks Slide N, a
      // heading with no words dropped.
      expect(
        [for (final x in old.slides) '${x.label}:${x.text}'],
        ['Verse 1:A\nB\nC\nD', 'Verse 1:E', 'Chorus:F\nG', 'Slide 4:H\nI'],
      );
      expect(old.usesNewShape, isFalse);
      expect(old.toJson().keys, isNot(contains('sections')));
    });

    test('names must be unique and the order must name sections', () {
      expect(
        () => LyricItem(
          id: 's',
          kind: 'song',
          title: 'T',
          sections: const [
            LyricSection('Chorus', 'a'),
            LyricSection('chorus', 'b'),
          ],
        ).validate(),
        throwsA(isA<RuleError>()),
      );
      expect(
        () => LyricItem(
          id: 's',
          kind: 'song',
          title: 'T',
          sections: const [LyricSection('Verse 1', 'a')],
          order: const ['Bridge'],
        ).validate(),
        throwsA(isA<RuleError>()),
      );
    });

    test('reads back what it saved', () {
      final s = LyricItem(
        id: 's',
        kind: 'song',
        title: 'T',
        sections: sections,
        order: const ['Verse 1', 'Chorus', 'Chorus'],
        tags: const ['hymn'],
        linesPerSlide: 3,
      );
      final back = LyricItem.fromJson(jsonDecode(jsonEncode(s.toJson())));
      expect(back.sections, sections);
      expect(back.order, s.order);
      expect(back.tags, ['hymn']);
      expect(back.sameAs(s), isTrue);
    });
  });

  group('pasted words split into sections', () {
    test('headings name sections, a repeat plays the same one again', () {
      final r = splitSongSections(
        'Verse 1\nWhen peace like a river\n\n[Chorus]\nIt is well\nWith my soul\n\nVerse 2\nThough Satan should buffet\n\nChorus:\nIt is well\nWith my soul\n\nBridge\nAnd Lord haste the day\n\nChorus',
      );
      expect(
        [for (final s in r.sections) s.name],
        ['Verse 1', 'Chorus', 'Verse 2', 'Bridge'],
      );
      expect(r.order, [
        'Verse 1',
        'Chorus',
        'Verse 2',
        'Chorus',
        'Bridge',
        'Chorus',
      ]);
    });

    test(
      'parts without headings are verses; a part repeated is not typed twice',
      () {
        final r = splitSongSections(
          'Amazing grace\nHow sweet the sound\n\nRefrain line\nAgain\n\nTwas grace\nThat taught\n\nRefrain line\nAgain',
        );
        expect(
          [for (final s in r.sections) s.name],
          ['Verse 1', 'Verse 2', 'Verse 3'],
        );
        expect(r.order, ['Verse 1', 'Verse 2', 'Verse 3', 'Verse 2']);
      },
    );

    test('in turn, the order is left empty', () {
      final r = splitSongSections('Verse 1\nA\n\nChorus\nB');
      expect(r.order, isEmpty);
      expect(r.sections.length, 2);
    });

    test('Windows line endings and emphasis marks are read as typed', () {
      final r = splitSongSections('**Chorus**\r\nOne\r\n\r\nTwo');
      expect(r.sections.first.name, 'Chorus');
      expect(r.sections.first.words, 'One');
      expect(r.sections.last.name, 'Verse 1');
    });
  });

  group('tags, archived and dates', () {
    test('tags are kept once each, trimmed', () {
      expect(lyricTagsFrom([' hymn ', 'Hymn', 'Christmas  carol', '']), [
        'hymn',
        'Christmas carol',
      ]);
    });

    test('an announcement outside its dates is not yet due or expired', () {
      final a = notice('a', from: '2026-11-10', until: '2026-11-30');
      expect(a.windowOn('2026-11-09'), 'later');
      expect(a.windowOn('2026-11-10'), isNull);
      expect(a.windowOn('2026-11-30'), isNull);
      expect(a.windowOn('2026-12-01'), 'expired');
      expect(a.hiddenOn('2026-12-01'), isTrue);
      // Its slide is the same whatever the day: it can always be sent.
      expect(a.slides, hasLength(1));
      expect(
        () => notice('b', from: '2026-12-01', until: '2026-11-01').validate(),
        throwsA(isA<RuleError>()),
      );
      expect(
        () => notice('c', until: '2026-02-30').validate(),
        throwsA(isA<RuleError>()),
      );
    });

    test('the row says the dates in plain words', () {
      expect(
        libraryWindowLine(
          notice('a', from: '2026-11-10', until: '2026-11-30'),
          '2026-11-20',
        ),
        '10 Nov to 30 Nov',
      );
      expect(
        libraryWindowLine(notice('a', until: '2026-11-08'), '2026-11-20'),
        'Expired 8 Nov',
      );
      expect(
        libraryWindowLine(notice('a', from: '2027-01-03'), '2026-11-20'),
        'Starts 3 Jan 2027',
      );
    });
  });

  group('the list', () {
    final library = LyricsLibrary(
      items: [
        song('a', 'Way Maker', tags: ['worship', 'new'], updated: 3),
        song('b', 'Amazing Grace', tags: ['hymn'], updated: 2),
        song('c', 'Old Rugged Cross', tags: ['hymn'], archived: true),
        notice('n', until: '2026-11-08'),
        notice('m', until: '2026-12-31'),
        setOf('set', '17 Nov sermon', [passage('John 3:16-17', john)]),
      ],
      lastUsed: const {'b': 100, 'a': 50},
    );
    List<String> ids(LibraryQuery q) => [
      for (final i in libraryView(library, q)) i.id,
    ];
    const today = '2026-11-30';

    test('last used first, archived and expired left out', () {
      expect(ids(const LibraryQuery(today: today)), ['b', 'a', 'm', 'set']);
      expect(
        ids(const LibraryQuery(today: today, showHidden: true)),
        containsAll(['c', 'n']),
      );
      expect(libraryHiddenCount(library, today), 2);
    });

    test('by name, by tab, by tag', () {
      expect(ids(const LibraryQuery(today: today, sort: 'name')), [
        'set',
        'b',
        'm',
        'a',
      ]);
      // A set is a sermon now, on the Sermons tab.
      expect(ids(const LibraryQuery(today: today, kind: 'sermon')), ['set']);
      expect(ids(const LibraryQuery(today: today, kind: 'scripture')), isEmpty);
      expect(ids(const LibraryQuery(today: today, tags: {'HYMN'})), ['b']);
      expect(
        ids(const LibraryQuery(today: today, tags: {'hymn'}, showHidden: true)),
        ['b', 'c'],
      );
      expect(libraryTags(library), ['hymn', 'new', 'worship']);
    });

    test('a search looks at every kind, the words and the tags', () {
      expect(ids(const LibraryQuery(today: today, text: 'worship')), ['a']);
      expect(ids(const LibraryQuery(today: today, text: 'so loved')), ['set']);
    });
  });

  group('sets of passages', () {
    test('are their passages one after the other, sent as Bible slides', () {
      final set = setOf('set', 'Sunday sermon', [
        passage('John 3:16-17', john),
        passage('Romans 8:28', romans),
      ]);
      set.validate();
      final slides = set.slidesFor('1');
      expect(slides, hasLength(3));
      expect(slides.first.passage, contains('John 3:16-17'));
      expect(slides.last.passage, contains('Romans 8:28'));
      expect(slides.every((s) => s.kind == 'scripture'), isTrue);
      expect(set.summary, '2 slides');
      // Saved as the set it was, and read back as a sermon.
      expect(set.toJson()['kind'], 'set');
      final back = LyricItem.fromJson(jsonDecode(jsonEncode(set.toJson())));
      expect(back.deck.map((d) => d.passage!.title), [
        'John 3:16-17',
        'Romans 8:28',
      ]);
      expect(
        () => LyricItem.fromJson({
          'id': 'e',
          'kind': 'set',
          'title': 'Empty',
          'passages': const [],
        }),
        throwsA(isA<RuleError>()),
      );
    });
  });

  group('earlier versions', () {
    test('five of each, newest first, none twice in a row', () {
      var h = const LyricHistory();
      for (var n = 1; n <= 7; n++) {
        h = h.recorded(song('a', 'Take $n', updated: n));
        h = h.recorded(song('a', 'Take $n', updated: n));
      }
      expect(
        [for (final v in h.of('a')) v.title],
        ['Take 7', 'Take 6', 'Take 5', 'Take 4', 'Take 3'],
      );
      final back = LyricHistory.tryRead(jsonDecode(jsonEncode(h.toJson())));
      expect(back.of('a').first.title, 'Take 7');
    });

    test('at most 200 in all, the oldest going first', () {
      var h = const LyricHistory();
      for (var n = 0; n < 60; n++) {
        for (var v = 0; v < 5; v++) {
          h = h.recorded(song('s$n', 'Song $n v$v', updated: n * 10 + v));
        }
      }
      expect(h.versions.values.fold(0, (n, l) => n + l.length), 200);
      expect(h.of('s0'), isEmpty);
      expect(h.of('s59'), hasLength(5));
    });

    test('stay on this device: never in a backup', () {
      final a = AppState.fresh(epoch)
        ..lyrics = LyricsLibrary(items: [song('a', 'Now')])
        ..lyricHistory = const LyricHistory().recorded(song('a', 'Before'));
      expect(a.toJson()['lyricHistory'], isNotNull);
      final backup = jsonDecode(exportBackup(a, epoch)) as Json;
      expect((backup['data'] as Json).containsKey('lyricHistory'), isFalse);
      expect(jsonEncode(backup), isNot(contains('Before')));
    });
  });

  group('the library file', () {
    final here = LyricsLibrary(
      items: [song('a', 'Amazing Grace'), song('b', 'Holy, Holy, Holy')],
    );

    test('carries the items and reads them back', () {
      final raw = exportLibraryFile(here.items, epoch.wall);
      expect(isLibraryFile(raw), isTrue);
      final read = readLibraryFile(raw);
      expect(read.items.map((i) => i.title), [
        'Amazing Grace',
        'Holy, Holy, Holy',
      ]);
      expect(read.skipped, 0);
    });

    test('a file from a newer app, or not a library, is refused', () {
      final j = jsonDecode(exportLibraryFile(here.items, epoch.wall)) as Json;
      j['schemaVersion'] = libraryFileVersion + 1;
      expect(() => readLibraryFile(jsonEncode(j)), throwsA(isA<RuleError>()));
      expect(
        () => readLibraryFile(exportBackup(AppState.fresh(epoch), epoch)),
        throwsA(
          isA<RuleError>().having(
            (e) => e.message,
            'message',
            contains('backup'),
          ),
        ),
      );
    });

    test('same titles: keep both, replace or skip', () {
      final incoming = [
        song('z', 'amazing grace', words: 'New words'),
        song('y', 'Way Maker'),
      ];
      expect(libraryClashes(here, incoming), hasLength(1));
      var n = 0;
      String id() => 'new${n++}';
      final both = mergeLibrary(
        here,
        incoming,
        LibraryClash.keepBoth,
        newId: id,
        wall: 9,
      );
      expect(both.library.items, hasLength(4));
      final replace = mergeLibrary(
        here,
        incoming,
        LibraryClash.replace,
        newId: id,
        wall: 9,
      );
      expect(replace.library.items, hasLength(3));
      // The one here keeps its id (Today's plan still finds it) and takes
      // the file's words.
      expect(replace.library.byId('a')!.words, 'New words');
      expect(replace.replaced.single.words, 'A line');
      final skip = mergeLibrary(
        here,
        incoming,
        LibraryClash.skip,
        newId: id,
        wall: 9,
      );
      expect(skip.library.items.map((i) => i.title), [
        'Amazing Grace',
        'Holy, Holy, Holy',
        'Way Maker',
      ]);
    });

    test('an item that is here already by id clashes, whatever its title', () {
      final renamed = song('a', 'Amazing Grace (my words)');
      expect(libraryClashes(here, [renamed]), hasLength(1));
    });
  });

  group('older versions of the app', () {
    test('a library with none of the new things is saved as before', () {
      final a = AppState.fresh(epoch)
        ..lyrics = LyricsLibrary(items: [song('a', 'Plain')]);
      expect(a.toJson()['version'], 19);
      expect(
        (jsonDecode(exportBackup(a, epoch)) as Json)['schemaVersion'],
        lessThan(15),
      );
    });

    test(
      'tags, archived, sections, dates or a set make it a newer version',
      () {
        for (final item in [
          song('a', 'T', tags: ['hymn']),
          song('a', 'T', archived: true),
          LyricItem(
            id: 'a',
            kind: 'song',
            title: 'T',
            sections: const [LyricSection('Verse 1', 'x')],
          ),
          notice('a', until: '2026-12-01'),
          setOf('a', 'T', [passage('John 3:16-17', john)]),
        ]) {
          final a = AppState.fresh(epoch)
            ..lyrics = LyricsLibrary(items: [item]);
          final state = a.toJson();
          // An earlier version refuses saved state of a version it does not
          // know and keeps it, rather than dropping what it cannot read.
          expect(state['version'], 20, reason: item.toJson().toString());
          final back = AppState.fromJson(
            jsonDecode(jsonEncode(state)) as Json,
            now: epoch,
          );
          expect(back.lyrics.items.single.sameAs(item), isTrue);
          // A backup says it is newer, so an earlier version refuses it too
          // (it reads schema versions 1 to 14 only), and this one reads it.
          final raw = exportBackup(a, epoch);
          expect((jsonDecode(raw) as Json)['schemaVersion'], 15);
          expect(
            importBackup(raw, epoch).lyrics.items.single.sameAs(item),
            isTrue,
          );
        }
      },
    );

    test('a backup of the new version keeps the stock end screen rule', () {
      // Version 15 is newer than 14: a stock end screen chosen is kept.
      final a = AppState.fresh(epoch)
        ..defaults = DisplaySettings()
        ..lyrics = LyricsLibrary(
          items: [
            song('a', 'T', tags: ['x']),
          ],
        );
      final raw = exportBackup(a, epoch);
      expect((jsonDecode(raw) as Json)['schemaVersion'], 15);
      expect(importBackup(raw, epoch).defaults.end!.text, 'Hallelujah');
    });

    test('the sort and earlier versions stay on this device', () {
      final a = AppState.fresh(epoch)..slidesSort = 'name';
      final back = AppState.fromJson(
        jsonDecode(jsonEncode(a.toJson())) as Json,
        now: epoch,
      );
      expect(back.slidesSort, 'name');
      final data = (jsonDecode(exportBackup(a, epoch)) as Json)['data'] as Json;
      expect(data.containsKey('slidesSort'), isFalse);
      // Anything odd reads as the default.
      final odd = a.toJson()..['slidesSort'] = 'colour';
      expect(AppState.fromJson(odd, now: epoch).slidesSort, 'used');
    });
  });
}
