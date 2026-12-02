import 'dart:convert';
import 'dart:io';

import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/lyric_stage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget_setup.dart';

/// The cut for the bottom band is made by counting letters, once, on the
/// host. This measures real slides with the real font in the band's room,
/// as the screens lay them out, and holds the count to it: every slide of
/// the sample fits the band's lines at the band's fixed size. See
/// docs/LYRICS-DESIGN.md, "The bottom band (0.41)".
void main() {
  late Bible kjv;
  setUpAll(loadAppFonts);
  setUpAll(() {
    kjv = Bible.parse(
      utf8.decode(
        gzip.decode(File('assets/bible/kjv.txt.gz').readAsBytesSync()),
      ),
    );
  });

  /// How many lines [text] takes in the band's words column on a screen
  /// whose 16:9 width is 1000 logical pixels.
  int measured(String text, BandShape band) {
    const u = 1000.0;
    final painter = TextPainter(
      text: lyricLine(
        text,
        lyricTextStyle(
          band.fontSize * u,
          FontWeight.w500,
          Colors.white,
          const [],
          bandLineHeight,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout(maxWidth: bandWordsWidth * u);
    final lines = painter.computeLineMetrics().length;
    painter.dispose();
    return lines;
  }

  for (final (height, lines) in [('third', 3), ('third', 2), ('quarter', 2)]) {
    for (final per in ['fill', '2']) {
      testWidgets('$height band, $lines lines, $per: every slide of the '
          'sample fits', (t) async {
        final band = BandShape.of(height, lines);
        final mode = cutModeOf(per, band);
        var checked = 0, mostLines = 0;
        for (var b = 0; b < kjv.books.length; b++) {
          final book = kjv.books[b];
          for (var ch = 1; ch <= kjv.text[b].length; ch++) {
            // Every fourth chapter, spread over the whole Bible.
            if ((b + ch) % 4 != 0) continue;
            final r = kjv.read('${singularBook(book)} $ch');
            final item = LyricItem(
              id: 'p',
              kind: 'scripture',
              title: r.reference,
              version: r.version,
              verses: r.verses,
            );
            for (final s in item.slidesFor(mode)) {
              final n = measured(s.text, band);
              mostLines = n > mostLines ? n : mostLines;
              expect(
                n,
                lessThanOrEqualTo(band.lines),
                reason: '${s.label}: ${s.text}',
              );
              // The words column is as tall as the lines at the fixed size:
              // the band holds them with room above and below.
              checked++;
            }
          }
        }
        expect(checked, greaterThan(1000));
        expect(mostLines, band.lines, reason: 'the budget is used');
      }, timeout: const Timeout(Duration(minutes: 5)));
    }
  }

  testWidgets(
    'the band holds its lines at the fixed size, with room to spare',
    (t) async {
      // Three lines at the size of a third band take 72% of the band on a
      // 16:9 screen; the rest is the padding.
      for (final (h, n) in [('third', 3), ('third', 2), ('quarter', 2)]) {
        final band = BandShape.of(h, n);
        final tall = band.lines * band.fontSize * bandLineHeight;
        expect(tall, closeTo(band.fraction * 9 / 16 * .72, .0001));
        expect(tall, lessThan(band.fraction * 9 / 16));
      }
    },
  );
}
