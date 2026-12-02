import 'dart:math' as math;

import 'package:church_service_timer/domain/core.dart';

/// The scrolling notice along the bottom of the screens (see
/// docs/SCREENS-PANEL-DESIGN.md, Notices). The operator types a short
/// line, and it runs right to left over whatever the screens show.

/// The longest notice, in characters.
const noticeMaxLength = 120;

/// What a saved notice may hold to mark a gap the operator fills in: the
/// gap is selected when the notice is chosen, so they can type straight
/// into it.
const noticeBlank = '___';

/// The most notices kept to choose from.
const noticeSavedLimit = 12;

/// Whether a notice shows while the screens are Black. Black is on
/// purpose, but a notice is for something that cannot wait (a lost child,
/// a car blocking the gate), so it still runs; Stop now and Panic end it.
const noticeShowsOnBlack = true;

/// How many times a notice runs, by saved value: once, three times, or
/// until the operator stops it.
const noticeTimes = {'1': 'Once', '3': '3 times', 'until': 'Until I stop'};

/// How fast it runs. A speed is how much of the screen's width the text
/// moves in a second, so it looks the same on a projector and on a phone.
const noticeSpeeds = {'slow': 'Slow', 'normal': 'Normal', 'fast': 'Fast'};
const noticeScreensPerSecond = {'slow': .11, 'normal': .16, 'fast': .23};

/// With reduced motion a notice does not move: it shows a few words at a
/// time, still, each for this many seconds.
const noticeChunkSeconds = {'slow': 3.4, 'normal': 2.5, 'fast': 1.8};

/// The most characters of a chunk shown still with reduced motion.
const noticeChunkLength = 34;

/// The notices a new install starts with.
const defaultSavedNotices = [
  'Lost child at the welcome desk. Parents, please come now.',
  'A car is blocking the gate: plate ___',
  'Second service starts in 15 minutes.',
];

String noticeTimesValue(dynamic v) => noticeTimes.containsKey(v) ? v : '3';
String noticeSpeedValue(dynamic v) =>
    noticeSpeeds.containsKey(v) ? v : 'normal';

/// A notice as typed, made fit to show: one line (breaks and runs of
/// spaces become one space), trimmed, at most [noticeMaxLength]
/// characters.
String noticeTextValue(String text) {
  final one = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  final runes = one.runes.toList();
  return runes.length <= noticeMaxLength
      ? one
      : String.fromCharCodes(runes.take(noticeMaxLength)).trimRight();
}

/// The saved notices and the last choices of how many times and how fast.
/// Kept with the app's data and in backups. Data from before notices has
/// none of it and reads as the starting notices, three times, Normal.
class NoticeSettings {
  final List<String> saved;
  final String times, speed;
  NoticeSettings({
    List<String> saved = defaultSavedNotices,
    this.times = '3',
    this.speed = 'normal',
  }) : saved = List.unmodifiable(saved);

  bool get isDefault =>
      times == '3' &&
      speed == 'normal' &&
      saved.length == defaultSavedNotices.length &&
      [
        for (var i = 0; i < saved.length; i++)
          saved[i] == defaultSavedNotices[i],
      ].every((same) => same);

  NoticeSettings copyWith({
    List<String>? saved,
    String? times,
    String? speed,
  }) => NoticeSettings(
    saved: saved ?? this.saved,
    times: times ?? this.times,
    speed: speed ?? this.speed,
  );

  /// [text] added at the end, when it is not already saved (ignoring
  /// case) and there is room; null when it cannot be.
  NoticeSettings? withSaved(String text) {
    final clean = noticeTextValue(text);
    if (clean.isEmpty || saved.length >= noticeSavedLimit) return null;
    if (saved.any((s) => s.toLowerCase() == clean.toLowerCase())) return null;
    return copyWith(saved: [...saved, clean]);
  }

  /// The saved notice at [index] taken out.
  NoticeSettings withoutSaved(int index) => copyWith(
    saved: [
      for (var i = 0; i < saved.length; i++)
        if (i != index) saved[i],
    ],
  );

  /// [text] put back at [index] (Undo of a removal).
  NoticeSettings withSavedAt(int index, String text) => copyWith(
    saved: [...saved]..insert(math.min(math.max(index, 0), saved.length), text),
  );

  Json toJson() => {'saved': saved, 'times': times, 'speed': speed};

  /// Reads saved settings; anything missing or unreadable is the default,
  /// so data and backups from before notices need no version.
  static NoticeSettings fromJson(dynamic j) {
    if (j is! Map) return NoticeSettings();
    final seen = <String>{};
    final saved = j['saved'] is List
        ? <String>[
            for (final s in j['saved'] as List)
              if (s is String &&
                  noticeTextValue(s).isNotEmpty &&
                  seen.add(noticeTextValue(s).toLowerCase()))
                noticeTextValue(s),
          ].take(noticeSavedLimit).toList()
        : defaultSavedNotices;
    return NoticeSettings(
      saved: saved,
      times: noticeTimesValue(j['times']),
      speed: noticeSpeedValue(j['speed']),
    );
  }
}

/// The notice a screen is told to run, as it rides in a stage snapshot
/// (`notice`). [id] changes every time the operator presses Show, so a
/// screen restarts it for Show again; the field being gone is Stop.
class StageNotice {
  final String id, text, speed;
  const StageNotice(this.id, this.text, this.speed);

  Json toJson() => {'id': id, 'text': text, 'speed': speed};

  /// The notice in [data], or null: none sent, an older host, or a field
  /// that is not usable. Only known values come out.
  static StageNotice? of(Json data) {
    final n = data['notice'];
    if (n is! Map) return null;
    final id = n['id'], text = n['text'];
    if ((id is! String && id is! int) || text is! String) return null;
    final clean = noticeTextValue(text);
    if (clean.isEmpty) return null;
    return StageNotice('$id', clean, noticeSpeedValue(n['speed']));
  }
}

/// The notice's band is a tenth of the screen's shorter side tall, so it
/// has the same shape on a wide projector and an upright phone.
double noticeBandHeight(double width, double height) =>
    .1 * math.min(width, height);

/// The size of the text in a band [bandHeight] tall.
double noticeFontSize(double bandHeight) => bandHeight * .5;

/// The width of the "NOTICE" tab at the band's left end.
double noticeTabWidth(double bandHeight) => bandHeight * 2.2;

/// How long one pass takes: the text enters at the right edge of the part
/// of the band beside the tab and leaves at its left, moving [speed]
/// screen widths a second. [textWidth] is the text's width at
/// [noticeFontSize] for this band.
double noticePassSeconds({
  required double textWidth,
  required double screenWidth,
  required double bandHeight,
  required String speed,
}) {
  final track = math.max(1.0, screenWidth - noticeTabWidth(bandHeight));
  return (track + textWidth) /
      (screenWidth * noticeScreensPerSecond[noticeSpeedValue(speed)]!);
}

/// The notice cut into short pieces for reduced motion, which shows one
/// piece at a time, still: whole words, up to [noticeChunkLength]
/// characters a piece.
List<String> noticeChunks(String text) {
  final out = <String>[];
  var line = '';
  for (final word in text.split(RegExp(r'\s+'))) {
    if (word.isEmpty) continue;
    if (line.isNotEmpty && line.length + 1 + word.length > noticeChunkLength) {
      out.add(line);
      line = word;
    } else {
      line = line.isEmpty ? word : '$line $word';
    }
  }
  if (line.isNotEmpty) out.add(line);
  return out;
}
