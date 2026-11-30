import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/library_list.dart';
import 'package:church_service_timer/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget_setup.dart';
import 'lyrics_page_test.dart' show DesktopPort, settle;

// A church with a thousand songs: the Library list must find, sort and draw
// them without a pause the operator can see. See docs/LYRICS-DESIGN.md,
// "Managing the Library".

/// About as long as a real hymn: four verses and a chorus of four lines,
/// some 1,200 characters, with a word that only some songs have.
String words(int n) {
  final verse = [
    for (var l = 0; l < 4; l++)
      'Line $l of verse number with words to sing for song $n',
  ].join('\n');
  return [
    for (var v = 1; v <= 4; v++) 'Verse $v\n$verse',
    'Chorus\n${n % 10 == 0 ? 'Amazing grace how sweet the sound' : 'Holy holy holy Lord God almighty'}\nSing it again and again\nPraise him all you people\nAmen amen',
  ].join('\n\n');
}

List<LyricItem> thousand() => [
  for (var n = 0; n < 1000; n++)
    LyricItem(
      id: 'song$n',
      kind: 'song',
      title: 'Song ${(n * 7919 % 1000).toString().padLeft(3, '0')}',
      words: words(n),
      tags: [if (n % 3 == 0) 'hymn', if (n % 5 == 0) 'youth'],
      archived: n % 50 == 49,
      updated: n,
    ),
];

void main() {
  setUpAll(loadAppFonts);

  final library = LyricsLibrary(
    items: thousand(),
    lastUsed: {for (var n = 0; n < 1000; n += 4) 'song$n': 1000000 + n},
  );
  const today = '2026-11-30';

  test('a thousand songs: the list finds, narrows and sorts them right', () {
    List<LyricItem> view(LibraryQuery q) => libraryView(library, q);
    final all = view(const LibraryQuery(today: today));
    // 20 are archived and left out.
    expect(all, hasLength(980));
    // Last used first (newest first), then the rest by when they were saved.
    expect(all.first.id, 'song996');
    expect(all[249].id, 'song0');
    expect(all[250].id, 'song998');
    final byName = view(const LibraryQuery(today: today, sort: 'name'));
    final titles = [for (final i in byName) i.title];
    expect(titles, [...titles]..sort());
    // Words in the songs, with every kind looked at.
    final grace = view(const LibraryQuery(today: today, text: 'amazing GRACE'));
    expect(grace.every((i) => int.parse(i.id.substring(4)) % 10 == 0), isTrue);
    expect(grace, hasLength(100));
    // Tags all have to match.
    final both = view(const LibraryQuery(today: today, tags: {'hymn', 'Youth'}));
    expect(both.every((i) => i.hasTag('hymn') && i.hasTag('youth')), isTrue);
    expect(both, hasLength(67));
    expect(
      view(const LibraryQuery(today: today, showHidden: true)),
      hasLength(1000),
    );
  });

  test('a search of a thousand songs takes well under a frame', () {
    // A frame at 60 a second is 16.7 ms, and building and drawing the list
    // need most of it, so the search and sort at each key are allowed a
    // quarter: 4 ms. Each song's search text is worked out once (on first
    // use, here in the warm-up), as it is in the app.
    for (final q in ['a', 'gr', 'grace', 'zzz']) {
      libraryView(library, LibraryQuery(today: today, text: q));
    }
    final times = <int>[];
    final keys = ['a', 'am', 'ama', 'amaz', 'amazi', 'amazin', 'amazing'];
    for (var run = 0; run < 5; run++) {
      for (final q in keys) {
        for (final sort in librarySorts.keys) {
          final w = Stopwatch()..start();
          libraryView(
            library,
            LibraryQuery(today: today, text: q, sort: sort),
          );
          times.add(w.elapsedMicroseconds);
        }
      }
    }
    times.sort();
    final median = times[times.length ~/ 2];
    // ignore: avoid_print
    print(
      'A thousand songs: search and sort take ${median / 1000} ms '
      '(median of ${times.length}; slowest ${times.last / 1000} ms).',
    );
    expect(median, lessThan(4000));
  });

  testWidgets('a thousand songs: the list builds only the rows it shows', (
    t,
  ) async {
    setScreen(t, const Size(1366, 768));
    final c = AppController(DesktopPort());
    await c.initialize(startTicker: false);
    await c.lyrics.changeLibrary((now) => now.savedAll(thousand()));
    await t.pumpWidget(TimerApp(controller: c));
    await settle(t);
    await t.tap(find.text('Slides').first);
    await settle(t);
    expect(t.takeException(), isNull);
    final rows = find.byType(LibraryRow).evaluate().length;
    expect(rows, inInclusiveRange(1, 30));
    // Typing in the box does not build them all either.
    await t.enterText(find.byKey(const ValueKey('lyrics-search')), 'song 5');
    await settle(t);
    expect(find.byType(LibraryRow).evaluate().length, lessThan(30));
    await t.pumpWidget(const SizedBox());
  });
}
