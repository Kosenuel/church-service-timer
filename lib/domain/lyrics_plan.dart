import 'package:church_service_timer/domain/bible.dart';
import 'package:church_service_timer/domain/core.dart';
import 'package:church_service_timer/domain/lyrics.dart';
import 'package:church_service_timer/domain/plan_templates.dart';
import 'package:church_service_timer/domain/session.dart';

/// The most things Today's plan holds. A service has a handful of songs and
/// passages; the limit only keeps what is saved on the device small.
const planLimit = 40;

/// The longest stage note, who-leads name, slot label and segment name a
/// plan row keeps.
const planNoteLimit = 100, planLeadLimit = 40, planSlotLimit = 30;
const planSegmentLimit = 60;

/// The word for a kind of item in a plan, a template and on paper.
String planKindName(String kind) => switch (kind) {
  'scripture' => 'Bible reading',
  'announcement' => 'Announcement',
  'sermon' => 'Sermon',
  'picture' => 'Picture',
  _ => 'Song',
};

/// The labels of empty template slots, as a service would start without
/// them: up to three by name, then how many more (“Opening song”,
/// “Worship song 1”, “Sermon” and 2 more).
String emptySlotsList(List<String> labels) {
  final shown = [for (final l in labels.take(3)) '“$l”'];
  final more = labels.length - shown.length;
  if (more > 0) return '${shown.join(', ')} and $more more';
  if (shown.length < 2) return shown.join();
  return '${shown.sublist(0, shown.length - 1).join(', ')} and ${shown.last}';
}

/// One thing in Today's plan: a song, an announcement, a sermon or a saved
/// Bible passage from the Library (by its id, so editing it changes it here
/// too), a Bible passage found by search that is not in the Library, or
/// (since 0.41) an empty slot from a service template, such as "Opening
/// song", waiting to be filled from the Library.
class PlanEntry {
  /// Its place in the plan's numbering; the same through reordering and
  /// extending it, never reused within a plan.
  final int number;

  /// The Library item, or null for a passage found by search or an empty
  /// slot.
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

  /// For a row that came from a template's slot: the kind it is for (one of
  /// [lyricKinds]) and its label ("Opening song"). Kept once the slot is
  /// filled, so it can be emptied again and its label stays on the row.
  /// Empty for every other row.
  final String slotKind, slot;

  /// The stage note for the whole item, shown on Slides and timer screens
  /// and in the operator's pane while it is on the screens; never on the
  /// screens the congregation sees.
  final String note;

  /// Stage notes for single slides, by the slide's place in the item (from
  /// 0, as the slide cards count).
  final Map<int, String> slideNotes;

  /// Who leads it, for the printed order of service and the shared text
  /// only.
  final String lead;

  /// The program segment it belongs to ("Worship"), a label only: when the
  /// program loaded has a segment of that name the row shows its time.
  final String segment;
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
    this.slotKind = '',
    this.slot = '',
    this.note = '',
    this.slideNotes = const {},
    this.lead = '',
    this.segment = '',
  });

  /// An empty slot of [kind] labelled [label].
  const PlanEntry.slot({
    required this.number,
    required String kind,
    String label = '',
    this.segment = '',
    this.note = '',
    this.lead = '',
  }) : itemId = null,
       book = '',
       reference = '',
       version = '',
       verses = const [],
       revision = 0,
       source = 'search',
       heardAs = null,
       saved = false,
       shown = false,
       slotKind = kind,
       slot = label,
       slideNotes = const {};

  bool get inLibrary => itemId != null;

  /// Whether it is a template's slot not filled yet: nothing to show.
  bool get isEmptySlot => itemId == null && slotKind.isNotEmpty;

  /// Whether it is a Bible passage found by search (not in the Library).
  bool get isPassage => itemId == null && !isEmptySlot;

  /// Whether it has a stage note, for the whole item or a slide.
  bool get hasNotes =>
      note.isNotEmpty || slideNotes.values.any((n) => n.isNotEmpty);

  /// The slot's label, or the kind's name when it has none.
  String get slotLabel => slot.isNotEmpty ? slot : planKindName(slotKind);

  /// Whether it uses anything a version of the app from before 0.41 would
  /// lose: a slot, a stage note, who leads, a segment.
  bool get usesNew =>
      slotKind.isNotEmpty || hasNotes || lead.isNotEmpty || segment.isNotEmpty;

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
    String? note,
    Map<int, String>? slideNotes,
    String? lead,
    String? segment,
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
    slotKind: slotKind,
    slot: slot,
    note: note ?? this.note,
    slideNotes: slideNotes ?? this.slideNotes,
    lead: lead ?? this.lead,
    segment: segment ?? this.segment,
  );

  /// The slot filled with the Library item [id]. Notes for single slides
  /// belonged to what was there before, so they go.
  PlanEntry filled(String id) => PlanEntry(
    number: number,
    itemId: id,
    slotKind: slotKind,
    slot: slot,
    note: note,
    lead: lead,
    segment: segment,
  );

  /// The filled slot emptied again, keeping its label, note, who leads and
  /// segment.
  PlanEntry emptied() => PlanEntry.slot(
    number: number,
    kind: slotKind,
    label: slot,
    segment: segment,
    note: note,
    lead: lead,
  );

  /// The stage note for the slide at [index] (from 0), or ''.
  String slideNote(int index) => slideNotes[index] ?? '';

  Json toJson() => {
    'n': number,
    if (itemId != null) 'id': itemId,
    if (isPassage) ...{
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
    if (slotKind.isNotEmpty) 'k': slotKind,
    if (slot.isNotEmpty) 'slot': slot,
    if (note.isNotEmpty) 'note': note,
    if (slideNotes.values.any((n) => n.isNotEmpty))
      'notes': {
        for (final e in slideNotes.entries)
          if (e.value.isNotEmpty) '${e.key}': e.value,
      },
    if (lead.isNotEmpty) 'lead': lead,
    if (segment.isNotEmpty) 'seg': segment,
  };

  /// Reads a saved entry, or null when it is not one: one bad entry never
  /// takes the plan with it. The fields since 0.41 (a slot, notes, who
  /// leads, a segment) are each read on their own: one that is not right
  /// is left out and the entry kept.
  static PlanEntry? tryRead(Object? raw) {
    if (raw is! Map) return null;
    final n = raw['n'];
    if (n is! int || n < 1) return null;
    final shown = raw['shown'] == true;
    String text(String key, int limit) {
      final v = raw[key];
      return v is String && v.length <= limit && !v.contains('\n')
          ? v.trim()
          : '';
    }

    final kind = raw['k'] is String && lyricKinds.contains(raw['k'])
        ? raw['k'] as String
        : '';
    final slot = kind.isEmpty ? '' : text('slot', planSlotLimit);
    final note = text('note', planNoteLimit);
    final lead = text('lead', planLeadLimit);
    final segment = text('seg', planSegmentLimit);
    final notes = <int, String>{};
    if (raw['notes'] case final Map m) {
      for (final e in m.entries) {
        final at = int.tryParse('${e.key}');
        final v = e.value;
        if (at != null &&
            at >= 0 &&
            at < 1000 &&
            v is String &&
            v.trim().isNotEmpty &&
            v.length <= planNoteLimit) {
          notes[at] = v.trim();
        }
      }
    }
    final id = raw['id'];
    if (id is String && id.isNotEmpty && id.length <= 80) {
      return PlanEntry(
        number: n,
        itemId: id,
        shown: shown,
        slotKind: kind,
        slot: slot,
        note: note,
        slideNotes: notes,
        lead: lead,
        segment: segment,
      );
    }
    final book = raw['book'], ref = raw['ref'], ver = raw['ver'];
    final list = raw['verses'];
    if (book == null && ref == null && kind.isNotEmpty) {
      return PlanEntry.slot(
        number: n,
        kind: kind,
        label: slot,
        segment: segment,
        note: note,
        lead: lead,
      );
    }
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
        note: note,
        slideNotes: notes,
        lead: lead,
        segment: segment,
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

  /// The name of the service template it was started from, or ''.
  final String from;
  const TodaysPlanData({
    required this.day,
    required this.counter,
    required this.entries,
    this.from = '',
  });

  bool get isEmpty => entries.isEmpty;

  /// Whether it uses anything a version of the app from before 0.41 would
  /// lose (see [PlanEntry.usesNew]), so the saved state says it is newer.
  bool get usesNew => from.isNotEmpty || entries.any((e) => e.usesNew);

  Json toJson() => {
    'day': day,
    'counter': counter,
    'entries': [for (final e in entries) e.toJson()],
    if (from.isNotEmpty) 'from': from,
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
    final from = raw['from'];
    return TodaysPlanData(
      day: day,
      counter: counter is int && counter >= top ? counter : top,
      entries: entries,
      from: from is String && from.length <= planTemplateNameLimit ? from : '',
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
