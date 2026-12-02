/// The bottom band for verse words: its shape, the room it gives the words,
/// and the cut that makes songs and Bible passages fit it. Plain Dart; see
/// docs/LYRICS-DESIGN.md, "The bottom band (0.41)".
library;

import 'package:church_service_timer/domain/lyrics.dart';
import 'package:church_service_timer/domain/scripture_flow.dart';

/// Where the words of verses sit: across the screen, or in a band at the
/// bottom (for a church that shows the preacher on the screen).
const bandPlaceChoices = {'full': 'Full screen', 'band': 'Bottom band'};

/// How tall the band is, as a share of the screen's height.
const bandHeightChoices = {'third': 'A third', 'quarter': 'A quarter'};

/// How many lines of words the band holds.
const bandLineChoices = [2, 3];

/// The opacity of the band's dark panel, in whole percents. The step is
/// what a press of an arrow key on the slider is about.
const bandOpacityDefault = 75, bandOpacityStep = 5;

/// The plain green a video mixer keys out: the broadcast chroma green.
const bandGreen = 0xff00b140;

/// The smallest the band's words ever are, as a share of the screen's width
/// at 16:9: a quarter band with three lines would be smaller than this, so
/// it holds two. About three quarters of the smallest full-screen size.
const bandSmallest = .032;

/// How wide a letter of the King James text is in Roboto, in ems, with a
/// little to spare. The cut counts letters with it, once, so that every
/// screen shows the same words on the same slide.
const bandLetterEm = .52;

/// The room the band gives its words and its reference, as shares of the
/// screen's "16:9 width" (`min(width, height * 16 / 9)`): the same on every
/// shape of screen, which is why a slide cut once fits them all.
const bandPad = .025,
    bandRefWidth = .19,
    bandGap = .03,
    bandWordsWidth = .73,
    bandRefSize = .023,
    bandSubSize = .018,
    bandLineHeight = 1.25;

/// The band of one choice of height and lines.
class BandShape {
  /// A key of [bandHeightChoices].
  final String height;
  final int lines;
  const BandShape._(this.height, this.lines);

  /// The shape for [height] and [lines]; where that many lines would be
  /// smaller than the smallest size, one line fewer.
  factory BandShape.of(String height, int lines) {
    final h = bandHeightChoices.containsKey(height) ? height : 'third';
    var n = bandLineChoices.contains(lines) ? lines : 3;
    while (n > bandLineChoices.first &&
        BandShape._(h, n).fontSize < bandSmallest) {
      n--;
    }
    return BandShape._(h, n);
  }

  /// A key as [key] says it, or null for anything else.
  static BandShape? parse(String key) {
    final m = RegExp(r'^(third|quarter)([23])$').firstMatch(key);
    return m == null ? null : BandShape.of(m[1]!, int.parse(m[2]!));
  }

  /// The shape a cut mode asks for (`fill@third3`), or null for a mode
  /// that fills the screen.
  static BandShape? ofMode(String mode) {
    final at = mode.indexOf('@');
    return at < 0 ? null : parse(mode.substring(at + 1));
  }

  String get key => '$height$lines';

  /// The share of the screen's height the band takes.
  double get fraction => height == 'quarter' ? .25 : 1 / 3;

  /// The size of the words, as a share of the 16:9 width. Fixed: the band
  /// never searches for a size, and the words are cut to fit it. They take
  /// 72% of the band's height on a 16:9 screen.
  double get fontSize => fraction * 9 / 16 * .72 / (lines * bandLineHeight);

  /// Whether a quarter band with three lines would be below the smallest
  /// size (it is never made: see [BandShape.of]).
  static bool readable(String height, int lines) =>
      BandShape._(height, lines).fontSize >= bandSmallest;

  /// How many letters a line of the cut holds.
  int get charsPerLine => (bandWordsWidth / (fontSize * bandLetterEm)).floor();

  /// What a slide of this band may hold: the budget of the cut.
  FitBudget get budget => FitBudget(charsPerLine, lines);

  @override
  bool operator ==(Object other) => other is BandShape && other.key == key;
  @override
  int get hashCode => key.hashCode;
}

/// The Verses per slide choice [mode] with the band's shape after it
/// (`fill@third3`), or [mode] alone for the full screen. This is the key
/// every slide cut is made under.
String cutModeOf(String versesPerSlide, BandShape? band) =>
    band == null ? versesPerSlide : '$versesPerSlide@${band.key}';

/// The Verses per slide choice in a cut mode.
String versesOfMode(String mode) {
  final at = mode.indexOf('@');
  return at < 0 ? mode : mode.substring(0, at);
}

// ---- Songs and pasted words ---------------------------------------------------

/// [slides] cut to fit [band]: a slide that holds more lines than the band
/// (counting a long line as the lines it wraps to) becomes several, as even
/// as can be and cut between lines where it can. A slide that fits, and
/// one with no words (a title only), is kept.
List<LyricSlide> bandSlides(List<LyricSlide> slides, BandShape band) {
  final budget = band.budget;
  return [
    for (final s in slides)
      ...() {
        final parts = bandSplit(s.text, budget);
        if (parts.length < 2) return [s];
        return [
          for (var i = 0; i < parts.length; i++)
            s.copyWith(
              label: '${s.label} (${i + 1})',
              text: parts[i],
              // A Bible slide names what it shows, as a verse split in two
              // does: "verse 16 · 1 of 2".
              shown: s.shown.isEmpty
                  ? null
                  : '${s.shown} · ${i + 1} of ${parts.length}',
            ),
        ];
      }(),
  ];
}

/// [text] cut into parts that each fit [budget], between typed lines where
/// it can and otherwise at punctuation and words. Parts are of about the
/// same length. One part when it fits.
List<String> bandSplit(String text, FitBudget budget) {
  int weight(String line) => budgetLines(line, budget.chars);
  final lines = text.split('\n');
  final total = lines.fold<int>(0, (a, l) => a + weight(l));
  if (total <= budget.lines) return [text];
  // A typed line that is longer than the band is cut at its punctuation
  // first; every piece then fits alone.
  final pieces = [
    for (final l in lines)
      if (weight(l) <= budget.lines) l else ...splitLongVerse(l, budget),
  ];
  final weights = [for (final p in pieces) weight(p)];
  final sum = weights.fold<int>(0, (a, b) => a + b);
  // The fewest parts that each fit, and among those the most even: the
  // sum of the squares of the parts' lines is the least.
  final n = pieces.length;
  const none = 1 << 30;
  for (var k = (sum / budget.lines).ceil(); k <= n; k++) {
    // cost[j][i]: the best way to put the first i pieces in j parts.
    final cost = [for (var j = 0; j <= k; j++) List<int>.filled(n + 1, none)];
    final from = [for (var j = 0; j <= k; j++) List<int>.filled(n + 1, 0)];
    cost[0][0] = 0;
    for (var j = 1; j <= k; j++) {
      for (var i = j; i <= n; i++) {
        var load = 0;
        for (var start = i; start >= j; start--) {
          load += weights[start - 1];
          if (load > budget.lines) break;
          final before = cost[j - 1][start - 1];
          if (before == none) continue;
          if (before + load * load < cost[j][i]) {
            cost[j][i] = before + load * load;
            from[j][i] = start - 1;
          }
        }
      }
    }
    if (cost[k][n] == none) continue;
    final parts = <String>[];
    for (var j = k, i = n; j > 0; j--) {
      final start = from[j][i];
      parts.insert(0, pieces.sublist(start, i).join('\n'));
      i = start;
    }
    return parts;
  }
  return [for (final p in pieces) p];
}

// ---- What the band says beside the words --------------------------------------

/// The two lines at the band's left: what is being read (a passage or a
/// song) and where in it, "John 3:16-18" over "KJV · verse 16 · 1 of 2".
/// [slide] is what is showing, [title] the item's title, [song] whether it
/// is a song.
({String ref, String sub}) bandReference(
  LyricSlide slide,
  String title, {
  required bool song,
}) {
  if (song) return (ref: title.trim(), sub: slide.label);
  final passage = slide.passage.isNotEmpty ? slide.passage : slide.reference;
  final cut = passage.lastIndexOf(' · ');
  final ref = cut < 0 ? passage : passage.substring(0, cut);
  final version = cut < 0 ? '' : passage.substring(cut + 3);
  final sub = [
    if (version.isNotEmpty) version,
    if (slide.shown.isNotEmpty) slide.shown else slide.label,
  ].join(' · ');
  return (ref: ref.isEmpty ? title.trim() : ref, sub: sub);
}
