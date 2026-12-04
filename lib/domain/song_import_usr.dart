/// CCLI SongSelect's .usr file (and the .bin it was later called): a small
/// text file of `Key=value` lines, the words in `Words=` as parts divided
/// by `/t`, with `/n` for a new line, and the parts named in `Fields=`.
/// Plain Dart; see docs/LYRICS-DESIGN.md, "Importing songs".
library;

import 'package:church_service_timer/domain/lyric_credit.dart';
import 'package:church_service_timer/domain/song_import_types.dart';

/// Whether [text] is a SongSelect .usr file: its first lines are `[File]`
/// or its song section `[S A…]`.
bool looksLikeUsr(String text) {
  for (final raw in songText(text).split('\n').take(12)) {
    final l = raw.trim();
    if (l.isEmpty) continue;
    return l.toLowerCase() == '[file]' || RegExp(r'^\[S\s*A?\d*\]').hasMatch(l);
  }
  return false;
}

/// "Newton, John" as "John Newton"; a name with no comma as it is.
String _firstLast(String name) {
  final parts = name.split(',').map((p) => p.trim()).toList();
  return parts.length == 2 && parts.every((p) => p.isNotEmpty)
      ? '${parts[1]} ${parts[0]}'
      : name.trim();
}

/// The name of a part from its `Fields=` entry, in the writer's language
/// when it is the common one: "Vers 1" and "Verse 1" are Verse 1, "Chorus 1"
/// is Chorus. Anything else keeps its own name.
String _partName(String field) {
  final f = field.trim();
  final n = RegExp(r'(\d+)\s*$').firstMatch(f)?.group(1);
  final lower = f.toLowerCase();
  if (lower.startsWith('ver')) return n == null ? 'Verse' : 'Verse $n';
  if (lower.startsWith('ch') || lower.startsWith('ref')) {
    return n == null || n == '1' ? 'Chorus' : 'Chorus $n';
  }
  if (lower.startsWith('br'))
    return n == null || n == '1' ? 'Bridge' : 'Bridge $n';
  if (lower.startsWith('pre'))
    return n == null || n == '1' ? 'Pre-chorus' : 'Pre-chorus $n';
  if (lower.startsWith('int')) return 'Intro';
  if (lower.startsWith('end')) return 'Ending';
  if (lower.startsWith('tag')) return 'Tag';
  return f;
}

/// The song in a .usr file.
SongsFound readUsr(String text) {
  String title = '', author = '', copyright = '', fields = '', words = '';
  var ccli = '';
  for (final raw in songText(text).split('\n')) {
    final line = raw.trim();
    if (line.startsWith('[S ') || line.startsWith('[S')) {
      final close = line.indexOf(']');
      if (close > 0) ccli = ccliDigits(line.substring(2, close));
      continue;
    }
    String after(String key) => line.substring(key.length).trim();
    if (line.startsWith('Title=')) {
      title = after('Title=');
    } else if (line.startsWith('Author=')) {
      author = after('Author=');
    } else if (line.startsWith('Copyright=')) {
      copyright = after('Copyright=');
    } else if (line.startsWith('Fields=')) {
      fields = after('Fields=');
    } else if (line.startsWith('Words=')) {
      words = after('Words=');
    }
  }
  final name = songTitle(title);
  if (name.isEmpty || words.isEmpty) {
    return (
      songs: const <ReadSong>[],
      problems: [
        ImportProblem(
          name.isEmpty ? 'A SongSelect file' : name,
          'This SongSelect file has no ${name.isEmpty ? 'title' : 'words'} in it.',
          'In SongSelect, download the song again, or choose its Lyrics text file.',
        ),
      ],
    );
  }
  final names = fields.split('/t');
  final parts = words.split('/t');
  final build = SectionBuilder();
  for (var i = 0; i < parts.length; i++) {
    var part = parts[i].replaceAll('/n', '\n').replaceAll(' | ', '\n');
    var label = i < names.length && names[i].trim().isNotEmpty
        ? _partName(names[i])
        : null;
    // A first line in brackets names the part: "(PRE-CHORUS)", "(BRIDGE)".
    final lines = part.split('\n');
    final head = lines.first.trim();
    if (head.startsWith('(') && head.endsWith(')') && head.length > 2) {
      final inner = head.substring(1, head.length - 1);
      final known = _partName(inner);
      if (label == null ||
          !const {'Verse', 'Chorus', 'Bridge'}.any(label.startsWith)) {
        label = known == inner ? sectionName(_title(inner)) : known;
      } else if (inner.toLowerCase().startsWith('pre')) {
        label = 'Pre-chorus';
      } else if (inner.toLowerCase().startsWith('br')) {
        label = 'Bridge';
      }
      part = lines.skip(1).join('\n');
    }
    build.add(label, part);
  }
  final authors = author
      .split(RegExp(r'\s*[|/]\s*'))
      .map(_firstLast)
      .where((a) => a.isNotEmpty);
  final song = ReadSong(
    title: name,
    by: songWriters(authors),
    copyright: songCopyright(
      copyright
          .split('|')
          .map((c) => c.trim())
          .where((c) => c.isNotEmpty)
          .join('; '),
    ),
    ccli: ccli,
    sections: build.sections,
    order: build.playOrder,
  );
  final bad = songProblem(song);
  return (
    songs: bad == null ? [song] : const <ReadSong>[],
    problems: [if (bad != null) ImportProblem(name, bad, '', true)],
  );
}

String _title(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1).toLowerCase()}';
