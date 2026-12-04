/// The small print under the first slide of a song: who wrote it, its
/// copyright and the CCLI numbers. Plain Dart; see docs/LYRICS-DESIGN.md,
/// "Importing songs".
library;

import 'package:church_service_timer/domain/lyrics.dart';

/// Digits only, at most [lyricCcliDigits]: what a CCLI number is kept as.
/// "CCLI Song # 108389" and "108,389" both become "108389".
String ccliDigits(String raw) {
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  return digits.length > lyricCcliDigits
      ? digits.substring(0, lyricCcliDigits)
      : digits;
}

/// The church's own CCLI licence number as kept in Church profile: digits
/// only.
String ccliLicenceValue(Object? raw) => ccliDigits('${raw ?? ''}');

/// How the line is drawn on every screen (the web page uses the same
/// numbers): its type is this share of the screen's 16:9 width, never under
/// [creditSmallest] pixels (about a tenth of an inch on a phone), in two
/// lines at most on a wide screen and three on a narrow one; the margin
/// under it is [creditMargin] of that width, at least 6 pixels.
const creditSize = .016, creditMargin = .012, creditSmallest = 11.0;

/// Whether a screen this wide (pixels) is a small one, where the type is
/// held at [creditSmallest] and the line may take three lines.
bool creditNarrow(double u) => u < 600;

/// The most characters a line holds: a longer one has its writers and
/// copyright shortened with "…" first, so the CCLI numbers, which a licence
/// asks for most, are never the part that is cut off.
const creditLimit = 170;

/// The line printed under the first slide of [song], or null when there
/// is nothing to print: the writers, the copyright, "CCLI Song # …" and,
/// when the church has one, "CCLI Licence # …". A song with none of its
/// own details has no line, whatever the licence: the licence number is
/// printed beside a song's details, never alone.
String? copyrightLine(LyricItem song, String licence) {
  if (song.kind != 'song') return null;
  if (song.by.trim().isEmpty &&
      song.copyright.trim().isEmpty &&
      song.ccli.isEmpty) {
    return null;
  }
  final numbers = [
    if (song.ccli.isNotEmpty) 'CCLI Song # ${song.ccli}',
    if (licence.isNotEmpty) 'CCLI Licence # $licence',
  ];
  final text = [
    if (song.by.trim().isNotEmpty) song.by.trim(),
    if (song.copyright.trim().isNotEmpty) song.copyright.trim(),
  ];
  String cut(String s, int most) => s.runes.length <= most || most < 2
      ? s
      : '${String.fromCharCodes(s.runes.take(most - 1)).trimRight()}…';
  // Shorten the copyright, then the writers, to keep the numbers whole.
  var room = creditLimit - numbers.join(' · ').length - 3 * numbers.length;
  if (text.length == 2) {
    final copyright = cut(text[1], (room - text[0].length - 3).clamp(12, 200));
    text[1] = copyright;
    room -= copyright.length + 3;
  }
  if (text.isNotEmpty) text[0] = cut(text[0], room.clamp(12, 200));
  return [...text, ...numbers].join(' · ');
}
