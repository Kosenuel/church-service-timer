/// Service templates: the shape of a service kept once and used to start
/// Today's plan each week. See docs/LYRICS-DESIGN.md, "Service templates,
/// stage notes and printing (0.41)".
library;

import 'package:church_service_timer/domain/core.dart';
import 'package:church_service_timer/domain/lyrics.dart';
import 'package:church_service_timer/domain/lyrics_plan.dart';
import 'package:church_service_timer/domain/session.dart';
import 'package:church_service_timer/domain/stage_output.dart';

/// The most templates a library keeps, and the longest name one has.
const planTemplateLimit = 50, planTemplateNameLimit = 40;

/// One row of a template: an item that is the same every week (a Library
/// item, by its id) or a slot chosen each week ("Opening song"), with the
/// program segment it belongs to, if any.
class TemplateSlot {
  /// One of [lyricKinds].
  final String kind;

  /// The Library item that is there every week, or null for a slot.
  final String? itemId;

  /// The slot's label ("Worship song 1"); empty for a fixed item.
  final String label;
  final String segment;
  const TemplateSlot({
    required this.kind,
    this.itemId,
    this.label = '',
    this.segment = '',
  });

  bool get fixed => itemId != null;

  /// The slot's label, or the kind's name when it has none.
  String get slotLabel => label.isNotEmpty ? label : planKindName(kind);

  Json toJson() => {
    'k': kind,
    if (itemId != null) 'id': itemId,
    if (itemId == null && label.isNotEmpty) 'label': label,
    if (segment.isNotEmpty) 'seg': segment,
  };

  static TemplateSlot? tryRead(Object? raw) {
    if (raw is! Map) return null;
    final kind = raw['k'];
    if (kind is! String || !lyricKinds.contains(kind)) return null;
    final id = raw['id'];
    String text(String key, int limit) {
      final v = raw[key];
      return v is String && v.length <= limit && !v.contains('\n')
          ? v.trim()
          : '';
    }

    return TemplateSlot(
      kind: kind,
      itemId: id is String && id.isNotEmpty && id.length <= 80 ? id : null,
      label: text('label', planSlotLimit),
      segment: text('seg', planSegmentLimit),
    );
  }
}

/// A service template: a name, its rows in order, and whether it is the
/// one offered first for a new plan.
class PlanTemplate {
  final String id, name;

  /// The default: an empty plan offers "Start from" and its name as its main
  /// button. It is offered, never applied by itself.
  final bool isDefault;
  final List<TemplateSlot> slots;
  const PlanTemplate({
    required this.id,
    required this.name,
    required this.slots,
    this.isDefault = false,
  });

  /// How many rows are chosen each week.
  int get toChoose => slots.where((s) => !s.fixed).length;

  PlanTemplate copyWith({
    String? id,
    String? name,
    bool? isDefault,
    List<TemplateSlot>? slots,
  }) => PlanTemplate(
    id: id ?? this.id,
    name: name ?? this.name,
    isDefault: isDefault ?? this.isDefault,
    slots: slots ?? this.slots,
  );

  void validate() {
    final n = name.trim();
    require(n.isNotEmpty, 'Give the template a name.');
    require(
      n.length <= planTemplateNameLimit && !n.contains('\n'),
      'Keep the name to $planTemplateNameLimit letters.',
    );
    require(slots.isNotEmpty, 'A template needs at least one row.');
    require(
      slots.length <= planLimit,
      'A template holds $planLimit rows, as the plan does.',
    );
  }

  Json toJson() => {
    'id': id,
    'name': name,
    if (isDefault) 'default': true,
    'slots': [for (final s in slots) s.toJson()],
  };

  /// Reads a saved template, or null when it is not one.
  static PlanTemplate? tryRead(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], name = raw['name'], list = raw['slots'];
    if (id is! String || id.isEmpty || id.length > 80) return null;
    if (name is! String || list is! List) return null;
    final t = PlanTemplate(
      id: id,
      name: name.trim(),
      isDefault: raw['default'] == true,
      slots: [for (final s in list.take(planLimit)) ?TemplateSlot.tryRead(s)],
    );
    try {
      t.validate();
    } on RuleError {
      return null;
    }
    return t;
  }
}

/// Reads a saved list of templates: those that cannot be read are left
/// out, a repeated id is kept once, and at most one is the default.
List<PlanTemplate> readPlanTemplates(Object? raw) {
  if (raw is! List) return const [];
  final out = <PlanTemplate>[];
  final ids = <String>{};
  var hasDefault = false;
  for (final e in raw) {
    if (out.length >= planTemplateLimit) break;
    final t = PlanTemplate.tryRead(e);
    if (t == null || !ids.add(t.id)) continue;
    if (t.isDefault && hasDefault) {
      out.add(t.copyWith(isDefault: false));
    } else {
      hasDefault = hasDefault || t.isDefault;
      out.add(t);
    }
  }
  return out;
}

/// A new template id.
String newTemplateId() => 't${newLyricId()}';

/// The rows of a plan started from [template], numbered from [first]. An
/// item that is the same every week but is no longer in [library] becomes
/// a slot of its kind, so the shape stays.
List<PlanEntry> planFromTemplate(
  PlanTemplate template,
  LyricsLibrary library, {
  int first = 1,
}) {
  var n = first;
  return [
    for (final s in template.slots.take(planLimit))
      if (s.itemId != null && library.byId(s.itemId) != null)
        PlanEntry(number: n++, itemId: s.itemId, segment: s.segment)
      else
        PlanEntry.slot(
          number: n++,
          kind: s.kind,
          label: s.fixed ? '' : s.label,
          segment: s.segment,
        ),
  ];
}

/// How one plan row goes into a new template: the same every week, or a
/// slot chosen each week with [label].
class TemplateChoice {
  final bool fixed;
  final String label;
  const TemplateChoice({required this.fixed, this.label = ''});
}

/// The kind a plan row is in a template: its slot's, its item's, or a
/// Bible reading for a passage found by search.
String templateKindOf(PlanEntry e, LyricsLibrary library) {
  if (e.slotKind.isNotEmpty) return e.slotKind;
  final kind = library.byId(e.itemId)?.kind;
  return kind ?? 'scripture';
}

/// What a new template from [rows] offers for each row before anything is
/// changed: an announcement in the Library stays the same every week;
/// songs, sermons, Bible readings and slots are chosen each week, under
/// their slot's label or the kind's name.
TemplateChoice templateSuggestion(PlanEntry e, LyricsLibrary library) {
  final kind = templateKindOf(e, library);
  final inLibrary = e.inLibrary && library.byId(e.itemId) != null;
  return TemplateChoice(
    fixed: inLibrary && kind == 'announcement',
    label: e.slot.isNotEmpty ? e.slot : planKindName(kind),
  );
}

/// The rows of a template made from [rows] and [choices] (one each, in
/// order). A row can be the same every week only when it is a Library
/// item; anything else is a slot.
List<TemplateSlot> templateSlotsFrom(
  List<PlanEntry> rows,
  List<TemplateChoice> choices,
  LyricsLibrary library,
) => [
  for (var i = 0; i < rows.length && i < planLimit; i++)
    () {
      final e = rows[i], c = choices[i];
      final kind = templateKindOf(e, library);
      final canFix = e.inLibrary && library.byId(e.itemId) != null;
      final label = c.label.trim();
      return c.fixed && canFix
          ? TemplateSlot(kind: kind, itemId: e.itemId, segment: e.segment)
          : TemplateSlot(
              kind: kind,
              label: label.length > planSlotLimit
                  ? label.substring(0, planSlotLimit)
                  : label,
              segment: e.segment,
            );
    }(),
];

/// When each segment of the program loaded in [session] is planned to
/// start, by its name (the first of a name), as the clock says it
/// ("10:10"), counted from when the service started or is set to start.
/// Empty with no program, or when neither time is known: the rows then
/// show the segment's name only.
Map<String, String> segmentStartTimes(Session session, String clockFormat) {
  final t = session.timeline;
  final start = session.run?.startedWall ?? session.startsAtWall;
  if (t == null || start == null) return const {};
  final out = <String, String>{};
  var at = start;
  for (final s in t.segments) {
    out.putIfAbsent(s.name, () => stageClockText(at, clockFormat));
    at += s.durationMs;
  }
  return out;
}

/// The names of the segments of the program loaded in [session], each once,
/// in order: what a plan row can be put under.
List<String> programSegmentNames(Session session) {
  final seen = <String>{};
  return [
    for (final s in session.timeline?.segments ?? const [])
      if (s.name.trim().isNotEmpty && seen.add(s.name)) s.name,
  ];
}
