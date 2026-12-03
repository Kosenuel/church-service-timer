import 'dart:convert';
import 'dart:io';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/lyric_backgrounds.dart';
import 'package:church_service_timer/pairing/stage_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/widget_setup.dart';

/// A song and a Bible passage on a stage screen, each in its own look: the
/// song full screen on Sunrise, the passage on Midnight in a bottom band,
/// or full screen on Linen, smaller and from the left. See
/// docs/LYRICS-DESIGN.md, "A look for songs and another for Bible
/// passages".
late Bible kjv;

const songs = KindLook(background: 'sunrise', dim: 35, size: 'l');

Future<AppController> open(KindLook bible) async {
  final c = AppController(FakePort());
  await c.initialize(startTicker: false);
  addTearDown(c.dispose);
  BibleLibrary.adopt(kjv);
  await c.lyrics.save(
    LyricItem(
      id: 'grace',
      kind: 'song',
      title: 'Amazing Grace',
      words:
          'Verse 2\n’Twas grace that taught my heart to fear,\nAnd grace my fears relieved;\nHow precious did that grace appear\nThe hour I first believed.',
    ),
  );
  final r = kjv.read('John 3:16-18');
  await c.lyrics.save(
    LyricItem(
      id: 'john',
      kind: 'scripture',
      title: r.reference,
      version: r.version,
      verses: r.verses,
    ),
  );
  await c.lyrics.setLook(
    LyricsLook(songs: songs, bible: bible, perKind: true, motion: 'still'),
  );
  return c;
}

Future<void> show(WidgetTester t, AppController c) async {
  const size = Size(960, 540);
  setScreen(t, size);
  final data = c.stageWindowSnapshot();
  await t.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: MediaQuery(
        data: const MediaQueryData(size: size),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: StageSurface(data: data, stale: false),
        ),
      ),
    ),
  );
  await t.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() {
    kjv = Bible.parse(
      utf8.decode(
        gzip.decode(File('assets/bible/kjv.txt.gz').readAsBytesSync()),
      ),
    );
  });

  const band = KindLook(
    background: 'midnight',
    dim: 20,
    size: 's',
    align: 'left',
    place: 'band',
    bandOpacity: 70,
  );
  const linen = KindLook(background: 'linen', size: 's', align: 'left');

  testWidgets('a song full screen in the Songs look', (t) async {
    final c = await open(band);
    c.lyrics.show('grace', 0);
    await show(t, c);
    expect(find.byKey(const ValueKey('lyric-band')), findsNothing);
    expect(t.takeException(), isNull);
    await expectLater(
      find.byType(StageSurface),
      matchesGoldenFile('../goldens/look-kind-stage-song.png'),
    );
  });

  testWidgets('a passage in a bottom band in the Bible look, while songs '
      'fill the screen', (t) async {
    final c = await open(band);
    c.lyrics.show('john', 0);
    await show(t, c);
    expect(find.byKey(const ValueKey('lyric-band')), findsOneWidget);
    expect(t.takeException(), isNull);
    await expectLater(
      find.byType(StageSurface),
      matchesGoldenFile('../goldens/look-kind-stage-passage-band.png'),
    );
  });

  testWidgets('a passage full screen on Linen, smaller, from the left', (
    t,
  ) async {
    final c = await open(linen);
    c.lyrics.show('john', 0);
    await show(t, c);
    expect(find.byKey(const ValueKey('lyric-band')), findsNothing);
    expect(t.takeException(), isNull);
    await expectLater(
      find.byType(StageSurface),
      matchesGoldenFile('../goldens/look-kind-stage-passage-linen.png'),
    );
  });

  testWidgets('a change of background between a song and a passage keeps '
      'the last one up until the next is ready, with no gap', (t) async {
    final c = await open(band);
    c.lyrics.show('grace', 0);
    await show(t, c);
    c.lyrics.show('john', 0);
    await show(t, c);
    // Drawn designs are ready at once: the passage's is up.
    expect(find.byKey(const ValueKey('lyric-band')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a photo not read yet: the last background stays up until it '
      'is, then the photo; read once, it comes at once', (t) async {
    Widget bg(String id) =>
        MaterialApp(home: LyricBackground(id: id, moving: false));
    bool drawn(String id) => find
        .byWidgetPredicate(
          (w) =>
              w is CustomPaint &&
              w.painter is LyricBackgroundPainter &&
              (w.painter! as LyricBackgroundPainter).id == id,
        )
        .evaluate()
        .isNotEmpty;
    await t.pumpWidget(bg('midnight'));
    expect(drawn('midnight'), isTrue);
    await t.pumpWidget(bg('photo:candle'));
    // Held: no dark gap while the photo is read.
    expect(drawn('midnight'), isTrue);
    expect(find.byType(Image), findsNothing);
    for (var i = 0; i < 50 && find.byType(Image).evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }
    expect(find.byType(Image), findsOneWidget);
    expect(drawn('midnight'), isFalse);
    // Back to the design and to the photo again: in the cache, so at once.
    await t.pumpWidget(bg('midnight'));
    await t.pumpWidget(bg('photo:candle'));
    expect(find.byType(Image), findsOneWidget);
  });
}
