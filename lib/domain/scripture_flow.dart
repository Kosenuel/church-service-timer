/// Bible passages on the screens: how verses are cut into slides (Verses
/// per slide), how Next and Previous walk on past the ends of the passage,
/// what the footer says, and how a number typed after a passage is read.
/// See docs/LYRICS-DESIGN.md.
library;

import 'dart:math' as math;

import 'package:church_service_timer/domain/domain.dart';

/// The Verses per slide choices, in the order the Look row shows them. The
/// key is what is saved; `fill` is the default.
const versesPerSlideChoices = {
  'fill': 'Fill the screen',
  '1': 'One verse',
  '2': 'Two',
  '3': 'Three',
};

// ---- The budget that decides how many verses fit ---------------------------

/// How much a "Fill the screen" slide may hold. It is decided here, once,
/// by counting, and not by each screen measuring for itself, so every
/// screen cuts the same passage the same way and shows the same verses on
/// the same slide; a screen of another shape scales the words to fit.
///
/// The budget is the main slides screen (16:9) at the smallest text size
/// (S): the words get 86% of the width and, under the footer, 7 lines of
/// 1.22 spacing at 4.5% of the width, which at the average width of the
/// King James text in Roboto is about 40 letters across. 38 is used, a
/// little under, so a slide that fits by the count also fits when words
/// wrap early. (test/domain/scripture_flow_test.dart checks the count
/// against real measuring of the whole King James Bible.)
const fillLineChars = 38;
const fillLines = 7;

/// How much one slide may hold: [lines] lines of [chars] letters. Fill the
/// screen has [fillBudget]; the bottom band has its own (see [BandShape]).
class FitBudget {
  final int chars, lines;
  const FitBudget(this.chars, this.lines);
}

const fillBudget = FitBudget(fillLineChars, fillLines);

/// How many lines [text] takes wrapped at [chars] letters (the Fill the
/// screen line by default), a word never broken unless it alone is wider
/// than a line.
int budgetLines(String text, [int chars = fillLineChars]) {
  var lines = 1, used = 0;
  for (final word in text.split(RegExp(r'\s+'))) {
    if (word.isEmpty) continue;
    if (used == 0) {
      used = word.length;
    } else if (used + 1 + word.length <= chars) {
      used += 1 + word.length;
    } else {
      lines++;
      used = word.length;
    }
    while (used > chars) {
      lines++;
      used -= chars;
    }
  }
  return lines;
}

bool _fits(String text, [FitBudget budget = fillBudget]) =>
    budgetLines(text, budget.chars) <= budget.lines;

/// One slide's share of a passage: verses [first] to [last] (indexes into
/// the passage's verses) and, for one long verse split into parts, which
/// part this is.
class ScriptureCut {
  final int first, last, part, parts;
  final String text;
  const ScriptureCut(
    this.first,
    this.last,
    this.text, {
    this.part = 0,
    this.parts = 1,
  });
}

/// A verse too long for one slide, split at its punctuation into the
/// fewest parts that each fit, of about the same length.
List<String> splitLongVerse(String text, [FitBudget budget = fillBudget]) {
  if (_fits(text, budget)) return [text];
  final pieces = [
    for (final m in RegExp(r'[^.;:!?,]+[.;:!?,]*\s*').allMatches(text)) m[0]!,
  ];
  var n = math.max(2, (budgetLines(text, budget.chars) / budget.lines).ceil());
  // A band holds few lines, so a long verse may take more parts.
  for (final most = budget.lines >= fillLines ? 8 : 16; n <= most; n++) {
    final parts = _balanced(pieces, text.length, n);
    if (parts.length > 1 && parts.every((p) => _fits(p, budget))) return parts;
  }
  // A stretch with no punctuation to split at: split at words instead.
  final parts = <String>[];
  var current = '';
  for (final word in text.split(' ')) {
    final next = current.isEmpty ? word : '$current $word';
    if (current.isNotEmpty && !_fits(next, budget)) {
      parts.add(current);
      current = word;
    } else {
      current = next;
    }
  }
  if (current.isNotEmpty) parts.add(current);
  return parts;
}

/// [pieces] gathered into [n] parts of about the same length.
List<String> _balanced(List<String> pieces, int total, int n) {
  final parts = <String>[];
  var current = '', at = 0;
  for (final piece in pieces) {
    final middle = at + piece.length / 2;
    if (current.isNotEmpty &&
        parts.length < n - 1 &&
        middle > total * (parts.length + 1) / n) {
      parts.add(current.trim());
      current = '';
    }
    current += piece;
    at += piece.length;
  }
  if (current.trim().isNotEmpty) parts.add(current.trim());
  return parts;
}

/// [verses] cut into slides by [mode] (a key of [versesPerSlideChoices],
/// with the band's shape after it when the words go in the bottom band:
/// see [cutModeOf]).
///
/// Fill takes as many whole verses as the budget holds, never beyond the
/// end of [verses]; a number takes that many; neither crosses a chapter.
/// One verse too long for a slide is split at its punctuation. A slide of
/// several verses starts each with its number, as small raised digits.
///
/// In the band the budget is the band's lines (which hold much less), and
/// a number is "at most that many": a slide never holds more than the band
/// can show at its size, so the words never get smaller, and a verse that
/// does not fit alone is split also with Two and Three.
List<ScriptureCut> cutVerses(List<LyricVerse> verses, String mode) {
  final band = BandShape.ofMode(mode);
  final budget = band?.budget ?? fillBudget;
  final fixed = int.tryParse(versesOfMode(mode));
  String join(int a, int b) => b == a
      ? verses[a].text
      : [
          for (var i = a; i <= b; i++)
            '${superscriptNumber(verses[i].verse)} ${verses[i].text}',
        ].join(' ');
  final cuts = <ScriptureCut>[];
  var i = 0;
  while (i < verses.length) {
    var j = i;
    bool more() =>
        j + 1 < verses.length && verses[j + 1].chapter == verses[i].chapter;
    if (fixed != null) {
      while (more() &&
          j - i + 1 < fixed &&
          (band == null || _fits(join(i, j + 1), budget))) {
        j++;
      }
    } else if (_fits(verses[i].text, budget)) {
      while (more() && _fits(join(i, j + 1), budget)) {
        j++;
      }
    }
    if (j == i && (fixed == null || fixed == 1 || band != null)) {
      final parts = splitLongVerse(verses[i].text, budget);
      for (var p = 0; p < parts.length; p++) {
        cuts.add(ScriptureCut(i, i, parts[p], part: p, parts: parts.length));
      }
    } else {
      cuts.add(ScriptureCut(i, j, join(i, j)));
    }
    i = j + 1;
  }
  return cuts;
}

// ---- Beyond the passage ------------------------------------------------------

/// A verse the screens show that was not asked for: Next after the last
/// slide of a passage, or Previous before the first, goes on one verse at
/// a time, through the chapter and into the next chapter and book.
class OutVerse {
  /// The book as the Bible file names it ("Psalms").
  final String book;
  final LyricVerse verse;

  /// Which part of a long verse, and how many parts it has.
  final int part, parts;

  /// Whether it is after the end of the passage (else before its start).
  final bool after;
  const OutVerse(
    this.book,
    this.verse, {
    this.part = 0,
    this.parts = 1,
    required this.after,
  });
}

/// Where a passage's walk is: one of its slides, or a verse outside it.
class ScripturePlace {
  final int? slide;
  final OutVerse? out;
  const ScripturePlace.slide(int this.slide) : out = null;
  const ScripturePlace.out(OutVerse this.out) : slide = null;
}

/// A looked-up passage of the bundled Bible, cut into slides for one
/// Verses per slide choice, with the steps beyond it.
class ScripturePassage {
  /// The reference as asked ("Zechariah 1:9-12") and its translation.
  final String title, version;

  /// The book as the Bible file names it ("Psalms") and as a reference
  /// says it ("Psalm").
  final String book, name;
  final List<LyricVerse> verses;
  final String mode;
  ScripturePassage({
    required this.title,
    required this.version,
    required this.book,
    required this.verses,
    required this.mode,
  }) : name = singularBook(book);

  /// The passage a Bible verses item is, or null when it is not a looked-up
  /// passage of the bundled Bible (pasted text keeps the slides it has).
  static ScripturePassage? of(LyricItem item, String mode) {
    if (item.kind != 'scripture' ||
        item.verses.isEmpty ||
        !bundledBibleCodes.contains(item.version)) {
      return null;
    }
    final book = bibleBookOf(bookOfReference(item.title));
    if (book == null) return null;
    return ScripturePassage(
      title: item.title,
      version: item.version,
      book: book,
      verses: item.verses,
      mode: mode,
    );
  }

  late final List<ScriptureCut> cuts = cutVerses(verses, mode);

  /// What a slide of this cut may hold: the verses beyond the passage are
  /// cut to the same room.
  late final FitBudget budget = BandShape.ofMode(mode)?.budget ?? fillBudget;

  /// What the footer's left side says on every slide: "Zechariah 1:9-10 ·
  /// KJV".
  String get asked => '$title · $version';

  late final List<LyricSlide> slides = [for (final cut in cuts) _slide(cut)];

  LyricSlide _slide(ScriptureCut cut) {
    final vs = verses.sublist(cut.first, cut.last + 1);
    final range = verseRange(name, vs);
    return LyricSlide(
      label: cut.parts == 1 ? range : '$range (${cut.part + 1})',
      text: cut.text,
      reference: '$range · $version',
      passage: asked,
      shown: _shown(book, vs.first, vs.last, cut.part, cut.parts),
    );
  }

  /// The slide of a verse outside the passage.
  LyricSlide outSlide(OutVerse o) {
    final text = splitLongVerse(o.verse.text, budget)[o.part];
    final range = verseRange(singularBook(o.book), [o.verse]);
    return LyricSlide(
      label: o.parts == 1 ? range : '$range (${o.part + 1})',
      text: text,
      reference: '$range · $version',
      passage: asked,
      shown: _shown(o.book, o.verse, o.verse, o.part, o.parts),
      beyond: true,
    );
  }

  /// The footer's right side: "verses 9-10", "verse 11", "verse 2:1" (the
  /// chapter when it is not the passage's), "Malachi 1:1" (the book when
  /// it is not), with "· 1 of 2" for part of a long verse.
  String _shown(
    String inBook,
    LyricVerse a,
    LyricVerse b,
    int part,
    int parts,
  ) {
    final chapterShown =
        inBook != book ||
        verses.first.chapter != verses.last.chapter ||
        a.chapter != verses.first.chapter;
    String at(LyricVerse v) =>
        chapterShown ? '${v.chapter}:${v.verse}' : '${v.verse}';
    final words = inBook != book
        ? '${singularBook(inBook)} ${a.chapter}:${a.verse}'
        : a.verse == b.verse && a.chapter == b.chapter
        ? 'verse ${at(a)}'
        : 'verses ${at(a)}-${b.verse}';
    return parts > 1 ? '$words · ${part + 1} of $parts' : words;
  }

  /// The index of the slide that holds [chapter]:[verse] (part [part] of it
  /// when it was split and that part exists), or null when the passage
  /// does not hold it.
  int? slideOf(int chapter, int verse, [int part = 0]) {
    int? found;
    for (var i = 0; i < cuts.length; i++) {
      final c = cuts[i];
      final from = verses[c.first], to = verses[c.last];
      final holds =
          (chapter > from.chapter ||
              (chapter == from.chapter && verse >= from.verse)) &&
          (chapter < to.chapter ||
              (chapter == to.chapter && verse <= to.verse));
      if (!holds) continue;
      found ??= i;
      if (c.part == part) return i;
    }
    return found;
  }

  /// The verse a slide starts with, and which part of it: what is kept
  /// when the choice of Verses per slide changes.
  ({int chapter, int verse, int part}) anchorOf(int slide) {
    final c = cuts[slide];
    final v = verses[c.first];
    return (chapter: v.chapter, verse: v.verse, part: c.part);
  }

  /// Where Next ([by] 1) or Previous ([by] -1) goes from [from], or null
  /// where there is nowhere to go (the first or last verse of the Bible,
  /// or the Bible is not at hand).
  ScripturePlace? step(ScripturePlace from, int by, Bible? bible) {
    final out = from.out;
    if (out == null) {
      final to = from.slide! + by;
      if (to >= 0 && to < cuts.length) return ScripturePlace.slide(to);
      if (bible == null) return null;
      final edge = by > 0 ? verses.last : verses.first;
      final next = by > 0
          ? bible.verseAfter(book, edge.chapter, edge.verse)
          : bible.verseBefore(book, edge.chapter, edge.verse);
      return next == null ? null : _enter(next.book, next.verse, by, by > 0);
    }
    if (by > 0 && out.part + 1 < out.parts) {
      return ScripturePlace.out(
        OutVerse(
          out.book,
          out.verse,
          part: out.part + 1,
          parts: out.parts,
          after: out.after,
        ),
      );
    }
    if (by < 0 && out.part > 0) {
      return ScripturePlace.out(
        OutVerse(
          out.book,
          out.verse,
          part: out.part - 1,
          parts: out.parts,
          after: out.after,
        ),
      );
    }
    if (bible == null) return null;
    final next = by > 0
        ? bible.verseAfter(out.book, out.verse.chapter, out.verse.verse)
        : bible.verseBefore(out.book, out.verse.chapter, out.verse.verse);
    if (next == null) return null;
    // Back into the passage from either side.
    final back = out.after ? by < 0 : by > 0;
    if (back) {
      final edge = out.after ? verses.last : verses.first;
      if (next.book == book &&
          next.verse.chapter == edge.chapter &&
          next.verse.verse == edge.verse) {
        return ScripturePlace.slide(out.after ? cuts.length - 1 : 0);
      }
    }
    return _enter(next.book, next.verse, by, out.after);
  }

  /// Arrives at [verse]: its first part going forwards, its last going
  /// back.
  ScripturePlace _enter(String inBook, LyricVerse verse, int by, bool after) {
    final parts = splitLongVerse(verse.text, budget).length;
    return ScripturePlace.out(
      OutVerse(
        inBook,
        verse,
        part: by > 0 ? 0 : parts - 1,
        parts: parts,
        after: after,
      ),
    );
  }

  /// The slide at [place].
  LyricSlide slideAt(ScripturePlace place) =>
      place.out != null ? outSlide(place.out!) : slides[place.slide!];
}

// ---- A number typed after a passage -----------------------------------------

/// What typing just a verse, a range or chapter:verse after a passage
/// means, or null when it means nothing of the kind.
///
/// The rule: there is a last passage (one sent or readied), and the whole
/// text is only digits as `18`, `18-20`, `4:2` or `4:2-5`, and that verse
/// is in the Bible, in the last passage's book (and, for a bare verse or
/// range, its chapter). Anything else is searched as it always was, so a
/// word, a song's number such as `250` in a chapter that has 36 verses, or
/// text with a book name in it is never taken for a verse.
({String reference, String understood})? followOnReference(
  String input,
  BibleReading? last,
  Bible bible,
) {
  if (last == null) return null;
  final m = RegExp(
    r'^(?:(\d{1,3}):)?(\d{1,3})(?:\s*[-–]\s*(\d{1,3}))?\s*[-:]?$',
  ).firstMatch(input.trim());
  if (m == null) return null;
  final BibleReference was;
  try {
    was = parseBibleReference(last.reference);
  } on RuleError {
    return null;
  }
  final chapter = m[1] == null ? was.chapter : int.parse(m[1]!);
  final from = int.parse(m[2]!);
  final to = m[3] == null ? from : int.parse(m[3]!);
  if (to < from || bible.verseAt(was.book, chapter, from) == null) return null;
  if (bible.verseAt(was.book, chapter, to) == null) return null;
  final name = singularBook(was.book);
  final text = to == from ? '$name $chapter:$from' : '$name $chapter:$from-$to';
  return (reference: text, understood: text);
}
