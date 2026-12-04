/// The two XML song formats, read with the standard `xml` package: OpenLyrics
/// (what OpenLP writes) and OpenSong. Plain Dart; see
/// docs/LYRICS-DESIGN.md, "Importing songs".
library;

import 'package:church_service_timer/domain/lyric_credit.dart';
import 'package:church_service_timer/domain/song_import_types.dart';
import 'package:xml/xml.dart';

/// [text] as an XML document, or null when it is not well formed (the
/// first line it fails at is [xmlProblem]).
XmlDocument? parseXml(String text) {
  try {
    return XmlDocument.parse(text);
  } on XmlException {
    return null;
  }
}

/// Where [text] stops being XML, as a short phrase ("line 12"), or empty.
String xmlProblem(String text) {
  try {
    XmlDocument.parse(text);
    return '';
  } on XmlFormatException catch (e) {
    return e.line > 0 ? 'line ${e.line}' : '';
  } on XmlException {
    return '';
  }
}

XmlElement? _child(XmlElement e, String name) {
  for (final c in e.childElements) {
    if (c.name.local == name) return c;
  }
  return null;
}

Iterable<XmlElement> _children(XmlElement e, String name) =>
    e.childElements.where((c) => c.name.local == name);

String _text(XmlElement? e) => e == null ? '' : e.innerText.trim();

// ---- OpenLyrics --------------------------------------------------------------

/// Whether [root] is an OpenLyrics song: a `song` with `properties` or with
/// `verse`s in its `lyrics`.
bool isOpenLyrics(XmlElement root) =>
    root.name.local == 'song' &&
    (_child(root, 'properties') != null ||
        (_child(root, 'lyrics') != null &&
            _children(_child(root, 'lyrics')!, 'verse').isNotEmpty));

/// The name a verse is shown as: v1 is Verse 1, c Chorus, b Bridge, p
/// Pre-chorus, e Ending, i Intro, o Other, with numbers kept; v1a and v1b
/// are two parts of Verse 1. A name that is none of these is kept.
({String name, String base}) _verseName(String raw) {
  final m = RegExp(r'^([a-z])(\d*)([a-z]?)$').firstMatch(raw.toLowerCase());
  if (m == null) return (name: raw, base: raw.toLowerCase());
  const kinds = {
    'v': 'Verse',
    'c': 'Chorus',
    'b': 'Bridge',
    'p': 'Pre-chorus',
    'e': 'Ending',
    'i': 'Intro',
    'o': 'Other',
  };
  final word = kinds[m[1]];
  if (word == null) return (name: raw, base: raw.toLowerCase());
  final n = m[2]!;
  final name = n.isEmpty ? word : '$word $n';
  return (name: name, base: '${m[1]}$n');
}

/// One chord counted, and the words with the chords taken out.
class _Lines {
  final text = StringBuffer();
  var chords = 0;
  String? sampleBefore;
  final before = StringBuffer();
}

void _walk(XmlNode node, _Lines out, StringBuffer plainWithChords) {
  for (final c in node.children) {
    if (c is XmlText || c is XmlCDATA) {
      out.text.write(c.value);
      plainWithChords.write(c.value);
    } else if (c is XmlElement) {
      switch (c.name.local) {
        case 'br':
          out.text.write('\n');
          plainWithChords.write('\n');
        case 'comment':
          break;
        case 'chord':
          out.chords++;
          final name =
              c.getAttribute('name') ??
              [
                c.getAttribute('root'),
                c.getAttribute('structure'),
              ].whereType<String>().join();
          plainWithChords.write('[$name]');
          _walk(c, out, plainWithChords);
        case 'line':
          // The older layout: a `line` element for each line.
          if (out.text.isNotEmpty && !out.text.toString().endsWith('\n')) {
            out.text.write('\n');
            plainWithChords.write('\n');
          }
          _walk(c, out, plainWithChords);
        default:
          // `tag` (a formatting extension) and anything else: its words.
          _walk(c, out, plainWithChords);
      }
    }
  }
}

/// The song in an OpenLyrics file.
SongsFound readOpenLyrics(XmlElement root, {String fileName = ''}) {
  final props = _child(root, 'properties');
  final lyrics = _child(root, 'lyrics');
  final title = songTitle(
    _text(_child(_child(props ?? root, 'titles') ?? root, 'title')),
  );
  if (title.isEmpty) {
    return (
      songs: const <ReadSong>[],
      problems: [
        const ImportProblem(
          'An OpenLyrics file',
          'This OpenLyrics file has no title.',
          'Open it in OpenLP, give the song a title, and export it again.',
        ),
      ],
    );
  }
  final writers = [
    if (props != null && _child(props, 'authors') != null)
      for (final a in _children(_child(props, 'authors')!, 'author'))
        if ((a.getAttribute('type') ?? 'words') != 'translation') _text(a),
  ];
  final build = SectionBuilder();
  var chords = 0;
  var sampleBefore = '', sampleAfter = '';
  final parts = <String, StringBuffer>{};
  final names = <String, String>{};
  final firstLang = <String, String?>{};
  var otherLanguages = false;
  final arrangement = <String>[];
  if (lyrics != null) {
    for (final verse in _children(lyrics, 'verse')) {
      final raw = verse.getAttribute('name') ?? '';
      final v = _verseName(raw);
      final lang = verse.getAttribute('lang');
      if (firstLang.containsKey(v.base) && firstLang[v.base] != lang) {
        otherLanguages = true;
        continue;
      }
      firstLang[v.base] = lang;
      final lines = _Lines();
      final withChords = StringBuffer();
      final blocks = _children(verse, 'lines').toList();
      for (var i = 0; i < blocks.length; i++) {
        if (i > 0) {
          lines.text.write('\n');
          withChords.write('\n');
        }
        _walk(blocks[i], lines, withChords);
      }
      chords += lines.chords;
      if (lines.chords > 0 && sampleBefore.isEmpty) {
        final line = withChords
            .toString()
            .split('\n')
            .firstWhere((l) => l.contains('['), orElse: () => '');
        sampleBefore = line.trim();
        sampleAfter = line.replaceAll(RegExp(r'\[[^\]]*\]'), '').trim();
      }
      // Two parts of one verse (v1a, v1b) share a base, and are one section.
      final group = v.base;
      names[group] = v.name;
      (parts[group] ??= StringBuffer()).writeln(lines.text);
      if (!arrangement.contains(group)) arrangement.add(group);
    }
  }
  // Played in the order the file gives, else as written.
  final order = _text(props == null ? null : _child(props, 'verseOrder'))
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .map((t) => _verseName(t).base)
      .where(parts.containsKey)
      .toList();
  for (final g in arrangement) {
    build.add(names[g], parts[g].toString());
  }
  final sections = build.sections;
  final nameOf = {
    for (final g in arrangement) g: build.named(names[g] ?? '')?.name ?? '',
  };
  final played = order.isEmpty
      ? build.playOrder
      : [
          for (final g in order)
            if (nameOf[g]!.isNotEmpty) nameOf[g]!,
        ];
  final inTurn =
      played.length == sections.length &&
      [
        for (var i = 0; i < played.length; i++) played[i] == sections[i].name,
      ].every((x) => x);
  final ccli = ccliDigits(
    _text(props == null ? null : _child(props, 'ccliNo')),
  );
  final song = ReadSong(
    title: title,
    by: songWriters(writers),
    copyright: songCopyright(
      _text(props == null ? null : _child(props, 'copyright')),
    ),
    ccli: ccli,
    sections: sections,
    order: inTurn ? const [] : played,
    chords: chords,
    chordBefore: sampleBefore,
    chordAfter: sampleAfter,
    notes: [
      if (chords > 0)
        ImportNote(
          true,
          '$chords chords taken out. The screens show the words only.',
        ),
      if (otherLanguages)
        const ImportNote(
          false,
          'Only the first language of each part is brought in.',
        ),
      if (writers.isEmpty)
        const ImportNote(
          false,
          'No writer in the file. You can add one later.',
        ),
    ],
  );
  final bad = sections.isEmpty ? 'This song has no words.' : songProblem(song);
  return (
    songs: bad == null ? [song] : const <ReadSong>[],
    problems: [if (bad != null) ImportProblem(title, bad, '', true)],
  );
}

// ---- OpenSong ------------------------------------------------------------------

/// Whether [root] is an OpenSong song: a `song` whose `lyrics` is text.
bool isOpenSong(XmlElement root) =>
    root.name.local == 'song' &&
    _child(root, 'lyrics') != null &&
    _child(root, 'properties') == null;

String _openSongName(String tag, String number) {
  const kinds = {
    'v': 'Verse',
    'c': 'Chorus',
    'b': 'Bridge',
    'p': 'Pre-chorus',
    't': 'Tag',
    'e': 'Ending',
    'i': 'Intro',
  };
  final word =
      kinds[tag] ??
      (tag.isEmpty ? 'Verse' : '${tag[0].toUpperCase()}${tag.substring(1)}');
  if (number.isEmpty) return tag == 'v' ? 'Verse 1' : word;
  return '$word $number';
}

/// The song in an OpenSong file. Its `lyrics` text is lines that begin with
/// a space (the words), section marks such as `[V1]` and `[C]`, a line
/// beginning with `.` for chords above the words, `;` for a comment, `|` for
/// a line break inside a line and `||` for a new slide, and `_` to draw a
/// word out.
SongsFound readOpenSong(XmlElement root) {
  final title = songTitle(_text(_child(root, 'title')));
  if (title.isEmpty) {
    return (
      songs: const <ReadSong>[],
      problems: [
        const ImportProblem(
          'An OpenSong file',
          'This OpenSong file has no title.',
          'Open it in OpenSong, give the song a title, and save it again.',
        ),
      ],
    );
  }
  final raw = _child(root, 'lyrics')?.innerText ?? '';
  // Parts by (mark, number), each part's lines by the number they go to.
  final parts = <String, Map<String, List<String>>>{};
  final seen = <String>[]; // "tag|number" in first-seen order
  var tag = 'v', number = '1';
  var chords = 0;
  var sampleBefore = '', sampleAfter = '';
  var chordLine = '';
  for (var line in songText(raw).split('\n')) {
    if (line.trim().isEmpty || line.startsWith(';')) continue;
    if (line.startsWith('---') || line.startsWith('-!!')) continue;
    if (line.startsWith('.')) {
      chordLine = line.substring(1);
      chords += chordLine.trim().isEmpty
          ? 0
          : chordLine.trim().split(RegExp(r'\s+')).length;
      continue;
    }
    if (line.startsWith('[')) {
      final close = line.indexOf(']');
      final inside = (close < 0 ? line.substring(1) : line.substring(1, close))
          .trim()
          .toLowerCase();
      final m = RegExp(r'^(\D*?)\s*(\d+)').firstMatch(inside);
      tag = m == null ? inside : m.group(1)!;
      number = m == null ? '' : m.group(2)!;
      if (tag.isEmpty) tag = 'v';
      continue;
    }
    // Line grouping: "1First line / 2Another" puts each line in a verse.
    var n = number;
    if (RegExp(r'^\d').hasMatch(line)) {
      n = line[0];
      line = line.substring(1);
    }
    if (chordLine.isNotEmpty && sampleBefore.isEmpty) {
      sampleBefore = '$chordLine\n${line.trim()}';
      sampleAfter = line.trim().replaceAll('_', '');
    }
    chordLine = '';
    final text = line
        .trim()
        .replaceAll('_', '')
        .replaceAll('||', '\n\n')
        .replaceAll('|', '\n');
    final key = '$tag|$n';
    if (!seen.contains(key)) seen.add(key);
    ((parts[tag] ??= {})[n] ??= []).add(text == '' ? '' : text);
  }
  // Each section, in the order its mark first appeared.
  final build = SectionBuilder();
  final nameOf = <String, String>{};
  for (final key in seen) {
    final bits = key.split('|');
    nameOf[key] = _openSongName(bits[0], bits[1]);
    build.add(nameOf[key], parts[bits[0]]![bits[1]]!.join('\n'));
  }
  // The order of play: "V1 C V2 C".
  final order = <String>[];
  for (final t in _text(
    _child(root, 'presentation'),
  ).toLowerCase().split(RegExp(r'\s+'))) {
    final m = RegExp(r'^(\D*?)(\d*)$').firstMatch(t);
    if (t.isEmpty || m == null) continue;
    final tg = m[1]!.isEmpty ? 'v' : m[1]!;
    final name = nameOf['$tg|${m[2]}'] ?? nameOf['$tg|'] ?? nameOf['$tg|1'];
    if (name != null) order.add(build.named(name)?.name ?? name);
  }
  final sections = build.sections;
  final played = order.isEmpty ? build.playOrder : order;
  final inTurn =
      played.length == sections.length &&
      [
        for (var i = 0; i < played.length; i++) played[i] == sections[i].name,
      ].every((x) => x);
  final writers = _text(
    _child(root, 'author'),
  ).split(RegExp(r'\s*(?:;|&|\band\b)\s*'));
  final song = ReadSong(
    title: title,
    by: songWriters(writers),
    copyright: songCopyright(_text(_child(root, 'copyright'))),
    ccli: ccliDigits(_text(_child(root, 'ccli'))),
    sections: sections,
    order: inTurn ? const [] : played,
    chords: chords,
    chordBefore: sampleBefore,
    chordAfter: sampleAfter,
    notes: [
      if (chords > 0)
        ImportNote(
          true,
          '$chords chords taken out. The screens show the words only.',
        ),
      if (_text(_child(root, 'author')).isEmpty)
        const ImportNote(
          false,
          'No writer in the file. You can add one later.',
        ),
    ],
  );
  final bad = sections.isEmpty ? 'This song has no words.' : songProblem(song);
  return (
    songs: bad == null ? [song] : const <ReadSong>[],
    problems: [if (bad != null) ImportProblem(title, bad, '', true)],
  );
}
