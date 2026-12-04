/// What every song reader makes, and the shared tools they use: reading
/// bytes as text whatever the encoding, and building a song's sections.
/// Plain Dart; see docs/LYRICS-DESIGN.md, "Importing songs".
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:church_service_timer/domain/core.dart';
import 'package:church_service_timer/domain/lyric_credit.dart';
import 'package:church_service_timer/domain/lyrics.dart';

/// The most a song file may be, and a Library file (which may carry
/// pictures). A bigger file is refused in plain words, never read.
const songFileLimit = 2 * 1024 * 1024;
const songLibraryFileLimit = 16 * 1024 * 1024;

/// The most songs one file may hold.
const songsPerFileLimit = 500;

/// A line of explanation under a song in the check list: [good] for what
/// was done for the person ("41 chords taken out"), otherwise for what they
/// may want to know ("No writer in the file").
class ImportNote {
  final bool good;
  final String text;
  const ImportNote(this.good, this.text);
}

/// One song as a reader found it. [sections] are named and unique;
/// [order] is empty when they play in turn.
class ReadSong {
  final String title, by, copyright, ccli;
  final List<LyricSection> sections;
  final List<String> order;

  /// How many chords were taken out, and the first line that had some, as
  /// it was and as it is now, for the example in Look inside.
  final int chords;
  final String chordBefore, chordAfter;
  final List<ImportNote> notes;
  const ReadSong({
    required this.title,
    this.by = '',
    this.copyright = '',
    this.ccli = '',
    required this.sections,
    this.order = const [],
    this.chords = 0,
    this.chordBefore = '',
    this.chordAfter = '',
    this.notes = const [],
  });

  /// The song as a Library item (its words are the sections), not yet
  /// checked: [LyricItem.validate] says whether it may be saved.
  LyricItem toItem(String id) => LyricItem(
    id: id,
    kind: 'song',
    title: title,
    by: by,
    ccli: ccli,
    copyright: copyright,
    sections: sections,
    order: order,
  );
}

/// Why a file, or a song in it, was not read, in plain words, and the one
/// step that fixes it.
class ImportProblem {
  /// What it is: the file's name, or the title of a song in it.
  final String name;
  final String said, fix;

  /// Whether it is one song of a file that was otherwise read, not the
  /// whole file.
  final bool song;
  const ImportProblem(this.name, this.said, [this.fix = '', this.song = false]);
}

// ---- Bytes to text ---------------------------------------------------------

/// The Windows-1252 characters of 0x80 to 0x9F, which Latin-1 has as
/// controls.
const _cp1252 = <int, int>{
  0x80: 0x20AC,
  0x82: 0x201A,
  0x83: 0x0192,
  0x84: 0x201E,
  0x85: 0x2026,
  0x86: 0x2020,
  0x87: 0x2021,
  0x88: 0x02C6,
  0x89: 0x2030,
  0x8A: 0x0160,
  0x8B: 0x2039,
  0x8C: 0x0152,
  0x8E: 0x017D,
  0x91: 0x2018,
  0x92: 0x2019,
  0x93: 0x201C,
  0x94: 0x201D,
  0x95: 0x2022,
  0x96: 0x2013,
  0x97: 0x2014,
  0x98: 0x02DC,
  0x99: 0x2122,
  0x9A: 0x0161,
  0x9B: 0x203A,
  0x9C: 0x0153,
  0x9E: 0x017E,
  0x9F: 0x0178,
};

String _windows1252(Uint8List bytes) =>
    String.fromCharCodes([for (final b in bytes) _cp1252[b] ?? b]);

String _utf16(Uint8List bytes, int start, {required bool little}) {
  final units = <int>[];
  for (var i = start; i + 1 < bytes.length; i += 2) {
    units.add(
      little ? bytes[i] | (bytes[i + 1] << 8) : (bytes[i] << 8) | bytes[i + 1],
    );
  }
  return String.fromCharCodes(units);
}

/// [bytes] as text, or null when they are not text at all: UTF-8 (with or
/// without a byte order mark), UTF-16 with a mark or plainly UTF-16 by its
/// zero bytes, otherwise Windows-1252, as Notepad once saved. Binary files
/// (a NUL, or many control characters, in what is not UTF-16) are not text.
String? decodeSongBytes(Uint8List bytes) {
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    return _utf16(bytes, 2, little: true);
  }
  if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    return _utf16(bytes, 2, little: false);
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    return _utf8OrWindows(bytes.sublist(3));
  }
  // UTF-16 with no mark: Latin text has a zero byte beside every letter.
  final sample = bytes.length < 400 ? bytes.length : 400;
  var evenZeros = 0, oddZeros = 0;
  for (var i = 0; i < sample; i++) {
    if (bytes[i] == 0) i.isEven ? evenZeros++ : oddZeros++;
  }
  if (sample >= 4 && (oddZeros + evenZeros) * 3 > sample) {
    final String text;
    if (oddZeros > evenZeros * 4) {
      text = _utf16(bytes, 0, little: true);
    } else if (evenZeros > oddZeros * 4) {
      text = _utf16(bytes, 0, little: false);
    } else {
      return null;
    }
    // Real text has hardly a control character; a binary file has many.
    final odd = text.codeUnits.where(
      (u) => u < 32 && u != 9 && u != 10 && u != 13 && u != 12,
    );
    return odd.length * 20 > text.length ? null : text;
  }
  if (evenZeros + oddZeros > 0) return null;
  var controls = 0;
  for (var i = 0; i < sample; i++) {
    final b = bytes[i];
    if (b < 32 && b != 9 && b != 10 && b != 13 && b != 12) controls++;
  }
  if (controls * 20 > sample) return null;
  return _utf8OrWindows(bytes);
}

String _utf8OrWindows(Uint8List bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return _windows1252(bytes);
  }
}

/// [text] with the byte order mark, odd line endings and invisible
/// characters taken out, one `\n` between lines.
String songText(String text) => text
    .replaceAll('﻿', '')
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n')
    .replaceAll(RegExp('[​‌‍⁠]'), '')
    .replaceAll('\u0000', '');

// ---- Building a song ---------------------------------------------------------

String _oneLine(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

String _cut(String s, int runes) =>
    s.runes.length <= runes ? s : String.fromCharCodes(s.runes.take(runes));

/// A title as the Library keeps it: one line, at most [lyricTitleLimit]
/// characters.
String songTitle(String raw) => _cut(_oneLine(raw), lyricTitleLimit).trim();

/// Writers as one credit line of at most 80 characters, cut between names.
String songWriters(Iterable<String> names) {
  final seen = <String>{};
  final out = <String>[];
  for (final n in names) {
    final name = _oneLine(n);
    if (name.isNotEmpty && seen.add(name.toLowerCase())) out.add(name);
  }
  var line = out.join(', ');
  while (line.runes.length > 80 && out.length > 1) {
    out.removeLast();
    line = out.join(', ');
  }
  return _cut(line, 80).trim();
}

/// A copyright line: one line, at most [lyricCopyrightLimit] characters.
String songCopyright(String raw) =>
    _cut(_oneLine(raw), lyricCopyrightLimit).trim();

/// A name for a section as the Library keeps it: short, one line.
String sectionName(String raw) =>
    _cut(_oneLine(raw), lyricSectionNameLength).trim();

/// Sections built a part at a time, as the readers find them. A name that
/// is taken is numbered; a part that repeats an earlier one word for word
/// plays that section again instead of being typed twice; a name with no
/// words ("Chorus" alone) plays that section again.
class SectionBuilder {
  final sections = <LyricSection>[];
  final order = <String>[];

  LyricSection? named(String name) {
    for (final s in sections) {
      if (s.name.toLowerCase() == name.toLowerCase()) return s;
    }
    return null;
  }

  String _fresh(String name) {
    if (named(name) == null) return name;
    for (var n = 2; ; n++) {
      final next = _cut('$name ($n)', lyricSectionNameLength);
      if (named(next) == null) return next;
    }
  }

  /// A part [name] with [words]; null [name] means the next Verse.
  void add(String? name, String words) {
    final text = cleanLyricText(
      words,
    ).split('\n').map((l) => l.trim()).join('\n').trim();
    final label = name == null ? null : sectionName(name);
    if (text.isEmpty) {
      final again = label == null ? null : named(label);
      if (again != null) order.add(again.name);
      return;
    }
    final same = sections.where((s) => s.words == text).firstOrNull;
    if (same != null && (label == null || named(label) == same)) {
      order.add(same.name);
      return;
    }
    var use = label;
    if (use == null || use.isEmpty) {
      var n = sections.length + 1;
      while (named('Verse $n') != null) {
        n++;
      }
      use = 'Verse $n';
    }
    final fresh = _fresh(use);
    sections.add(LyricSection(fresh, text));
    order.add(fresh);
  }

  /// The order, empty when the sections simply play in turn.
  List<String> get playOrder {
    final inTurn =
        order.length == sections.length &&
        [
          for (var i = 0; i < order.length; i++) order[i] == sections[i].name,
        ].every((x) => x);
    return inTurn ? const [] : order;
  }
}

/// A CCLI number out of a line such as "CCLI Song # 108389".
String ccliFrom(String line) => ccliDigits(line);

/// The Library's own check of a read song, as a plain sentence when it
/// cannot be kept, or null.
String? songProblem(ReadSong song) {
  try {
    song.toItem('check').validate();
    return null;
  } on RuleError catch (e) {
    return e.message;
  }
}

/// What one reader found in one file: the songs it could read, and what it
/// could not.
typedef SongsFound = ({List<ReadSong> songs, List<ImportProblem> problems});

/// A file name without its folder and its ending, read as a title:
/// "amazing-grace.txt" is "amazing grace".
String titleFromFileName(String name) {
  final base = name.split(RegExp(r'[\\/]')).last;
  final dot = base.lastIndexOf('.');
  final stem = dot > 0 ? base.substring(0, dot) : base;
  return songTitle(stem.replaceAll(RegExp(r'[_]+'), ' '));
}
