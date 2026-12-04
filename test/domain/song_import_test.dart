import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:church_service_timer/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/versions.dart';

// Reading song files by looking inside them: each format, the encodings it
// may come in, files that cannot be read and say why, and a pasted run of
// songs. Fixtures are public-domain hymns laid out as each format's
// documentation describes (see docs/LYRICS-DESIGN.md, "Importing songs").

Uint8List fixture(String name) =>
    File('test/fixtures/songs/$name').readAsBytesSync();

Uint8List utf8Bytes(String s) => Uint8List.fromList(utf8.encode(s));

SongFileReading read(String name, [Uint8List? bytes]) =>
    readSongFile(name, bytes ?? fixture(name));

LyricItem only(SongFileReading r) {
  expect(r.songs, hasLength(1), reason: '${r.problems.map((p) => p.said)}');
  return r.songs.single.item;
}

String wordsOf(LyricItem i) => i.sections.map((s) => s.words).join('\n');

void main() {
  group('plain text', () {
    test('one song: the first line is the title, headings name sections', () {
      final r = read('amazing-grace.txt');
      expect(r.format, formatPlain);
      final i = only(r);
      expect(i.title, 'Amazing Grace');
      expect(i.sections.map((s) => s.name), ['Verse 1', 'Verse 2', 'Verse 3']);
      expect(i.sections.first.words, startsWith('Amazing grace! How sweet'));
      expect(i.kind, 'song');
      i.validate();
    });

    test('several songs divided by a line of three dashes', () {
      final r = read('sunday-hymns.txt');
      expect(r.songs.map((s) => s.item.title), [
        'Rock of Ages',
        'Abide with Me',
        'When I Survey the Wondrous Cross',
      ]);
      // No section names in it: Verse 1, Verse 2 and a note saying so.
      final rock = r.songs.first;
      expect(rock.item.sections.map((s) => s.name), ['Verse 1', 'Verse 2']);
      expect(
        rock.notes.map((n) => n.text),
        contains(contains('No section names in the file')),
      );
    });

    test('a title line, then the words straight after, with no blank line', () {
      final r = readSongFile(
        'when-i-survey.txt',
        utf8Bytes(
          'When I survey the wondrous cross\nOn which the Prince of glory died,\n',
        ),
      );
      // No title line of its own: the file's name is the title.
      expect(only(r).title, 'when-i-survey');
      expect(
        r.songs.single.notes.single.text,
        contains('file’s name is the title'),
      );
    });

    test('a file that opens with a heading takes its title from its name', () {
      final r = readSongFile(
        'Abide_with_me.txt',
        utf8Bytes('Verse 1\nAbide with me; fast falls the eventide;\n'),
      );
      expect(only(r).title, 'Abide with me');
    });

    test('Windows line endings, a byte order mark and tabs', () {
      final text =
          '﻿Rock of Ages\r\n\r\nRock of Ages, cleft for me,\r\n\tLet me hide myself in Thee;\r\n';
      final i = only(readSongFile('r.txt', utf8Bytes(text)));
      expect(i.title, 'Rock of Ages');
      expect(i.sections.single.words, contains('Let me hide myself in Thee;'));
      expect(i.sections.single.words, isNot(contains('\r')));
    });

    test('UTF-16 with a mark, either way round', () {
      const text = 'Abide with Me\n\nAbide with me; fast falls the eventide;\n';
      Uint8List utf16(bool little) {
        final out = <int>[little ? 0xFF : 0xFE, little ? 0xFE : 0xFF];
        for (final u in text.codeUnits) {
          out.addAll(little ? [u & 255, u >> 8] : [u >> 8, u & 255]);
        }
        return Uint8List.fromList(out);
      }

      for (final little in [true, false]) {
        final i = only(readSongFile('a.txt', utf16(little)));
        expect(i.title, 'Abide with Me');
        expect(i.sections.single.words, contains('fast falls'));
      }
    });

    test('Windows-1252 when it is not UTF-8', () {
      // 0x92 is a right single quote in Windows-1252, 0xE9 an e acute.
      final bytes = Uint8List.fromList([
        ...latin1.encode('Abide with Me\n\nEarth'),
        0x92,
        ...latin1.encode('s joys, caf'),
        0xE9,
        ...latin1.encode('\n'),
      ]);
      final i = only(readSongFile('a.txt', bytes));
      expect(i.sections.single.words, 'Earth’s joys, café');
    });

    test('a file with no words, or empty, says so', () {
      final empty = readSongFile('e.txt', Uint8List(0));
      expect(empty.songs, isEmpty);
      expect(empty.problems.single.said, 'This file is empty.');
      final blank = readSongFile('b.txt', utf8Bytes('  \n \n'));
      expect(blank.problems.single.said, 'This file is empty.');
      final title = readSongFile('t.txt', utf8Bytes('Only A Title\n'));
      expect(title.songs, isEmpty);
      expect(title.problems.single.said, contains('No words were found'));
    });

    test('a huge file is refused in plain words, not read', () {
      final big = Uint8List(songFileLimit + 1)
        ..fillRange(0, songFileLimit + 1, 65);
      final r = readSongFile('big.txt', big);
      expect(r.songs, isEmpty);
      expect(r.problems.single.said, contains('too big'));
      expect(r.problems.single.fix, isNotEmpty);
    });

    test('a song too long for the Library is a problem, not a crash', () {
      final long =
          'Long Song\n\n${List.filled(900, 'Words of the song go on').join('\n')}\n';
      final r = readSongFile('long.txt', utf8Bytes(long));
      expect(r.songs, isEmpty);
      expect(r.problems.single.said, contains('12000'));
    });
  });

  group('chords in plain text', () {
    SongFileReading plain(String text, {String name = 'song.txt'}) =>
        readSongFile(name, utf8Bytes(text));

    test('a hymn sheet with chords above the words keeps the words only', () {
      const sheet = '''Amazing Grace

Verse 1
G          G7       C       G
Amazing grace! How sweet the sound
G              Em7   A7  D
That saved a wretch like me!
G         D/F#     Em7    Cadd9
I once was lost, but now am found;
G     D     G
Was blind, but now I see.

Verse 2
G            C       G
’Twas grace that taught my heart to fear,
''';
      final r = plain(sheet);
      final i = only(r);
      expect(i.sections.first.words, startsWith('Amazing grace! How sweet'));
      expect(wordsOf(i), isNot(contains('G7')));
      expect(wordsOf(i), isNot(contains('Em7')));
      expect(wordsOf(i), isNot(contains('Cadd9')));
      expect(i.sections.first.words.split('\n'), hasLength(4));
      final c = r.songs.single;
      // 4 + 4 + 4 + 3 chords in the first verse, 3 in the second.
      expect(c.chords, 18);
      expect(
        c.notes.first.text,
        '18 chords taken out. The screens show the words only.',
      );
      expect(c.chordBefore, startsWith('G          G7'));
      expect(c.chordAfter, 'Amazing grace! How sweet the sound');
    });

    test('words that look like chords stay', () {
      const text = '''Title

A
Add
Bad
Egg
Am I lost
Be Thou my Vision
Dad and Gran
''';
      final i = only(plain(text));
      expect(wordsOf(i), contains('A\nAdd\nBad\nEgg\nAm I lost'));
      expect(plain(text).songs.single.chords, 0);
      for (final word in [
        'A',
        'Add',
        'Bad',
        'Egg',
        'Am',
        'Dad',
        'Be',
        'Amen',
        'Dim',
        'Cab',
      ]) {
        expect(isChordSymbol(word), word == 'A' || word == 'Am', reason: word);
      }
    });

    test(
      'a single chord goes only beside lines of chords, and above words',
      () {
        const sheet = '''Title

Verse 1
G   D   Em
Words of the first line
Am
Words after a lone chord

Verse 2
A
Words only here
''';
        final i = only(plain(sheet));
        expect(wordsOf(i), isNot(contains('Am\n')));
        expect(
          i.sections[0].words,
          'Words of the first line\nWords after a lone chord',
        );
        // With no other line of chords, a lone "A" is a word.
        final lone = only(plain('Title\n\nA\nWords here\n'));
        expect(wordsOf(lone), 'A\nWords here');
        // A lone chord above another line of chords is not taken alone.
        final two = plain('Title\n\nG   D\nAm\nD\nWords\n');
        expect(wordsOf(only(two)), contains('Am'));
      },
    );

    test('tabs or spaces, bar lines, slashes, N.C. and a heading between', () {
      const sheet =
          'Title\n\nVerse 1\nG\tD\tEm\nFirst words\n\n'
          'Chorus\n| A | E |\nChorus words\nN.C.  D/F#  x2\nMore words\n\n'
          'Bridge\nBb   F/A  Gsus4  C+\nBridge words\n';
      final r = plain(sheet);
      final i = only(r);
      expect(i.sections.map((s) => s.name), ['Verse 1', 'Chorus', 'Bridge']);
      expect(i.sections[0].words, 'First words');
      expect(i.sections[1].words, 'Chorus words\nMore words');
      expect(i.sections[2].words, 'Bridge words');
      expect(r.songs.single.chords, 3 + 2 + 1 + 4);
    });

    test('inline [G] chords go; [Chorus] stays a heading', () {
      const text = '''Title

[Verse 1]
Be Thou my [D]Vision, O [G]Lord of my [Em7]heart;
[A] [D]

[Chorus]
High King of [A/C#]Heaven
''';
      final r = plain(text);
      final i = only(r);
      expect(i.sections.map((s) => s.name), ['Verse 1', 'Chorus']);
      expect(i.sections[0].words, 'Be Thou my Vision, O Lord of my heart;');
      expect(i.sections[1].words, 'High King of Heaven');
      expect(r.songs.single.chords, 6);
    });

    test('pasted songs lose their chords too', () {
      final r = readPastedSongs(
        'One\n\nC   G\nWords of one\n---\nTwo\n\nWords of [Am]two\n',
      );
      expect(r.songs.map((s) => s.item.sections.first.words), [
        'Words of one',
        'Words of two',
      ]);
      expect(r.songs.map((s) => s.chords), [2, 1]);
    });
  });

  group('SongSelect lyrics text', () {
    test('the licence lines are the song\'s details, not words', () {
      final r = read('come-thou-fount-songselect.txt');
      expect(r.format, formatSongSelect);
      final i = only(r);
      expect(i.title, 'Come Thou Fount of Every Blessing');
      expect(i.by, 'Robert Robinson');
      expect(i.ccli, '108389');
      expect(i.copyright, 'Public Domain');
      expect(wordsOf(i), isNot(contains('CCLI')));
      expect(wordsOf(i), isNot(contains('SongSelect')));
      expect(i.sections.map((s) => s.name), ['Verse 1', 'Verse 2']);
      expect(r.songs.single.notes.single.good, isTrue);
      expect(r.songs.single.notes.single.text, contains('not words'));
    });

    test('the older order: number, copyright with ©, writers, licence', () {
      const text = '''Amazing Grace

Verse 1
Amazing grace! How sweet the sound
That saved a wretch like me!

CCLI Song # 22025
© Public Domain
John Newton
For use solely with the SongSelect Terms of Use. All rights reserved. www.ccli.com
CCLI License # 99''';
      final i = only(readSongFile('ag.txt', utf8Bytes(text)));
      expect(i.ccli, '22025');
      expect(i.copyright, '© Public Domain');
      expect(i.by, 'John Newton');
    });

    test('a song with no CCLI number but a licence line still ends there', () {
      final found = readPlainSongs(
        'One\n\nWords one\nCCLI License # 1\nTwo\n\nWords two\nCCLI License # 1\n',
      );
      expect(found.songs.map((s) => s.title), ['One', 'Two']);
    });
  });

  group('SongSelect .usr', () {
    test('title, writers, number, copyright and the parts as listed', () {
      final r = read('blessed-assurance.usr');
      expect(r.format, formatUsr);
      final i = only(r);
      expect(i.title, 'Blessed Assurance');
      // "Crosby, Fanny J." reads as "Fanny J. Crosby".
      expect(i.by, 'Fanny J. Crosby, Phoebe P. Knapp');
      expect(i.ccli, '108389');
      expect(i.copyright, 'Public Domain');
      expect(i.sections.map((s) => s.name), ['Verse 1', 'Chorus', 'Verse 2']);
      expect(i.sections[1].words, startsWith('This is my story'));
      expect(i.sections[1].words, contains('\nPraising my Saviour'));
    });

    test('a part named in brackets on its first line', () {
      const usr = '''[File]
[S A1]
Title=Test
Fields=Andere 1/tVers 1
Words=(PRE-CHORUS)/nWords of the pre-chorus/tFirst verse words''';
      final i = only(readSongFile('t.usr', utf8Bytes(usr)));
      expect(i.sections.map((s) => s.name), ['Pre-chorus', 'Verse 1']);
      expect(i.sections.first.words, 'Words of the pre-chorus');
    });

    test('Windows-1252 and a .bin name still read, by looking inside', () {
      final bytes = Uint8List.fromList(
        latin1.encode('[File]\r\n[S A5]\r\nTitle=Caf') +
            [0xE9] +
            latin1.encode('\r\nFields=Verse 1\r\nWords=A line/nAnother\r\n'),
      );
      final i = only(readSongFile('song.bin', bytes));
      expect(i.title, 'Café');
    });

    test('with no words it says so', () {
      final r = readSongFile(
        'x.usr',
        utf8Bytes('[File]\n[S A1]\nTitle=Empty\n'),
      );
      expect(r.songs, isEmpty);
      expect(r.problems.single.said, contains('no words'));
    });
  });

  group('OpenLyrics (OpenLP)', () {
    test('title, writers, copyright, number, order, chords taken out', () {
      final r = read('holy-holy-holy.xml');
      expect(r.format, formatOpenLyrics);
      final i = only(r);
      expect(i.title, 'Holy, Holy, Holy');
      expect(i.by, 'Reginald Heber, John B. Dykes');
      expect(i.copyright, 'Public Domain');
      expect(i.ccli, '20481');
      expect(i.sections.map((s) => s.name), ['Verse 1', 'Verse 2', 'Verse 3']);
      expect(i.order, ['Verse 1', 'Verse 2', 'Verse 3', 'Verse 1']);
      expect(i.sections.first.words, startsWith('Holy, holy, holy! Lord God'));
      expect(
        i.sections.first.words,
        contains('\nEarly in the morning our song shall rise to Thee;'),
      );
      // The comment is not words, the two chords are counted.
      expect(wordsOf(i), isNot(contains('sing softly')));
      final c = r.songs.single;
      expect(c.chords, 2);
      expect(c.chordBefore, contains('[D]Holy'));
      expect(c.chordAfter, startsWith('Holy, holy, holy! Lord God'));
      expect(
        c.notes.first.text,
        '2 chords taken out. The screens show the words only.',
      );
    });

    test('the older layout with a line element, no namespace', () {
      const xml =
          '''<song version="0.7"><properties><titles><title>Rock of Ages</title></titles></properties>
<lyrics><verse name="v1"><lines><line>Rock of Ages, cleft for me,</line><line>Let me hide myself in Thee;</line></lines></verse>
<verse name="c"><lines><line>Refrain words</line></lines></verse></lyrics></song>''';
      final i = only(readSongFile('r.xml', utf8Bytes(xml)));
      expect(i.sections.map((s) => s.name), ['Verse 1', 'Chorus']);
      expect(
        i.sections.first.words,
        'Rock of Ages, cleft for me,\nLet me hide myself in Thee;',
      );
    });

    test(
      'two parts of one verse are one section; another language is left out',
      () {
        const xml =
            '''<song xmlns="http://openlyrics.info/namespace/2009/song" version="0.8"><properties><titles><title>Test</title></titles></properties>
<lyrics><verse name="v1a"><lines>First part</lines></verse><verse name="v1b"><lines>Second part</lines></verse>
<verse name="v1" lang="de"><lines>Deutsch</lines></verse><verse name="v1" lang="en"><lines>Dup</lines></verse></lyrics></song>''';
        final r = readSongFile('t.xml', utf8Bytes(xml));
        final i = only(r);
        expect(i.sections.single.name, 'Verse 1');
        expect(i.sections.single.words, contains('First part'));
        expect(i.sections.single.words, contains('Second part'));
      },
    );

    test('malformed XML is a clear problem, never a crash', () {
      final r = readSongFile(
        'broken.xml',
        utf8Bytes(
          '<?xml version="1.0"?>\n<song><properties><titles><title>Oops</titles></properties>',
        ),
      );
      expect(r.songs, isEmpty);
      expect(r.problems.single.said, contains('could not be read'));
      expect(r.problems.single.said, contains('line'));
      expect(r.problems.single.fix, isNotEmpty);
    });

    test('an XML file that is no song', () {
      final r = readSongFile(
        'x.xml',
        utf8Bytes('<?xml version="1.0"?><recipe><step/></recipe>'),
      );
      expect(r.songs, isEmpty);
      expect(r.problems.single.said, contains('recipe'));
    });

    test('no title', () {
      final r = readSongFile(
        't.xml',
        utf8Bytes(
          '<song><properties/><lyrics><verse name="v1"><lines>Words</lines></verse></lyrics></song>',
        ),
      );
      expect(r.problems.single.said, contains('no title'));
    });
  });

  group('ChordPro', () {
    test('directives, environments, chords stripped and counted', () {
      final r = read('be-thou-my-vision.cho');
      expect(r.format, formatChordPro);
      final i = only(r);
      expect(i.title, 'Be Thou My Vision');
      expect(i.by, 'Eleanor Hull');
      expect(i.copyright, 'Public Domain');
      expect(i.ccli, '5281');
      expect(i.sections.map((s) => s.name), ['Verse 1', 'Verse 2', 'Chorus']);
      expect(
        i.sections.first.words,
        startsWith('Be Thou my Vision, O Lord of my heart;'),
      );
      expect(wordsOf(i), isNot(contains('[')));
      // The guitar tab is not words.
      expect(wordsOf(i), isNot(contains('e|---')));
      final c = r.songs.single;
      expect(c.chords, 22);
      expect(c.chordBefore, startsWith('[D]Be Thou my [G]Vision'));
      expect(c.chordAfter, 'Be Thou my Vision, O Lord of my heart;');
      expect(
        c.notes.first.text,
        '22 chords taken out. The screens show the words only.',
      );
    });

    test(
      '{meta: ccli …}, {c: Chorus} as a mark, a repeated chorus plays again',
      () {
        const cho = '''{t: Rock of Ages}
{meta: ccli 4433}
{c: Verse 1}
Rock of [G]Ages, cleft for me,
{c: Chorus}
Words of the chorus
{c: Verse 2}
Not the labours of my hands
{c: Chorus}
''';
        final i = only(readSongFile('rock.chopro', utf8Bytes(cho)));
        expect(i.ccli, '4433');
        expect(i.sections.map((s) => s.name), ['Verse 1', 'Chorus', 'Verse 2']);
        expect(i.order, ['Verse 1', 'Chorus', 'Verse 2', 'Chorus']);
      },
    );

    test('{new_song} makes two songs; no title falls back to the name', () {
      const cho =
          '{title: One}\nWords one\n{new_song}\n{title: Two}\nWords two\n';
      final r = readSongFile('two.cho', utf8Bytes(cho));
      expect(r.songs.map((s) => s.item.title), ['One', 'Two']);
      final bare = readSongFile(
        'Just_Words.cho',
        utf8Bytes('Some [C]words here\n'),
      );
      expect(only(bare).title, 'Just Words');
    });

    test(
      'a .pro file that is text reads as ChordPro; one that is not does not',
      () {
        final text = readSongFile(
          's.pro',
          utf8Bytes('{title: Test}\nA [G]line\n'),
        );
        expect(only(text).title, 'Test');
        final binary = readSongFile(
          'Worship set.pro',
          Uint8List.fromList([
            0x0A,
            0x04,
            0x00,
            0x08,
            0x01,
            0x12,
            0x00,
            0xFF,
            0x00,
            0x03,
          ]),
        );
        expect(binary.songs, isEmpty);
        expect(binary.problems.single.said, contains('ProPresenter 7'));
        expect(
          binary.problems.single.fix,
          contains('File, Export, Plain text'),
        );
      },
    );
  });

  group('OpenSong', () {
    test('title, writers, number, parts, order, chords and comments', () {
      final r = read('it-is-well.xml');
      expect(r.format, formatOpenSong);
      final i = only(r);
      expect(i.title, 'It Is Well with My Soul');
      expect(i.by, 'Horatio Spafford');
      expect(i.copyright, 'Public Domain');
      expect(i.ccli, '25264');
      expect(i.sections.map((s) => s.name), ['Verse 1', 'Chorus', 'Verse 2']);
      expect(i.order, ['Verse 1', 'Chorus', 'Verse 2', 'Chorus']);
      expect(
        i.sections.first.words,
        'When peace, like a river, attendeth my way,\nWhen sorrows like sea billows roll;',
      );
      expect(wordsOf(i), isNot(contains('a comment')));
      expect(r.songs.single.chords, 2);
    });

    test('line grouping, | and || and _', () {
      const xml = '''<song><title>Test</title><lyrics>[V]
1Line one of verse one
2Line one of verse two

1Line two of verse one
2Line two of verse two
[C]
 Come___ in|and sit||New slide</lyrics></song>''';
      final i = only(readSongFile('t.xml', utf8Bytes(xml)));
      expect(
        i.sections[0].words,
        'Line one of verse one\nLine two of verse one',
      );
      expect(i.sections[1].name, 'Verse 2');
      expect(i.sections[2].words, 'Come in\nand sit\n\nNew slide');
    });

    test('with no lyrics', () {
      final r = readSongFile(
        't.xml',
        utf8Bytes('<song><title>Empty</title><lyrics></lyrics></song>'),
      );
      expect(r.songs, isEmpty);
      expect(r.problems.single.said, contains('no words'));
    });
  });

  group('this app\'s Library files', () {
    test('read as items, templates and pictures with them', () {
      final items = [
        LyricItem(
          id: 'a',
          kind: 'song',
          title: 'Way Maker',
          words: 'x',
          ccli: '1',
        ),
        LyricItem(
          id: 'b',
          kind: 'announcement',
          title: 'Picnic',
          words: 'Sunday',
        ),
      ];
      final file = exportLibraryFile(items, 0);
      final r = readSongFile('slides.json', utf8Bytes(file));
      expect(r.format, formatLibrary);
      expect(r.songs.map((s) => s.item.id), ['a', 'b']);
      expect(r.songs.first.item.ccli, '1');
    });

    test('a backup, a newer file and another JSON say what they are', () {
      final backup = readSongFile(
        'b.json',
        utf8Bytes(jsonEncode({'type': 'church-service-timer-backup'})),
      );
      expect(backup.problems.single.said, contains('full backup'));
      final newer = readSongFile(
        'n.json',
        utf8Bytes(
          jsonEncode({
            'type': libraryFileType,
            'schemaVersion': newerLibraryFile,
            'items': [],
          }),
        ),
      );
      expect(newer.problems.single.said, contains('newer version'));
      final other = readSongFile('o.json', utf8Bytes('{"a": 1}'));
      expect(other.problems.single.said, contains('not a Slides library file'));
    });
  });

  group('files that cannot be read', () {
    void says(String name, List<int> bytes, String said, String fix) {
      final r = readSongFile(name, Uint8List.fromList(bytes));
      expect(r.songs, isEmpty, reason: name);
      expect(r.problems.single.said, contains(said), reason: name);
      expect(r.problems.single.fix, contains(fix), reason: name);
    }

    test('Word, PDF, PowerPoint, EasyWorship, pictures and archives', () {
      says(
        'a.docx',
        [
          ...'PK'.codeUnits,
          3,
          4,
          ...'[Content_Types].xml word/document.xml'.codeUnits,
        ],
        'Word document',
        'Save As, Plain text',
      );
      says(
        'a.doc',
        [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1, 0],
        'Word document',
        'Plain text',
      );
      says('a.pdf', '%PDF-1.4\n%âã\u0000'.codeUnits, 'PDF', 'text file');
      says(
        'a.pptx',
        [...'PK'.codeUnits, 3, 4, ...'ppt/slides/slide1.xml'.codeUnits],
        'PowerPoint',
        'text file',
      );
      says(
        'Songs.db',
        [...'SQLite format 3'.codeUnits, 0, 1, 2],
        'EasyWorship',
        'OpenLyrics',
      );
      says(
        'p.png',
        [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
        'picture',
        'song files',
      );
      says(
        'x.zip',
        [...'PK'.codeUnits, 3, 4, 1, 2, 3, 0],
        'compressed',
        'Unzip',
      );
      says(
        'x.bin',
        [1, 0, 2, 0, 3, 0, 4, 0, 255, 0],
        'not a text file',
        'plain text',
      );
    });

    test('Rich Text', () {
      says(
        'a.rtf',
        '{\\rtf1\\ansi Hello}'.codeUnits,
        'Rich Text',
        'Plain text',
      );
    });

    test('ProPresenter 6 (XML)', () {
      says(
        'a.pro6',
        '<?xml version="1.0"?><RVPresentationDocument/>'.codeUnits,
        'ProPresenter 6',
        'Export',
      );
    });

    test('nothing throws, whatever the bytes', () {
      for (var seed = 0; seed < 60; seed++) {
        final bytes = Uint8List.fromList([
          for (var i = 0; i < 300; i++) (i * 31 + seed * 7 + (i >> 3)) % 256,
        ]);
        final r = readSongFile('f$seed.txt', bytes);
        expect(r.songs.isEmpty || r.songs.isNotEmpty, isTrue);
      }
    });
  });

  group('pasted songs', () {
    test('divided by three dashes or more, with the count', () {
      const text =
          'Amazing Grace\n\nVerse 1\nAmazing grace\n---\nRock of Ages\n\nRock of Ages, cleft for me\n-----\nAbide with Me\n\nAbide with me';
      expect(pastedSongCount(text), 3);
      final r = readPastedSongs(text);
      expect(r.songs.map((s) => s.item.title), [
        'Amazing Grace',
        'Rock of Ages',
        'Abide with Me',
      ]);
      expect(r.format, formatPasted);
    });

    test('SongSelect endings divide songs with no dashes', () {
      const text = '''Come Thou Fount of Every Blessing

Verse 1
Come, Thou Fount of every blessing,

CCLI Song # 108389
Robert Robinson
Public Domain
CCLI License # 1234567
Abide with Me

Abide with me; fast falls the eventide;''';
      final r = readPastedSongs(text);
      expect(r.songs.map((s) => s.item.title), [
        'Come Thou Fount of Every Blessing',
        'Abide with Me',
      ]);
      expect(r.songs.first.item.ccli, '108389');
      expect(r.songs.first.item.by, 'Robert Robinson');
      expect(r.songs.last.item.ccli, isEmpty);
    });

    test('a count that follows what is typed', () {
      expect(pastedSongCount(''), 0);
      expect(pastedSongCount('\n\n'), 0);
      expect(pastedSongCount('One\n\nwords'), 1);
      expect(pastedSongCount('One\n\nwords\n---\n'), 1);
      expect(pastedSongCount('One\n\nwords\n--\nstill one song'), 1);
      expect(pastedSongCount('One\n\nwords\n---\nTwo\n\nmore'), 2);
    });

    test('a pasted song\'s first line is always its title', () {
      final r = readPastedSongs('Verse One Title\nsome words follow');
      expect(r.songs.single.item.title, 'Verse One Title');
    });
  });

  group('the song fields', () {
    test(
      'CCLI number and copyright are saved only when used, and read back',
      () {
        final plain = LyricItem(id: 'a', kind: 'song', title: 'A', words: 'x');
        expect(plain.toJson().containsKey('ccli'), isFalse);
        expect(plain.toJson().containsKey('copyright'), isFalse);
        expect(plain.usesSongDetails, isFalse);
        final item = plain.copyWith(ccli: '108389', copyright: 'Public Domain');
        final back = LyricItem.fromJson(item.toJson());
        expect(back.ccli, '108389');
        expect(back.copyright, 'Public Domain');
        expect(back.usesSongDetails, isTrue);
        expect(item.searchText, contains('108389'));
      },
    );

    test('are checked', () {
      LyricItem with_({
        String ccli = '',
        String copyright = '',
        String kind = 'song',
      }) => LyricItem(
        id: 'a',
        kind: kind,
        title: 'A',
        words: 'x',
        ccli: ccli,
        copyright: copyright,
      );
      expect(() => with_(ccli: '12ab').validate(), throwsA(isA<RuleError>()));
      expect(() => with_(ccli: '1' * 13).validate(), throwsA(isA<RuleError>()));
      expect(
        () => with_(copyright: 'a\nb').validate(),
        throwsA(isA<RuleError>()),
      );
      expect(
        () => with_(copyright: 'x' * 201).validate(),
        throwsA(isA<RuleError>()),
      );
      expect(
        () => with_(ccli: '1', kind: 'announcement').validate(),
        throwsA(isA<RuleError>()),
      );
      with_(ccli: '108389', copyright: 'Public Domain').validate();
    });

    test('the line printed under the first slide', () {
      final song = LyricItem(
        id: 'a',
        kind: 'song',
        title: 'A',
        words: 'x',
        by: 'Robert Robinson',
        copyright: 'Public Domain',
        ccli: '108389',
      );
      expect(
        copyrightLine(song, '1234567'),
        'Robert Robinson · Public Domain · CCLI Song # 108389 · CCLI Licence # 1234567',
      );
      expect(
        copyrightLine(song, ''),
        'Robert Robinson · Public Domain · CCLI Song # 108389',
      );
      // No details of its own: no line, whatever the licence.
      expect(
        copyrightLine(
          song.copyWith(by: '', copyright: '', ccli: ''),
          '1234567',
        ),
        isNull,
      );
      expect(
        copyrightLine(
          LyricItem(id: 'b', kind: 'announcement', title: 'B', words: 'x'),
          '1',
        ),
        isNull,
      );
    });
  });
}
