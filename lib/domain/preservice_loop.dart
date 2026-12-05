/// The pre-service loop: the Standby before the service, which plays
/// announcements, pictures and videos of the Library in turn with the time
/// to the start in view, and ends the moment the service starts. Plain
/// Dart: what is saved, the order the screens play and when it runs. See
/// docs/LYRICS-DESIGN.md, "The pre-service loop".
library;

import 'dart:convert';

import 'package:church_service_timer/domain/core.dart';
import 'package:church_service_timer/domain/lyrics.dart';

/// Seconds an item shows for (each slide, for an announcement of several).
const loopSecondsDefault = 8, loopSecondsLeast = 3, loopSecondsMost = 120;

/// The countdown slide's line over the time, and what it says past the
/// start time.
const loopCountHead = 'The service starts in';
const loopStartingSoon = 'Starting soon';

/// How long a countdown slide between items shows.
const loopCountdownSeconds = 8;

/// The most items a loop holds.
const loopItemLimit = 40;

/// The choices for a countdown slide after every so many items, for the
/// last minutes that show only the countdown, and for how long before the
/// start time it starts by itself.
const loopEveryChoices = [1, 2, 3, 4, 5, 6, 7, 8, 9];
const loopLastChoices = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];
const loopAutoChoices = [5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60];

/// The kinds of Library item a loop plays: announcements, and pictures
/// (a video is a picture with its video).
const loopKinds = {'announcement', 'picture'};

/// How long after the start time a loop that starts by itself still does:
/// a start time left from last week does not start one.
const loopStaleMs = 3 * 3600000;

/// How long Start the loop holds when no service starts after it.
const loopStartedMs = 12 * 3600000;

/// One item of the loop: which Library item, and for how many seconds each
/// of its slides shows. Its title is kept as it was when it was added, so
/// the note for an item deleted from the Library can still name it.
class LoopEntry {
  final String id;
  final int seconds;
  final String title;
  const LoopEntry(
    this.id, {
    this.seconds = loopSecondsDefault,
    this.title = '',
  });

  LoopEntry withSeconds(int next) => LoopEntry(
    id,
    seconds: next.clamp(loopSecondsLeast, loopSecondsMost),
    title: title,
  );

  Json toJson() => {
    'id': id,
    if (seconds != loopSecondsDefault) 's': seconds,
    if (title.isNotEmpty) 't': title,
  };

  static LoopEntry? tryRead(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], s = raw['s'], t = raw['t'];
    if (id is! String || id.isEmpty || id.length > 80) return null;
    return LoopEntry(
      id,
      seconds: s is int
          ? s.clamp(loopSecondsLeast, loopSecondsMost)
          : loopSecondsDefault,
      title: t is String && t.length <= lyricTitleLimit ? t : '',
    );
  }
}

/// The loop as it is set up: one setting for the whole app, saved with the
/// library and carried by backups.
class PreServiceLoop {
  /// Before the service: A loop (true), or the same Standby as during it.
  final bool on;
  final List<LoopEntry> entries;

  /// The countdown in the corner of every slide.
  final bool corner;

  /// A countdown slide after every [everyN] items.
  final bool every;
  final int everyN;

  /// The last [lastMinutes] minutes show only the countdown.
  final bool last;
  final int lastMinutes;

  /// It starts by itself [autoMinutes] before the start time set on Live;
  /// off, only when Start the loop is pressed.
  final bool auto;
  final int autoMinutes;

  /// Groups showing Slides that are left out: they keep what they show
  /// without the loop.
  final Set<String> leftOut;

  /// Play videos in the loop (off until the church has tried it on its
  /// computer): off, a video shows its first frame for its seconds.
  final bool videos;

  const PreServiceLoop({
    this.on = false,
    this.entries = const [],
    this.corner = true,
    this.every = true,
    this.everyN = 3,
    this.last = true,
    this.lastMinutes = 2,
    this.auto = true,
    this.autoMinutes = 30,
    this.leftOut = const {},
    this.videos = false,
  });

  /// Nothing set up: what nothing saved reads as, and is not saved.
  bool get isDefault => jsonEncode(toJson()) == '{}';

  PreServiceLoop copyWith({
    bool? on,
    List<LoopEntry>? entries,
    bool? corner,
    bool? every,
    int? everyN,
    bool? last,
    int? lastMinutes,
    bool? auto,
    int? autoMinutes,
    Set<String>? leftOut,
    bool? videos,
  }) => PreServiceLoop(
    on: on ?? this.on,
    entries: entries ?? this.entries,
    corner: corner ?? this.corner,
    every: every ?? this.every,
    everyN: everyN ?? this.everyN,
    last: last ?? this.last,
    lastMinutes: lastMinutes ?? this.lastMinutes,
    auto: auto ?? this.auto,
    autoMinutes: autoMinutes ?? this.autoMinutes,
    leftOut: leftOut ?? this.leftOut,
    videos: videos ?? this.videos,
  );

  /// Checks what is about to be saved.
  void validate() {
    require(
      entries.length <= loopItemLimit,
      'A loop holds at most $loopItemLimit items. Take some out first.',
    );
    require(
      entries.map((e) => e.id).toSet().length == entries.length,
      'An item is in the loop once.',
    );
    require(
      loopEveryChoices.contains(everyN) &&
          loopLastChoices.contains(lastMinutes) &&
          loopAutoChoices.contains(autoMinutes),
      'Choose one of the times offered.',
    );
  }

  /// Each setting only when it is not the default, so a loop never set up
  /// is not saved at all.
  Json toJson() => {
    if (on) 'on': true,
    if (entries.isNotEmpty) 'items': [for (final e in entries) e.toJson()],
    if (!corner) 'corner': false,
    if (!every) 'every': false,
    if (everyN != 3) 'everyN': everyN,
    if (!last) 'last': false,
    if (lastMinutes != 2) 'lastMinutes': lastMinutes,
    if (!auto) 'auto': false,
    if (autoMinutes != 30) 'autoMinutes': autoMinutes,
    if (leftOut.isNotEmpty) 'leftOut': [...leftOut],
    if (videos) 'videos': true,
  };

  /// Reads a saved loop; anything missing or odd is the default, and an
  /// entry that cannot be read is left out.
  factory PreServiceLoop.fromJson(Object? raw) {
    const d = PreServiceLoop();
    if (raw is! Map) return d;
    T pick<T>(String key, T fallback, bool Function(T v) ok) {
      final v = raw[key];
      return v is T && ok(v) ? v : fallback;
    }

    final seen = <String>{};
    return PreServiceLoop(
      on: pick<bool>('on', d.on, (_) => true),
      entries: [
        for (final e
            in (raw['items'] is List ? raw['items'] as List : const []))
          if (LoopEntry.tryRead(e) case final entry?)
            if (seen.add(entry.id) && seen.length <= loopItemLimit) entry,
      ],
      corner: pick<bool>('corner', d.corner, (_) => true),
      every: pick<bool>('every', d.every, (_) => true),
      everyN: pick<int>('everyN', d.everyN, loopEveryChoices.contains),
      last: pick<bool>('last', d.last, (_) => true),
      lastMinutes: pick<int>(
        'lastMinutes',
        d.lastMinutes,
        loopLastChoices.contains,
      ),
      auto: pick<bool>('auto', d.auto, (_) => true),
      autoMinutes: pick<int>(
        'autoMinutes',
        d.autoMinutes,
        loopAutoChoices.contains,
      ),
      leftOut: {
        for (final g
            in (raw['leftOut'] is List ? raw['leftOut'] as List : const []))
          if (g is String && g.length <= 40) g,
      },
      videos: pick<bool>('videos', d.videos, (_) => true),
    );
  }
}

/// One thing the loop puts on the screens, in the order it plays them: a
/// slide of an item, or a countdown slide.
class LoopStep {
  /// The entry it is of, or -1 for a countdown slide.
  final int entry;
  final String itemId;

  /// The slide of the item shown (its whole slide, with every point).
  final int slide;

  /// Which slide of the item this is, and how many it has: "slide 1 of 3".
  final int part, parts;
  final int seconds;

  /// A video that plays to its end, with no sound.
  final bool video;

  /// Which countdown slide of the round this is.
  final int count;

  const LoopStep.item({
    required this.entry,
    required this.itemId,
    required this.slide,
    required this.part,
    required this.parts,
    required this.seconds,
    this.video = false,
  }) : count = -1;

  const LoopStep.countdown(this.count)
    : entry = -1,
      itemId = '',
      slide = 0,
      part = 0,
      parts = 1,
      seconds = loopCountdownSeconds,
      video = false;

  bool get countdown => entry < 0;

  /// What it is, for keeping the place when the loop is changed.
  String get key => countdown ? 'count@$count' : '$itemId:$slide';
}

/// The steps of one round, in the order the screens play them: every
/// slide of each announcement, a picture, a video (to its end where
/// [plays] says it plays), and with [countdowns] a countdown slide after
/// every [PreServiceLoop.everyN] items and at the end of the round.
/// [find] gives the Library's item, [slidesOf] its slides as the screens
/// get them; an entry whose item is gone or cannot be played is passed
/// over.
List<LoopStep> loopSteps(
  PreServiceLoop loop, {
  required LyricItem? Function(String id) find,
  required List<LyricSlide> Function(LyricItem item) slidesOf,
  required bool Function(LyricItem item) plays,
  required bool countdowns,
}) {
  final steps = <LoopStep>[];
  final usable = <(int, LyricItem)>[
    for (var i = 0; i < loop.entries.length; i++)
      if (find(loop.entries[i].id) case final item?
          when loopKinds.contains(item.kind) && slidesOf(item).isNotEmpty)
        (i, item),
  ];
  var counts = 0;
  for (var n = 0; n < usable.length; n++) {
    final (i, item) = usable[n];
    final entry = loop.entries[i];
    final whole = loopWholeSlides(slidesOf(item));
    final video = item.video != null && plays(item);
    for (var p = 0; p < whole.length; p++) {
      steps.add(
        LoopStep.item(
          entry: i,
          itemId: item.id,
          slide: whole[p],
          part: p,
          parts: whole.length,
          seconds: video
              ? (item.video!.ms / 1000).ceil().clamp(1, 1 << 20)
              : entry.seconds,
          video: video,
        ),
      );
    }
    final between = (n + 1) % loop.everyN == 0 && n < usable.length - 1;
    if (countdowns && loop.every && between) {
      steps.add(LoopStep.countdown(counts++));
    }
  }
  if (countdowns && loop.every && steps.isNotEmpty) {
    steps.add(LoopStep.countdown(counts));
  }
  return steps;
}

/// The slides of an item as the loop shows them: each slide whole, with
/// every point (the last step of points shown one at a time).
List<int> loopWholeSlides(List<LyricSlide> slides) => [
  for (var i = 0; i < slides.length; i++)
    if (i + 1 >= slides.length || slides[i + 1].step == 0) i,
];

/// The time left to the start as the loop says it: "17:59", "2:00", or
/// "1:05:00" over an hour.
String loopClock(int ms) {
  final s = (ms / 1000).ceil().clamp(0, 359999);
  final h = s ~/ 3600, m = (s ~/ 60) % 60, x = s % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(x)}' : '$m:${two(x)}';
}

/// "1 min 40 s", "45 s", "12 min".
String loopLength(int seconds) {
  final m = seconds ~/ 60, s = seconds % 60;
  if (m == 0) return '$s s';
  return s == 0 ? '$m min' : '$m min $s s';
}

/// Start the loop or Stop, pressed on this device: kept on this device
/// only (not in backups), so a restart before the service resumes as it
/// was. Forgotten when a service starts.
class LoopRun {
  /// Start the loop (true) or Stop (false).
  final bool started;

  /// When it was pressed (wall time).
  final int at;

  /// The start time set on Live when it was pressed, or null.
  final int? startsAt;

  const LoopRun({required this.started, required this.at, this.startsAt});

  Json toJson() => {
    'started': started,
    'at': at,
    if (startsAt != null) 'startsAt': startsAt,
  };

  static LoopRun? tryRead(Object? raw) {
    if (raw is! Map) return null;
    final started = raw['started'], at = raw['at'], starts = raw['startsAt'];
    if (started is! bool || at is! int) return null;
    return LoopRun(
      started: started,
      at: at,
      startsAt: starts is int ? starts : null,
    );
  }
}

/// Whether the loop runs at [now] (wall time): set to A loop, before the
/// service ([before]: no service running or ended), and Start the loop
/// pressed (in the last [loopStartedMs]), or by itself from
/// [PreServiceLoop.autoMinutes] before [startsAt] unless Stop was pressed
/// for that start time. With no start time it waits for the press. It
/// never starts a service.
bool loopRuns(
  PreServiceLoop loop, {
  required bool before,
  required int? startsAt,
  required int now,
  LoopRun? run,
}) {
  if (!loop.on || !before) return false;
  if (run != null && (now - run.at).abs() < loopStartedMs) {
    if (run.started) return true;
    if (run.startsAt == startsAt) return false;
  }
  if (!loop.auto || startsAt == null) return false;
  return now >= startsAt - loop.autoMinutes * 60000 &&
      now < startsAt + loopStaleMs;
}
