/// Today's plan on paper and as plain text: an order of service, or the
/// full words for the band, and the same as text for WhatsApp. See
/// docs/LYRICS-DESIGN.md, "Print or share the plan".
library;

import 'package:church_service_timer/domain/lyrics.dart';
import 'package:church_service_timer/domain/lyrics_plan.dart';

/// What goes on the page. Stage notes are private, so they are off unless
/// ticked; who leads is on; planned times need a program with times.
class PlanPrintOptions {
  /// `a4` or `letter`.
  final String paper;

  /// `order` (one line each) or `words` (every slide's words, for the
  /// band).
  final String layout;
  final bool notes, lead, times, banner, large;
  const PlanPrintOptions({
    this.paper = 'a4',
    this.layout = 'order',
    this.notes = false,
    this.lead = true,
    this.times = false,
    this.banner = true,
    this.large = false,
  });

  bool get words => layout == 'words';

  PlanPrintOptions copyWith({
    String? paper,
    String? layout,
    bool? notes,
    bool? lead,
    bool? times,
    bool? banner,
    bool? large,
  }) => PlanPrintOptions(
    paper: paper ?? this.paper,
    layout: layout ?? this.layout,
    notes: notes ?? this.notes,
    lead: lead ?? this.lead,
    times: times ?? this.times,
    banner: banner ?? this.banner,
    large: large ?? this.large,
  );
}

/// One row of the printed plan, worked out from a plan row.
class PlanSheetRow {
  final int number;

  /// The kind's word ("Song", "Bible reading").
  final String kind;

  /// The item's title, or for an empty slot "Not chosen yet".
  final String title;

  /// The line under the title: a song's first line, an announcement's
  /// first words, a sermon's speaker, a passage's reference and
  /// translation; an empty slot's label.
  final String line;

  /// Who leads, the planned time (only on the first row of a segment),
  /// and the stage notes, each only when the options ask for them.
  final String lead, time;
  final List<String> notes;

  /// Every slide's name and words, for the full words.
  final List<(String, String)> slides;
  final bool empty;
  const PlanSheetRow({
    required this.number,
    required this.kind,
    required this.title,
    this.line = '',
    this.lead = '',
    this.time = '',
    this.notes = const [],
    this.slides = const [],
    this.empty = false,
  });
}

/// The page: the church's name, whether its banner heads the page (the
/// banner picture when the church has one, else the name in capitals), the
/// heading, the date line and the rows.
class PlanSheet {
  final String church, heading, date;
  final bool banner;
  final List<PlanSheetRow> rows;
  const PlanSheet({
    required this.church,
    required this.heading,
    required this.date,
    required this.rows,
    this.banner = true,
  });
}

/// The first line of [text] that has words, without emphasis marks.
String _firstLine(String text) {
  for (final line in text.split('\n')) {
    final t = lyricShownLine(line.trim());
    if (t.isNotEmpty) return t;
  }
  return '';
}

/// The line under a row's title on paper (see [PlanSheetRow.line]).
String planSheetLine(LyricItem item, List<LyricSlide> slides) {
  switch (item.kind) {
    case 'scripture':
      return [
        item.title,
        if (item.version.isNotEmpty) '(${item.version})',
      ].join(' ');
    case 'sermon':
      return [
        if (item.by.trim().isNotEmpty) item.by.trim(),
        if (item.detail.trim().isNotEmpty) item.detail.trim(),
      ].join(' · ');
    case 'announcement':
      final first = slides.isEmpty ? '' : _firstLine(slides.first.text);
      return first.isNotEmpty ? first : item.detail.trim();
    case 'picture':
      return item.video == null ? 'Picture' : 'Video · ${item.video!.length}';
    default:
      return slides.isEmpty ? '' : _firstLine(slides.first.text);
  }
}

/// The sheet for [rows] of the plan as [options] ask. [itemOf] gives the
/// item a row shows (null for an empty slot), [slidesOf] its slides as the
/// screens cut them, and [times] when each program segment starts, by name.
PlanSheet planSheet({
  required List<PlanEntry> rows,
  required LyricItem? Function(PlanEntry e) itemOf,
  required List<LyricSlide> Function(LyricItem item) slidesOf,
  required PlanPrintOptions options,
  required String church,
  required String date,
  Map<String, String> times = const {},
}) {
  var segment = '';
  final out = <PlanSheetRow>[];
  for (final (i, e) in rows.indexed) {
    final item = itemOf(e);
    final kind = planKindName(item?.kind ?? e.slotKind);
    // The time goes on the first row of each segment only.
    var time = '';
    if (options.times && e.segment.isNotEmpty && e.segment != segment) {
      time = times[e.segment] ?? '';
    }
    if (e.segment.isNotEmpty) segment = e.segment;
    final slides = item == null ? const <LyricSlide>[] : slidesOf(item);
    // A point shown one at a time is one slide on paper: its last step.
    final whole = [
      for (var s = 0; s < slides.length; s++)
        if (s == slides.length - 1 || slides[s + 1].step == 0) slides[s],
    ];
    out.add(
      PlanSheetRow(
        number: i + 1,
        kind: kind,
        title: item == null ? 'Not chosen yet' : lyricShownLine(item.title),
        line: item == null ? e.slotLabel : planSheetLine(item, slides),
        lead: options.lead ? e.lead : '',
        time: time,
        notes: options.notes
            ? [
                if (e.note.isNotEmpty) e.note,
                for (final k in e.slideNotes.keys.toList()..sort())
                  if (e.slideNotes[k]!.isNotEmpty) e.slideNotes[k]!,
              ]
            : const [],
        slides: options.words
            ? [
                for (final s in whole)
                  (
                    s.label,
                    [
                      if (s.title.isNotEmpty) s.title,
                      if (s.text.isNotEmpty) s.text,
                      if (s.detail.isNotEmpty) s.detail,
                    ].map(lyricShownLine).join('\n').trim(),
                  ),
              ]
            : const [],
        empty: item == null,
      ),
    );
  }
  return PlanSheet(
    church: church.trim(),
    banner: options.banner,
    heading: 'Order of service',
    date: date,
    rows: out,
  );
}

/// The sheet as plain text for WhatsApp: the church and heading in bold
/// (WhatsApp's stars), the date, then each row with its kind, and under it
/// what the page has under it, indented.
String planShareText(PlanSheet sheet, PlanPrintOptions options) {
  final lines = <String>[
    if (sheet.church.isNotEmpty) '*${sheet.church}*',
    '*${sheet.heading}*',
    sheet.date,
    '',
  ];
  for (final r in sheet.rows) {
    final title = r.empty ? '(not chosen yet)' : r.title;
    lines.add(
      '${r.number}. $title (${r.kind.toLowerCase()})${r.time.isEmpty ? '' : ' · ${r.time}'}',
    );
    if (!options.words && r.line.isNotEmpty) lines.add('   ${r.line}');
    if (r.lead.isNotEmpty) lines.add('   Leads: ${r.lead}');
    if (options.words) {
      for (final (label, words) in r.slides) {
        lines.add('   $label: ${words.replaceAll('\n', ' / ')}');
      }
    }
    for (final n in r.notes) {
      lines.add('   Note: $n');
    }
  }
  return lines.join('\n');
}
