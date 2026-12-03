import 'dart:convert';
import 'dart:io';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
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
}
