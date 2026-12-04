import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/slides_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget_setup.dart';
import 'lyrics_page_test.dart' show openLyrics, settle;
import 'slides_page_test.dart' show k, openRow;
import '../support/look_edit.dart';

// The Look section's Where the words sit and the band's controls, on the
// Slides page: at 1366 x 768 and on an upright phone, at both text scales.
// See docs/LYRICS-DESIGN.md, "The bottom band (0.41)".
void main() {
  setUpAll(loadAppFonts);
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BibleLibrary.load();
  });

  /// Scrolls the column that holds the Look until [key] is built, then
  /// brings it into view.
  Future<void> bring(WidgetTester t, String key) async {
    final column = [
      find.byKey(k('lyrics-column-narrow')),
      find.byKey(k('lyrics-column-screens')),
    ].firstWhere((f) => f.evaluate().isNotEmpty);
    for (var i = 0; i < 30 && find.byKey(k(key)).evaluate().isEmpty; i++) {
      await t.drag(column, const Offset(0, -300));
      await t.pump();
    }
    await Scrollable.ensureVisible(
      t.element(find.byKey(k(key))),
      alignment: .4,
    );
    await settle(t);
  }

  /// Opens the Look row, with its header clear of the navigation bar.
  Future<void> openLook(WidgetTester t) async {
    await bring(t, 'lyrics-look-header');
    await t.tap(find.byKey(k('lyrics-look-header')));
    await settle(t);
  }

  testWidgets('the choice is Full screen by default and the band controls '
      'come with the band', (t) async {
    final c = await openLyrics(t, size: const Size(1366, 1500), running: false);
    await openRow(t, 'lyrics-look');
    expect(find.text('Where the words sit'), findsOneWidget);
    expect(
      t.widget<ChoiceChip>(find.byKey(k('lyrics-place-full'))).selected,
      isTrue,
    );
    expect(find.byKey(k('lyrics-band-height')), findsNothing);
    expect(find.byKey(k('lyrics-band-opacity')), findsNothing);
    await t.tap(find.text('Bottom band'));
    await settle(t);
    expect(c.lyrics.look.usesBand, isTrue);
    for (final key in [
      'lyrics-band-height',
      'lyrics-band-lines',
      'lyrics-band-opacity',
      'lyrics-band-behind',
    ]) {
      expect(find.byKey(k(key)), findsOneWidget, reason: key);
    }
    // Verses per slide says what Fill does now.
    expect(find.text('Fill the band'), findsOneWidget);
    await t.tap(find.text('Full screen'));
    await settle(t);
    expect(c.lyrics.look.usesBand, isFalse);
    expect(find.text('Fill the screen'), findsOneWidget);
  });

  testWidgets('a quarter band offers two lines only', (t) async {
    final c = await openLyrics(t, size: const Size(1366, 1500), running: false);
    await c.lyrics.setLook(c.lyrics.look.edited(place: 'band'));
    await openRow(t, 'lyrics-look');
    expect(c.lyrics.look.songs.band.lines, 3);
    await t.tap(find.text('A quarter'));
    await settle(t);
    expect(c.lyrics.look.songs.bandHeight, 'quarter');
    expect(c.lyrics.look.songs.band.lines, 2);
    final lines = t.widget<SegmentedButton<int>>(
      find.byKey(k('lyrics-band-lines')),
    );
    expect(lines.selected, {2});
    expect(lines.segments.firstWhere((s) => s.value == 3).enabled, isFalse);
    expect(find.byKey(k('lyrics-band-lines-note')), findsOneWidget);
    await t.tap(find.text('A third'));
    await settle(t);
    expect(c.lyrics.look.songs.band.lines, 3);
    expect(find.byKey(k('lyrics-band-lines-note')), findsNothing);
  });

  testWidgets('plain green sets the opacity aside and says what it is for', (
    t,
  ) async {
    final c = await openLyrics(t, size: const Size(1366, 1500), running: false);
    await c.lyrics.setLook(c.lyrics.look.edited(place: 'band'));
    await openRow(t, 'lyrics-look');
    expect(
      t.widget<Slider>(find.byKey(k('lyrics-band-opacity'))).onChanged,
      isNotNull,
    );
    await t.tap(find.textContaining('Plain green'));
    await settle(t);
    expect(c.lyrics.look.bandOnGreen, isTrue);
    expect(
      t.widget<Slider>(find.byKey(k('lyrics-band-opacity'))).onChanged,
      isNull,
    );
    expect(find.textContaining('video mixer'), findsWidgets);
    expect(lyricLookSummary(c.lyrics.look), contains('green'));
  });

  testWidgets('the Look row says the band when it is closed', (t) async {
    final c = await openLyrics(t, size: const Size(1366, 768), running: false);
    await c.lyrics.setLook(
      c.lyrics.look.edited(place: 'band', bandHeight: 'quarter'),
    );
    await settle(t);
    expect(find.textContaining('Bottom band · a quarter'), findsOneWidget);
  });

  for (final scale in [1.0, 1.6]) {
    testWidgets('the Look section with the band, 1366 x 768, text $scale', (
      t,
    ) async {
      final c = await openLyrics(
        t,
        size: const Size(1366, 768),
        running: false,
        textScale: scale,
      );
      await c.lyrics.setLook(
        c.lyrics.look.edited(place: 'band', bandOpacity: 60),
      );
      await openLook(t);
      await bring(t, 'lyrics-band-behind');
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile(
          scale == 1.0
              ? '../goldens/band-look-1366.png'
              : '../goldens/band-look-1366-text16.png',
        ),
      );
    });
  }

  for (final scale in [1.0, 1.6]) {
    testWidgets('the Look section with the band on a phone, text $scale', (
      t,
    ) async {
      final c = await openLyrics(
        t,
        size: const Size(360, 780),
        desktop: false,
        running: false,
        textScale: scale,
      );
      await c.lyrics.setLook(
        c.lyrics.look.edited(
          place: 'band',
          bandHeight: 'quarter',
          bandOnGreen: true,
        ),
      );
      await openLook(t);
      await bring(t, 'lyrics-band-behind');
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile(
          scale == 1.0
              ? '../goldens/band-look-phone.png'
              : '../goldens/band-look-phone-text16.png',
        ),
      );
    });
  }
}
