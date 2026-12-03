import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget_setup.dart';
import 'lyrics_page_test.dart' show openLyrics, settle;
import 'slides_page_test.dart' show k;

// The switch for a look for songs and another for Bible passages, on the
// Slides page: Look and Background with their tabs, the tag on the status
// line, the cells of the strip and the dot on the tab on the screens. At
// 1366 x 768 and on an upright phone, at both text scales. See
// docs/LYRICS-DESIGN.md, "A look for songs and another for Bible passages".

/// John 3:16-18 as the Bible search saves it.
LyricItem john() {
  final r = BibleLibrary.peek('KJV')!.read('John 3:16-18');
  return LyricItem(
    id: 'john',
    kind: 'scripture',
    title: r.reference,
    version: r.version,
    verses: r.verses,
  );
}

/// A calm Bible look, clearly not the songs': Midnight, smaller, left, in a
/// bottom band, two verses a slide.
const bible = KindLook(
  background: 'midnight',
  dim: 30,
  size: 's',
  align: 'left',
  place: 'band',
  versesPerSlide: '2',
);

/// The page with the songs and John 3:16-18 saved; with [split] the look
/// is different for each kind, the Bible look [bible].
Future<AppController> open(
  WidgetTester t, {
  Size size = const Size(1366, 768),
  double textScale = 1,
  bool split = true,
}) async {
  final c = await openLyrics(
    t,
    size: size,
    desktop: size.width > 900,
    textScale: textScale,
  );
  await t.runAsync(() async {
    await c.lyrics.save(john());
    if (split) {
      await c.lyrics.setLook(
        c.lyrics.look.withPerKind(true).withKind(LookKind.bible, bible),
      );
    }
  });
  await settle(t);
  return c;
}

/// Scrolls the column that holds the pane until [key] is built, then
/// brings it into view.
Future<void> bring(WidgetTester t, String key, {double alignment = .4}) async {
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
    alignment: alignment,
  );
  await settle(t);
}

/// Opens a cell of the strip under the picture.
Future<void> openCell(WidgetTester t, String cell) async {
  await bring(t, '$cell-header');
  await t.tap(find.byKey(k('$cell-header')));
  await settle(t);
}

String cellValue(WidgetTester t, String cell) => [
  for (final e
      in find
          .descendant(of: find.byKey(k(cell)), matching: find.byType(Text))
          .evaluate())
    (e.widget as Text).data ?? '',
].join('|');

bool has(String key) => find.byKey(k(key)).evaluate().isNotEmpty;

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BibleLibrary.load();
  });

  group('the switch', () {
    testWidgets('off: one look, no tabs, no tag, the cells as before', (
      t,
    ) async {
      final c = await open(t, split: false);
      c.lyrics.show('john', 0);
      await settle(t);
      expect(has('lyrics-look-tag'), isFalse);
      expect(cellValue(t, 'lyrics-background-row'), isNot(contains(':')));
      expect(cellValue(t, 'lyrics-look'), startsWith('LOOK|Dim 40%'));
      await openCell(t, 'lyrics-look');
      expect(has('lyrics-per-kind'), isTrue);
      expect(has('lyrics-look-tabs'), isFalse);
      // Verses per slide stays where it is.
      expect(has('lyrics-verses-per-slide'), isTrue);
      expect(find.byKey(k('lyrics-why-dim')), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('turned on for the first time: the Bible look is a copy, so '
        'nothing on the screens changes; the tabs open on what is showing', (
      t,
    ) async {
      final c = await open(t, split: false);
      c.lyrics.show('john', 0);
      await settle(t);
      final before = c.lyrics.field(LyricTarget.second);
      await openCell(t, 'lyrics-look');
      await t.runAsync(() async {
        await t.tap(find.byKey(k('lyrics-per-kind')));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await settle(t);
      expect(c.lyrics.look.perKind, isTrue);
      expect(c.lyrics.look.bible, c.lyrics.look.songs);
      expect(c.lyrics.field(LyricTarget.second), before);
      expect(has('lyrics-look-tabs'), isTrue);
      // On the Bible tab, which is on the screens: Verses per slide is here.
      expect(has('lyrics-look-tab-dot-bible'), isTrue);
      expect(has('lyrics-verses-per-slide'), isTrue);
      expect(find.textContaining('For every Bible passage'), findsOneWidget);
      expect(find.text('SAME FOR SONGS AND BIBLE PASSAGES'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('a change on the Bible tab changes only the Bible look', (
      t,
    ) async {
      final c = await open(t);
      c.lyrics.show('john', 0);
      await settle(t);
      await openCell(t, 'lyrics-look');
      await bring(t, 'lyrics-align');
      await t.runAsync(() async {
        await t.tap(find.text('Centre'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await settle(t);
      expect(c.lyrics.look.bible!.align, 'center');
      expect(c.lyrics.look.songs.align, 'center');
      expect(c.lyrics.look.songs.size, 'm', reason: 'untouched');
      // The Songs tab: no Verses per slide, and a change there is the songs'.
      await bring(t, 'lyrics-look-tab-songs');
      await t.tap(find.byKey(k('lyrics-look-tab-songs')));
      await settle(t);
      expect(has('lyrics-verses-per-slide'), isFalse);
      expect(
        find.textContaining('Also used by announcements and sermons'),
        findsOneWidget,
      );
      await bring(t, 'lyrics-size');
      await t.runAsync(() async {
        await t.tap(find.text('L'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await settle(t);
      expect(c.lyrics.look.songs.size, 'l');
      expect(c.lyrics.look.bible!.size, 's');
      expect(t.takeException(), isNull);
    });
  });

  group('which is in force', () {
    testWidgets('the tag names the look of what is showing and opens it on '
        'its tab; the cells say whose look they show', (t) async {
      final c = await open(t);
      c.lyrics.show('amazing', 0);
      await settle(t);
      expect(
        find.descendant(
          of: find.byKey(k('lyrics-look-tag')),
          matching: find.text('Songs look'),
        ),
        findsOneWidget,
      );
      expect(
        cellValue(t, 'lyrics-background-row'),
        'BACKGROUND|Songs: Mountain dusk',
      );
      expect(cellValue(t, 'lyrics-look'), startsWith('LOOK|Songs: Dim 40%'));

      c.lyrics.show('john', 0);
      await settle(t);
      expect(
        find.descendant(
          of: find.byKey(k('lyrics-look-tag')),
          matching: find.text('Bible look'),
        ),
        findsOneWidget,
      );
      expect(
        cellValue(t, 'lyrics-background-row'),
        'BACKGROUND|Bible: Midnight',
      );
      expect(
        cellValue(t, 'lyrics-look'),
        startsWith('LOOK|Bible: Bottom band · a third · Dim 30%'),
      );
      await t.tap(find.byKey(k('lyrics-look-tag')));
      await settle(t);
      expect(c.lyrics.paneSection, 'look');
      expect(has('lyrics-look-tab-dot-bible'), isTrue);
      expect(has('lyrics-look-tab-dot-songs'), isFalse);
      expect(has('lyrics-verses-per-slide'), isTrue, reason: 'the Bible tab');

      // A song sent with Look open: the tab follows, the dot moves.
      c.lyrics.show('amazing', 1);
      await settle(t);
      expect(has('lyrics-look-tab-dot-songs'), isTrue);
      expect(has('lyrics-verses-per-slide'), isFalse);
      expect(t.takeException(), isNull);
    });

    testWidgets(
      'Standby shows the Songs look; Black and the countdown no tag',
      (t) async {
        final c = await open(t);
        await t.runAsync(
          () => c.lyrics.setLook(c.lyrics.look.copyWith(standby: 'welcome')),
        );
        c.lyrics.show('john', 0);
        c.lyrics.toggleBlack();
        await settle(t);
        expect(has('lyrics-look-tag'), isFalse);
        c.lyrics.toggleBlack();
        c.lyrics.clear();
        await settle(t);
        expect(find.text('Songs look'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets('Background opens on the tab of what is showing, and a tile '
        'changes only that look', (t) async {
      final c = await open(t);
      c.lyrics.show('john', 0);
      await settle(t);
      await openCell(t, 'lyrics-background-row');
      expect(has('lyrics-bg-tabs'), isTrue);
      expect(has('lyrics-bg-tab-dot-bible'), isTrue);
      expect(find.byKey(k('lyrics-bg-why')), findsOneWidget);
      await bring(t, 'lyrics-bg-ocean');
      await t.runAsync(() async {
        await t.tap(find.byKey(k('lyrics-bg-ocean')));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await settle(t);
      expect(c.lyrics.look.bible!.background, 'ocean');
      expect(c.lyrics.look.songs.background, 'mountain_dusk');
      expect(t.takeException(), isNull);
    });
  });

  group('goldens', () {
    for (final (name, size, scale) in [
      ('1366', const Size(1366, 768), 1.0),
      ('phone', const Size(360, 780), 1.0),
      ('phone-text16', const Size(360, 780), 1.6),
    ]) {
      testWidgets('Look with the switch off, $name', (t) async {
        final c = await open(t, size: size, textScale: scale, split: false);
        c.lyrics.show('amazing', 0);
        await settle(t);
        await openCell(t, 'lyrics-look');
        await bring(t, 'lyrics-per-kind', alignment: .25);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/look-kind-off-$name.png'),
        );
      });

      testWidgets('Look on the Songs tab, $name', (t) async {
        final c = await open(t, size: size, textScale: scale);
        c.lyrics.show('amazing', 0);
        await settle(t);
        await openCell(t, 'lyrics-look');
        await bring(t, 'lyrics-per-kind', alignment: .25);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/look-kind-songs-$name.png'),
        );
      });

      testWidgets('Look on the Bible tab, $name', (t) async {
        final c = await open(t, size: size, textScale: scale);
        c.lyrics.show('john', 0);
        await settle(t);
        await openCell(t, 'lyrics-look');
        await bring(t, 'lyrics-per-kind', alignment: .25);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/look-kind-bible-$name.png'),
        );
      });

      testWidgets('the shared part of Look, $name', (t) async {
        final c = await open(t, size: size, textScale: scale);
        c.lyrics.show('john', 0);
        await settle(t);
        await openCell(t, 'lyrics-look');
        await bring(t, 'lyrics-look-shared', alignment: .3);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/look-kind-shared-$name.png'),
        );
      });

      testWidgets('Background with its tabs, $name', (t) async {
        final c = await open(t, size: size, textScale: scale);
        c.lyrics.show('john', 0);
        await settle(t);
        await openCell(t, 'lyrics-background-row');
        await bring(t, 'lyrics-bg-tabs', alignment: .25);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/look-kind-background-$name.png'),
        );
      });

      for (final (what, id) in [('song', 'amazing'), ('passage', 'john')]) {
        testWidgets('the pane with the tag for a $what, $name', (t) async {
          final c = await open(t, size: size, textScale: scale);
          c.lyrics.show(id, 0);
          await settle(t);
          await bring(t, 'lyrics-preview', alignment: .25);
          expect(t.takeException(), isNull);
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('../goldens/look-kind-pane-$what-$name.png'),
          );
        });
      }
    }
  });
}
