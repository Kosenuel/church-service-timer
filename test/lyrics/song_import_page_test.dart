import 'dart:convert';
import 'dart:io';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/app/platform.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/song_import_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget_setup.dart';
import 'library_page_test.dart'
    show LibraryPort, chord, golden, k, kjv, openLibrary, openSheet, tap;
import 'lyrics_page_test.dart' show settle;

// Import songs and files: the menu, choosing files, the check list (songs
// here already, unreadable files, Look inside), adding with a tag, Undo,
// and pasting several songs. See docs/LYRICS-DESIGN.md, "Importing songs".

Uint8List fixture(String name) =>
    File('test/fixtures/songs/$name').readAsBytesSync();

PickedFile picked(String name, [String? as]) =>
    PickedFile(as ?? name, fixture(name));

PickedFile text(String name, String content) =>
    PickedFile(name, Uint8List.fromList(utf8.encode(content)));

/// A pick of the files a church might choose: six formats, a text file of
/// three songs, and two that cannot be read.
List<PickedFile> aChoice() => [
  picked('amazing-grace.txt'),
  picked('holy-holy-holy.xml', 'Holy Holy Holy.xml'),
  picked('be-thou-my-vision.cho'),
  picked('come-thou-fount-songselect.txt', 'Come Thou Fount - SongSelect.txt'),
  picked('blessed-assurance.usr', 'BlessedAssurance.usr'),
  picked('sunday-hymns.txt', 'Sunday hymns.txt'),
  picked('it-is-well.xml', 'It Is Well'),
  PickedFile(
    'Abide-with-me.docx',
    Uint8List.fromList([
      ...'PK'.codeUnits,
      3,
      4,
      ...'[Content_Types].xml word/document.xml'.codeUnits,
    ]),
  ),
  PickedFile(
    'Worship set.pro',
    Uint8List.fromList([0x0A, 0x04, 0x00, 0x08, 0x01, 0x12, 0x00, 0xFF, 0x00]),
  ),
];

/// Songs already in the Library: Amazing Grace with the same words as the
/// file, Holy Holy Holy with two verses where the file has three.
Future<void> seed(AppController c) async {
  final grace = readSongFile(
    'a.txt',
    fixture('amazing-grace.txt'),
  ).songs.single;
  final holy = readSongFile(
    'h.xml',
    fixture('holy-holy-holy.xml'),
  ).songs.single;
  await c.lyrics.changeLibrary(
    (now) => now.savedAll([
      grace.item.copyWith(id: 'grace', updated: 1),
      holy.item.copyWith(
        id: 'holy',
        updated: 1,
        sections: [holy.item.sections[0], holy.item.sections[1]],
        order: const [],
        by: 'Reginald Heber',
        ccli: '',
        copyright: '',
      ),
    ]),
  );
}

Future<AppController> openImport(
  WidgetTester t, {
  Size size = const Size(1366, 900),
  bool desktop = true,
  List<PickedFile>? files,
  bool seeded = true,
  bool paste = false,
}) async {
  final c = await openLibrary(t, size: size, desktop: desktop);
  if (seeded) await seed(c);
  (c.port as LibraryPort).songFiles = files;
  // On a phone the Library is in a sheet.
  if (size.width < 600) await openSheet(t);
  await tap(t, 'lyrics-library-menu');
  await t.tap(
    find.byKey(k(paste ? 'lyrics-library-paste' : 'lyrics-library-import')),
  );
  await settle(t);
  return c;
}

Future<void> choose(WidgetTester t) async {
  await t.tap(find.byKey(k('song-import-pick')));
  await settle(t);
  // A file at a time between frames.
  for (var i = 0; i < 40; i++) {
    await t.pump(const Duration(milliseconds: 20));
  }
  await settle(t);
}

Future<void> tapKey(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(k(key)));
  await t.pump();
  await t.tap(find.byKey(k(key)));
  await settle(t);
}

String says(WidgetTester t, String key) =>
    (t.widget(find.byKey(k(key))) as Text).data ?? '';

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    kjv = await BibleLibrary.load();
  });

  group('the menu', () {
    testWidgets('has one Import songs and files, Paste several songs, Export', (
      t,
    ) async {
      final c = await openLibrary(t);
      await tap(t, 'lyrics-library-menu');
      expect(find.text('Import songs and files…'), findsOneWidget);
      expect(find.text('Paste several songs…'), findsOneWidget);
      expect(find.text('Export the library…'), findsOneWidget);
      expect(find.text('Import a library file…'), findsNothing);
      await t.tap(find.byKey(k('lyrics-library-import')));
      await settle(t);
      expect(find.byKey(k('song-import-choose')), findsOneWidget);
      expect(find.text('Choose files…'), findsOneWidget);
      expect(find.textContaining('right to show'), findsOneWidget);
      expect(
        find.textContaining('Nothing is fetched from the internet'),
        findsOneWidget,
      );
      expect(c.state.lyrics.items, hasLength(8));
    });

    testWidgets('Paste several songs starts on the paste box', (t) async {
      await openImport(t, paste: true, seeded: false);
      final field = t.widget<TextField>(find.byKey(k('song-import-paste')));
      expect(field.focusNode!.hasFocus, isTrue);
    });
  });

  group('the check', () {
    testWidgets('counts, a row for each song, the format of each', (t) async {
      await openImport(t, size: const Size(1366, 1800), files: aChoice());
      await choose(t);
      expect(find.byKey(k('song-import-list')), findsOneWidget);
      // 7 files that hold songs, one of them three; two cannot be read.
      expect(says(t, 'song-import-found-count'), '9');
      expect(find.textContaining('songs found in 9 files'), findsOneWidget);
      for (final title in [
        'Amazing Grace',
        'Holy, Holy, Holy',
        'Be Thou My Vision',
        'Come Thou Fount of Every Blessing',
        'Blessed Assurance',
        'Rock of Ages',
        'Abide with Me',
        'When I Survey the Wondrous Cross',
        'It Is Well with My Soul',
      ]) {
        expect(find.textContaining(title), findsWidgets, reason: title);
      }
      for (final f in [
        'Plain text',
        'OpenLP (OpenLyrics)',
        'ChordPro',
        'SongSelect text',
        'SongSelect .usr',
        'OpenSong',
      ]) {
        expect(find.text(f), findsWidgets, reason: f);
      }
      expect(find.text('3 songs in one file: '), findsNothing);
      expect(find.textContaining('in one file:'), findsOneWidget);
      // Chords are said to be taken out; the line saying who wrote it is
      // the song's own.
      expect(find.textContaining('22 chords taken out'), findsOneWidget);
      expect(find.textContaining('No section names in the file'), findsWidgets);
    });

    testWidgets('songs here already: same words Skip, different Keep both', (
      t,
    ) async {
      await openImport(t, size: const Size(1366, 1800), files: aChoice());
      await choose(t);
      expect(
        find.textContaining('You have this song already, with the same words.'),
        findsOneWidget,
      );
      // Holy Holy Holy and It Is Well have other words here.
      expect(
        find.textContaining('You have a song with this title already.'),
        findsNWidgets(2),
      );
      expect(
        find.textContaining('The file has 3 slides. Yours has 2.'),
        findsNWidgets(2),
      );
      // Amazing Grace is skipped, Holy Holy Holy is kept beside.
      final chosen = {
        for (final e in t.widgetList<InkWell>(find.byType(InkWell)))
          if (e.key is ValueKey<String>) (e.key! as ValueKey<String>).value,
      };
      expect(chosen, contains('song-import-choice-0:0-skip'));
      // 9 found: Amazing Grace skipped, the other 8 to add.
      expect(says(t, 'song-import-add-count'), '8');
      // Replace all, then Skip all, then Keep both.
      await tapKey(t, 'song-import-all-replace');
      expect(says(t, 'song-import-add-count'), '9');
      expect(find.text('to replace'), findsOneWidget);
      await tapKey(t, 'song-import-all-skip');
      // Skipping the three here already leaves the other six.
      expect(says(t, 'song-import-add-count'), '6');
      await tapKey(t, 'song-import-all-keepBoth');
      expect(says(t, 'song-import-add-count'), '9');
    });

    testWidgets('files that cannot be read say why and the one step', (
      t,
    ) async {
      await openImport(t, size: const Size(1366, 1800), files: aChoice());
      await choose(t);
      expect(find.text('Could not be read'), findsOneWidget);
      expect(find.text('A Word document cannot be read.'), findsOneWidget);
      expect(
        find.text(
          'In Word choose File, Save As, Plain text (.txt), then import that file.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'This is a ProPresenter 7 file, which only ProPresenter can open.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'In ProPresenter choose File, Export, Plain text, then import the .txt file.',
        ),
        findsOneWidget,
      );
      expect(find.text('Not added'), findsNWidgets(2));
    });

    testWidgets('Look inside shows the sections, and the chords taken out', (
      t,
    ) async {
      await openImport(t, size: const Size(1366, 1800), files: aChoice());
      await choose(t);
      expect(find.text('In the file'), findsNothing);
      // Be Thou My Vision is the third file.
      await tapKey(t, 'song-import-peek-2:0');
      expect(find.text('Hide the words'), findsOneWidget);
      expect(find.text('IN THE FILE'), findsOneWidget);
      expect(find.text('ON THE SCREENS'), findsOneWidget);
      expect(find.textContaining('[D]Be Thou my [G]Vision'), findsOneWidget);
      expect(find.text('VERSE 1'), findsWidgets);
      await tapKey(t, 'song-import-peek-2:0');
      expect(find.text('IN THE FILE'), findsNothing);
    });

    testWidgets('unticking a song, and the count follows', (t) async {
      await openImport(t, size: const Size(1366, 1800), files: aChoice());
      await choose(t);
      await tapKey(t, 'song-import-on-2:0');
      expect(says(t, 'song-import-add-count'), '7');
      expect(find.text('Add 7 songs'), findsOneWidget);
      await tapKey(t, 'song-import-on-2:0');
      expect(says(t, 'song-import-add-count'), '8');
      // A song here already: ticking it again keeps both.
      await tapKey(t, 'song-import-on-0:0');
      expect(says(t, 'song-import-add-count'), '9');
    });
  });

  group('the same song twice in one import', () {
    List<PickedFile> twice() => [
      picked('amazing-grace.txt', 'Amazing Grace.txt'),
      picked('amazing-grace.txt', 'Amazing Grace copy.txt'),
      picked('be-thou-my-vision.cho'),
    ];

    testWidgets('one is added, the other is a row under Left out', (t) async {
      final c = await openImport(
        t,
        size: const Size(1366, 1200),
        files: twice(),
        seeded: false,
      );
      await choose(t);
      expect(says(t, 'song-import-found-count'), '2');
      expect(find.text('Left out'), findsWidgets);
      expect(find.byKey(k('song-import-left-out')), findsOneWidget);
      expect(
        find.text('The same song is in this import twice: only one is added.'),
        findsOneWidget,
      );
      expect(find.text('Amazing Grace copy.txt'), findsOneWidget);
      expect(find.text('1'), findsWidgets);
      await tapKey(t, 'song-import-add');
      expect(says(t, 'song-import-done-head'), '2 songs added, 1 left out.');
      expect(
        c.state.lyrics.items.where((i) => i.title == 'Amazing Grace'),
        hasLength(1),
      );
      expect(c.lyrics.undoWhat, 'Imported: 2 songs added, 1 left out.');
    });

    testWidgets('on a computer', (t) async {
      await openImport(
        t,
        size: const Size(1366, 768),
        files: twice().take(2).toList(),
        seeded: false,
      );
      await choose(t);
      await golden(t, 'song-import-left-out-1366');
    });
  });

  group('the top bar', () {
    testWidgets('the title starts 56 px in and the steps end 16 px in', (
      t,
    ) async {
      await openImport(t, size: const Size(1366, 768));
      expect(t.getTopLeft(find.text('Import songs')).dx, 56);
      expect(t.getTopRight(find.byKey(k('song-import-steps'))).dx, 1366 - 16);
    });
  });

  group('adding', () {
    testWidgets('tags every song, one Undo takes the whole import back', (
      t,
    ) async {
      final c = await openImport(
        t,
        size: const Size(1366, 1800),
        files: aChoice(),
      );
      await choose(t);
      final before = c.state.lyrics.items.length;
      await tapKey(t, 'song-import-add');
      expect(find.byKey(k('song-import-done')), findsOneWidget);
      expect(says(t, 'song-import-done-head'), '8 songs added, 1 skipped.');
      expect(find.textContaining('Each is tagged “imported”'), findsOneWidget);
      expect(c.state.lyrics.items.length, before + 8);
      final fresh = c.state.lyrics.items.where(
        (i) => i.tags.contains('imported'),
      );
      expect(fresh, hasLength(8));
      // Details kept.
      final fount = c.state.lyrics.items.firstWhere(
        (i) => i.title == 'Come Thou Fount of Every Blessing',
      );
      expect(fount.ccli, '108389');
      expect(fount.copyright, 'Public Domain');
      expect(fount.by, 'Robert Robinson');
      expect(
        c.state.lyrics.items.where((i) => i.title == 'Amazing Grace'),
        hasLength(1),
      );
      // The files that were not read are said again, with the one step.
      expect(find.byKey(k('song-import-done-problems')), findsOneWidget);
      expect(find.textContaining('2 files could not be read'), findsOneWidget);
      // One Undo.
      expect(c.lyrics.undoWhat, 'Imported: 8 songs added, 1 skipped.');
      await tapKey(t, 'song-import-undo');
      expect(c.state.lyrics.items.length, before);
      expect(find.byKey(k('song-import-list')), findsOneWidget);
      expect(says(t, 'song-import-add-count'), '8');
    });

    testWidgets('Ctrl+Z in the Library takes the import back too', (t) async {
      final c = await openImport(
        t,
        size: const Size(1366, 1800),
        files: aChoice(),
      );
      await choose(t);
      final before = c.state.lyrics.items.length;
      await tapKey(t, 'song-import-add');
      await t.tap(find.byKey(k('song-import-show')));
      await settle(t);
      expect(c.state.lyrics.items.length, before + 8);
      await chord(t, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyZ);
      expect(c.state.lyrics.items.length, before);
    });

    testWidgets('Replace keeps the old words as an earlier version', (t) async {
      final c = await openImport(
        t,
        size: const Size(1366, 1800),
        files: aChoice(),
      );
      await choose(t);
      await tapKey(t, 'song-import-choice-1:0-replace');
      expect(find.text('to replace'), findsOneWidget);
      await tapKey(t, 'song-import-add');
      expect(
        says(t, 'song-import-done-head'),
        '7 songs added, 1 replaced, 1 skipped.',
      );
      expect(find.textContaining('kept as earlier versions'), findsOneWidget);
      final holy = c.state.lyrics.byId('holy')!;
      expect(holy.sections, hasLength(3));
      expect(holy.tags, contains('imported'));
      expect(holy.ccli, '20481');
      final earlier = c.state.lyricHistory.of('holy');
      expect(earlier, hasLength(1));
      expect(earlier.single.sections, hasLength(2));
      // Replaced, not added: there is still one.
      expect(
        c.state.lyrics.items.where((i) => i.title == 'Holy, Holy, Holy'),
        hasLength(1),
      );
      await tapKey(t, 'song-import-undo');
      expect(c.state.lyrics.byId('holy')!.sections, hasLength(2));
    });

    testWidgets('Keep both adds a second one; Skip all adds nothing for them', (
      t,
    ) async {
      final c = await openImport(
        t,
        size: const Size(1366, 1800),
        files: aChoice(),
      );
      await choose(t);
      await tapKey(t, 'song-import-add');
      expect(
        c.state.lyrics.items.where((i) => i.title == 'Holy, Holy, Holy'),
        hasLength(2),
      );
    });

    testWidgets('a tag of your own, or none', (t) async {
      final c = await openImport(
        t,
        files: [picked('amazing-grace.txt')],
        seeded: false,
      );
      await choose(t);
      await t.enterText(find.byKey(k('song-import-tag')), 'Sunday 6 Dec');
      await t.pump();
      expect(find.text('Tagged “Sunday 6 Dec”'), findsOneWidget);
      await t.enterText(find.byKey(k('song-import-tag')), '');
      await t.pump();
      expect(find.textContaining('Tagged'), findsNothing);
      await tapKey(t, 'song-import-add');
      expect(c.state.lyrics.items.last.tags, isEmpty);
      expect(find.textContaining('is tagged'), findsNothing);
    });

    testWidgets('nothing to add leaves Add off', (t) async {
      await openImport(t, files: [picked('amazing-grace.txt')]);
      await choose(t);
      expect(find.text('Nothing to add'), findsOneWidget);
      expect(
        t.widget<FilledButton>(find.byKey(k('song-import-add'))).onPressed,
        isNull,
      );
    });

    testWidgets('respects the Library\'s limit', (t) async {
      final c = await openLibrary(t, size: const Size(1366, 900));
      final many = [
        for (var i = 0; i < lyricLibraryLimit - 8; i++)
          LyricItem(id: 'f$i', kind: 'song', title: 'Filler $i', words: 'a$i'),
      ];
      await c.lyrics.changeLibrary((now) => now.savedAll(many));
      (c.port as LibraryPort).songFiles = [picked('amazing-grace.txt')];
      await tap(t, 'lyrics-library-menu');
      await t.tap(find.byKey(k('lyrics-library-import')));
      await settle(t);
      await choose(t);
      expect(find.textContaining('this is 1 over'), findsOneWidget);
      expect(
        t.widget<FilledButton>(find.byKey(k('song-import-add'))).onPressed,
        isNull,
      );
    });

    testWidgets('a Library file comes through the same check', (t) async {
      final c = await openImport(
        t,
        size: const Size(1366, 1800),
        files: [
          text(
            'slides.json',
            exportLibraryFile([
              LyricItem(
                id: 'x1',
                kind: 'song',
                title: 'Way Maker',
                words: 'Their words',
                ccli: '7',
              ),
              LyricItem(
                id: 'faith',
                kind: 'announcement',
                title: 'Picnic',
                words: 'Sunday at noon',
              ),
            ], 0),
          ),
        ],
      );
      await choose(t);
      expect(find.text('Library file'), findsNWidgets(2));
      expect(find.text('Picnic'), findsWidgets);
      // The id 'faith' is in the Library already (as a song): the same id
      // is a duplicate whatever it is called.
      await tapKey(t, 'song-import-add');
      expect(
        c.state.lyrics.items.any(
          (i) => i.title == 'Way Maker' && i.ccli == '7',
        ),
        isTrue,
      );
      expect(c.state.lyrics.items.any((i) => i.title == 'Picnic'), isTrue);
    });
  });

  group('pasting', () {
    testWidgets('the count follows what is typed', (t) async {
      await openImport(t, paste: true, seeded: false);
      expect(
        t
            .widget<FilledButton>(find.byKey(k('song-import-paste-check')))
            .onPressed,
        isNull,
      );
      await t.enterText(
        find.byKey(k('song-import-paste')),
        'One\n\nwords of one',
      );
      await t.pump();
      expect(find.text('1 song found:'), findsOneWidget);
      expect(find.text('Check 1 song'), findsOneWidget);
      await t.enterText(
        find.byKey(k('song-import-paste')),
        'One\n\nwords of one\n---\nTwo\n\nwords of two',
      );
      await t.pump();
      expect(find.text('2 songs found:'), findsOneWidget);
      expect(find.text('Check 2 songs'), findsOneWidget);
    });

    testWidgets('the example is three dashes, SongSelect and four songs', (
      t,
    ) async {
      final c = await openImport(t, paste: true);
      await t.tap(find.byKey(k('song-import-example')));
      await t.pump();
      expect(find.text('4 songs found:'), findsOneWidget);
      await tapKey(t, 'song-import-paste-check');
      expect(find.text('Pasted'), findsWidgets);
      expect(find.textContaining('songs found in 1 file'), findsOneWidget);
      await tapKey(t, 'song-import-add');
      final fount = c.state.lyrics.items.firstWhere(
        (i) => i.title == 'Come Thou Fount of Every Blessing',
      );
      expect(fount.ccli, '108389');
      expect(fount.by, 'Robert Robinson');
    });
  });

  group('picking', () {
    testWidgets('cancelling the picker changes nothing', (t) async {
      await openImport(t, files: null);
      await t.tap(find.byKey(k('song-import-pick')));
      await settle(t);
      expect(find.byKey(k('song-import-choose')), findsOneWidget);
    });

    testWidgets('Cancel on the check goes back to choosing', (t) async {
      final c = await openImport(
        t,
        files: [picked('amazing-grace.txt')],
        seeded: false,
      );
      await choose(t);
      await tapKey(t, 'song-import-cancel');
      expect(find.byKey(k('song-import-choose')), findsOneWidget);
      expect(c.state.lyrics.items, hasLength(8));
    });
  });

  group('screenshots', () {
    testWidgets('Choose on a computer', (t) async {
      await openImport(t, size: const Size(1366, 768));
      await golden(t, 'song-import-choose-1366');
    });

    testWidgets('Choose on a phone, with songs pasted', (t) async {
      await openImport(
        t,
        size: const Size(360, 780),
        desktop: false,
        paste: true,
      );
      await t.enterText(find.byKey(k('song-import-paste')), songImportExample);
      await t.pump();
      await golden(t, 'song-import-choose-phone');
    });

    testWidgets(
      'Check on a computer, with songs here already and files that cannot be read',
      (t) async {
        await openImport(
          t,
          size: const Size(1366, 768),
          files: [
            picked('amazing-grace.txt'),
            picked('holy-holy-holy.xml', 'Holy Holy Holy.xml'),
            aChoice()[7],
          ],
        );
        await choose(t);
        await golden(t, 'song-import-check-1366');
      },
    );

    testWidgets('Check on a phone', (t) async {
      await openImport(
        t,
        size: const Size(360, 780),
        desktop: false,
        files: [
          picked('amazing-grace.txt'),
          picked('holy-holy-holy.xml', 'Holy Holy Holy.xml'),
          aChoice()[7],
        ],
      );
      await choose(t);
      await golden(t, 'song-import-check-phone');
    });

    testWidgets('Look inside, with the chords taken out', (t) async {
      await openImport(
        t,
        size: const Size(1366, 768),
        files: [
          picked('be-thou-my-vision.cho'),
          picked('holy-holy-holy.xml', 'Holy Holy Holy.xml'),
        ],
      );
      await choose(t);
      await tapKey(t, 'song-import-peek-0:0');
      await golden(t, 'song-import-inside-1366');
    });

    testWidgets('Look inside on a phone', (t) async {
      await openImport(
        t,
        size: const Size(360, 780),
        desktop: false,
        files: [picked('be-thou-my-vision.cho')],
      );
      await choose(t);
      await tapKey(t, 'song-import-peek-0:0');
      await golden(t, 'song-import-inside-phone');
    });

    testWidgets('Done on a computer', (t) async {
      await openImport(
        t,
        size: const Size(1366, 768),
        files: [
          picked('amazing-grace.txt'),
          picked('holy-holy-holy.xml', 'Holy Holy Holy.xml'),
          picked('be-thou-my-vision.cho'),
          aChoice()[7],
        ],
      );
      await choose(t);
      await tapKey(t, 'song-import-choice-1:0-replace');
      await tapKey(t, 'song-import-add');
      await golden(t, 'song-import-done-1366');
    });

    testWidgets('Done on a phone', (t) async {
      await openImport(
        t,
        size: const Size(360, 780),
        desktop: false,
        files: [
          picked('holy-holy-holy.xml', 'Holy Holy Holy.xml'),
          picked('be-thou-my-vision.cho'),
          aChoice()[7],
        ],
      );
      await choose(t);
      await tapKey(t, 'song-import-add');
      await golden(t, 'song-import-done-phone');
    });
  });
}
