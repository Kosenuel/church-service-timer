import 'dart:math' as math;

import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/lyric_stage.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:flutter/material.dart';

/// The `deck` part of a slide's picture field: how a slide made in the
/// slide editor is drawn (see [deckScreenSlides]), or null for any other
/// slide and for a Bible passage slide, which is drawn as every Bible
/// slide is.
Json? stageDeck(Json slide) {
  final d = slide['deck'];
  if (d is! Map || d['layout'] == 'verse') return null;
  return Map<String, dynamic>.from(d);
}

/// One run of words on a slide made in the slide editor: its words, size
/// (a fraction of the stage's width at 16:9, before any shrinking),
/// weight, line spacing and colour, and what comes after it.
class _Piece {
  final String text;
  final double size, line;
  final FontWeight weight;
  final Color color;

  /// A point: drawn after a dot, [indent] in from the edge.
  final bool point;

  /// For points shown one at a time: not shown yet (its room is kept, so
  /// nothing moves as it appears).
  final bool hidden;

  /// The quote mark, drawn large in a box of [box] height.
  final double? box;

  /// The running words (points, the text, the quote): what the floor is for.
  final bool body;

  /// The space after it, as a fraction of the width.
  final double gap;
  const _Piece(
    this.text,
    this.size, {
    this.line = deckBodyLine,
    this.weight = FontWeight.w500,
    required this.color,
    this.point = false,
    this.hidden = false,
    this.box,
    this.gap = 0,
    this.body = false,
  });
}

/// The words of a slide made in the slide editor, as every screen draws
/// them: the heading in its colour, points with their dots, a quote with
/// its mark and who said it, a title with the line under it. The sizes
/// are the editor's; on a slide whose words do not fit they shrink, but
/// never below the size the host cut the slide for (Smaller at the least),
/// which is why the host carries long words on to a continued slide.
class DeckWords extends StatelessWidget {
  final Json deck;

  /// The size of the stage.
  final Size size;
  final LyricInk ink;

  /// Where the words sit across: `left`, `center` or `right`.
  final String across;
  const DeckWords({
    super.key,
    required this.deck,
    required this.size,
    required this.ink,
    required this.across,
  });

  /// The colour of the heading, the dots, the quote mark and who said it.
  Color get _accent => ink.text != Colors.white
      ? ink.accent
      : Color(deckHeadingInk[deck['ink']] ?? deckHeadingInk['gold']!);

  String _s(String key) {
    final v = deck[key];
    return v is String ? v : '';
  }

  List<_Piece> _pieces() {
    final sizes = DeckSizes.of(deck['size'] as String?);
    final r = sizes.scale, body = sizes.body;
    final accent = _accent, text = ink.text, detail = ink.detail;
    final heading = _s('heading');
    final gap = deckHeadingGap * r;
    List<_Piece> withGaps(List<_Piece> list, double between) => [
      for (var i = 0; i < list.length; i++)
        i == list.length - 1
            ? list[i]
            : _Piece(
                list[i].text,
                list[i].size,
                line: list[i].line,
                weight: list[i].weight,
                color: list[i].color,
                point: list[i].point,
                hidden: list[i].hidden,
                box: list[i].box,
                gap: list[i].gap > 0 ? list[i].gap : between,
                body: list[i].body,
              ),
    ];
    _Piece head() => _Piece(
      heading,
      sizes.heading,
      line: deckHeadingLine,
      weight: FontWeight.w700,
      color: accent,
      gap: gap,
    );
    switch (deck['layout']) {
      case 'title':
        return withGaps([
          if (heading.isNotEmpty)
            _Piece(
              heading,
              .086 * r,
              line: 1.1,
              weight: FontWeight.w700,
              color: accent,
            ),
          if (_s('sub').isNotEmpty)
            _Piece(_s('sub'), .046 * r, line: 1.25, color: text),
        ], gap);
      case 'details':
        return withGaps([
          if (heading.isNotEmpty)
            _Piece(
              heading,
              .076 * r,
              line: 1.1,
              weight: FontWeight.w700,
              color: accent,
            ),
          if (_s('date').isNotEmpty) _Piece(_s('date'), .052 * r, color: text),
          if (_s('time').isNotEmpty)
            _Piece(_s('time'), .044 * r, color: detail),
          if (_s('place').isNotEmpty)
            _Piece(_s('place'), .044 * r, color: detail),
        ], gap);
      case 'bullets':
        final points = [
          for (final p in deck['points'] as List? ?? const [])
            if (p is String) p,
        ];
        final shown = deck['shown'] is int
            ? deck['shown'] as int
            : points.length;
        return [
          if (heading.isNotEmpty) head(),
          ...withGaps([
            for (var i = 0; i < points.length; i++)
              _Piece(
                points[i],
                body,
                color: text,
                point: true,
                hidden: i >= shown,
                body: true,
              ),
          ], deckPointGap * r),
        ];
      case 'text':
        return [
          if (heading.isNotEmpty) head(),
          if (_s('text').isNotEmpty)
            _Piece(
              _s('text'),
              body,
              color: text,
              gap: _s('sub').isNotEmpty ? .6 * body : 0,
              body: true,
            ),
          if (_s('sub').isNotEmpty)
            _Piece(_s('sub'), .62 * body, color: accent),
        ];
      case 'quote':
        final words = _s('text');
        return [
          if (deck['mark'] == true)
            _Piece(
              '“',
              .13 * r,
              line: .6,
              weight: FontWeight.w700,
              color: accent,
              box: .05 * r,
              gap: gap,
            ),
          _Piece(
            deck['more'] == true ? '$words …' : words,
            body * 1.08,
            color: text,
            gap: _s('who').isNotEmpty ? gap : 0,
            body: true,
          ),
          if (_s('who').isNotEmpty) _Piece(_s('who'), .04 * r, color: accent),
        ];
      case 'picture':
        return [
          if (_s('caption').isNotEmpty)
            _Piece(_s('caption'), .046 * r, line: 1.25, color: text),
        ];
    }
    return const [];
  }

  TextStyle _style(_Piece p, double basis, double f) => lyricTextStyle(
    p.size * basis * f,
    p.weight,
    p.color,
    ink.shadows,
    p.line,
  );

  TextAlign get _align => switch (across) {
    'left' => TextAlign.left,
    'right' => TextAlign.right,
    _ => TextAlign.center,
  };

  @override
  Widget build(BuildContext context) {
    final pieces = _pieces();
    if (pieces.isEmpty) return const SizedBox.expand();
    final room = lyricRoom(size);
    final padX = (size.width - room.width) / 2,
        padY = (size.height - room.height) / 2;
    // A screen of another shape takes the sizes it would have at 16:9 at
    // most: the words are as wide on an upright phone as across its width.
    final basis = math.min(size.width, size.height * 16 / 9);
    final r = DeckSizes.of(deck['size'] as String?).scale;
    final indent = deckPointIndent * r * basis;

    double? height(double f) {
      var total = 0.0;
      for (final p in pieces) {
        if (p.box != null) {
          total += p.box! * basis * f + p.gap * basis * f;
          continue;
        }
        final width = room.width - (p.point ? indent * f : 0);
        final painter = TextPainter(
          text: lyricLine(p.text, _style(p, basis, f)),
          textDirection: TextDirection.ltr,
          textAlign: _align,
          textScaler: TextScaler.noScaling,
        )..layout(maxWidth: width);
        final wide = painter.minIntrinsicWidth > width + .5;
        total += painter.height + p.gap * basis * f;
        painter.dispose();
        if (wide) return null;
      }
      return total;
    }

    bool fits(double f) {
      final h = height(f);
      return h != null && h <= room.height + .5;
    }

    // As large as the editor's size, and smaller only as far as it must:
    // never below the size the slide was cut for (Smaller, the floor).
    final least = math.min(
      1.0,
      deckFloor / DeckSizes.of(deck['size'] as String?).body,
    );
    var f = 1.0;
    if (!fits(1)) {
      var lo = least, hi = 1.0;
      for (var i = 0; i < 14; i++) {
        final mid = (lo + hi) / 2;
        if (fits(mid)) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      f = lo;
    }
    final cross = switch (across) {
      'left' => CrossAxisAlignment.start,
      'right' => CrossAxisAlignment.end,
      _ => CrossAxisAlignment.center,
    };
    final alignment = Alignment(
      switch (across) {
        'left' => -1,
        'right' => 1,
        _ => 0,
      },
      switch (deck['upDown']) {
        'top' => -1,
        'bottom' => 1,
        _ => 0,
      },
    );
    final motion = reduceAppMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 260);
    Widget piece(_Piece p) {
      final words = Text.rich(
        key: p.body ? const ValueKey('deck-body') : null,
        style: const TextStyle(letterSpacing: 0, wordSpacing: 0),
        lyricLine(p.text, _style(p, basis, f), number: ink.accent),
        textAlign: _align,
        textScaler: TextScaler.noScaling,
      );
      if (p.box != null) {
        return SizedBox(
          height: p.box! * basis * f,
          child: OverflowBox(
            maxHeight: double.infinity,
            alignment: Alignment.topCenter,
            child: words,
          ),
        );
      }
      if (!p.point) return words;
      final dot = p.size * basis * f * .3;
      return AnimatedOpacity(
        // Points shown one at a time keep their room, so the heading and
        // the points already up never move as the next appears.
        opacity: p.hidden ? 0 : 1,
        duration: motion,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: indent * f,
              child: Padding(
                padding: EdgeInsets.only(
                  top:
                      p.size * basis * f * (p.line - 1) / 2 +
                      p.size * basis * f * .36,
                  left: basis * f * .002,
                ),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: _accent,
                      shape: BoxShape.circle,
                    ),
                    child: SizedBox.square(dimension: dot),
                  ),
                ),
              ),
            ),
            Flexible(
              child: Text.rich(
                key: const ValueKey('deck-body'),
                style: const TextStyle(letterSpacing: 0, wordSpacing: 0),
                lyricLine(p.text, _style(p, basis, f), number: ink.accent),
                textAlign: TextAlign.left,
                textScaler: TextScaler.noScaling,
              ),
            ),
          ],
        ),
      );
    }

    final points = pieces.where((p) => p.point).toList();
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: padX, vertical: padY),
      child: FittedBox(
        // Never needed when the host's cut is right; a last guard against
        // any overflow at all.
        fit: BoxFit.scaleDown,
        alignment: alignment,
        child: SizedBox(
          width: room.width,
          height: room.height,
          child: Align(
            alignment: alignment,
            child: Column(
              key: const ValueKey('deck-words'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: cross,
              children: [
                for (final p in pieces)
                  if (!p.point) ...[
                    piece(p),
                    if (p.gap > 0) SizedBox(height: p.gap * basis * f),
                  ] else if (identical(p, points.first)) ...[
                    // The points as one block, left aligned among
                    // themselves wherever the block sits.
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: room.width),
                      child: IntrinsicWidth(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final q in points) ...[
                              piece(q),
                              if (q.gap > 0)
                                SizedBox(height: q.gap * basis * f),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The speaker's name, small at the top left of a sermon's slides.
class DeckCorner extends StatelessWidget {
  final String name;
  final Size size;
  final LyricInk ink;
  const DeckCorner({
    super.key,
    required this.name,
    required this.size,
    required this.ink,
  });

  @override
  Widget build(BuildContext context) {
    final basis = math.min(size.width, size.height * 16 / 9);
    return Positioned(
      key: const ValueKey('deck-corner'),
      left: size.width * .032,
      top: basis * .024,
      right: size.width * .3,
      child: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textScaler: TextScaler.noScaling,
        style: lyricTextStyle(
          basis * .025,
          FontWeight.w500,
          ink.detail,
          ink.shadows,
          1.2,
        ),
      ),
    );
  }
}
