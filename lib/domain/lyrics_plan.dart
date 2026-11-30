import 'package:church_service_timer/domain/bible.dart';
import 'package:church_service_timer/domain/core.dart';
import 'package:church_service_timer/domain/lyrics.dart';
import 'package:church_service_timer/domain/session.dart';

/// The most things Today's plan holds. A service has a handful of songs and
/// passages; the limit only keeps what is saved on the device small.
const planLimit = 40;

/// One thing in Today's plan: a song, an announcement or a saved Bible
/// passage from the Library (by its id, so editing it changes it here too),
/// or a Bible passage found by search that is not in the Library.
class PlanEntry {
  /// Its place in the plan's numbering; the same through reordering and
  /// extending it, never reused within a plan.
  final int number;

  /// The Library item, or null for a passage found by search.
  final String? itemId;

  /// For a passage: the book as the Bible file names it ("Psalms"), the
  /// reference as it is shown ("Psalm 23:1-3") and the translation's code.
  final String book, reference, version;
  final List<LyricVerse> verses;

  /// How many times a passage has been extended, so a screen that was
  /// showing it sees the words changed.
  final int revision;

  /// Where a passage came from: `search`, or `listening` for a suggestion
  /// made by the verse listener.
  final String source;

  /// What was heard, for a suggestion made from speech.
  final String? heardAs;

  /// Whether a passage has been saved to the Library as it is now.
  final bool saved;

  /// Whether it has been on the screens during this plan: shown as done.
  final bool shown;
  const PlanEntry({
    required this.number,
    this.itemId,
    this.book = '',
    this.reference = '',
    this.version = '',
    this.verses = const [],
    this.revision = 0,
    this.source = 'search',
    this.heardAs,
    this.saved = false,
    this.shown = false,
  });

  bool get inLibrary => itemId != null;

  /// What the screens are given for a passage: a Bible verses item that is
  /// not in the Library, with the same slides as one that is.
  LyricItem get passage => LyricItem(
    id: 'plan-$number-$revision',
    kind: 'scripture',
    title: reference,
    version: version,
    verses: verses,
  );

  /// The id the controller knows what is on the screens by.
  String get screenId => itemId ?? passage.id;

  /// The first words of a passage, for its row.
  String get preview => verses.map((v) => v.text).join(' ');

  PlanEntry copyWith({
    String? reference,
    List<LyricVerse>? verses,
    bool? saved,
    bool? shown,
    String? source,
    String? heardAs,
    bool extended = false,
  }) => PlanEntry(
    number: number,
    itemId: itemId,
    book: book,
    reference: reference ?? this.reference,
    version: version,
    verses: verses ?? this.verses,
    revision: extended ? revision + 1 : revision,
    source: source ?? this.source,
    heardAs: heardAs ?? this.heardAs,
    saved: saved ?? this.saved,
    shown: shown ?? this.shown,
  );

  Json toJson() => {
    'n': number,
    if (itemId != null) 'id': itemId,
    if (itemId == null) ...{
      'book': book,
      'ref': reference,
      'ver': version,
      'verses': [for (final v in verses) v.toJson()],
      if (revision > 0) 'rev': revision,
      if (source != 'search') 'src': source,
      if (heardAs != null) 'heard': heardAs,
      if (saved) 'saved': true,
    },
    if (shown) 'shown': true,
  };

  /// Reads a saved entry, or null when it is not one: one bad entry never
  /// takes the plan with it.
  static PlanEntry? tryRead(Object? raw) {
    if (raw is! Map) return null;
    final n = raw['n'];
    if (n is! int || n < 1) return null;
    final shown = raw['shown'] == true;
    final id = raw['id'];
    if (id is String && id.isNotEmpty && id.length <= 80) {
      return PlanEntry(number: n, itemId: id, shown: shown);
    }
    final book = raw['book'], ref = raw['ref'], ver = raw['ver'];
    final list = raw['verses'];
    if (book is! String ||
        ref is! String ||
        ver is! String ||
        list is! List ||
        list.isEmpty ||
        list.length > 200 ||
        ref.isEmpty ||
        ref.length > 80) {
      return null;
    }
    try {
      return PlanEntry(
        number: n,
        book: book,
        reference: ref,
        version: ver,
        verses: [
          for (final v in list)
            LyricVerse.fromJson((v as Map).cast<String, dynamic>()),
        ],
        revision: raw['rev'] is int ? raw['rev'] as int : 0,
        source: raw['src'] is String ? raw['src'] as String : 'search',
        heardAs: raw['heard'] is String ? raw['heard'] as String : null,
        saved: raw['saved'] == true,
        shown: shown,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Today's plan as it is saved on the device (and never in a backup): the
/// day it was started, the order, and the numbering, so a crash or restart
/// in the middle of a service gets it back as it was.
class TodaysPlanData {
  /// The local day the plan was started or last kept, "2026-11-29".
  final String day;
  final int counter;
  final List<PlanEntry> entries;
  const TodaysPlanData({
    required this.day,
    required this.counter,
    required this.entries,
  });

  bool get isEmpty => entries.isEmpty;

  Json toJson() => {
    'day': day,
    'counter': counter,
    'entries': [for (final e in entries) e.toJson()],
  };

  /// Null for nothing saved, an empty plan, or anything that is not a plan.
  static TodaysPlanData? tryRead(Object? raw) {
    if (raw is! Map) return null;
    final day = raw['day'], counter = raw['counter'], list = raw['entries'];
    if (day is! String || !RegExp(r'^\d{4}-\d\d-\d\d$').hasMatch(day)) {
      return null;
    }
    if (list is! List) return null;
    final entries = <PlanEntry>[
      for (final e in list.take(planLimit)) ?PlanEntry.tryRead(e),
    ];
    if (entries.isEmpty) return null;
    final top = entries.fold<int>(0, (m, e) => e.number > m ? e.number : m);
    return TodaysPlanData(
      day: day,
      counter: counter is int && counter >= top ? counter : top,
      entries: entries,
    );
  }
}

/// "2026-11-29" for the local day of [wall] (milliseconds since 1970).
String planDay(int wall) {
  final d = DateTime.fromMillisecondsSinceEpoch(wall);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

/// "Sunday 29 Nov" for a plan's day, for the line that offers to clear it.
String planDayName(String day) {
  final d = DateTime.tryParse(day);
  if (d == null) return day;
  const weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${weekdays[d.weekday - 1]} ${d.day} ${months[d.month - 1]}';
}

/// Whether the plan should offer to be cleared: a service is running that
/// started on a later day than the one the plan was made for. Never
/// automatic, and never while no service runs, so a plan made the evening
/// before is safe until the service starts.
bool planIsFromEarlier(TodaysPlanData? plan, Session session) {
  if (plan == null || plan.isEmpty) return false;
  if (!session.active || session.quickTimer) return false;
  final started = session.run?.startedWall;
  if (started == null) return false;
  return planDay(started).compareTo(plan.day) > 0;
}

/// A passage put on the screens from the search box without going into
/// today's plan: the same passage always has the same id.
LyricItem shownPassage(BibleReading reading) => LyricItem(
  id: 'show-${reading.version}-${reading.reference}',
  kind: 'scripture',
  title: reading.reference,
  version: reading.version,
  verses: reading.verses,
);

/// Whether [item] is one [shownPassage] made.
bool isShownPassage(LyricItem item) => item.id.startsWith('show-');
