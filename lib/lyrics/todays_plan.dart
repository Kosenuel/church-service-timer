import 'dart:async';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/scripture_memory.dart';
import 'package:flutter/foundation.dart';

/// Today's plan: the songs, Bible passages and announcements of this
/// service, in order, each a tap from the screens. Kept for the session
/// with the app's controller, and saved on this device only (never in a
/// backup) so a crash or a restart in the middle of a service gets it
/// back. It is for one service: see [offersClear].
///
/// Anything that finds passages adds them with [addReady]: the Bible
/// search (`source: 'search'`), a pasted list of references, and later the
/// verse listener (`source: 'listening'`, with what it [heardAs]). Library
/// songs, announcements and saved passages are added with [addLibrary].
class TodaysPlan extends ChangeNotifier {
  static final _plans = Expando<TodaysPlan>('TodaysPlan');

  /// The plan of [app], made on first use from what was saved.
  static TodaysPlan of(AppController app) {
    final known = _plans[app];
    if (known != null) return known;
    final plan = TodaysPlan._(app);
    // What was saved is read once the app has read its saved data.
    if (app.ready) {
      plan._load();
      _plans[app] = plan;
    }
    return plan;
  }

  /// How the Bible is read to extend a passage; tests replace it.
  static Future<Bible> Function(String code) bibleLoader = BibleLibrary.load;

  final AppController app;
  TodaysPlan._(this.app);

  final _items = <PlanEntry>[];
  var _counter = 0;
  String _day = '';
  String _from = '';

  void _load() {
    final saved = app.state.todaysPlan;
    if (saved == null) return;
    _items.addAll(saved.entries);
    _counter = saved.counter;
    _day = saved.day;
    _from = saved.from;
  }

  /// What the plan holds, in order. A Library item that has been deleted
  /// is no longer there; a template's slot it filled is empty again.
  List<PlanEntry> get items => [
    for (final e in _items)
      if (!e.inLibrary || app.state.lyrics.byId(e.itemId) != null)
        e
      else if (e.slotKind.isNotEmpty)
        e.emptied(),
  ];

  /// The name of the service template the plan was started from, or ''.
  String get from => _from;

  /// The template slots not filled yet.
  List<PlanEntry> get emptySlots => [
    for (final e in items)
      if (e.isEmptySlot) e,
  ];

  bool get isEmpty => items.isEmpty;

  /// The service whose start was confirmed with slots still empty (Start
  /// anyway), so starting that same service again, after an Undo start, does
  /// not ask twice. Kept for the session only.
  String? _startedAnyway;

  /// The empty slots to warn about before starting the service [session]:
  /// none once the operator chose Start anyway for it.
  List<PlanEntry> slotsToWarnAbout(String session) =>
      session == _startedAnyway ? const [] : emptySlots;

  /// Remembers that [session] was started with its empty slots.
  void startedAnyway(String session) => _startedAnyway = session;

  /// The day (local, "2026-11-29") the plan was started or kept for.
  String get day => _day;

  PlanEntry? byNumber(int number) {
    for (final e in items) {
      if (e.number == number) return e;
    }
    return null;
  }

  /// The Library item an entry is, if it is one.
  LyricItem? libraryItem(PlanEntry e) => app.state.lyrics.byId(e.itemId);

  /// Whether the Library item [id] is in the plan.
  bool hasLibrary(String id) => items.any((e) => e.itemId == id);

  /// Whether a passage with this reference is in the plan.
  bool hasPassage(String reference, [String version = 'KJV']) => items.any(
    (e) => e.isPassage && e.reference == reference && e.version == version,
  );

  /// The title an entry is shown under: an empty slot's label.
  String titleOf(PlanEntry e) => e.inLibrary
      ? (libraryItem(e)?.title ?? '')
      : e.isEmptySlot
      ? e.slotLabel
      : e.reference;

  /// What the screens are given for an entry; nothing for an empty slot.
  LyricItem? itemOf(PlanEntry e) => e.inLibrary
      ? libraryItem(e)
      : e.isEmptySlot
      ? null
      : e.passage;

  /// Whether an offer to clear the plan stands: see [planIsFromEarlier].
  bool get offersClear => planIsFromEarlier(_data(), app.state.session);

  // ---- Saving --------------------------------------------------------------

  TodaysPlanData? _data() => _items.isEmpty
      ? null
      : TodaysPlanData(
          day: _day,
          counter: _counter,
          entries: [..._items],
          from: _from,
        );

  void _changed() {
    notifyListeners();
    unawaited(app.lyrics.keepPlan(_data()));
  }

  /// A copy of the plan as it is, for Undo.
  TodaysPlanData? snapshot() => _data();

  /// Puts the plan back as [before] had it (Undo of Clear the plan).
  void restore(TodaysPlanData? before) {
    _items
      ..clear()
      ..addAll(before?.entries ?? const []);
    if (before != null) {
      _counter = _counter > before.counter ? _counter : before.counter;
      _day = before.day;
    }
    _from = before?.from ?? '';
    _changed();
  }

  void _start() {
    if (_items.isEmpty) _day = planDay(app.now.wall);
  }

  // ---- Adding --------------------------------------------------------------

  /// Where a full plan lets go of an entry to make room: the first one
  /// already shown, else the first.
  int get _letGoAt {
    final shown = _items.indexWhere((e) => e.shown);
    return shown < 0 ? 0 : shown;
  }

  /// What the next addition would let go of: nothing until the plan holds
  /// [planLimit] things.
  PlanEntry? get letGo => _items.length >= planLimit ? _items[_letGoAt] : null;

  /// Puts the entry's place in the plan at the end, dropping [letGo] when
  /// the plan is full.
  PlanEntry _append(PlanEntry Function(int number) make) {
    _start();
    if (_items.length >= planLimit) _items.removeAt(_letGoAt);
    final entry = make(++_counter);
    _items.add(entry);
    _changed();
    return entry;
  }

  /// Puts [reading] on the end of the plan; a passage already there stays
  /// where it is. Returns the plan's entry.
  PlanEntry addReady(
    BibleReading reading, {
    String source = 'search',
    String? heardAs,
  }) {
    for (final e in items) {
      if (e.isPassage &&
          e.reference == reading.reference &&
          e.version == reading.version) {
        return e;
      }
    }
    final r = parseBibleReference(reading.reference);
    return _append(
      (n) => PlanEntry(
        number: n,
        book: r.book,
        reference: reading.reference,
        version: reading.version,
        verses: reading.verses,
        source: source,
        heardAs: heardAs,
      ),
    );
  }

  /// Puts the Library item on the end of the plan, once; returns its entry,
  /// or null when it was there already.
  PlanEntry? addLibrary(LyricItem item) {
    if (hasLibrary(item.id)) return null;
    return _append((n) => PlanEntry(number: n, itemId: item.id));
  }

  /// Adds [item] like [addLibrary], and says what it cost: `letGo` is what a
  /// full plan let go of, and `undo` takes the addition back and puts that
  /// entry back where it was. Null when the item was there already.
  ({PlanEntry entry, PlanEntry? letGo, VoidCallback undo})? addLibraryWithUndo(
    LyricItem item,
  ) {
    if (hasLibrary(item.id)) return null;
    final gone = letGo, at = _letGoAt;
    final entry = addLibrary(item)!;
    return (
      entry: entry,
      letGo: gone,
      undo: () {
        remove(entry.number);
        if (gone != null) putBack(gone, at);
      },
    );
  }

  /// Adds each of [readings] in order, those already there left alone.
  /// Returns how many were added.
  int addReadings(List<BibleReading> readings) {
    var added = 0;
    for (final r in readings) {
      final had = hasPassage(r.reference, r.version);
      addReady(r);
      if (!had) added++;
    }
    if (readings.isNotEmpty) {
      ScriptureMemory.of(app).readied(readings.last);
    }
    return added;
  }

  // ---- Changing ------------------------------------------------------------

  /// Takes an entry out; returns where it was, for Undo, or null.
  int? remove(int number) {
    final at = _items.indexWhere((e) => e.number == number);
    if (at < 0) return null;
    _items.removeAt(at);
    _changed();
    return at;
  }

  /// Puts a removed entry back where it was (Undo).
  void putBack(PlanEntry entry, int at) {
    if (_items.any((e) => e.number == entry.number)) return;
    _start();
    _items.insert(at.clamp(0, _items.length), entry);
    _changed();
  }

  /// Moves an entry up ([by] -1) or down (+1) by one place in what is
  /// shown.
  void move(int number, int by) {
    final shown = items;
    final from = shown.indexWhere((e) => e.number == number);
    if (from < 0) return;
    final to = from + by;
    if (to < 0 || to >= shown.length) return;
    reorder(from, to);
  }

  /// Moves the entry at place [from] to place [to] of the list as it will
  /// be, as a reorderable list's `onReorderItem` says it.
  void reorder(int from, int to) {
    final shown = items;
    if (from < 0 || from >= shown.length) return;
    final target = to.clamp(0, shown.length - 1);
    if (target == from) return;
    // Entries of deleted Library items keep their place among the rest. By
    // number, as a slot emptied by a delete is shown as a copy.
    final numbers = [for (final e in shown) e.number];
    final moving = numbers.removeAt(from);
    numbers.insert(target, moving);
    final byNumber = {for (final e in _items) e.number: e};
    final hidden = [
      for (final e in _items)
        if (!numbers.contains(e.number)) e,
    ];
    _items
      ..clear()
      ..addAll([for (final n in numbers) byNumber[n]!])
      ..addAll(hidden);
    _changed();
  }

  /// Empties the plan; returns it as it was, for Undo.
  TodaysPlanData? clear() {
    final before = _data();
    _items.clear();
    _from = '';
    _changed();
    return before;
  }

  // ---- Templates, slots, notes ------------------------------------------------

  /// Replaces the plan with one started from [template] (see
  /// [planFromTemplate]); returns the plan as it was, for Undo. Never done
  /// by itself: the default template is only offered.
  TodaysPlanData? startFrom(PlanTemplate template) {
    final before = _data();
    _items
      ..clear()
      ..addAll(
        planFromTemplate(template, app.state.lyrics, first: _counter + 1),
      );
    _counter += _items.length;
    _day = planDay(app.now.wall);
    _from = template.name;
    _changed();
    return before;
  }

  void _replace(int number, PlanEntry Function(PlanEntry e) change) {
    final at = _items.indexWhere((e) => e.number == number);
    if (at < 0) return;
    // A slot whose item was deleted is changed as the empty slot it is now.
    final now = items.where((e) => e.number == number).firstOrNull;
    _items[at] = change(now ?? _items[at]);
    _changed();
  }

  /// Puts the Library item [id] in the slot [number] (or in place of what
  /// a slot holds). False when the item is in the plan already.
  bool fill(int number, String id) {
    if (items.any((e) => e.itemId == id && e.number != number)) return false;
    _replace(number, (e) => e.filled(id));
    return true;
  }

  /// Puts a row back as [before] had it (Undo of filling a slot, a note).
  void restoreRow(PlanEntry before) {
    final at = _items.indexWhere((e) => e.number == before.number);
    if (at < 0) return;
    _items[at] = before;
    _changed();
  }

  /// Empties the slot [number] again, keeping its label.
  void emptySlot(int number) =>
      _replace(number, (e) => e.slotKind.isEmpty ? e : e.emptied());

  /// Sets the stage notes of [number]: for the whole item and for single
  /// slides by their place (from 0).
  void setNotes(int number, String note, Map<int, String> slides) => _replace(
    number,
    (e) => e.copyWith(
      note: _clip(note, planNoteLimit),
      slideNotes: {
        for (final s in slides.entries)
          if (s.value.trim().isNotEmpty) s.key: _clip(s.value, planNoteLimit),
      },
    ),
  );

  /// Sets who leads [number], for paper and the shared text.
  void setLead(int number, String lead) =>
      _replace(number, (e) => e.copyWith(lead: _clip(lead, planLeadLimit)));

  /// Puts [number] under the program segment [segment] ('' for none).
  void setSegment(int number, String segment) => _replace(
    number,
    (e) => e.copyWith(segment: _clip(segment, planSegmentLimit)),
  );

  static String _clip(String text, int limit) {
    final t = text.replaceAll(RegExp(r'\s*\n\s*'), ' ').trim();
    return t.length > limit ? t.substring(0, limit).trim() : t;
  }

  /// The entry on the screens now, if what is showing came from the plan.
  PlanEntry? get onScreens {
    for (final e in items) {
      if (isOnScreens(e)) return e;
    }
    return null;
  }

  /// "Keep it": the plan stays and is now this service's.
  void keepForToday() {
    _day = planDay(app.now.wall);
    _changed();
  }

  /// [screenId] (an item's id, or a passage's from [PlanEntry.passage]) has
  /// been put on the screens: its entry is done.
  void markShown(String screenId) {
    final at = _items.indexWhere((e) => e.screenId == screenId);
    if (at < 0 || _items[at].shown) return;
    _items[at] = _items[at].copyWith(shown: true);
    _changed();
  }

  // ---- Sending -------------------------------------------------------------

  /// Whether [entry] is on the screens now: its own copy, or the same
  /// passage put up from the search box without being in the plan.
  bool isOnScreens(PlanEntry entry) =>
      _showing(entry, app.lyrics.item) && app.lyrics.slide != null;

  static bool _showing(PlanEntry entry, LyricItem? on) {
    if (on == null || entry.isEmptySlot) return false;
    if (on.id == entry.screenId) return true;
    return entry.isPassage &&
        isShownPassage(on) &&
        on.title == entry.reference &&
        on.version == entry.version;
  }

  /// The entry Next in plan would send: the first one after what is on the
  /// screens that has not been shown yet, else the first not shown yet
  /// anywhere in the plan. Null when everything has been shown, so a row is
  /// never both done and next. Empty slots are skipped: there is nothing to
  /// show.
  PlanEntry? nextUp() {
    final shown = [
      for (final e in items)
        if (!e.isEmptySlot) e,
    ];
    final at = shown.indexWhere(isOnScreens);
    if (at >= 0) {
      for (var i = at + 1; i < shown.length; i++) {
        if (!shown[i].shown) return shown[i];
      }
    }
    for (final e in shown) {
      if (!e.shown) return e;
    }
    return null;
  }

  /// Puts the entry's first slide on the screens, through the same show
  /// method a Library slide uses.
  void send(int number) {
    final e = byNumber(number);
    if (e == null || e.isEmptySlot) return;
    final l = app.lyrics;
    if (e.inLibrary) {
      l.selectedId = e.itemId;
      l.show(e.itemId!, 0);
    } else {
      l.selectedId = null;
      l.showTransient(e.passage, 0);
      ScriptureMemory.of(
        app,
      ).sent(BibleReading(e.reference, e.version, e.verses));
    }
  }

  /// Sends [nextUp]; returns the entry, or null when there was none.
  PlanEntry? sendNext() {
    final e = nextUp();
    if (e != null) send(e.number);
    return e;
  }

  /// Adds the verse after the last one (the next chapter's first at a
  /// chapter's end), or with [wholeChapter] fills the chapter (or every
  /// chapter) the passage touches. Returns what to tell the operator
  /// when it cannot, else null. A passage showing on the screens keeps
  /// its slide and gains the words.
  Future<String?> extend(int number, {bool wholeChapter = false}) async {
    final p = byNumber(number);
    if (p == null || !p.isPassage) return null;
    final Bible bible;
    try {
      bible = await bibleLoader(p.version);
    } on RuleError catch (e) {
      return e.message;
    }
    final b = bible.books.indexOf(p.book);
    if (b < 0) return 'The ${p.version} does not have ${p.book}.';
    final chapters = bible.text[b];
    final first = p.verses.first, last = p.verses.last;
    var endChapter = last.chapter, endVerse = last.verse;
    var startChapter = first.chapter, startVerse = first.verse;
    String? whole;
    if (wholeChapter) {
      startVerse = 1;
      endVerse = chapters[endChapter - 1].length;
      if (startVerse == first.verse &&
          endVerse == last.verse &&
          p.verses.length ==
              _count(
                chapters,
                startChapter,
                startVerse,
                endChapter,
                endVerse,
              )) {
        return 'That is already the whole chapter.';
      }
      whole = startChapter == endChapter
          ? '${singularBook(p.book)} $startChapter'
          : '${singularBook(p.book)} $startChapter-$endChapter';
    } else if (endVerse < chapters[endChapter - 1].length) {
      endVerse++;
    } else if (endChapter < chapters.length) {
      endChapter++;
      endVerse = 1;
    } else {
      return 'That is the end of ${singularBook(p.book)}.';
    }
    final BibleReading reading;
    try {
      reading = bible.read(
        whole ??
            referenceText(
              BibleReference(
                p.book,
                startChapter,
                verse: startVerse,
                endChapter: endChapter == startChapter ? null : endChapter,
                endVerse: endVerse == startVerse && endChapter == startChapter
                    ? null
                    : endVerse,
              ),
            ),
      );
    } on RuleError catch (e) {
      return e.message;
    }
    final current = byNumber(number);
    if (current == null) return null;
    final next = current.copyWith(
      reference: reading.reference,
      verses: reading.verses,
      saved: false,
      extended: true,
    );
    final showing = _showing(current, app.lyrics.item);
    final keeping = app.lyrics.anchor;
    final at = _items.indexWhere((e) => e.number == number);
    if (at >= 0) _items[at] = next;
    _changed();
    if (showing) app.lyrics.showTransient(next.passage, 0, keeping);
    return null;
  }

  static int _count(
    List<List<String>> chapters,
    int c1,
    int v1,
    int c2,
    int v2,
  ) {
    var n = 0;
    for (var c = c1; c <= c2; c++) {
      final from = c == c1 ? v1 : 1;
      final to = c == c2 ? v2 : chapters[c - 1].length;
      n += to - from + 1;
    }
    return n;
  }

  /// Saves the passage to the Library as Bible verses, once: a reading
  /// already there is not saved again. Returns what to tell the operator.
  Future<String> saveToLibrary(int number) async {
    final p = byNumber(number);
    if (p == null || !p.isPassage)
      return 'That passage is no longer in the plan.';
    final already = app.state.lyrics.items.any(
      (i) =>
          i.kind == 'scripture' &&
          i.title == p.reference &&
          i.version == p.version,
    );
    void markSaved() {
      final at = _items.indexWhere((e) => e.number == number);
      if (at >= 0) _items[at] = _items[at].copyWith(saved: true);
      _changed();
    }

    if (already) {
      markSaved();
      return '${p.reference} is already in the Library.';
    }
    final saved = await app.lyrics.save(
      LyricItem(
        id: newLyricId(),
        kind: 'scripture',
        title: p.reference,
        version: p.version,
        verses: p.verses,
      ),
    );
    if (!saved) return app.error ?? 'It could not be saved.';
    if (byNumber(number) != null) markSaved();
    return 'Saved ${p.reference} to the Library.';
  }
}
