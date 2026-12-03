import 'dart:convert';
import 'dart:io';

import 'package:church_service_timer/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/look_edit.dart';

late Bible kjv;

LyricItem passage(String reference) {
  final r = kjv.read(reference);
  return LyricItem(
    id: 'p',
    kind: 'scripture',
    title: r.reference,
    version: r.version,
    verses: r.verses,
  );
}

ScripturePassage cut(String reference, [String mode = 'fill']) =>
    passage(reference).passageFor(mode)!;

/// The verse numbers each slide holds, as "9-10".
List<String> holds(ScripturePassage p) => [
  for (final c in p.cuts)
    c.first == c.last
        ? '${p.verses[c.first].verse}'
        : '${p.verses[c.first].verse}-${p.verses[c.last].verse}',
];

void main() {
  setUpAll(() {
    kjv = Bible.parse(
      utf8.decode(
        gzip.decode(File('assets/bible/kjv.txt.gz').readAsBytesSync()),
      ),
    );
  });

  group('the cut', () {
    test(
      'Fill the screen takes whole verses and never goes past the passage',
      () {
        // Two verses of 120 letters make 7 lines; a third would not fit.
        final p = cut('John 3:16-18');
        expect(holds(p), ['16-17', '18']);
        expect(p.cuts.last.last, p.verses.length - 1);
        // Verses of 140 to 170 letters are a slide each.
        expect(holds(cut('Zechariah 1:9-12')), ['9', '10', '11', '12']);
        for (final c in p.cuts) {
          expect(budgetLines(c.text), lessThanOrEqualTo(fillLines));
        }
        // A short passage is one slide, and never more than was asked for.
        expect(holds(cut('Psalm 23:1-3')), ['1-3']);
        expect(holds(cut('John 3:16')), ['16']);
        expect(cut('John 3:16').slides.single.text, isNot(contains('¹')));
      },
    );

    test('a whole chapter is cut into slides that each fit the budget', () {
      final p = cut('Psalm 23');
      expect(
        p.cuts.map((c) => c.last - c.first + 1).reduce((a, b) => a + b),
        6,
      );
      final covered = [
        for (final c in p.cuts) ...[c.first, c.last],
      ];
      expect(covered.first, 0);
      expect(covered.last, 5);
      for (final c in p.cuts) {
        expect(budgetLines(c.text), lessThanOrEqualTo(fillLines));
      }
    });

    test('One verse, Two and Three take that many, short of a chapter end', () {
      expect(holds(cut('Psalm 23', '1')), ['1', '2', '3', '4', '5', '6']);
      expect(holds(cut('Psalm 23', '2')), ['1-2', '3-4', '5-6']);
      expect(holds(cut('Psalm 23', '3')), ['1-3', '4-6']);
      // The last slide holds what is left.
      expect(holds(cut('Psalm 23:1-5', '2')), ['1-2', '3-4', '5']);
      // A slide never runs across a chapter.
      expect(holds(cut('John 3:35-4:2', '3')), ['35-36', '1-2']);
      expect(holds(cut('John 3:35-4:2', 'fill')), ['35-36', '1-2']);
    });

    test(
      'verse numbers are raised digits on a slide of several, not of one',
      () {
        final two = cut('Psalm 23:1-2', '2').slides.single.text;
        expect(two, startsWith('¹ The LORD is my shepherd'));
        expect(two, contains(' ² He maketh me'));
        expect(
          cut('Psalm 23:1-2', '1').slides.first.text,
          startsWith('The LORD'),
        );
      },
    );

    test('one verse too long for a slide is split at its punctuation', () {
      // Esther 8:9 is one of the longest verses in the Bible.
      final p = cut('Esther 8:9', 'fill');
      expect(p.cuts.length, greaterThan(1));
      for (final c in p.cuts) {
        expect(budgetLines(c.text), lessThanOrEqualTo(fillLines));
        expect(c.parts, p.cuts.length);
      }
      expect(
        p.cuts.map((c) => c.text).join(' ').replaceAll(RegExp(r'\s+'), ' '),
        kjv.verseAt('Esther', 8, 9)!.text,
      );
      expect(p.cuts.length, 3);
      expect(p.slides.map((s) => s.shown), [
        'verse 9 · 1 of 3',
        'verse 9 · 2 of 3',
        'verse 9 · 3 of 3',
      ]);
      // The same in One verse; with Two a pair is kept as a pair.
      expect(cut('Esther 8:9', '1').cuts.length, p.cuts.length);
    });

    test('the same passage cuts the same on every call', () {
      expect(holds(cut('Romans 8:18-39')), holds(cut('Romans 8:18-39')));
    });

    test('pasted text and other translations keep the slides they had', () {
      final pasted = LyricItem(
        id: 'n',
        kind: 'scripture',
        title: 'Romans 8:28',
        version: 'NLT',
        words: 'One part.\n\nAnother part.',
      );
      expect(pasted.passageFor('fill'), isNull);
      expect(pasted.slidesFor('3').map((s) => s.text), [
        'One part.',
        'Another part.',
      ]);
      // Verses of a translation that does not come with the app.
      final other = LyricItem(
        id: 'o',
        kind: 'scripture',
        title: 'John 3:16',
        version: 'NIV',
        verses: kjv.read('John 3:16').verses,
      );
      expect(other.passageFor('fill'), isNull);
      expect(other.slidesFor('fill').single.reference, 'John 3:16 · NIV');
      expect(other.slidesFor('fill').single.passage, isEmpty);
    });

    test('an item reports its slides by the choice and keeps them apart', () {
      final item = passage('Psalm 23');
      expect(item.slidesFor('1'), hasLength(6));
      expect(item.slidesFor('3'), hasLength(2));
      expect(item.slidesFor('fill').length, item.slides.length);
      expect(item.summaryFor('1'), 'KJV · 6 slides');
    });

    test(
      're-cutting keeps the slide that holds the verse that was showing',
      () {
        final item = passage('Romans 8:28-39');
        final two = item.passageFor('2')!;
        final slide = two.slideOf(8, 33)!;
        final anchor = two.anchorOf(slide);
        for (final mode in versesPerSlideChoices.keys) {
          final p = item.passageFor(mode)!;
          final i = p.slideOf(anchor.chapter, anchor.verse, anchor.part)!;
          final first = p.verses[p.cuts[i].first].verse;
          final last = p.verses[p.cuts[i].last].verse;
          expect(
            anchor.verse >= first && anchor.verse <= last,
            isTrue,
            reason: 'mode $mode slide $first-$last holds ${anchor.verse}',
          );
        }
        expect(item.passageFor('1')!.slideOf(8, 33), 5);
      },
    );
  });

  group('the setting', () {
    test('Verses per slide is saved, and missing or odd reads as Fill', () {
      const look = LyricsLook();
      expect(look.songs.versesPerSlide, 'fill');
      // Left out at the default, so an unchanged look is saved as before.
      expect(look.toJson().containsKey('versesPerSlide'), isFalse);
      final two = look.edited(versesPerSlide: '2');
      expect(two.toJson()['versesPerSlide'], '2');
      expect(LyricsLook.fromJson(two.toJson()).songs.versesPerSlide, '2');
      expect(LyricsLook.fromJson(const {}).songs.versesPerSlide, 'fill');
      expect(
        LyricsLook.fromJson({'versesPerSlide': 'forty'}).songs.versesPerSlide,
        'fill',
      );
      expect(
        LyricsLook.fromJson({'versesPerSlide': 3}).songs.versesPerSlide,
        'fill',
      );
    });

    test('it travels in a backup, and an old backup reads as Fill', () {
      final library = LyricsLibrary(
        look: const LyricsLook().edited(versesPerSlide: '3'),
      );
      expect(
        LyricsLibrary.fromJson(library.toJson()).look.songs.versesPerSlide,
        '3',
      );
      expect(library.toBackupJson()['look']['versesPerSlide'], '3');
      final old = library.toBackupJson();
      (old['look'] as Map).remove('versesPerSlide');
      expect(LyricsLibrary.fromJson(old).look.songs.versesPerSlide, 'fill');
    });
  });

  group('the footer', () {
    test('says the passage asked for and what is showing', () {
      final p = cut('John 3:16-18');
      expect(p.slides.map((s) => s.passage).toSet(), {'John 3:16-18 · KJV'});
      expect(p.slides.map((s) => s.shown), ['verses 16-17', 'verse 18']);
      // An older screen draws the reference, which names the verses showing.
      expect(p.slides.map((s) => s.reference), [
        'John 3:16-17 · KJV',
        'John 3:18 · KJV',
      ]);
      expect(cut('John 3:16').slides.single.shown, 'verse 16');
    });

    test(
      'a verse past the passage names the chapter and book when they change',
      () {
        final p = cut('John 3:35-36');
        final lastVerse = ScripturePlace.slide(p.cuts.length - 1);
        final next = p.step(lastVerse, 1, kjv)!;
        final slide = p.slideAt(next);
        expect(slide.beyond, isTrue);
        expect(slide.shown, 'verse 4:1');
        expect(slide.passage, 'John 3:35-36 · KJV');
        expect(slide.reference, 'John 4:1 · KJV');
        expect(slide.label, 'John 4:1');
        final q = cut('Malachi 4:6');
        final book = q.slideAt(q.step(const ScripturePlace.slide(0), 1, kjv)!);
        expect(book.shown, 'Matthew 1:1');
        expect(book.reference, 'Matthew 1:1 · KJV');
        final same = cut('Zechariah 1:9-10', '2');
        final more = same.slideAt(
          same.step(const ScripturePlace.slide(0), 1, kjv)!,
        );
        expect(more.shown, 'verse 11');
      },
    );

    test(
      'the wire form has the new fields only when there is something to say',
      () {
        final json = cut('John 3:16-17').slides.single.toJson();
        expect(json['passage'], 'John 3:16-17 · KJV');
        expect(json['shown'], 'verses 16-17');
        expect(json.containsKey('beyond'), isFalse);
        final plain = const LyricSlide(
          label: 'Verse 1',
          text: 'Words',
        ).toJson();
        expect(plain.keys, ['label', 'text']);
      },
    );
  });

  group('walking on past the passage', () {
    ScripturePlace? walk(ScripturePassage p, ScripturePlace from, int by) =>
        p.step(from, by, kjv);

    String shown(ScripturePassage p, ScripturePlace? at) =>
        p.slideAt(at!).reference;

    test(
      'Next goes slide by slide, then one verse at a time through the chapter',
      () {
        final p = cut('Zechariah 1:9-10', '1');
        var at = const ScripturePlace.slide(0);
        final seen = <String>[];
        for (var i = 0; i < 6; i++) {
          at = walk(p, at, 1)!;
          seen.add(shown(p, at));
        }
        expect(seen, [
          'Zechariah 1:10 · KJV',
          'Zechariah 1:11 · KJV',
          'Zechariah 1:12 · KJV',
          'Zechariah 1:13 · KJV',
          'Zechariah 1:14 · KJV',
          'Zechariah 1:15 · KJV',
        ]);
        expect(p.slideAt(at).beyond, isTrue);
      },
    );

    test('across a chapter and a book boundary', () {
      final p = cut('Zechariah 1:20-21');
      var at = walk(p, ScripturePlace.slide(p.cuts.length - 1), 1)!;
      expect(shown(p, at), 'Zechariah 2:1 · KJV');
      final q = cut('Malachi 4:5-6', '1');
      at = walk(q, const ScripturePlace.slide(1), 1)!;
      expect(shown(q, at), 'Matthew 1:1 · KJV');
      at = walk(q, at, 1)!;
      expect(shown(q, at), 'Matthew 1:2 · KJV');
      final r = cut('Jude 25', '1');
      at = walk(r, const ScripturePlace.slide(0), 1)!;
      expect(shown(r, at), 'Revelation 1:1 · KJV');
      final s = cut('Psalm 150:6');
      expect(
        shown(s, walk(s, const ScripturePlace.slide(0), 1)),
        'Proverbs 1:1 · KJV',
      );
    });

    test('Previous before the first slide goes back one verse at a time', () {
      final p = cut('John 4:1-2', '1');
      var at = walk(p, const ScripturePlace.slide(0), -1)!;
      expect(shown(p, at), 'John 3:36 · KJV');
      at = walk(p, at, -1)!;
      expect(shown(p, at), 'John 3:35 · KJV');
      final q = cut('Matthew 1:1');
      at = walk(q, const ScripturePlace.slide(0), -1)!;
      expect(shown(q, at), 'Malachi 4:6 · KJV');
    });

    test('and back into the passage from either side', () {
      final p = cut('Zechariah 1:9-10', '1');
      var at = walk(p, const ScripturePlace.slide(1), 1)!;
      expect(at.out, isNotNull);
      at = walk(p, at, 1)!;
      at = walk(p, at, -1)!;
      at = walk(p, at, -1)!;
      expect(at.slide, 1, reason: 'back on the last slide of the passage');
      final q = cut('Zechariah 1:9-10', '1');
      var before = walk(q, const ScripturePlace.slide(0), -1)!;
      expect(before.out!.after, isFalse);
      before = walk(q, before, -1)!;
      before = walk(q, before, 1)!;
      before = walk(q, before, 1)!;
      expect(before.slide, 0, reason: 'back on the first slide');
    });

    test('at the very start and end of the Bible there is nowhere to go', () {
      final end = cut('Revelation 22:21');
      expect(walk(end, const ScripturePlace.slide(0), 1), isNull);
      final start = cut('Genesis 1:1');
      expect(walk(start, const ScripturePlace.slide(0), -1), isNull);
      // Stepping on from the last verse of a book that ends the Bible.
      final near = cut('Revelation 22:20-21', '1');
      expect(walk(near, const ScripturePlace.slide(1), 1), isNull);
      expect(
        shown(near, walk(near, const ScripturePlace.slide(1), -1)),
        'Revelation 22:20 · KJV',
      );
    });

    test('without the Bible at hand the passage stops at its ends', () {
      final p = cut('John 3:16');
      expect(p.step(const ScripturePlace.slide(0), 1, null), isNull);
      expect(p.step(const ScripturePlace.slide(0), -1, null), isNull);
    });

    test('a long verse beyond the passage goes part by part', () {
      final p = cut('Esther 8:8', '1');
      var at = walk(p, ScripturePlace.slide(p.cuts.length - 1), 1)!;
      expect(p.slideAt(at).shown, 'verse 9 · 1 of 3');
      at = walk(p, at, 1)!;
      expect(p.slideAt(at).shown, 'verse 9 · 2 of 3');
      at = walk(p, at, 1)!;
      at = walk(p, at, 1)!;
      expect(p.slideAt(at).shown, 'verse 10');
      at = walk(p, at, -1)!;
      expect(p.slideAt(at).shown, 'verse 9 · 3 of 3');
    });
  });

  group('the Bible walk', () {
    test('verseAfter and verseBefore cross chapters and books', () {
      expect(kjv.verseAfter('John', 3, 36)!.verse.chapter, 4);
      expect(kjv.verseAfter('Genesis', 50, 26)!.book, 'Exodus');
      expect(kjv.verseBefore('Exodus', 1, 1)!.book, 'Genesis');
      expect(kjv.verseBefore('Genesis', 1, 1), isNull);
      expect(kjv.verseAfter('Revelation', 22, 21), isNull);
      expect(kjv.verseAfter('Nowhere', 1, 1), isNull);
    });
  });

  group('a number typed after a passage', () {
    BibleReading last(String reference) => kjv.read(reference);

    String? follow(String input, [String after = 'John 3:16-18']) =>
        followOnReference(input, last(after), kjv)?.reference;

    test(
      'a verse, a range or chapter:verse means the last passage\'s book',
      () {
        expect(follow('18'), 'John 3:18');
        expect(follow(' 18 '), 'John 3:18');
        expect(follow('18-20'), 'John 3:18-20');
        expect(follow('18–20'), 'John 3:18-20');
        expect(follow('4:2'), 'John 4:2');
        expect(follow('4:2-5'), 'John 4:2-5');
        expect(follow('1', 'Psalm 23:1-3'), 'Psalm 23:1');
        expect(follow('5', 'Psalm 119'), 'Psalm 119:5');
        // Still typing.
        expect(follow('18-'), 'John 3:18');
      },
    );

    test('it needs a last passage', () {
      expect(followOnReference('18', null, kjv), isNull);
    });

    test('anything else is searched as it always was', () {
      expect(follow('love'), isNull);
      expect(follow('john 3'), isNull);
      expect(follow('3 John'), isNull);
      expect(follow('18 love'), isNull);
      expect(follow(''), isNull);
      // A song's number, or a text, is not a verse of this chapter.
      expect(follow('250'), isNull);
      expect(follow('37'), isNull, reason: 'John 3 has 36 verses');
      expect(follow('4:99'), isNull);
      expect(follow('20-10'), isNull);
      expect(follow('30-40'), isNull);
      expect(follow('99:1'), isNull);
    });

    test('says what it understood', () {
      expect(
        followOnReference('18', last('John 3:16-18'), kjv)!.understood,
        'John 3:18',
      );
    });
  });
}
