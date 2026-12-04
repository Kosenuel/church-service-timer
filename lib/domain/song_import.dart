/// Reading a file of songs by looking inside it, whatever its name: plain
/// text, SongSelect, OpenLyrics, ChordPro, OpenSong and this app's own
/// Library files; and saying plainly what cannot be read and the one step
/// that fixes it. Plain Dart; see docs/LYRICS-DESIGN.md, "Importing songs".
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:church_service_timer/domain/core.dart';
import 'package:church_service_timer/domain/lyrics.dart';
import 'package:church_service_timer/domain/lyrics_library.dart';
import 'package:church_service_timer/domain/plan_templates.dart';
import 'package:church_service_timer/domain/song_import_chordpro.dart';
import 'package:church_service_timer/domain/song_import_plain.dart';
import 'package:church_service_timer/domain/song_import_types.dart';
import 'package:church_service_timer/domain/song_import_usr.dart';
import 'package:church_service_timer/domain/song_import_xml.dart';

export 'package:church_service_timer/domain/song_import_plain.dart'
    show isChordSymbol, pastedSongCount, readPlainSongs, splitPastedSongs;
export 'package:church_service_timer/domain/song_import_types.dart'
    show
        ImportNote,
        ImportProblem,
        ReadSong,
        songFileLimit,
        songLibraryFileLimit,
        songsPerFileLimit;
export 'package:church_service_timer/domain/song_import_plan.dart';

/// The names of the formats a file is read as, as the check list shows them.
const formatPlain = 'Plain text',
    formatSongSelect = 'SongSelect text',
    formatUsr = 'SongSelect .usr',
    formatOpenLyrics = 'OpenLP (OpenLyrics)',
    formatChordPro = 'ChordPro',
    formatOpenSong = 'OpenSong',
    formatLibrary = 'Library file',
    formatPasted = 'Pasted';

/// One song found in a file, as it would be saved (its id is only for this
/// import), with what to say about it.
class ImportCandidate {
  final String key, file, format;
  final LyricItem item;
  final List<ImportNote> notes;

  /// How many chords were taken out, and the first line that had some as it
  /// was and as it is now.
  final int chords;
  final String chordBefore, chordAfter;
  const ImportCandidate({
    required this.key,
    required this.file,
    required this.format,
    required this.item,
    this.notes = const [],
    this.chords = 0,
    this.chordBefore = '',
    this.chordAfter = '',
  });
}

/// What was found in one file.
class SongFileReading {
  final String file, format;
  final List<ImportCandidate> songs;

  /// What could not be read: the whole file, or songs in it.
  final List<ImportProblem> problems;

  /// A Library file's service templates and pictures, which come with its
  /// songs.
  final List<PlanTemplate> templates;
  final Map<String, Uint8List> pictures;
  const SongFileReading({
    required this.file,
    this.format = '',
    this.songs = const [],
    this.problems = const [],
    this.templates = const [],
    this.pictures = const {},
  });

  /// Nothing in it could be read.
  bool get unreadable => songs.isEmpty;
}

SongFileReading _problem(String file, String said, [String fix = '']) =>
    SongFileReading(file: file, problems: [ImportProblem(file, said, fix)]);

const _exportPlain =
    'In ProPresenter choose File, Export, Plain text, then import the .txt file.';

/// [file] read by looking inside [bytes]. Never throws: a file that cannot
/// be read comes back as a problem in plain words. [index] numbers the file
/// among those chosen, so every song has its own key.
SongFileReading readSongFile(String file, Uint8List bytes, {int index = 0}) {
  try {
    return _read(file, bytes, index);
  } catch (_) {
    return _problem(
      file,
      'This file could not be read.',
      'Save the song as plain text (.txt) in the program that made it, then import that.',
    );
  }
}

String _ending(String file) {
  final dot = file.lastIndexOf('.');
  return dot < 0 ? '' : file.substring(dot + 1).toLowerCase();
}

bool _starts(Uint8List b, List<int> magic) {
  if (b.length < magic.length) return false;
  for (var i = 0; i < magic.length; i++) {
    if (b[i] != magic[i]) return false;
  }
  return true;
}

bool _hasMagic(Uint8List b) =>
    _starts(b, [0x25, 0x50, 0x44, 0x46]) ||
    _starts(b, [0x50, 0x4B, 0x03, 0x04]) ||
    _starts(b, [0xD0, 0xCF, 0x11, 0xE0]) ||
    _starts(b, [0x89, 0x50, 0x4E, 0x47]) ||
    _starts(b, [0xFF, 0xD8, 0xFF]) ||
    String.fromCharCodes(b.take(16)).startsWith('SQLite format 3') ||
    String.fromCharCodes(b.take(4)) == 'GIF8';

/// What a file that is not text is, from its first bytes and its name.
SongFileReading? _notText(String file, Uint8List b) {
  final ext = _ending(file);
  final head = String.fromCharCodes(b.take(8192));
  if (_starts(b, [0x25, 0x50, 0x44, 0x46])) {
    return _problem(
      file,
      'A PDF cannot be read: its layout gets in the way of the words.',
      'Copy the words into a text file, or in the program that made it choose Save As, Plain text, then import that.',
    );
  }
  if (_starts(b, [0x50, 0x4B, 0x03, 0x04])) {
    if (head.contains('word/')) {
      return _problem(
        file,
        'A Word document cannot be read.',
        'In Word choose File, Save As, Plain text (.txt), then import that file.',
      );
    }
    if (head.contains('ppt/')) {
      return _problem(
        file,
        'A PowerPoint file cannot be read.',
        'Copy the words from the slides into a text file, then import that.',
      );
    }
    if (head.contains('xl/')) {
      return _problem(
        file,
        'A spreadsheet cannot be read as songs.',
        'Copy the words into a text file, then import that.',
      );
    }
    if (ext == 'probundle' || ext == 'pro') {
      return _problem(
        file,
        'This is a ProPresenter file, which only ProPresenter can open.',
        _exportPlain,
      );
    }
    return _problem(
      file,
      'This is a compressed file.',
      'Unzip it first, then choose the song files inside.',
    );
  }
  if (_starts(b, [0xD0, 0xCF, 0x11, 0xE0])) {
    return _problem(
      file,
      ext == 'ppt'
          ? 'A PowerPoint file cannot be read.'
          : 'A Word document cannot be read.',
      ext == 'ppt'
          ? 'Copy the words from the slides into a text file, then import that.'
          : 'In Word choose File, Save As, Plain text (.txt), then import that file.',
    );
  }
  if (head.startsWith('SQLite format 3')) {
    return _problem(
      file,
      'This is an EasyWorship database, which only EasyWorship can read.',
      'In EasyWorship print the songs to a text file, or bring them through OpenLP, which exports OpenLyrics.',
    );
  }
  if (_starts(b, [0x89, 0x50, 0x4E, 0x47]) ||
      _starts(b, [0xFF, 0xD8, 0xFF]) ||
      head.startsWith('GIF8')) {
    return _problem(
      file,
      'This is a picture, not a song.',
      'Choose the song files instead.',
    );
  }
  if (ext == 'pro' || ext == 'pro7' || ext == 'propresenter') {
    return _problem(
      file,
      'This is a ProPresenter 7 file, which only ProPresenter can open.',
      _exportPlain,
    );
  }
  if (const {'docx', 'doc', 'odt'}.contains(ext)) {
    return _problem(
      file,
      'A Word document cannot be read.',
      'In Word choose File, Save As, Plain text (.txt), then import that file.',
    );
  }
  if (ext == 'pdf') {
    return _problem(
      file,
      'A PDF cannot be read: its layout gets in the way of the words.',
      'Copy the words into a text file, then import that.',
    );
  }
  return _problem(
    file,
    'This is not a text file, so the words cannot be read.',
    'Save the song as plain text (.txt) in the program that made it, then import that.',
  );
}

SongFileReading _read(String file, Uint8List bytes, int index) {
  if (bytes.isEmpty) return _problem(file, 'This file is empty.');
  if (bytes.length > songLibraryFileLimit) {
    return _problem(
      file,
      'This file is too big to be songs (over ${songLibraryFileLimit ~/ 1048576} MB).',
      'Choose the song files themselves, not a whole folder’s archive.',
    );
  }
  // Word, PDF, pictures and the rest say what they are in their first bytes.
  if (_hasMagic(bytes)) return _notText(file, bytes)!;
  final decoded = decodeSongBytes(bytes);
  if (decoded == null) return _notText(file, bytes)!;
  final text = songText(decoded);
  final trimmed = text.trimLeft();
  if (trimmed.isEmpty) return _problem(file, 'This file is empty.');
  // A word processor's Rich Text is text, but not words.
  if (trimmed.startsWith('{\\rtf')) {
    return _problem(
      file,
      'A Rich Text file cannot be read: its codes get in the way of the words.',
      'In the program that made it choose Save As, Plain text (.txt), then import that file.',
    );
  }

  // This app's own Library file (or another JSON file, which says what it is).
  if (trimmed.startsWith('{')) {
    Object? j;
    try {
      j = jsonDecode(trimmed);
    } catch (_) {
      j = null;
    }
    if (j is Map) return _libraryFile(file, text, index);
  }
  if (bytes.length > songFileLimit) {
    return _problem(
      file,
      'This file is too big to be a song (over ${songFileLimit ~/ 1048576} MB).',
      'Choose song files, or split a long file into several.',
    );
  }
  if (trimmed.startsWith('<')) return _xml(file, text, index);
  if (looksLikeUsr(text)) {
    return _wrap(file, formatUsr, index, readUsr(text));
  }
  final ending = _ending(file);
  if (looksLikeChordPro(text, named: chordProEndings.contains(ending))) {
    return _wrap(
      file,
      formatChordPro,
      index,
      readChordPro(text, fileName: file),
    );
  }
  if (ending == 'pro' && decoded.isEmpty) return _notText(file, bytes)!;
  final plain = readPlainSongs(text, fileName: file);
  return _wrap(
    file,
    hasSongSelectFooter(text) ? formatSongSelect : formatPlain,
    index,
    plain,
  );
}

SongFileReading _xml(String file, String text, int index) {
  final doc = parseXml(text);
  if (doc == null) {
    final where = xmlProblem(text);
    return _problem(
      file,
      'This file could not be read: it is not well-formed XML${where.isEmpty ? '' : ' (it stops at $where)'}.',
      'Open it in the program that made it and export it again.',
    );
  }
  final root = doc.rootElement;
  if (isOpenLyrics(root)) {
    return _wrap(
      file,
      formatOpenLyrics,
      index,
      readOpenLyrics(root, fileName: file),
    );
  }
  if (isOpenSong(root)) {
    return _wrap(file, formatOpenSong, index, readOpenSong(root));
  }
  if (root.name.local == 'RVPresentationDocument') {
    return _problem(
      file,
      'This is a ProPresenter 6 file, which only ProPresenter can open.',
      _exportPlain,
    );
  }
  return _problem(
    file,
    'This is an XML file, but not a song file the app knows (it starts with “${root.name.local}”).',
    'Export the songs as OpenLyrics from OpenLP, or as plain text, then import those.',
  );
}

SongFileReading _wrap(String file, String format, int index, SongsFound found) {
  final songs = <ImportCandidate>[];
  final problems = [...found.problems];
  for (var i = 0; i < found.songs.length; i++) {
    if (i >= songsPerFileLimit) {
      problems.add(
        ImportProblem(
          file,
          '${found.songs.length - songsPerFileLimit} more songs in this file were left out: a file may hold $songsPerFileLimit.',
          'Split the file into smaller files.',
          true,
        ),
      );
      break;
    }
    final s = found.songs[i];
    songs.add(
      ImportCandidate(
        key: '$index:$i',
        file: file,
        format: format,
        item: s.toItem('import-$index-$i'),
        notes: s.notes,
        chords: s.chords,
        chordBefore: s.chordBefore,
        chordAfter: s.chordAfter,
      ),
    );
  }
  if (songs.isEmpty && problems.isEmpty) {
    problems.add(
      ImportProblem(
        file,
        'No words were found in this file.',
        'Check that it holds the song’s words, then try again.',
      ),
    );
  }
  return SongFileReading(
    file: file,
    format: format,
    songs: songs,
    problems: problems,
  );
}

SongFileReading _libraryFile(String file, String text, int index) {
  if (!isLibraryFile(text)) {
    // Whatever the other file is, readLibraryFile says so (a backup, a
    // newer version).
    try {
      readLibraryFile(text);
    } on RuleError catch (e) {
      return _problem(file, e.message);
    }
  }
  try {
    final read = readLibraryFile(text);
    return SongFileReading(
      file: file,
      format: formatLibrary,
      songs: [
        for (var i = 0; i < read.items.length; i++)
          ImportCandidate(
            key: '$index:$i',
            file: file,
            format: formatLibrary,
            item: read.items[i],
          ),
      ],
      problems: [
        if (read.skipped > 0)
          ImportProblem(
            file,
            read.skipped == 1
                ? '1 item in this file could not be read.'
                : '${read.skipped} items in this file could not be read.',
            '',
            true,
          ),
      ],
      templates: read.templates,
      pictures: read.pictures,
    );
  } on RuleError catch (e) {
    return _problem(file, e.message);
  }
}

/// The songs of a paste, as the check list takes them.
SongFileReading readPastedSongs(String text) {
  final found = readPlainSongs(text, paste: true);
  final r = _wrap('Pasted text', formatPasted, 0, found);
  return r;
}
