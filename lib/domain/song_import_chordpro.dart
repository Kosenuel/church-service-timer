/// ChordPro (.cho, .chordpro, .chopro, .crd, and .pro when it is text):
/// lyrics with chords in [brackets] and directives in {braces}. Chords are
/// taken out, since the screens show words only. Plain Dart; see
/// docs/LYRICS-DESIGN.md, "Importing songs".
library;

import 'package:church_service_timer/domain/lyric_credit.dart';
import 'package:church_service_timer/domain/lyrics.dart';
import 'package:church_service_timer/domain/song_import_types.dart';

/// The ending a file name has when ChordPro files are given one.
const chordProEndings = {'cho', 'chordpro', 'chopro', 'chord', 'crd', 'pro'};

final _directive = RegExp(r'^\{\s*([A-Za-z_]+)\s*(?:[:\s]\s*(.*?))?\s*\}\s*$');

const _known = {
  'title',
  't',
  'subtitle',
  'st',
  'su',
  'artist',
  'composer',
  'lyricist',
  'author',
  'copyright',
  'ccli',
  'meta',
  'comment',
  'c',
  'comment_italic',
  'ci',
  'comment_box',
  'cb',
  'start_of_chorus',
  'soc',
  'end_of_chorus',
  'eoc',
  'start_of_verse',
  'sov',
  'end_of_verse',
  'eov',
  'start_of_bridge',
  'sob',
  'end_of_bridge',
  'eob',
  'start_of_tab',
  'sot',
  'end_of_tab',
  'eot',
  'new_song',
  'ns',
  'key',
  'capo',
  'tempo',
  'time',
  'define',
  'chord',
  'columns',
  'col',
  'new_page',
  'np',
  'new_physical_page',
  'npp',
  'sort',
  'album',
  'year',
  'duration',
  'textsize',
  'textfont',
  'chordsize',
  'chordfont',
  'start_of_grid',
  'end_of_grid',
  'sog',
  'eog',
  'image',
};

/// Whether [text] reads as ChordPro: a directive in braces among its first
/// lines, or (with [named] true, for a file whose name says so) chords in
/// brackets.
bool looksLikeChordPro(String text, {bool named = false}) {
  var seen = 0;
  for (final raw in songText(text).split('\n')) {
    final l = raw.trim();
    if (l.isEmpty || l.startsWith('#')) continue;
    final m = _directive.firstMatch(l);
    if (m != null && _known.contains(m[1]!.toLowerCase())) return true;
    if (++seen >= 20) break;
  }
  return named && RegExp(r'\[[A-G][^\]\s]{0,8}\]').hasMatch(text);
}

final _chord = RegExp(r'( +- +)?\[[^\]]*\]( +- +)?');

/// [line] without its chords, and how many there were.
({String text, int chords}) _stripChords(String line) {
  final n = RegExp(r'\[[^\]]*\]').allMatches(line).length;
  return (text: n == 0 ? line : line.replaceAll(_chord, ''), chords: n);
}

class _Song {
  String title = '', ccli = '', copyright = '';
  final writers = <String>[];
  final build = SectionBuilder();
  var chords = 0;
  var before = '', after = '';
  var any = false;
}

/// The songs of a ChordPro file: one, or several divided by `{new_song}`.
SongsFound readChordPro(String text, {String fileName = ''}) {
  final songs = <ReadSong>[];
  final problems = <ImportProblem>[];
  var s = _Song();
  var kind = ''; // the environment open: 'Chorus', 'Verse', 'Bridge' or ''
  String? label;
  var block = <String>[];
  var inTab = false;
  var envOpen = false;
  var verses = 0;

  void flush() {
    final words = block.join('\n');
    block = [];
    if (words.trim().isEmpty) {
      // A part named with no words under it ("{c: Chorus}") plays that
      // part again.
      if (label != null) s.build.add(label, '');
      return;
    }
    s.any = true;
    final name = switch (kind) {
      'Chorus' => label ?? 'Chorus',
      'Bridge' => label ?? 'Bridge',
      _ => label,
    };
    if (kind == 'Verse' || kind.isEmpty) {
      // A verse is named Verse N unless the file named it.
      if (name == null) {
        var n = ++verses;
        while (s.build.named('Verse $n') != null) {
          n++;
        }
        verses = n;
        s.build.add('Verse $n', words);
        return;
      }
    }
    s.build.add(name, words);
  }

  void finish() {
    flush();
    if (s.title.isEmpty && s.build.sections.isNotEmpty) {
      s.title = fileName.isEmpty ? '' : titleFromFileName(fileName);
    }
    if (s.build.sections.isEmpty && s.title.isEmpty) {
      s = _Song();
      return;
    }
    final song = ReadSong(
      title: songTitle(s.title),
      by: songWriters(s.writers),
      copyright: songCopyright(s.copyright),
      ccli: s.ccli,
      sections: s.build.sections,
      order: s.build.playOrder,
      chords: s.chords,
      chordBefore: s.before,
      chordAfter: s.after,
      notes: [
        if (s.chords > 0)
          ImportNote(
            true,
            '${s.chords} chords taken out. The screens show the words only.',
          ),
        if (s.writers.isEmpty)
          const ImportNote(
            false,
            'No writer in the file. You can add one later.',
          ),
        if (s.title.isNotEmpty &&
            fileName.isNotEmpty &&
            s.title == titleFromFileName(fileName) &&
            !text.contains(RegExp(r'\{\s*(title|t)\b', caseSensitive: false)))
          const ImportNote(
            false,
            'No title in the file, so the file’s name is the title.',
          ),
      ],
    );
    final bad = song.title.isEmpty
        ? 'This song has no title.'
        : song.sections.isEmpty
        ? 'This song has no words.'
        : songProblem(song);
    if (bad == null) {
      songs.add(song);
    } else {
      problems.add(
        ImportProblem(
          song.title.isEmpty ? 'A ChordPro song' : song.title,
          bad,
          '',
          true,
        ),
      );
    }
    s = _Song();
    verses = 0;
    kind = '';
    label = null;
  }

  for (final raw in songText(text).split('\n')) {
    final line = raw.trimRight();
    final t = line.trim();
    if (t.startsWith('#')) continue;
    final d = t.startsWith('{') ? _directive.firstMatch(t) : null;
    if (d != null) {
      final name = d[1]!.toLowerCase();
      final value = (d[2] ?? '').trim();
      switch (name) {
        case 'title' || 't':
          s.title = value;
        case 'artist' || 'composer' || 'lyricist' || 'author':
          if (value.isNotEmpty) s.writers.add(value);
        case 'copyright':
          s.copyright = value;
        case 'ccli':
          s.ccli = ccliDigits(value);
        case 'meta':
          final at = value.indexOf(RegExp(r'\s'));
          final key = (at < 0 ? value : value.substring(0, at)).toLowerCase();
          final v = at < 0 ? '' : value.substring(at).trim();
          if (key == 'title' && v.isNotEmpty) s.title = v;
          if (key.contains('ccli')) s.ccli = ccliDigits(v);
          if (key == 'copyright' && v.isNotEmpty) s.copyright = v;
          if (const {
                'artist',
                'composer',
                'lyricist',
                'author',
              }.contains(key) &&
              v.isNotEmpty) {
            s.writers.add(v);
          }
        case 'comment' ||
            'c' ||
            'comment_italic' ||
            'ci' ||
            'comment_box' ||
            'cb':
          // "{c: Chorus}" names the part after it, or with no words under
          // it plays that part again.
          final low = value.toLowerCase();
          if (low.startsWith('chorus') ||
              low.startsWith('verse') ||
              low.startsWith('bridge') ||
              low.startsWith('ending') ||
              low.startsWith('intro')) {
            flush();
            envOpen = false;
            kind = low.startsWith('chorus')
                ? 'Chorus'
                : low.startsWith('bridge')
                ? 'Bridge'
                : low.startsWith('verse')
                ? 'Verse'
                : '';
            label = lyricHeading(value) ?? sectionName(value);
          }
        case 'start_of_chorus' || 'soc':
          flush();
          kind = 'Chorus';
          envOpen = true;
          label = value.isEmpty ? null : sectionName(value);
        case 'start_of_verse' || 'sov':
          flush();
          kind = 'Verse';
          envOpen = true;
          label = value.isEmpty ? null : sectionName(value);
        case 'start_of_bridge' || 'sob':
          flush();
          kind = 'Bridge';
          envOpen = true;
          label = value.isEmpty ? null : sectionName(value);
        case 'end_of_chorus' ||
            'eoc' ||
            'end_of_verse' ||
            'eov' ||
            'end_of_bridge' ||
            'eob':
          flush();
          kind = '';
          envOpen = false;
          label = null;
        case 'start_of_tab' || 'sot' || 'start_of_grid' || 'sog':
          flush();
          inTab = true;
        case 'end_of_tab' || 'eot' || 'end_of_grid' || 'eog':
          inTab = false;
        case 'new_song' || 'ns':
          if (s.any || s.title.isNotEmpty) finish();
        default:
          // Chord diagrams, key, capo and the rest: nothing to show.
          break;
      }
      continue;
    }
    if (inTab) continue;
    if (t.isEmpty) {
      // A blank line ends a part, except inside a chorus, which {eoc}
      // ends.
      if (envOpen && kind == 'Chorus') {
        block.add('');
      } else {
        flush();
        label = null;
        if (!envOpen) kind = '';
      }
      continue;
    }
    final stripped = _stripChords(t);
    if (stripped.chords > 0) {
      if (s.before.isEmpty) {
        s.before = t;
        s.after = stripped.text.replaceAll(RegExp(r' {2,}'), ' ').trim();
      }
      s.chords += stripped.chords;
    }
    final words = stripped.text.trim();
    // A line of chords alone has nothing to show.
    if (words.isNotEmpty) block.add(words);
  }
  finish();
  return (songs: songs, problems: problems);
}
