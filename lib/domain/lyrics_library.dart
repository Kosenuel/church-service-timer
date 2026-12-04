/// Managing the Slides Library: what the list shows (tab, search, tags,
/// sort, archived and expired), earlier versions of items, copies, and the
/// library file for moving songs to another computer. Plain Dart; see
/// docs/LYRICS-DESIGN.md, "Managing the Library".
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:church_service_timer/domain/core.dart';
import 'package:church_service_timer/domain/lyrics.dart';
import 'package:church_service_timer/domain/plan_templates.dart';
import 'package:church_service_timer/domain/slide_picture.dart';

// ---- What the list shows ----------------------------------------------------

/// How the Library list is sorted: by when each was last on the screens
/// (the order the list always had), or by name.
const librarySorts = {'used': 'Last used', 'name': 'Name'};

/// What the Library list is asked to show.
class LibraryQuery {
  /// A tab: `song`, `scripture`, `announcement`, `sermon` or `all`.
  final String kind;

  /// What is typed in the search box; while it is not empty every kind is
  /// searched, so a search never misses a thing because another tab was
  /// open.
  final String text;

  /// Tags the item must all have (none: any).
  final Set<String> tags;

  /// A key of [librarySorts].
  final String sort;

  /// Whether archived items and announcements outside their dates show.
  final bool showHidden;

  /// The local day, "2026-11-30", that announcements' dates are read for.
  final String today;
  const LibraryQuery({
    this.kind = 'all',
    this.text = '',
    this.tags = const {},
    this.sort = 'used',
    this.showHidden = false,
    required this.today,
  });

  @override
  bool operator ==(Object other) =>
      other is LibraryQuery &&
      other.kind == kind &&
      other.text == text &&
      other.sort == sort &&
      other.showHidden == showHidden &&
      other.today == today &&
      other.tags.length == tags.length &&
      other.tags.containsAll(tags);

  @override
  int get hashCode => Object.hash(
    kind,
    text,
    sort,
    showHidden,
    today,
    Object.hashAllUnordered(tags),
  );
}

/// Whether [item] belongs on the tab [kind].
bool libraryTabHas(String kind, LyricItem item) =>
    kind == 'all' || item.kind == kind;

/// The items the Library list shows for [q], in its order. One pass over
/// the items, with each item's search text and its pairs of letters worked
/// out once (see [LyricItem.searchText], [LyricItem.letterPairs]), then a
/// sort. A thousand songs take a few milliseconds at most even in a test's
/// unoptimised build (see test/lyrics/library_scale_test.dart).
List<LyricItem> libraryView(LyricsLibrary library, LibraryQuery q) {
  final text = q.text.trim().toLowerCase();
  final pairs = lyricLetterPairs(text);
  final tags = [for (final t in q.tags) t.toLowerCase()];
  final out = <LyricItem>[
    for (final i in library.items)
      if ((text.isNotEmpty || libraryTabHas(q.kind, i)) &&
          (q.showHidden || !i.hiddenOn(q.today)) &&
          (text.isEmpty || (i.mayHave(pairs) && i.searchText.contains(text))) &&
          tags.every(i.hasTag))
        i,
  ];
  // Each item's sort keys are looked up once, not at every comparison.
  final used = library.lastUsed;
  final keyed = [for (final i in out) (item: i, used: used[i.id] ?? 0)];
  int byUse(({LyricItem item, int used}) a, ({LyricItem item, int used}) b) {
    final u = b.used.compareTo(a.used);
    return u != 0 ? u : b.item.updated.compareTo(a.item.updated);
  }

  int byName(({LyricItem item, int used}) a, ({LyricItem item, int used}) b) {
    final n = a.item.sortTitle.compareTo(b.item.sortTitle);
    return n != 0 ? n : byUse(a, b);
  }

  keyed.sort(q.sort == 'name' ? byName : byUse);
  return [for (final k in keyed) k.item];
}

/// Every tag in the library, each once (spelt as it was first seen), in
/// alphabetical order.
List<String> libraryTags(LyricsLibrary library) {
  final seen = <String, String>{};
  for (final i in library.items) {
    for (final t in i.tags) {
      seen.putIfAbsent(t.toLowerCase(), () => t);
    }
  }
  final keys = seen.keys.toList()..sort();
  return [for (final k in keys) seen[k]!];
}

/// How many items the list leaves out on [today] because they are archived,
/// expired or not yet due.
int libraryHiddenCount(LyricsLibrary library, String today) =>
    library.items.where((i) => i.hiddenOn(today)).length;

/// "16 Nov" for when an item was last used, or "16 Nov 2025" for another
/// year than [today]'s.
String libraryDayShort(int wall, String today) {
  final d = DateTime.fromMillisecondsSinceEpoch(wall);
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
  final day = '${d.day} ${months[d.month - 1]}';
  return today.startsWith('${d.year}-') ? day : '$day ${d.year}';
}

/// "30 Nov" (or "30 Nov 2027") for an announcement's day as kept.
String libraryDayName(String day, String today) {
  final d = DateTime.tryParse(day);
  if (d == null) return day;
  return libraryDayShort(d.millisecondsSinceEpoch, today);
}

/// What an announcement's dates say in its row: "Until 30 Nov",
/// "10 Nov to 30 Nov", "Expired 8 Nov", "Starts 3 Dec". Empty without
/// dates.
String libraryWindowLine(LyricItem item, String today) {
  if (item.from.isEmpty && item.until.isEmpty) return '';
  String name(String d) => libraryDayName(d, today);
  return switch (item.windowOn(today)) {
    'expired' => 'Expired ${name(item.until)}',
    'later' => 'Starts ${name(item.from)}',
    _ =>
      item.from.isNotEmpty && item.until.isNotEmpty
          ? '${name(item.from)} to ${name(item.until)}'
          : item.until.isNotEmpty
          ? 'Until ${name(item.until)}'
          : 'From ${name(item.from)}',
  };
}

// ---- Titles ------------------------------------------------------------------

/// Items that clash by title are of the same kind: two songs or two
/// announcements of the same name are usually one typed twice.
bool _sameShelf(LyricItem a, LyricItem b) => a.kind == b.kind;

/// Another item of the same kind with [item]'s title (whatever its
/// capitals and spaces), or null.
LyricItem? libraryTitleClash(LyricsLibrary library, LyricItem item) {
  final t = item.title.trim().toLowerCase();
  for (final i in library.items) {
    if (i.id != item.id &&
        _sameShelf(i, item) &&
        i.title.trim().toLowerCase() == t) {
      return i;
    }
  }
  return null;
}

/// "Amazing Grace (copy)", or "(copy 2)" and on when that is taken too.
String libraryCopyTitle(LyricsLibrary library, String title) {
  final taken = {for (final i in library.items) i.title.toLowerCase()};
  String fit(String suffix) {
    final room = lyricTitleLimit - suffix.length;
    final base = title.runes.length > room
        ? String.fromCharCodes(title.runes.take(room)).trimRight()
        : title;
    return '$base$suffix';
  }

  var name = fit(' (copy)');
  for (var n = 2; taken.contains(name.toLowerCase()); n++) {
    name = fit(' (copy $n)');
  }
  return name;
}

// ---- Earlier versions ----------------------------------------------------------

/// How many earlier versions of each item are kept, and of all items
/// together, on this device. Five is enough to step back from a few bad
/// edits; the total keeps the saved state small with a large library.
const lyricVersionsEach = 5;
const lyricVersionsAll = 200;

/// Earlier saved versions of library items, newest first, kept on this
/// device only (not in backups: a backup carries the library as it is).
/// Recorded each time an item is saved over, deleted or replaced by an
/// import.
class LyricHistory {
  final Map<String, List<LyricItem>> versions;
  const LyricHistory([this.versions = const {}]);

  bool get isEmpty => versions.isEmpty;

  /// The pictures its earlier versions show, so their files are kept.
  Set<String> get pictureIds => {
    for (final list in versions.values)
      for (final i in list) ...i.pictureIds,
  };

  /// The copies of the part that shows of its earlier versions' turned or
  /// cropped pictures, so they are kept with the pictures.
  Set<String> get shownPictureIds => {
    for (final list in versions.values)
      for (final i in list)
        for (final p in i.pictures)
          if (p.cropped) p.shownId,
  };

  /// The videos its earlier versions play, so their files are kept.
  Set<String> get videoIds => {
    for (final list in versions.values)
      for (final i in list)
        if (i.video != null) i.video!.id,
  };

  /// The earlier versions of [id], newest first.
  List<LyricItem> of(String id) => versions[id] ?? const [];

  /// With [previous] kept as the newest earlier version of its item, unless
  /// it is the same as the one kept last. The oldest go first past
  /// [lyricVersionsEach] for the item and [lyricVersionsAll] in all.
  LyricHistory recorded(LyricItem previous) {
    final mine = of(previous.id);
    if (mine.isNotEmpty && mine.first.sameAs(previous)) return this;
    final next = {
      ...versions,
      previous.id: [previous, ...mine].take(lyricVersionsEach).toList(),
    };
    var count = next.values.fold(0, (n, l) => n + l.length);
    while (count > lyricVersionsAll) {
      // The oldest version of any item goes first.
      String? oldestId;
      var oldest = 1 << 62;
      for (final e in next.entries) {
        final u = e.value.last.updated;
        if (u < oldest) {
          oldest = u;
          oldestId = e.key;
        }
      }
      final list = [...next[oldestId]!]..removeLast();
      if (list.isEmpty) {
        next.remove(oldestId);
      } else {
        next[oldestId!] = list;
      }
      count--;
    }
    return LyricHistory(next);
  }

  Json toJson() => {
    for (final e in versions.entries)
      e.key: [for (final v in e.value) v.toJson()],
  };

  /// Reads what was saved; anything that cannot be read is left out.
  static LyricHistory tryRead(Object? raw) {
    if (raw is! Map) return const LyricHistory();
    final out = <String, List<LyricItem>>{};
    var count = 0;
    for (final e in raw.entries) {
      if (e.key is! String || e.value is! List) continue;
      final list = <LyricItem>[];
      for (final v in e.value as List) {
        if (list.length >= lyricVersionsEach || count >= lyricVersionsAll) {
          break;
        }
        try {
          final item = LyricItem.fromJson(Map<String, dynamic>.from(v as Map));
          if (item.id == e.key) {
            list.add(item);
            count++;
          }
        } catch (_) {
          // Left out; the rest are kept.
        }
      }
      if (list.isNotEmpty) out[e.key as String] = list;
    }
    return LyricHistory(out);
  }
}

// ---- The library file ----------------------------------------------------------

/// The `type` of a library file, and the newest version this app reads.
/// A file is version 8 only when a song has a CCLI number or a copyright
/// line (7 is a version built beside it, which this one also reads; the
/// highest version in use wins). A file is version 6 only when a picture
/// it shows is turned or cropped (0.41): it carries the picture as it was
/// added, with the turn and the crop. A file is version 5 only when it
/// holds videos (0.41): it carries their
/// first frames, never the videos. A file is version 4 only when it shows
/// pictures (0.41), and carries their files. A file is version 3 only when it holds service templates (the whole
/// library exported, since 0.41), and version 2 only when it holds slides
/// made in the slide editor (a sermon that is not a set, an announcement of
/// slides), which an earlier version would lose: it refuses the file
/// instead. Every other file stays version 1.
const libraryFileType = 'church-service-timer-library';
const libraryFileVersion = 8;

/// The library file for [items]: one JSON file another computer imports.
/// It holds the items as they are (tags, sections, dates, sermons), not
/// when they were last used or their earlier versions, and not the screen
/// look. With the whole library it also holds the service [templates].
/// The [pictures] the items show (id to base64) travel with them.
String exportLibraryFile(
  List<LyricItem> items,
  int wall, {
  List<PlanTemplate> templates = const [],
  Map<String, String> pictures = const {},
}) => const JsonEncoder.withIndent('  ').convert({
  'type': libraryFileType,
  'schemaVersion': items.any((i) => i.usesSongDetails)
      ? 8
      : items.any((i) => i.usesCrops)
      ? 6
      : items.any((i) => i.usesVideos)
      ? 5
      : items.any((i) => i.usesPictures)
      ? 4
      : templates.isNotEmpty
      ? 3
      : items.any((i) => i.usesSlides)
      ? 2
      : 1,
  'createdUtc': DateTime.fromMillisecondsSinceEpoch(
    wall,
    isUtc: true,
  ).toIso8601String(),
  'items': [for (final i in items) i.toJson()],
  if (templates.isNotEmpty)
    'templates': [
      for (final t in templates) t.copyWith(isDefault: false).toJson(),
    ],
  if (_carried(items, pictures) case final carried when carried.isNotEmpty)
    'pictures': carried,
});

/// The ones of [pictures] that [items] show.
Map<String, String> _carried(
  List<LyricItem> items,
  Map<String, String> pictures,
) {
  final names = {for (final i in items) ...i.pictureIds};
  return {
    for (final e in pictures.entries)
      if (names.contains(e.key)) e.key: e.value,
  };
}

/// The name a library file is offered under: the day, and how many items
/// when it is not the whole library.
String libraryFileName(String today, {int? count}) => count == null
    ? 'slides-library-$today.json'
    : 'slides-library-$today-$count-${count == 1 ? 'item' : 'items'}.json';

/// Whether [raw] looks like a library file (for a file picked elsewhere in
/// the app, to say where it goes).
bool isLibraryFile(String raw) {
  try {
    final j = jsonDecode(raw.replaceFirst('﻿', ''));
    return j is Map && j['type'] == libraryFileType;
  } catch (_) {
    return false;
  }
}

/// The items of a library file, and how many could not be read. Refuses a
/// file that is not one, or is from a newer version of the app.
({
  List<LyricItem> items,
  int skipped,
  List<PlanTemplate> templates,
  Map<String, Uint8List> pictures,
})
readLibraryFile(String raw) {
  Object? j;
  try {
    j = jsonDecode(raw.replaceFirst('﻿', ''));
  } catch (_) {
    throw RuleError('This file could not be read as a Slides library.');
  }
  if (j is! Map || j['type'] != libraryFileType) {
    throw RuleError(
      j is Map && j['type'] == 'church-service-timer-backup'
          ? 'This file is a full backup. Restore it from Settings › Backup & restore.'
          : 'This is not a Slides library file. Choose a file made with Export the library.',
    );
  }
  final version = j['schemaVersion'];
  if (version is! int || version > libraryFileVersion || version < 1) {
    throw RuleError(
      'This library file was made by a newer version of the app. Update the app on this computer, then import it.',
    );
  }
  final items = <LyricItem>[];
  final ids = <String>{};
  var skipped = 0;
  for (final e in j['items'] as List? ?? const []) {
    try {
      final item = LyricItem.fromJson(Map<String, dynamic>.from(e as Map));
      if (ids.add(item.id)) {
        items.add(item);
      } else {
        skipped++;
      }
    } catch (_) {
      skipped++;
    }
  }
  final templates = readPlanTemplates(j['templates']);
  if (items.isEmpty && templates.isEmpty) {
    throw RuleError(
      skipped == 0
          ? 'This library file is empty.'
          : 'Nothing in this library file could be read.',
    );
  }
  return (
    items: items,
    skipped: skipped,
    templates: templates,
    pictures: readSlidePictures(j['pictures']),
  );
}

/// [incoming] templates (from a library file) as this library takes them:
/// fixed items point to the items as they were merged ([ids]: the file's
/// id to the id here; one that did not come in and is not here becomes a
/// slot), none is the default, a name already here is left out, and no
/// more than [planTemplateLimit] in all. Returns the ones to add.
List<PlanTemplate> importedTemplates(
  LyricsLibrary library,
  List<PlanTemplate> incoming,
  Map<String, String> ids, {
  required String Function() newId,
}) {
  final names = {for (final t in library.templates) t.name.toLowerCase()};
  final taken = {for (final t in library.templates) t.id};
  final out = <PlanTemplate>[];
  for (final t in incoming) {
    if (library.templates.length + out.length >= planTemplateLimit) break;
    if (!names.add(t.name.toLowerCase())) continue;
    var id = t.id;
    while (taken.contains(id)) {
      id = newId();
    }
    taken.add(id);
    out.add(
      t.copyWith(
        id: id,
        isDefault: false,
        slots: [
          for (final s in t.slots)
            if (s.itemId == null)
              s
            else if (ids[s.itemId] ??
                    (library.byId(s.itemId) != null ? s.itemId : null)
                case final here?)
              TemplateSlot(kind: s.kind, itemId: here, segment: s.segment)
            else
              TemplateSlot(kind: s.kind, segment: s.segment),
        ],
      ),
    );
  }
  return out;
}

/// What to do with an imported item whose title (or id) is already in the
/// library: keep both, replace the one here, or leave it out.
enum LibraryClash { keepBoth, replace, skip }

/// The imported items that clash with one already in [library]: the same
/// item (by id) or another of the same kind and title.
List<({LyricItem incoming, LyricItem existing})> libraryClashes(
  LyricsLibrary library,
  List<LyricItem> incoming,
) => [
  for (final i in incoming)
    if (library.byId(i.id) ?? libraryTitleClash(library, i) case final e?)
      (incoming: i, existing: e),
];

/// [library] with [incoming] merged in, item by item: those that clash are
/// kept beside the one here (under a new id), replace it (keeping its id,
/// so Today's plan still finds it) or are left out, as [clash] says. Others
/// are added, under a new id when theirs is taken. Returns what was added
/// and what was replaced, for Undo and earlier versions.
({
  LyricsLibrary library,
  List<String> added,
  List<LyricItem> replaced,
  Map<String, String> ids,
})
mergeLibrary(
  LyricsLibrary library,
  List<LyricItem> incoming,
  LibraryClash clash, {
  required String Function() newId,
  required int wall,
}) {
  final clashes = {
    for (final c in libraryClashes(library, incoming))
      c.incoming.id: c.existing,
  };
  final taken = {for (final i in library.items) i.id};
  final save = <LyricItem>[];
  final added = <String>[];
  final replaced = <LyricItem>[];
  // The file's id of each item to its id here, for the templates that
  // name it.
  final ids = <String, String>{};
  for (final i in incoming) {
    final existing = clashes[i.id];
    if (existing != null) {
      switch (clash) {
        case LibraryClash.skip:
          ids.putIfAbsent(i.id, () => existing.id);
          continue;
        case LibraryClash.replace:
          ids.putIfAbsent(i.id, () => existing.id);
          // A second import line for the same item changes nothing more.
          if (replaced.any((r) => r.id == existing.id)) continue;
          replaced.add(existing);
          save.add(i.copyWith(id: existing.id, updated: wall));
          continue;
        case LibraryClash.keepBoth:
          break;
      }
    }
    var id = i.id;
    while (taken.contains(id)) {
      id = newId();
    }
    taken.add(id);
    added.add(id);
    ids.putIfAbsent(i.id, () => id);
    save.add(i.copyWith(id: id, updated: wall));
  }
  return (
    library: library.savedAll(save),
    added: added,
    replaced: replaced,
    ids: ids,
  );
}
