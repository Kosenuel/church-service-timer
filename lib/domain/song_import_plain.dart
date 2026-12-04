/// Plain text songs: one song, several with a line of three or more dashes
/// between them, and CCLI SongSelect's lyrics text, whose licence lines
/// end each song. Plain Dart; see docs/LYRICS-DESIGN.md, "Importing songs".
library;

import 'package:church_service_timer/domain/lyrics.dart';
import 'package:church_service_timer/domain/song_import_types.dart';

final _dashes = RegExp(r'^\s*-{3,}\s*$');
final _licenceLine = RegExp(
  r'^CCLI[\s-]*(Licen[cs]e|Lizenz|Liedlizenz)',
  caseSensitive: false,
);
final _songLine = RegExp(
  r'^CCLI[\s-]*(Song|Number|Liednummer|Nr|No)',
  caseSensitive: false,
);
final _licenceFiller = RegExp(
  r'^(For use solely|All rights reserved|www\.ccli|https?://.*ccli)',
  caseSensitive: false,
);

/// The songs of [text] as separate pieces: split at every line of three or
/// more dashes, and after every SongSelect licence line, which ends a song.
List<List<String>> splitPastedSongs(String text) {
  final chunks = <List<String>>[];
  var current = <String>[];
  void end() {
    if (current.any((l) => l.trim().isNotEmpty)) chunks.add(current);
    current = [];
  }

  for (final line in songText(text).split('\n')) {
    if (_dashes.hasMatch(line)) {
      end();
      continue;
    }
    current.add(line);
    if (_licenceLine.hasMatch(line.trim())) end();
  }
  end();
  return chunks;
}

/// How many songs [text] holds, for the count under the paste box.
int pastedSongCount(String text) =>
    readPlainSongs(text, paste: true).songs.length;

/// Whether [text] has the lines SongSelect ends its lyrics with.
bool hasSongSelectFooter(String text) => songText(text)
    .split('\n')
    .any(
      (l) => _songLine.hasMatch(l.trim()) || _licenceLine.hasMatch(l.trim()),
    );

/// The songs of a plain text file or a paste. [fileName] gives a title to a
/// file that has none of its own; with [paste] the first line of each song
/// is its title.
SongsFound readPlainSongs(String text, {String? fileName, bool paste = false}) {
  final chunks = splitPastedSongs(text);
  final songs = <ReadSong>[];
  final problems = <ImportProblem>[];
  for (var i = 0; i < chunks.length; i++) {
    final one = chunks.length == 1;
    final song = _chunk(
      chunks[i],
      fileName: one && !paste ? fileName : null,
      paste: paste || !one,
    );
    if (song == null) continue;
    final bad = songProblem(song);
    if (bad == null) {
      songs.add(song);
    } else {
      problems.add(ImportProblem(song.title, bad, '', true));
    }
  }
  return (songs: songs, problems: problems);
}

ReadSong? _chunk(List<String> raw, {String? fileName, required bool paste}) {
  final lines = [for (final l in raw) l.trim()];
  while (lines.isNotEmpty && lines.first.isEmpty) {
    lines.removeAt(0);
  }
  while (lines.isNotEmpty && lines.last.isEmpty) {
    lines.removeLast();
  }
  if (lines.isEmpty) return null;

  // SongSelect's lines at the end: the block with the song's CCLI number
  // (or, without one, with the licence line) and everything after it.
  var mark = lines.indexWhere((l) => _songLine.hasMatch(l));
  if (mark < 0) mark = lines.indexWhere((l) => _licenceLine.hasMatch(l));
  var footerStart = lines.length;
  if (mark >= 0) {
    footerStart = mark;
    // With the song's number the footer is its whole block (the newer
    // layout has the writers just above it); a licence line alone is only
    // itself.
    if (_songLine.hasMatch(lines[mark])) {
      while (footerStart > 0 && lines[footerStart - 1].isNotEmpty) {
        footerStart--;
      }
    }
  }
  final body = lines.sublist(0, footerStart);
  final footer = lines.sublist(footerStart);

  var ccli = '';
  final writers = <String>[];
  final copyrights = <String>[];
  var seenSong = false;
  for (final l in footer) {
    if (l.isEmpty || _licenceLine.hasMatch(l) || _licenceFiller.hasMatch(l)) {
      continue;
    }
    if (_songLine.hasMatch(l)) {
      ccli = ccliFrom(l);
      seenSong = true;
    } else if (l.contains('©') ||
        RegExp(r'^public domain', caseSensitive: false).hasMatch(l)) {
      copyrights.add(l);
    } else if (!seenSong || writers.isEmpty) {
      // Before the number (the newer layout) or the first line after it.
      writers.add(l);
    } else {
      copyrights.add(l);
    }
  }
  final songSelect = footer.isNotEmpty;

  // The title: the first line, unless the file has none of its own.
  while (body.isNotEmpty && body.first.isEmpty) {
    body.removeAt(0);
  }
  if (body.isEmpty) return null;
  var title = '';
  var words = body;
  final first = body.first.replaceFirst(
    RegExp(r'^title\s*:\s*', caseSensitive: false),
    '',
  );
  final followed =
      body.length < 2 || body[1].isEmpty || lyricHeading(body[1]) != null;
  final fromName = fileName != null && fileName.isNotEmpty;
  var titleNote = false;
  if (lyricHeading(body.first) != null || (fromName && !followed)) {
    if (fromName) {
      title = titleFromFileName(fileName);
      titleNote = true;
    }
  } else {
    title = songTitle(first);
    words = body.sublist(1);
  }
  if (title.isEmpty) {
    if (!paste && fromName) {
      title = titleFromFileName(fileName);
      titleNote = true;
    } else {
      return null;
    }
  }

  // Chords above the words, and [G] chords inside them, are not words.
  final stripped = stripPlainChords(words);
  words = stripped.lines;
  final text = words.join('\n');
  final parts = splitSongSections(text);
  if (parts.sections.isEmpty) return null;
  final named = songBlocks(text).any((b) => b.heading != null);
  final copyright = songCopyright(copyrights.join(' '));
  final notes = <ImportNote>[
    if (stripped.chords > 0)
      ImportNote(
        true,
        '${stripped.chords} chords taken out. The screens show the words only.',
      ),
    if (songSelect)
      const ImportNote(
        true,
        'The licence lines at the end are not words, so they are not on a slide.',
      ),
    if (titleNote)
      const ImportNote(
        false,
        'No title line in the file, so the file’s name is the title.',
      ),
    if (!named && parts.sections.length > 1)
      ImportNote(
        false,
        'No section names in the file, so the ${parts.sections.length} parts are Verse 1 to Verse ${parts.sections.length}. You can rename them in the song.',
      ),
  ];
  return ReadSong(
    title: title,
    by: songWriters(writers),
    copyright: copyright,
    ccli: ccli,
    sections: parts.sections,
    order: parts.order,
    chords: stripped.chords,
    chordBefore: stripped.before,
    chordAfter: stripped.after,
    notes: notes,
  );
}

// ---- Chords in plain text ------------------------------------------------------

/// A chord symbol: a root A to G with an optional sharp or flat, a quality
/// (m, maj7, sus4, dim, aug, add9, 7, 6/9 and so on) and an optional bass
/// note after a slash. Capitals only, so "add", "bad" and "egg" are words.
final _chordSymbol = RegExp(
  r'^[A-G][#b♯♭]?(?:maj|min|dim|aug|sus|add|m|M|\+|°|ø|-|[#b♯♭]?\d{1,2}|\([^)]*\))*(?:/[A-G][#b♯♭]?)?$',
);

/// Bar lines, a lone slash, "N.C." and "x2" sit between chords on a line of
/// them.
final _chordFiller = RegExp(r'^(?:\|+|/|%|N\.?C\.?|x\d+)$');

/// Whether [token] is a chord symbol.
bool isChordSymbol(String token) => _chordSymbol.hasMatch(token);

/// How many chords [line] holds when it is made of nothing else but chords
/// and the marks between them, otherwise null. [tokens] is how many pieces it
/// has, the filler counted.
({int chords, int tokens})? _chordLine(String line) {
  final pieces = line
      .replaceAll('|', ' | ')
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  if (pieces.isEmpty) return null;
  var chords = 0;
  for (final t in pieces) {
    if (isChordSymbol(t)) {
      chords++;
    } else if (!_chordFiller.hasMatch(t)) {
      return null;
    }
  }
  return chords == 0 ? null : (chords: chords, tokens: pieces.length);
}

/// [lines] without the lines of chords above the words and without
/// `[G]`-style chords inside them, and how many chords that was. Careful
/// that no word is lost: a line goes only if every piece of it is a chord;
/// a line of one piece ("A", "Am") goes only when the song has other lines
/// of chords and the next line with anything on it is words.
({List<String> lines, int chords, String before, String after})
stripPlainChords(List<String> lines) {
  final found = [for (final l in lines) _chordLine(l)];
  final anySure = found.any((f) => f != null && f.tokens >= 2);
  bool isChords(int i) {
    final f = found[i];
    if (f == null) return false;
    if (f.tokens >= 2) return true;
    if (!anySure) return false;
    for (var j = i + 1; j < lines.length; j++) {
      if (lines[j].trim().isEmpty) continue;
      return found[j] == null;
    }
    return true;
  }

  final out = <String>[];
  var chords = 0;
  var before = '', after = '';
  void sample(String was, String now) {
    if (before.isEmpty) {
      before = was;
      after = now;
    }
  }

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (isChords(i)) {
      chords += found[i]!.chords;
      // The words under it show what the screens will have.
      final next = lines
          .skip(i + 1)
          .firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
      sample('$line\n$next', next);
      continue;
    }
    var inline = 0;
    final clean = line.replaceAllMapped(RegExp(r'\[([^\]]*)\]'), (m) {
      if (!isChordSymbol(m[1]!.trim())) return m[0]!;
      inline++;
      return '';
    });
    if (inline == 0) {
      out.add(line);
      continue;
    }
    chords += inline;
    final tidy = clean.replaceAll(RegExp(r' {2,}'), ' ').trim();
    sample(line, tidy);
    // A line of nothing but chords has no words left.
    if (tidy.isNotEmpty) out.add(tidy);
  }
  return (lines: out, chords: chords, before: before, after: after);
}
