/// The slides an owner makes in the slide editor, for a sermon or an
/// announcement: each slide has a layout and its words, a few choices for
/// that slide only over the item's own look, and how its words go on the
/// screens. Long words carry on to "continued" slides rather than shrink
/// below one readable size. Plain Dart; see docs/LYRICS-DESIGN.md,
/// "Sermons and the slide editor".
library;

import 'dart:math' as math;

import 'package:church_service_timer/domain/core.dart';
import 'package:church_service_timer/domain/lyrics.dart';
import 'package:church_service_timer/domain/slide_picture.dart';

/// The layouts a slide can have, in the order the editor offers them.
const deckLayouts = {
  'title': 'Title',
  'details': 'Title and details',
  'bullets': 'Bullets',
  'text': 'Text',
  'quote': 'Quote',
  'verse': 'Bible passage',
  'picture': 'Picture with caption',
};

/// The layouts whose words carry on to a continued slide when they do not
/// fit at a readable size.
const deckContinuing = {'bullets', 'text', 'quote'};

/// Where the words sit across the slide, and up and down.
const deckAcross = {'left': 'Left', 'center': 'Centre', 'right': 'Right'};
const deckUpDown = {'top': 'Top', 'middle': 'Middle', 'bottom': 'Bottom'};

/// Text sizes. Smaller is the smallest the words ever are: it is set so
/// they read from the back of a large room, the same for every church.
const deckSizes = {
  'smaller': 'Smaller',
  'normal': 'Normal',
  'larger': 'Larger',
};

/// The heading colours, a small fixed set that reads on every background,
/// as ARGB.
const deckHeadingColours = {
  'gold': 'Gold',
  'white': 'White',
  'lime': 'Lime',
  'sky': 'Sky blue',
  'rose': 'Rose',
};
const deckHeadingInk = {
  'gold': 0xfff6d47e,
  'white': 0xffffffff,
  'lime': 0xffd4f58a,
  'sky': 0xff9fd3ff,
  'rose': 0xffffb7c5,
};

/// The backgrounds a slide or an item can choose for itself, from the
/// drawn designs every screen has. Without a choice a slide has the
/// background chosen for all slides on the Slides page.
const deckBackgrounds = {
  'mountain_dusk': 'Mountain dusk',
  'midnight': 'Midnight',
  'forest_mist': 'Forest mist',
  'sunrise': 'Sunrise',
  'black': 'Black',
};

/// How many slides a sermon or announcement holds, how many points a
/// Bullets slide, and how long each piece of words may be.
const deckSlidesLimit = 60;
const deckPointsLimit = 20;
const deckPointLength = 200;
const deckLineLength = 120;
const deckTextLength = 1500;

/// Seconds per slide when an announcement moves on by itself.
const deckSecondsDefault = 8, deckSecondsLeast = 3, deckSecondsMost = 120;

// ---- The look -----------------------------------------------------------------

/// Where the words sit, how large they are, the heading colour and the
/// background: for one slide only, or for every slide of an item. Each is
/// null where nothing was chosen, and then follows the item's look (for a
/// slide) or the Slides page's look (for an item).
class DeckLook {
  final String? across, upDown, size, heading, background;
  const DeckLook({
    this.across,
    this.upDown,
    this.size,
    this.heading,
    this.background,
  });

  static const keys = ['across', 'upDown', 'size', 'heading', 'background'];

  /// The choice for [key] (one of [keys]).
  String? operator [](String key) => switch (key) {
    'across' => across,
    'upDown' => upDown,
    'size' => size,
    'heading' => heading,
    'background' => background,
    _ => null,
  };

  /// With [key] set to [value] (null: no choice).
  DeckLook withChoice(String key, String? value) => DeckLook(
    across: key == 'across' ? value : across,
    upDown: key == 'upDown' ? value : upDown,
    size: key == 'size' ? value : size,
    heading: key == 'heading' ? value : heading,
    background: key == 'background' ? value : background,
  );

  /// How many choices are made.
  int get count => keys.where((k) => this[k] != null).length;
  bool get isEmpty => count == 0;

  /// This look over [base]: a choice here wins.
  DeckLook over(DeckLook base) => DeckLook(
    across: across ?? base.across,
    upDown: upDown ?? base.upDown,
    size: size ?? base.size,
    heading: heading ?? base.heading,
    background: background ?? base.background,
  );

  static const _allowed = {
    'across': deckAcross,
    'upDown': deckUpDown,
    'size': deckSizes,
    'heading': deckHeadingColours,
    'background': deckBackgrounds,
  };

  Json toJson() => {for (final k in keys) k: ?this[k]};

  /// Reads a saved look; an unknown choice is no choice.
  factory DeckLook.fromJson(Object? raw) {
    if (raw is! Map) return const DeckLook();
    String? pick(String key) {
      final v = raw[key];
      return v is String && _allowed[key]!.containsKey(v) ? v : null;
    }

    return DeckLook(
      across: pick('across'),
      upDown: pick('upDown'),
      size: pick('size'),
      heading: pick('heading'),
      background: pick('background'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DeckLook && keys.every((k) => other[k] == this[k]);
  @override
  int get hashCode => Object.hashAll([for (final k in keys) this[k]]);
}

// ---- One slide ------------------------------------------------------------------

/// One slide as the owner made it: its layout and every field it has. A
/// field another layout uses is kept when the layout changes, so switching
/// back finds it again.
class DeckSlide {
  final String layout;

  /// The heading (Title, Title and details, Bullets, Text) or the caption
  /// (Picture with caption).
  final String heading;

  /// The line under the title (Title), or the small line under the words
  /// (Text): an announcement saved before slides keeps its date, time or
  /// place line here.
  final String sub;

  /// Title and details.
  final String date, time, place;

  /// Bullets: the points, in order.
  final List<String> points;

  /// Text and Quote: the words.
  final String text;

  /// Quote: who said it.
  final String who;

  /// Bible passage: the reference as typed, and the passage it was found
  /// as, with its verses copied in (as a set's were), so the slide never
  /// depends on a Bible file being there later.
  final String ref;
  final LyricItem? passage;

  /// Bullets: each Next shows the next point.
  final bool reveal;

  /// The choices for this slide only.
  final DeckLook look;

  /// Picture with caption: the picture, or null until one is chosen (the
  /// editor then shows a stand-in, and the screens the caption alone).
  /// Kept when the layout changes, as words are.
  final SlidePicture? picture;

  const DeckSlide({
    required this.layout,
    this.heading = '',
    this.sub = '',
    this.date = '',
    this.time = '',
    this.place = '',
    this.points = const [],
    this.text = '',
    this.who = '',
    this.ref = '',
    this.passage,
    this.reveal = false,
    this.look = const DeckLook(),
    this.picture,
  });

  /// A Bible passage slide of [passage], a Bible verses item.
  factory DeckSlide.verse(LyricItem passage) =>
      DeckSlide(layout: 'verse', ref: passage.title, passage: passage);

  DeckSlide copyWith({
    String? layout,
    String? heading,
    String? sub,
    String? date,
    String? time,
    String? place,
    List<String>? points,
    String? text,
    String? who,
    String? ref,
    LyricItem? passage,
    bool clearPassage = false,
    bool? reveal,
    DeckLook? look,
    SlidePicture? picture,
    bool clearPicture = false,
  }) => DeckSlide(
    layout: layout ?? this.layout,
    heading: heading ?? this.heading,
    sub: sub ?? this.sub,
    date: date ?? this.date,
    time: time ?? this.time,
    place: place ?? this.place,
    points: points ?? this.points,
    text: text ?? this.text,
    who: who ?? this.who,
    ref: ref ?? this.ref,
    passage: clearPassage ? null : passage ?? this.passage,
    reveal: reveal ?? this.reveal,
    look: look ?? this.look,
    picture: clearPicture ? null : picture ?? this.picture,
  );

  /// The fields each layout shows, as the editor lists them.
  static const fieldsOf = {
    'title': ['heading', 'sub'],
    'details': ['heading', 'date', 'time', 'place'],
    'bullets': ['heading', 'points'],
    'text': ['heading', 'text', 'sub'],
    'quote': ['text', 'who'],
    'verse': ['ref'],
    'picture': ['heading'],
  };

  /// What each field is called in "Also kept on this slide".
  static const fieldNames = {
    'heading': 'heading',
    'sub': 'line under it',
    'date': 'date',
    'time': 'time',
    'place': 'place',
    'points': 'points',
    'text': 'words',
    'who': 'who said it',
    'ref': 'passage',
  };

  String field(String name) => switch (name) {
    'heading' => heading,
    'sub' => sub,
    'date' => date,
    'time' => time,
    'place' => place,
    'points' => points.join('\n'),
    'text' => text,
    'who' => who,
    'ref' => ref,
    _ => '',
  };

  /// The fields with words in them that [layout] does not show: kept, and
  /// shown again by a layout that has them.
  List<String> get keptFields => [
    for (final f in fieldNames.keys)
      if (!fieldsOf[layout]!.contains(f) && field(f).trim().isNotEmpty) f,
  ];

  /// This slide in another layout. Nothing typed is lost; words move over
  /// where the new layout would otherwise be empty: Text or Quote words
  /// become points a sentence each, and points become words.
  DeckSlide withLayout(String to) {
    if (to == layout) return this;
    var next = copyWith(layout: to);
    final hasPoints = points.any((p) => p.trim().isNotEmpty);
    if (to == 'bullets' && !hasPoints && text.trim().isNotEmpty) {
      next = next.copyWith(
        points: [
          for (final s in deckSentences(text))
            s.replaceFirst(RegExp(r'\.$'), ''),
        ],
      );
    }
    if ((to == 'text' || to == 'quote') && text.trim().isEmpty && hasPoints) {
      next = next.copyWith(
        text: [
          for (final p in points)
            if (p.trim().isNotEmpty)
              RegExp(r'[.!?]$').hasMatch(p.trim()) ? p.trim() : '${p.trim()}.',
        ].join(' '),
      );
    }
    if (to == 'bullets' && next.points.isEmpty) {
      next = next.copyWith(points: const ['']);
    }
    return next;
  }

  /// Whether it has nothing to show.
  bool get blank => switch (layout) {
    'verse' => passage == null,
    'bullets' =>
      heading.trim().isEmpty && points.every((p) => p.trim().isEmpty),
    'quote' => text.trim().isEmpty && who.trim().isEmpty,
    'details' => [heading, date, time, place].every((s) => s.trim().isEmpty),
    'text' => [heading, text, sub].every((s) => s.trim().isEmpty),
    'picture' => picture == null && heading.trim().isEmpty,
    _ => heading.trim().isEmpty && sub.trim().isEmpty,
  };

  /// The words a search finds it by.
  String get searchText => [
    heading,
    sub,
    date,
    time,
    place,
    ...points,
    text,
    who,
    ref,
    if (passage != null) passage!.searchText,
  ].join('\n');

  void validate(int number) {
    final where = 'Slide $number';
    require(deckLayouts.containsKey(layout), '$where has no layout.');
    for (final (name, value) in [
      ('heading', heading),
      ('line under it', sub),
      ('date', date),
      ('time', time),
      ('place', place),
      ('who said it', who),
      ('passage', ref),
    ]) {
      require(
        value.runes.length <= deckLineLength && !value.contains('\n'),
        '$where: keep the $name to one line of $deckLineLength characters.',
      );
    }
    require(
      text.length <= deckTextLength,
      '$where: keep the words within $deckTextLength characters.',
    );
    require(
      points.length <= deckPointsLimit,
      '$where: keep it to $deckPointsLimit points.',
    );
    for (final p in points) {
      require(
        p.runes.length <= deckPointLength && !p.contains('\n'),
        '$where: keep each point to one line of $deckPointLength characters.',
      );
    }
    if (layout == 'verse') {
      require(
        passage != null,
        ref.trim().isEmpty
            ? '$where: type a Bible passage, such as John 3:16.'
            : '$where: “${ref.trim()}” was not found. Type the passage again.',
      );
    }
    if (passage case final p?) {
      require(
        p.kind == 'scripture' && p.deck.isEmpty,
        '$where: a Bible passage slide holds Bible verses only.',
      );
      p.validate();
    }
    picture?.validate();
  }

  Json toJson() => {
    'layout': layout,
    if (heading.isNotEmpty) 'heading': heading,
    if (sub.isNotEmpty) 'sub': sub,
    if (date.isNotEmpty) 'date': date,
    if (time.isNotEmpty) 'time': time,
    if (place.isNotEmpty) 'place': place,
    if (points.isNotEmpty) 'points': points,
    if (text.isNotEmpty) 'text': text,
    if (who.isNotEmpty) 'who': who,
    if (ref.isNotEmpty) 'ref': ref,
    if (passage != null) 'passage': passage!.toJson()..remove('updated'),
    if (reveal) 'reveal': true,
    if (!look.isEmpty) 'look': look.toJson(),
    if (picture != null) 'picture': picture!.toJson(),
  };

  factory DeckSlide.fromJson(Json j) {
    String s(String key) {
      final v = j[key];
      require(v == null || v is String, 'A saved slide is not valid.');
      return v as String? ?? '';
    }

    final p = j['passage'];
    return DeckSlide(
      layout: s('layout'),
      heading: s('heading'),
      sub: s('sub'),
      date: s('date'),
      time: s('time'),
      place: s('place'),
      points: [for (final x in j['points'] as List? ?? const []) x as String],
      text: s('text'),
      who: s('who'),
      ref: s('ref'),
      passage: p is Map
          ? LyricItem.passageFromJson(Map<String, dynamic>.from(p))
          : null,
      reveal: j['reveal'] as bool? ?? false,
      look: DeckLook.fromJson(j['look']),
      picture: SlidePicture.tryRead(j['picture']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DeckSlide &&
      other.layout == layout &&
      other.heading == heading &&
      other.sub == sub &&
      other.date == date &&
      other.time == time &&
      other.place == place &&
      other.text == text &&
      other.who == who &&
      other.ref == ref &&
      other.reveal == reveal &&
      other.look == look &&
      other.picture == picture &&
      other.points.length == points.length &&
      [
        for (var i = 0; i < points.length; i++) other.points[i] == points[i],
      ].every((x) => x) &&
      identical(other.passage, passage);
  @override
  int get hashCode => Object.hash(layout, heading, text, points.length);
}

// ---- Sentences ------------------------------------------------------------------

/// [text]'s sentences, each with its closing mark, in order.
List<String> deckSentences(String text) {
  final t = text.trim();
  if (t.isEmpty) return const [];
  return [
    for (final m in RegExp(
      r'''[^.!?]+[.!?]+["'’”)]*\s*|[^.!?]+$''',
    ).allMatches(t))
      if (m[0]!.trim().isNotEmpty) m[0]!.trim(),
  ];
}

// ---- How the words fit ------------------------------------------------------------

/// The sizes on a slide, as fractions of the stage's width (of a 16:9
/// screen; a screen of another shape takes the width it would have at
/// 16:9 at most): the words at each text size, the heading, and the space
/// between. Every screen draws the words at these sizes, and the host cuts
/// a slide that does not fit into continued slides by them, so every
/// screen shows the same words on the same slide.
class DeckSizes {
  final double body, heading;
  const DeckSizes(this.body, this.heading);

  static const _of = {
    'smaller': DeckSizes(.042, .057),
    'normal': DeckSizes(.048, .062),
    'larger': DeckSizes(.056, .068),
  };
  static DeckSizes of(String? size) => _of[size] ?? _of['normal']!;

  /// How much larger than Normal: for the parts that scale with the words
  /// (bullets, the quote mark, the space between).
  double get scale => body / .048;
}

/// The smallest the words of a slide ever are, as a fraction of the stage
/// width: Smaller's. The same for every church.
const deckFloor = .042;

/// The room for the words on a 16:9 stage, as fractions of its width: the
/// stage less its edges, as [lyricRoom] leaves them.
const deckRoomWidth = .86, deckRoomHeight = .45;

/// Line spacing of the words and of a heading.
const deckBodyLine = 1.22, deckHeadingLine = 1.12;

/// Space under a heading and between points, and the indent of a point
/// (its dot), at Normal, as fractions of the width.
const deckHeadingGap = .018, deckPointGap = .010, deckPointIndent = .036;

/// Widths of Roboto's letters (space to tilde), in ems, regular and bold,
/// as the stage draws them. Measured once from the bundled font.
const _regular = [
  .248, .257, .273, .616, .562, .732, .622, .127, .342, .348, .431, .567, //
  .196, .276, .263, .314, .562, .562, .562, .562, .562, .562, .562, .562, //
  .562, .562, .242, .211, .508, .549, .522, .472, .898, .652, .623, .651, //
  .656, .568, .553, .681, .713, .272, .552, .627, .538, .873, .713, .688, //
  .631, .688, .616, .593, .604, .648, .636, .887, .627, .608, .599, .265, //
  .410, .265, .418, .451, .309, .544, .561, .523, .564, .530, .347, .561, //
  .551, .243, .239, .507, .243, .876, .552, .570, .561, .568, .338, .516, //
  .327, .551, .484, .751, .496, .473, .496, .338, .244, .338, .680,
];
const _bold = [
  .249, .272, .305, .596, .574, .738, .656, .145, .351, .353, .453, .546, //
  .244, .388, .291, .265, .574, .574, .574, .574, .574, .574, .574, .574, //
  .574, .574, .282, .262, .509, .572, .517, .498, .895, .673, .638, .654, //
  .650, .563, .548, .681, .707, .292, .559, .635, .542, .876, .706, .690, //
  .645, .690, .638, .615, .626, .658, .654, .875, .635, .626, .606, .278, //
  .422, .278, .437, .446, .331, .536, .563, .521, .563, .541, .358, .571, //
  .560, .265, .260, .534, .265, .866, .560, .565, .563, .565, .365, .514, //
  .338, .560, .505, .735, .509, .502, .509, .330, .253, .330, .648,
];

/// How wide [word] is, in ems. A letter outside the table counts wide, so
/// the count errs on the side of more lines.
double deckWordWidth(String word, {bool bold = false}) {
  final table = bold ? _bold : _regular;
  var w = 0.0;
  for (final r in word.runes) {
    w += r >= 32 && r < 127 ? table[r - 32] : .72;
  }
  return w;
}

/// How many lines [text] takes at [size] across [width] (both fractions of
/// the stage width), each typed line wrapped word by word. A little room is
/// left at the end of each line, so the count is never fewer than a
/// screen draws.
int deckLineCount(String text, double size, double width, {bool bold = false}) {
  final room = width * .97 / size;
  final space = deckWordWidth(' ', bold: bold);
  var lines = 0;
  for (final line in text.split('\n')) {
    lines++;
    var at = 0.0;
    var first = true;
    for (final word in line.split(' ')) {
      if (word.isEmpty) continue;
      final w = deckWordWidth(word, bold: bold);
      if (first) {
        // A word wider than the line is broken over as many as it needs.
        lines += math.max(0, (w / room).ceil() - 1);
        at = w > room ? w % room : w;
        first = false;
      } else if (at + space + w <= room) {
        at += space + w;
      } else {
        lines++;
        lines += math.max(0, (w / room).ceil() - 1);
        at = w > room ? w % room : w;
      }
    }
  }
  return lines;
}

/// The heading a part of a slide shows: its own, and on a continued slide
/// "…, continued" (or "Continued" for a slide with none).
String deckPartHeading(DeckSlide s, int part) {
  final h = lyricShownLine(s.heading.trim());
  if (part == 0) return h;
  return h.isEmpty ? 'Continued' : '$h, continued';
}

/// One slide's worth of a [DeckSlide]: the points it shows (by number), or
/// its words, and whether it is the first or last of them.
class DeckPart {
  /// Bullets: which points, by their place in [DeckSlide.points].
  final List<int> points;

  /// Text and Quote: the words of this part.
  final String text;
  final int index, count;
  const DeckPart({
    this.points = const [],
    this.text = '',
    required this.index,
    required this.count,
  });
  bool get first => index == 0;
  bool get last => index == count - 1;

  DeckPart _numbered(int i, int n) =>
      DeckPart(points: points, text: text, index: i, count: n);
}

/// How tall the words of a part are, as a fraction of the stage width, at
/// [size] (a [DeckSizes]).
double deckPartHeight(
  DeckSlide s,
  DeckSizes size, {
  List<String> points = const [],
  String text = '',
  required bool first,
  required bool last,
  int part = 0,
}) {
  final w = deckRoomWidth, b = size.body, r = size.scale;
  double lines(String t, double at, double across, {bool bold = false}) =>
      deckLineCount(t, at, across, bold: bold) * at * deckBodyLine;
  double heading(String h) => h.isEmpty
      ? 0
      : deckLineCount(h, size.heading, w, bold: true) *
                size.heading *
                deckHeadingLine +
            deckHeadingGap * r;
  switch (s.layout) {
    case 'bullets':
      final shown = [
        for (final p in points)
          if (p.trim().isNotEmpty) p,
      ];
      return heading(deckPartHeading(s, part)) +
          shown.fold(0.0, (h, p) => h + lines(p, b, w - deckPointIndent * r)) +
          math.max(0, shown.length - 1) * deckPointGap * r;
    case 'text':
      final sub = lyricShownLine(s.sub.trim());
      return heading(deckPartHeading(s, part)) +
          (text.isEmpty ? 0 : lines(text, b, w)) +
          (last && sub.isNotEmpty ? .6 * b + lines(sub, .62 * b, w) : 0);
    case 'quote':
      final who = lyricShownLine(s.who.trim());
      return (first ? .05 * r + deckHeadingGap * r : 0) +
          lines(text.isEmpty ? ' ' : text, b * 1.08, w) +
          (last && who.isNotEmpty
              ? deckHeadingGap * r + lines(who, .04 * r, w)
              : 0);
  }
  return 0;
}

/// Whether a part fits the room at [size].
bool _fits(double height) => height <= deckRoomHeight + 1e-9;

/// How [s] is shared out over slides at its text size [sizeKey]: one part
/// when it fits, else as many as it takes, each holding whole points (a
/// Bullets slide) or whole sentences (Text, Quote), so no word is ever cut
/// or made smaller than Smaller. Worked out once, by the host, so every
/// screen, the editor's strip and the snapshot show the same split.
List<DeckPart> deckParts(DeckSlide s, String? sizeKey) {
  final size = DeckSizes.of(sizeKey);
  if (!deckContinuing.contains(s.layout)) {
    return const [DeckPart(index: 0, count: 1)];
  }
  final parts = <DeckPart>[];
  if (s.layout == 'bullets') {
    var current = <int>[];
    for (var i = 0; i < s.points.length; i++) {
      if (s.points[i].trim().isEmpty) continue;
      final trial = [...current, i];
      final h = deckPartHeight(
        s,
        size,
        points: [for (final n in trial) s.points[n]],
        first: parts.isEmpty,
        last: false,
        part: parts.length,
      );
      if (current.isNotEmpty && !_fits(h)) {
        parts.add(DeckPart(points: current, index: 0, count: 0));
        current = [i];
      } else {
        current = trial;
      }
    }
    parts.add(DeckPart(points: current, index: 0, count: 0));
  } else {
    // Text and Quote: whole sentences, each paragraph's on a line of its
    // own; a sentence too long for a slide alone is cut at its commas,
    // then between words.
    final units = <({String text, bool newLine})>[];
    final paragraphs = lyricShownText(
      cleanLyricText(s.text),
    ).split('\n').where((p) => p.trim().isNotEmpty).toList();
    for (final para in paragraphs) {
      var lead = true;
      for (final sentence in deckSentences(para)) {
        for (final piece in _pieces(s, size, sentence)) {
          units.add((text: piece, newLine: lead && units.isNotEmpty));
          lead = false;
        }
      }
    }
    String join(List<({String text, bool newLine})> u) => [
      for (var i = 0; i < u.length; i++)
        '${i == 0
            ? ''
            : u[i].newLine
            ? '\n'
            : ' '}${u[i].text}',
    ].join();
    var current = <({String text, bool newLine})>[];
    for (final u in units) {
      final trial = [...current, u];
      final h = deckPartHeight(
        s,
        size,
        text: join(trial),
        first: parts.isEmpty,
        // Room is kept for the closing line (who said it, the small line
        // under the words) on every slide, as any could be the last.
        last: true,
        part: parts.length,
      );
      if (current.isNotEmpty && !_fits(h)) {
        parts.add(DeckPart(text: join(current), index: 0, count: 0));
        current = [(text: u.text, newLine: false)];
      } else {
        current = trial;
      }
    }
    parts.add(DeckPart(text: join(current), index: 0, count: 0));
  }
  return [
    for (var i = 0; i < parts.length; i++) parts[i]._numbered(i, parts.length),
  ];
}

/// [sentence] in pieces that each fit a slide on their own: whole when it
/// does, else cut after its commas and semicolons, else between words.
List<String> _pieces(DeckSlide s, DeckSizes size, String sentence) {
  bool fits(String t) =>
      _fits(deckPartHeight(s, size, text: t, first: true, last: true));
  if (fits(sentence)) return [sentence];
  final out = <String>[];
  var current = '';
  for (final m in RegExp(r'[^,;:]+[,;:]*\s*').allMatches(sentence)) {
    final piece = m[0]!.trim();
    final trial = current.isEmpty ? piece : '$current $piece';
    if (current.isNotEmpty && !fits(trial)) {
      out.add(current);
      current = piece;
    } else {
      current = trial;
    }
  }
  if (current.isNotEmpty) out.add(current);
  // A clause still too long goes word by word.
  return [
    for (final p in out)
      if (fits(p)) p else ..._byWords(p, fits),
  ];
}

List<String> _byWords(String text, bool Function(String) fits) {
  final out = <String>[];
  var current = '';
  for (final w in text.split(' ')) {
    final trial = current.isEmpty ? w : '$current $w';
    if (current.isNotEmpty && !fits(trial)) {
      out.add(current);
      current = w;
    } else {
      current = trial;
    }
  }
  if (current.isNotEmpty) out.add(current);
  return out;
}

/// The lines a part's words need and the lines a slide holds at its size,
/// for the editor's meter: counted in lines of the words.
({int need, int fit}) deckLinesMeter(DeckSlide s, String? sizeKey) {
  final size = DeckSizes.of(sizeKey);
  final line = size.body * deckBodyLine;
  final all = switch (s.layout) {
    'bullets' => deckPartHeight(
      s,
      size,
      points: s.points,
      first: true,
      last: true,
    ),
    _ => deckPartHeight(
      s,
      size,
      text: lyricShownText(cleanLyricText(s.text)).trim(),
      first: true,
      last: true,
    ),
  };
  return (need: (all / line).ceil(), fit: (deckRoomHeight / line).floor());
}

// ---- To the screens --------------------------------------------------------------

/// The slides an item made in the slide editor puts on the screens, in
/// order: each [DeckSlide]'s parts (a Bible passage cut by Verses per slide
/// [mode]), and on a Bullets slide that shows its points one at a time, a
/// step for the heading alone and one more for each point.
List<LyricSlide> deckScreenSlides(LyricItem item, String mode) => [
  for (final g in deckScreenGroups(item, mode)) ...g,
];

/// [deckScreenSlides] slide by slide of the item's [LyricItem.deck]: what
/// each slide the owner made puts on the screens, for the editor's strip
/// and preview.
List<List<LyricSlide>> deckScreenGroups(LyricItem item, String mode) {
  final groups = <List<LyricSlide>>[];
  final speaker = item.kind == 'sermon' && item.speakerOnSlides
      ? lyricShownLine(item.by.trim())
      : '';
  for (var i = 0; i < item.deck.length; i++) {
    final s = item.deck[i];
    final out = <LyricSlide>[];
    groups.add(out);
    // Never on a Title slide, which carries the name already.
    final corner = s.layout == 'title' ? '' : speaker;
    final look = s.look.over(item.deckLook);
    final name = deckSlideName(s, i);
    final bg = look.background;
    final across = look.across;
    if (s.layout == 'verse') {
      final p = s.passage;
      if (p == null) continue;
      for (final v in p.slidesFor(mode)) {
        out.add(
          v.copyWith(kind: 'scripture', bg: bg, align: across, corner: corner),
        );
      }
      continue;
    }
    final parts = deckParts(s, look.size);
    for (final part in parts) {
      final label = part.first ? name : '$name, continued';
      final shownPoints = [for (final n in part.points) s.points[n]];
      final steps = s.layout == 'bullets' && s.reveal && shownPoints.isNotEmpty
          ? shownPoints.length + 1
          : 1;
      for (var k = 0; k < steps; k++) {
        final shown = steps == 1 ? shownPoints.length : k;
        out.add(
          _deckSlide(
            s,
            part,
            look,
            label: steps == 1
                ? label
                : '$label · ${k == 0 ? 'points to come' : 'point $k of ${steps - 1}'}',
            shown: shown,
            step: k,
            steps: steps,
            corner: corner,
            id: '$i.${part.index}',
            name: item.title,
          ),
        );
      }
    }
  }
  return groups;
}

/// What a slide is called on the operator's cards and status line: its
/// heading, or its layout.
String deckSlideName(DeckSlide s, int index) {
  final h = lyricShownLine((s.layout == 'quote' ? s.who : s.heading).trim());
  if (h.isNotEmpty) return h.length > 48 ? '${h.substring(0, 47)}…' : h;
  if (s.layout == 'picture') return 'Picture';
  if (s.layout == 'quote') return 'Quote';
  return 'Slide ${index + 1}';
}

LyricSlide _deckSlide(
  DeckSlide s,
  DeckPart part,
  DeckLook look, {
  required String label,
  required int shown,
  required int step,
  required int steps,
  required String corner,
  required String id,
  String name = '',
}) {
  String line(String t) => lyricShownLine(t.trim());
  final heading = deckPartHeading(s, part.index);
  final points = [for (final n in part.points) line(s.points[n])];
  // What a screen that does not know layouts draws: the title in gold, the
  // words under it and a small line, as an announcement.
  final ({String title, String text, String detail}) plain = switch (s.layout) {
    'title' => (title: line(s.heading), text: line(s.sub), detail: ''),
    'details' => (
      title: line(s.heading),
      text: line(s.date),
      detail: [
        line(s.time),
        line(s.place),
      ].where((x) => x.isNotEmpty).join(' · '),
    ),
    'bullets' => (
      title: heading,
      text: [for (final p in points.take(shown)) '• $p'].join('\n'),
      detail: '',
    ),
    'text' => (
      title: heading,
      text: part.text,
      detail: part.last ? line(s.sub) : '',
    ),
    'quote' => (
      title: '',
      text: '${part.first ? '“' : ''}${part.text}${part.last ? '”' : ' …'}',
      detail: part.last ? line(s.who) : '',
    ),
    // A picture with no caption: its name, so an older screen, or one
    // that has not got the file, still says what is meant to be there.
    'picture' when line(s.heading).isEmpty && s.picture != null => (
      title: line(name),
      text: '',
      detail: '',
    ),
    _ => (title: '', text: line(s.heading), detail: ''),
  };
  return LyricSlide(
    label: label,
    kind: 'announcement',
    title: plain.title,
    text: plain.text,
    detail: plain.detail,
    bg: look.background,
    align: look.across,
    corner: corner,
    step: step,
    steps: steps,
    lead: steps > 1 && step > 0 ? points[step - 1] : '',
    pic: s.layout == 'picture' ? s.picture : null,
    deck: {
      'layout': s.layout,
      'part': id,
      if (heading.isNotEmpty && s.layout != 'quote') 'heading': heading,
      if (s.layout == 'title' && line(s.sub).isNotEmpty) 'sub': line(s.sub),
      if (s.layout == 'text' && part.last && line(s.sub).isNotEmpty)
        'sub': line(s.sub),
      if (s.layout == 'details') ...{
        if (line(s.date).isNotEmpty) 'date': line(s.date),
        if (line(s.time).isNotEmpty) 'time': line(s.time),
        if (line(s.place).isNotEmpty) 'place': line(s.place),
      },
      if (s.layout == 'bullets') ...{
        'points': points,
        if (shown < points.length) 'shown': shown,
      },
      if (s.layout == 'text' || s.layout == 'quote') 'text': part.text,
      if (s.layout == 'quote') ...{
        if (part.first) 'mark': true,
        if (!part.last) 'more': true,
        if (part.last && line(s.who).isNotEmpty) 'who': line(s.who),
      },
      if (s.layout == 'picture' && line(s.heading).isNotEmpty)
        'caption': line(s.heading),
      'size': look.size ?? 'normal',
      'ink': look.heading ?? 'gold',
      'upDown': look.upDown ?? 'middle',
    },
  );
}

/// How many slides an item made in the slide editor shows, continued
/// slides counted and the steps of points shown one at a time not.
int deckSlideCount(List<LyricSlide> slides) =>
    slides.where((s) => s.step == 0).length;

// ---- Announcements saved before slides ------------------------------------------------

/// An announcement's slides as the editor shows them: its own, or for one
/// saved before the slide editor, one Text slide of its title, words and
/// date, time or place line.
List<DeckSlide> deckOf(LyricItem item) => item.deck.isNotEmpty
    ? item.deck
    : item.kind == 'announcement'
    ? [
        DeckSlide(
          layout: 'text',
          heading: item.title,
          text: item.words,
          sub: item.detail,
        ),
      ]
    : const [];

/// [item] as it is saved: an announcement of one Text slide that uses
/// nothing else of the slide editor (its heading is its title, it fits on
/// one slide, no choices of its own, no moving on by itself) is saved as an
/// announcement was before, its title, words and line under them, so an
/// earlier version of the app reads it and it looks exactly as it did.
LyricItem deckSettled(LyricItem item) {
  if (item.kind != 'announcement' || item.deck.isEmpty) return item;
  final s = item.deck.first;
  final plain =
      item.deck.length == 1 &&
      s.layout == 'text' &&
      s.look.isEmpty &&
      item.deckLook.isEmpty &&
      !item.auto &&
      !item.loop &&
      item.seconds == deckSecondsDefault &&
      !s.reveal &&
      s.keptFields.isEmpty &&
      s.heading.trim() == item.title.trim() &&
      s.text.length <= 600 &&
      deckParts(s, null).length == 1;
  return plain
      ? item.copyWith(words: s.text, detail: s.sub.trim(), deck: const [])
      : item.copyWith(words: '', detail: '');
}
