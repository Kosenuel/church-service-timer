import 'dart:math' as math;

import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/deck_stage.dart';
import 'package:church_service_timer/lyrics/lyric_backgrounds.dart';
import 'package:church_service_timer/lyrics/loop_stage.dart';
import 'package:church_service_timer/lyrics/picture_stage.dart';
import 'package:church_service_timer/lyrics/slide_pictures.dart';
import 'package:church_service_timer/lyrics/video_stage.dart';
import 'package:church_service_timer/pairing/stage_colors.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/ui_tools.dart';
import 'package:flutter/material.dart';

/// The face slides are drawn in, as every stage screen.
const lyricFontFamily = 'Roboto';

/// The `lyrics` field of a stage picture, when the screen should show a
/// slide: present, readable, and no quick message to the stage on top
/// (a speaker always sees one). Null otherwise, and the screen shows what
/// it would without lyrics.
Json? stageLyrics(Json data) {
  final l = data['lyrics'];
  if (l is! Map || data['quickMessage'] is Map) return null;
  return Map<String, dynamic>.from(l);
}

/// The bottom band a slide's picture field asks for (`band`), checked: the
/// words of a song or a Bible passage in a band across the bottom instead
/// of across the screen. Null when the field has none (a screen of an
/// older version draws the words across the screen, as before), or when
/// the slide is not verse words.
class StageBand {
  final BandShape shape;

  /// How dark the band's panel is, 0 to 100.
  final int opacity;

  /// Whether it is drawn on plain green, for a video mixer.
  final bool green;

  /// The two lines at the band's left.
  final String ref, sub;
  const StageBand(this.shape, this.opacity, this.green, this.ref, this.sub);

  static StageBand? of(Json data) {
    final b = data['band'];
    if (b is! Map || data['black'] == true) return null;
    final kind = data['kind'];
    if ((kind != 'song' && kind != 'scripture') || data['pic'] is Map) {
      return null;
    }
    final h = b['h'], lines = b['lines'], op = b['op'];
    String line(Object? v) => v is String ? lyricShownLine(v) : '';
    return StageBand(
      BandShape.of(
        bandHeightChoices.containsKey(h) ? '$h' : 'third',
        lines is int ? lines : 3,
      ),
      op is num ? op.round().clamp(0, 100) : bandOpacityDefault,
      b['green'] == true,
      line(b['ref']),
      line(b['sub']),
    );
  }
}

/// The copyright line under the first slide of a song (`credit`): the
/// writers, copyright and CCLI numbers as one line, drawn small along the
/// bottom. Null when the field has none (a screen of an older version never
/// shows it), or the slide is not song words.
String? stageCredit(Json data) {
  final c = data['credit'];
  if (c is! String || c.trim().isEmpty || data['black'] == true) return null;
  if (data['kind'] != 'song' || data['pic'] is Map || data['deck'] is Map) {
    return null;
  }
  return c.trim();
}

/// Where and how large the copyright line is on a screen of [size]: its
/// type (a share of the 16:9 width, never under [creditSmallest] pixels
/// except on a small preview), the space under it and the lines it may take.
({double font, double margin, int lines, double height}) creditGeometry(
  Size size,
  String text,
  double width,
) {
  final u = math.min(size.width, size.height * 16 / 9);
  final font = size.width >= 320
      ? math.max(creditSmallest, u * creditSize)
      : u * creditSize;
  final margin = math.max(size.width >= 320 ? 6.0 : 2.0, u * creditMargin);
  final lines = creditNarrow(u) ? 3 : 2;
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: lyricTextStyle(font, FontWeight.w400, Colors.white, const [], 1.3),
    ),
    textDirection: TextDirection.ltr,
    maxLines: lines,
    ellipsis: '…',
    textScaler: TextScaler.noScaling,
  )..layout(maxWidth: math.max(1, width));
  final height = painter.height;
  painter.dispose();
  return (font: font, margin: margin, lines: lines, height: height);
}

/// The colours of a slide's words: light on the dark backgrounds, dark on
/// Linen, and the drop shadow that keeps them readable.
class LyricInk {
  final Color text, accent, detail;
  final List<Shadow> shadows;
  const LyricInk(this.text, this.accent, this.detail, this.shadows);

  /// The shadow behind light words: a soft wide one that lifts them off the
  /// picture and a tight, slightly lower and darker one that keeps the
  /// edges crisp on a bright part of it. Everything is a fraction of the
  /// stage's [width], so it looks the same on a phone and on a hall screen.
  static List<Shadow> shadowFor(double width) => [
    Shadow(
      color: const Color(0xb3000000),
      offset: Offset(0, width * .0035),
      blurRadius: width * .021,
    ),
    Shadow(
      color: const Color(0xed000000),
      offset: Offset(0, width * .0017),
      blurRadius: width * .0046,
    ),
  ];

  /// [shadow] is the Look's Drop shadow. Dark words on Linen have none
  /// either way: a dark shadow under them only smudges, and the paper is
  /// already plain.
  static LyricInk of(String background, double width, {bool shadow = true}) =>
      lyricDarkInkBackgrounds.contains(background)
      ? const LyricInk(
          Color(0xff1b2420),
          Color(0xff7a4e0c),
          Color(0xff4a524c),
          [],
        )
      : LyricInk(
          Colors.white,
          const Color(0xfff5d88c),
          const Color(0xe6ffffff),
          shadow ? shadowFor(width) : const [],
        );
}

/// One run of words on a slide and how large it is beside the others.
class LyricBlock {
  final String text;
  final double scale;
  final FontWeight weight;
  final Color Function(LyricInk ink) color;

  /// The space after it, in the slide's font size.
  final double gap;

  /// For a Bible slide's footer: a second line of words on the right of
  /// the same line, [text] on the left. Where both do not fit on one line
  /// the right one goes under the left.
  final String? aside;
  const LyricBlock(
    this.text, {
    this.scale = 1,
    this.weight = FontWeight.w500,
    required this.color,
    this.gap = 0,
    this.aside,
  });
}

/// The blocks a slide's picture field makes.
List<LyricBlock> lyricBlocks(Json slide) {
  final kind = slide['kind'], text = '${slide['text'] ?? ''}';
  final title = '${slide['title'] ?? ''}', detail = '${slide['detail'] ?? ''}';
  final reference = '${slide['reference'] ?? ''}';
  Color main(LyricInk i) => i.text;
  if (kind == 'announcement') {
    return [
      if (title.isNotEmpty)
        LyricBlock(
          title,
          scale: 1.35,
          weight: FontWeight.w700,
          color: (i) => i.accent,
          gap: text.isEmpty && detail.isEmpty ? 0 : .55,
        ),
      if (text.isNotEmpty)
        LyricBlock(text, color: main, gap: detail.isEmpty ? 0 : .6),
      if (detail.isNotEmpty)
        LyricBlock(
          detail,
          scale: .62,
          color: (i) => i.accent,
          weight: FontWeight.w500,
        ),
    ];
  }
  // A Bible slide from a version that sends the footer in two parts: the
  // passage that was asked for, and what is showing. An older host sends
  // only the reference (the verses showing), which is drawn alone.
  final passage = '${slide['passage'] ?? ''}',
      shown = '${slide['shown'] ?? ''}';
  final twoParts = passage.isNotEmpty && shown.isNotEmpty;
  return [
    if (text.isNotEmpty)
      LyricBlock(
        text,
        color: main,
        gap: reference.isEmpty && !twoParts ? 0 : .7,
      ),
    if (twoParts)
      LyricBlock(
        passage,
        aside: shown,
        scale: .55,
        color: (i) => i.accent,
        weight: FontWeight.w500,
      )
    else if (reference.isNotEmpty)
      LyricBlock(
        reference,
        scale: .55,
        color: (i) => i.accent,
        weight: FontWeight.w500,
      ),
  ];
}

final _raised = RegExp('[⁰¹²³⁴⁵⁶⁷⁸⁹]+');
const _plainDigits = {
  '⁰': '0',
  '¹': '1',
  '²': '2',
  '³': '3',
  '⁴': '4',
  '⁵': '5',
  '⁶': '6',
  '⁷': '7',
  '⁸': '8',
  '⁹': '9',
};

/// A line of words as spans: verse numbers, sent as raised digits, are
/// drawn as small digits in [number] (Roboto has no raised 4 to 9).
TextSpan lyricLine(String line, TextStyle style, {Color? number}) {
  if (!_raised.hasMatch(line)) return TextSpan(text: line, style: style);
  final spans = <InlineSpan>[];
  var at = 0;
  for (final m in _raised.allMatches(line)) {
    if (m.start > at) spans.add(TextSpan(text: line.substring(at, m.start)));
    spans.add(
      TextSpan(
        text: m[0]!.split('').map((c) => _plainDigits[c]).join(),
        style: TextStyle(
          // The font's own numerator figures: small and raised, as a
          // verse number is printed.
          fontSize: (style.fontSize ?? 14) * 1.0,
          fontWeight: FontWeight.w700,
          color: number,
          fontFeatures: const [FontFeature.numerators()],
        ),
      ),
    );
    at = m.end;
  }
  if (at < line.length) spans.add(TextSpan(text: line.substring(at)));
  return TextSpan(style: style, children: spans);
}

/// How a slide's words are laid out: the font size, and for each typed
/// line the width it is wrapped to, so a line that must wrap is wrapped
/// into lines of nearly the same length.
class LyricFit {
  final double size;
  final List<List<double>> widths;

  /// For each block with an [LyricBlock.aside], whether both parts fit on
  /// one line at this size (false for every other block).
  final List<bool> besides;
  const LyricFit(this.size, this.widths, [this.besides = const []]);
}

final _fits = <String, LyricFit>{};

/// The largest size, up to [most], at which [blocks] fit [room]: every
/// line fits across without a word broken, and all fit the height.
LyricFit fitLyricBlocks(
  List<LyricBlock> blocks,
  Size room, {
  required double most,
  required double lineHeight,
  TextAlign align = TextAlign.center,
}) {
  final key =
      '${blocks.map((b) => '${b.text}|${b.aside}|${b.scale}|${b.weight.value}|${b.gap}').join('§')}#${room.width.round()}x${room.height.round()}#${most.round()}#$lineHeight';
  final known = _fits.remove(key);
  if (known != null) return _fits[key] = known;

  TextPainter painter(String line, double size, FontWeight weight) =>
      TextPainter(
        text: lyricLine(
          line,
          lyricTextStyle(size, weight, Colors.white, const [], lineHeight),
        ),
        textDirection: TextDirection.ltr,
        textAlign: align,
        textScaler: TextScaler.noScaling,
      );

  // A footer of two parts: both on one line, a gap of one letter's width
  // between them, or the second under the first. Null if a word is too
  // wide; otherwise the height, and whether they sit side by side.
  (double, bool)? asideHeight(LyricBlock b, double s) {
    final left = painter(b.text, s, b.weight)..layout(maxWidth: room.width);
    final right = painter(b.aside!, s, b.weight)..layout(maxWidth: room.width);
    final wide =
        left.minIntrinsicWidth > room.width + .5 ||
        right.minIntrinsicWidth > room.width + .5;
    final beside =
        left.maxIntrinsicWidth + right.maxIntrinsicWidth + s <= room.width;
    final h = beside
        ? math.max(left.height, right.height)
        : left.height + right.height;
    left.dispose();
    right.dispose();
    return wide ? null : (h, beside);
  }

  // The height the blocks take at [size], or null if a word is too wide
  // (or, with [whole], if any typed line would have to wrap).
  double? height(double size, {bool whole = false}) {
    var total = 0.0;
    for (final b in blocks) {
      final s = size * b.scale;
      if (b.aside != null) {
        final a = asideHeight(b, s);
        if (a == null) return null;
        total += a.$1 + b.gap * size;
        continue;
      }
      for (final line in b.text.split('\n')) {
        final p = painter(line.isEmpty ? ' ' : line, s, b.weight)
          ..layout(maxWidth: room.width);
        final wide =
            (whole ? p.maxIntrinsicWidth : p.minIntrinsicWidth) >
            room.width + .5;
        total += p.height;
        p.dispose();
        if (wide) return null;
      }
      total += b.gap * size;
    }
    return total;
  }

  double largest({bool whole = false}) {
    bool fits(double size) {
      final h = height(size, whole: whole);
      return h != null && h <= room.height;
    }

    var lo = 2.0, hi = math.max(lo, most);
    if (fits(hi)) return hi;
    for (var i = 0; i < 16; i++) {
      final mid = (lo + hi) / 2;
      if (fits(mid)) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  // Each typed line on a line of its own reads best, as the words were
  // written; it is kept when it costs no more than a fifth of the size.
  // Otherwise lines wrap, evenly.
  final any = largest(), whole = largest(whole: true);
  final size = whole >= any * .8 ? whole : any;
  // Each line that wraps, at the narrowest width that keeps its number
  // of lines: the lines come out even.
  final widths = <List<double>>[];
  final besides = <bool>[];
  for (final b in blocks) {
    final s = size * b.scale;
    final row = <double>[];
    if (b.aside != null) {
      besides.add(asideHeight(b, s)?.$2 ?? false);
      widths.add([room.width]);
      continue;
    }
    besides.add(false);
    for (final line in b.text.split('\n')) {
      final p = painter(line.isEmpty ? ' ' : line, s, b.weight)
        ..layout(maxWidth: room.width);
      final lines = p.computeLineMetrics().length;
      var width = room.width;
      if (lines > 1) {
        var a = math.max(p.minIntrinsicWidth, room.width / lines),
            z = room.width;
        for (var i = 0; i < 12; i++) {
          final mid = (a + z) / 2;
          p.layout(maxWidth: mid);
          if (p.computeLineMetrics().length <= lines) {
            z = mid;
          } else {
            a = mid;
          }
        }
        width = math.min(room.width, z + 1);
      }
      p.dispose();
      row.add(width);
    }
    widths.add(row);
  }
  final fit = LyricFit(size, widths, besides);
  _fits[key] = fit;
  while (_fits.length > 64) {
    _fits.remove(_fits.keys.first);
  }
  return fit;
}

TextStyle lyricTextStyle(
  double size,
  FontWeight weight,
  Color color,
  List<Shadow> shadows,
  double lineHeight,
) => TextStyle(
  // Not the app's text style: its letter spacing would make the words
  // wider than they were measured.
  inherit: false,
  fontFamily: lyricFontFamily,
  fontSize: size,
  height: lineHeight,
  fontWeight: weight,
  letterSpacing: 0,
  wordSpacing: 0,
  color: color,
  shadows: shadows,
);

/// The room the words of a slide have on a screen of [size]: clear of the
/// edges and of the countdown chip; on a tall screen they are sized as if
/// it were 16:9, so they never tower over a narrow width.
Size lyricRoom(Size size) {
  final padX = size.width * .07,
      padY = math.min(size.width * .06, size.height * .1);
  return Size(
    math.max(1, size.width - padX * 2),
    math.max(1, size.height - padY * 2),
  );
}

/// The largest the words may be on a screen of [size] for the text size
/// [key] (`s`, `m` or `l`).
double lyricMostSize(Size size, Object? key) =>
    math.min(size.width, size.height * 16 / 9) *
    switch (key) {
      's' => .045,
      'l' => .064,
      _ => .054,
    };

/// A lyric slide as every screen draws it: the background, the Dim layer,
/// the words as large as fit, and the countdown chip. [data] is the
/// picture's `lyrics` field.
class LyricStage extends StatelessWidget {
  final Json data;
  final bool stale;

  /// How far a bottom band is lifted off the bottom edge, to make room for
  /// a cue band and the scrolling notice there: they are never drawn over
  /// the words. Only the band uses it.
  final double bandLift;
  const LyricStage({
    super.key,
    required this.data,
    this.stale = false,
    this.bandLift = 0,
  });

  @override
  Widget build(BuildContext context) {
    if (data['black'] == true) {
      // Black is plain green where the band is sent over green, so the
      // mixer shows the camera alone.
      return ColoredBox(
        key: ValueKey(
          data['blackGreen'] == true ? 'lyric-green' : 'lyric-black',
        ),
        color: data['blackGreen'] == true
            ? const Color(bandGreen)
            : Colors.black,
        child: const SizedBox.expand(),
      );
    }
    if (data['pic'] is! Map) return _build(context);
    // A paired screen is sent the picture once, beside the picture of the
    // screen; it draws the words until the copy is here.
    return ValueListenableBuilder<int>(
      valueListenable: SlidePictureImages.arrived,
      builder: (context, _, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final bg = '${data['bg'] ?? 'black'}';
    final dark = lyricDarkInkBackgrounds.contains(bg);
    final dim = dark
        ? 0
        : ((data['dim'] as num?)?.toDouble() ?? 70).clamp(0, 90) / 100;
    final moving = data['motion'] != false && !reduceAppMotion(context);
    final chip = data['chip'] is String ? data['chip'] as String : null;
    // A slide made in the slide editor: drawn by its layout, and kept as one
    // picture through its points shown one at a time, which appear in place.
    final deck = stageDeck(data);
    // The countdown slide of the pre-service loop.
    final count = data['count'] is Map ? data['count'] as Map : null;
    final corner = data['corner'] is String ? data['corner'] as String : '';
    final pic = stagePicture(data);
    final boxed = pic != null && deck?['layout'] == 'picture';
    // A picture full screen: as it is, not dimmed, no words over it.
    final whole = pic != null && !boxed;
    // A video over it, where this screen plays videos; everywhere else its
    // first frame, which is [pic].
    final vid = whole && StageVideoPlayback.of(context)
        ? stageVid(data['vid'])
        : null;
    final band = deck == null && !whole ? StageBand.of(data) : null;
    final credit = deck == null && !whole ? stageCredit(data) : null;
    return LayoutBuilder(
      builder: (context, space) {
        final size = space.biggest;
        final ink = LyricInk.of(
          bg,
          size.width,
          shadow: data['shadow'] != false,
        );
        if (band != null) {
          return _band(context, band, size, bg, dim, chip, credit);
        }
        if (whole) {
          return Stack(
            key: const ValueKey('lyric-stage'),
            fit: StackFit.expand,
            children: [
              FreshSwitcher(
                duration: reduceAppMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 260),
                // A video plays only on the screen the congregation sees,
                // and is one view while it plays: Fit or Fill, Loop or
                // Sound change it in place, never start it again.
                child: KeyedSubtree(
                  key: ValueKey(
                    vid != null
                        ? 'vid|${vid.id}'
                        : 'pic|${pic['id']}|${pic['fit']}',
                  ),
                  child: Opacity(
                    opacity: stale ? .4 : 1,
                    child: vid != null
                        ? StageVideoView(pic: pic, vid: vid)
                        : SlidePictureView(pic: pic),
                  ),
                ),
              ),
              if (chip != null)
                Positioned(
                  right: size.width * .024,
                  top: size.width * .024,
                  child: _chip(chip, data['chipOver'] == true, size.width),
                ),
            ],
          );
        }
        return Stack(
          key: const ValueKey('lyric-stage'),
          fit: StackFit.expand,
          children: [
            LyricBackground(
              id: bg,
              moving: moving,
              picture: data['picture'] is String
                  ? data['picture'] as String
                  : null,
            ),
            if (dim > 0)
              ColoredBox(color: Colors.black.withValues(alpha: dim.toDouble())),
            FreshSwitcher(
              duration: reduceAppMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 260),
              child: KeyedSubtree(
                key: ValueKey(
                  // The countdown slide is one picture as its time counts;
                  // it changes only to Starting soon.
                  count != null
                      ? 'count|${data['key']}|${count['time'] == null}'
                      : deck != null
                      ? '${'${data['key']}'.split(':').first}|${deck['part']}|${deck['heading']}|${deck['points']}|${deck['text']}|${deck['size']}|${deck['upDown']}|${data['align']}'
                      : '${data['key']}|${data['text']}|${data['title']}|${data['shown']}',
                ),
                child: Opacity(
                  opacity: stale ? .4 : 1,
                  child: count != null
                      ? LoopCountWords(count: count, size: size, ink: ink)
                      : boxed
                      ? DeckPictureBox(
                          pic: pic,
                          caption: '${deck!['caption'] ?? ''}',
                          size: size,
                          across: '${data['align'] ?? 'center'}',
                          style: (s) => lyricTextStyle(
                            s,
                            FontWeight.w500,
                            ink.text,
                            ink.shadows,
                            1.25,
                          ),
                        )
                      : deck != null
                      ? DeckWords(
                          deck: deck,
                          size: size,
                          ink: ink,
                          across: '${data['align'] ?? 'center'}',
                        )
                      : _words(size, ink, credit),
                ),
              ),
            ),
            if (credit != null) _creditLine(context, credit, size, ink, 0),
            if (corner.isNotEmpty)
              DeckCorner(name: corner, size: size, ink: ink),
            if (chip != null)
              Positioned(
                right: size.width * .024,
                top: size.width * .024,
                child: _chip(chip, data['chipOver'] == true, size.width),
              ),
          ],
        );
      },
    );
  }

  /// The words in a band across the bottom, over the background (dimmed as
  /// ever) or plain green. The words are a fixed size, the same share of the
  /// screen's 16:9 width on every screen, because the cut was made for it
  /// (see [BandShape]); nothing is measured and nothing moves but the
  /// cross-fade between slides.
  Widget _band(
    BuildContext context,
    StageBand band,
    Size size,
    String bg,
    num dim,
    String? chip,
    String? credit,
  ) {
    final u = math.min(size.width, size.height * 16 / 9);
    final height = band.shape.fraction * size.height;
    // The panel is dark, so the words on it are light, unless the panel is
    // faint over Linen, whose words are dark. On green there is no panel.
    final faint = !band.green && band.opacity < 50;
    final ink = LyricInk.of(
      lyricDarkInkBackgrounds.contains(bg) && faint ? bg : 'black',
      size.width,
      shadow: data['shadow'] != false,
    );
    final fs = band.shape.fontSize * u;
    final words = '${data['text'] ?? ''}';
    final refStyle = lyricTextStyle(
      bandRefSize * u,
      FontWeight.w500,
      ink.accent,
      ink.shadows,
      1.3,
    );
    final subStyle = lyricTextStyle(
      bandSubSize * u,
      FontWeight.w400,
      ink.text.withValues(alpha: .75),
      ink.shadows,
      1.3,
    );
    return Stack(
      key: const ValueKey('lyric-stage'),
      fit: StackFit.expand,
      children: [
        if (band.green)
          const ColoredBox(
            key: ValueKey('lyric-green'),
            color: Color(bandGreen),
          )
        else ...[
          LyricBackground(
            id: bg,
            moving: data['motion'] != false && !reduceAppMotion(context),
            picture: data['picture'] is String
                ? data['picture'] as String
                : null,
          ),
          if (dim > 0)
            ColoredBox(color: Colors.black.withValues(alpha: dim.toDouble())),
        ],
        Positioned(
          left: 0,
          right: 0,
          bottom: bandLift,
          height: height,
          child: Stack(
            key: const ValueKey('lyric-band'),
            fit: StackFit.expand,
            children: [
              if (!band.green && band.opacity > 0)
                ColoredBox(
                  key: const ValueKey('lyric-band-panel'),
                  color: Colors.black.withValues(alpha: band.opacity / 100),
                ),
              Center(
                child: SizedBox(
                  width: u,
                  height: height,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: bandPad * u,
                      vertical: bandPad * u * .8,
                    ),
                    child: FreshSwitcher(
                      duration: reduceAppMotion(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 260),
                      child: KeyedSubtree(
                        key: ValueKey(
                          '${data['key']}|$words|${band.ref}|${band.sub}',
                        ),
                        child: Opacity(
                          opacity: stale ? .4 : 1,
                          child: Row(
                            children: [
                              SizedBox(
                                width: bandRefWidth * u,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: SizedBox(
                                    width: bandRefWidth * u,
                                    child: Column(
                                      key: const ValueKey('lyric-band-ref'),
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (band.ref.isNotEmpty)
                                          Text(
                                            band.ref,
                                            maxLines: 3,
                                            overflow: TextOverflow.ellipsis,
                                            textScaler: TextScaler.noScaling,
                                            style: refStyle,
                                          ),
                                        if (band.sub.isNotEmpty)
                                          Text(
                                            band.sub,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            textScaler: TextScaler.noScaling,
                                            style: subStyle,
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(width: bandGap * u),
                              SizedBox(
                                width: bandWordsWidth * u,
                                child: FittedBox(
                                  // Never needed when the cut is right; a
                                  // last guard against overflow.
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: SizedBox(
                                    width: bandWordsWidth * u,
                                    child: Text.rich(
                                      key: const ValueKey('lyric-band-words'),
                                      style: const TextStyle(
                                        letterSpacing: 0,
                                        wordSpacing: 0,
                                      ),
                                      lyricLine(
                                        words,
                                        lyricTextStyle(
                                          fs,
                                          FontWeight.w500,
                                          ink.text,
                                          ink.shadows,
                                          bandLineHeight,
                                        ),
                                        number: ink.accent,
                                      ),
                                      textScaler: TextScaler.noScaling,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        // The copyright line sits just above the band, clear of it.
        // (Not over plain green: the mixer keys the green away.)
        if (credit != null && !band.green)
          _creditLine(
            context,
            credit,
            size,
            LyricInk.of(bg, size.width, shadow: data['shadow'] != false),
            bandLift + height,
          ),
        if (chip != null)
          Positioned(
            right: size.width * .024,
            top: size.width * .024,
            child: _chip(chip, data['chipOver'] == true, size.width),
          ),
      ],
    );
  }

  /// The copyright line, small along the bottom, [lift] up from the bottom
  /// edge (above a band). It keeps the slide's alignment and fades with the
  /// slide. Never smaller than [creditSmallest] on a screen this size.
  Widget _creditLine(
    BuildContext context,
    String text,
    Size size,
    LyricInk ink,
    double lift,
  ) {
    final room = lyricRoom(size);
    final g = creditGeometry(size, text, room.width);
    final align = data['align'] == 'left'
        ? TextAlign.left
        : data['align'] == 'right'
        ? TextAlign.right
        : TextAlign.center;
    return Positioned(
      left: (size.width - room.width) / 2,
      width: room.width,
      bottom: lift + g.margin,
      child: FreshSwitcher(
        duration: reduceAppMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 260),
        child: KeyedSubtree(
          key: ValueKey('credit|${data['key']}|$text'),
          child: Opacity(
            opacity: stale ? .4 : 1,
            child: Text(
              text,
              key: const ValueKey('lyric-credit'),
              maxLines: g.lines,
              overflow: TextOverflow.ellipsis,
              textAlign: align,
              textScaler: TextScaler.noScaling,
              style: lyricTextStyle(
                g.font,
                FontWeight.w400,
                ink.detail,
                ink.shadows,
                1.3,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _chip(String text, bool over, double width) => DecoratedBox(
    key: const ValueKey('lyric-chip'),
    decoration: BoxDecoration(
      // In overtime the chip turns the stage's red with dark ink, as the
      // countdown's own screen does, so it is plain to see over any slide.
      color: over ? StageColors.overtimeRed : const Color(0x99000000),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: width * .02,
        vertical: width * .007,
      ),
      child: Text(
        text,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          inherit: false,
          letterSpacing: 0,
          fontFamily: lyricFontFamily,
          color: over ? StageColors.overtimeInk : Colors.white,
          fontSize: math.max(10, width * .03),
          fontWeight: over ? FontWeight.w700 : FontWeight.w500,
          fontFeatures: const [FontFeature.tabularFigures()],
          height: 1.2,
        ),
      ),
    ),
  );

  /// A footer of two parts: the passage asked for on the left, what is
  /// showing on the right, or one under the other where they do not fit
  /// side by side at this size.
  Widget _footer(
    LyricBlock b,
    LyricFit fit,
    int at,
    LyricInk ink,
    TextAlign align,
    double width,
    double lineHeight,
  ) {
    Text part(String text, TextAlign a) => Text.rich(
      style: const TextStyle(letterSpacing: 0, wordSpacing: 0),
      lyricLine(
        text,
        lyricTextStyle(
          fit.size * b.scale,
          b.weight,
          b.color(ink),
          ink.shadows,
          lineHeight,
        ),
      ),
      textAlign: a,
      textScaler: TextScaler.noScaling,
    );
    final beside = at < fit.besides.length && fit.besides[at];
    return SizedBox(
      key: const ValueKey('lyric-footer'),
      width: width,
      child: beside
          ? Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                part(b.text, TextAlign.left),
                part(b.aside!, TextAlign.right),
              ],
            )
          : Column(
              crossAxisAlignment: align == TextAlign.left
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: [part(b.text, align), part(b.aside!, align)],
            ),
    );
  }

  Widget _words(Size size, LyricInk ink, [String? credit]) {
    final blocks = lyricBlocks(data);
    if (blocks.isEmpty) return const SizedBox.expand();
    final base = lyricRoom(size);
    final padX = (size.width - base.width) / 2,
        padY = (size.height - base.height) / 2;
    // The copyright line takes the bottom of the screen: the words keep
    // clear of it, which only costs them size when the line is taller than
    // the margin they leave anyway.
    var under = 0.0;
    if (credit != null) {
      final g = creditGeometry(size, credit, base.width);
      under = math.max(0.0, g.height + g.margin * 2 - padY);
    }
    // A Bible slide often fills the height, and its first line is a long
    // one, so with the countdown chip in the corner it is set a little
    // lower, clear of the chip. (Songs and announcements keep their room.)
    final clear = data['kind'] == 'scripture' && data['chip'] is String
        ? math.max(0.0, size.width * .08 - padY)
        : 0.0;
    final room = Size(base.width, math.max(1, base.height - clear - under));
    final most = lyricMostSize(size, data['size']);
    final left = data['align'] == 'left', right = data['align'] == 'right';
    final align = left
        ? TextAlign.left
        : right
        ? TextAlign.right
        : TextAlign.center;
    const lineHeight = 1.22;
    final fit = fitLyricBlocks(
      blocks,
      room,
      most: most,
      lineHeight: lineHeight,
      align: align,
    );
    final cross = left
        ? CrossAxisAlignment.start
        : right
        ? CrossAxisAlignment.end
        : CrossAxisAlignment.center;
    return Padding(
      padding: EdgeInsets.fromLTRB(padX, padY + clear, padX, padY + under),
      child: FittedBox(
        // Never needed when the fit is right; a last guard against any
        // overflow at all.
        fit: BoxFit.scaleDown,
        alignment: left
            ? Alignment.centerLeft
            : right
            ? Alignment.centerRight
            : Alignment.center,
        child: SizedBox(
          width: room.width,
          child: Column(
            key: const ValueKey('lyric-words'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: cross,
            children: [
              for (var b = 0; b < blocks.length; b++) ...[
                if (blocks[b].aside != null)
                  _footer(blocks[b], fit, b, ink, align, room.width, lineHeight)
                else
                  for (var l = 0; l < fit.widths[b].length; l++)
                    SizedBox(
                      width: fit.widths[b][l],
                      child: Text.rich(
                        // The words' own style only, as they were measured:
                        // never the app's letter spacing.
                        style: const TextStyle(
                          letterSpacing: 0,
                          wordSpacing: 0,
                        ),
                        lyricLine(
                          blocks[b].text.split('\n')[l],
                          lyricTextStyle(
                            fit.size * blocks[b].scale,
                            blocks[b].weight,
                            blocks[b].color(ink),
                            ink.shadows,
                            lineHeight,
                          ),
                          number: ink.accent,
                        ),
                        textAlign: align,
                        textScaler: TextScaler.noScaling,
                      ),
                    ),
                if (blocks[b].gap > 0)
                  SizedBox(height: blocks[b].gap * fit.size),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
