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

  void _load() {
    final saved = app.state.todaysPlan;
    if (saved == null) return;
    _items.addAll(saved.entries);
    _counter = saved.counter;
    _day = saved.day;
  }

  /// What the plan holds, in order. A Library item that has been deleted
  /// is no longer there.
  List<PlanEntry> get items => [
    for (final e in _items)
      if (!e.inLibrary || app.state.lyrics.byId(e.itemId) != null) e,
  ];

  bool get isEmpty => items.isEmpty;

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
    (e) => !e.inLibrary && e.reference == reference && e.version == version,
  );

  /// The title an entry is shown under.
  String titleOf(PlanEntry e) =>
      e.inLibrary ? (libraryItem(e)?.title ?? '') : e.reference;

  /// What the screens are given for an entry.
  LyricItem? itemOf(PlanEntry e) => e.inLibrary ? libraryItem(e) : e.passage;

  /// Whether an offer to clear the plan stands: see [planIsFromEarlier].
  bool get offersClear => planIsFromEarlier(_data(), app.state.session);

  // ---- Saving --------------------------------------------------------------

  TodaysPlanData? _data() => _items.isEmpty
      ? null
      : TodaysPlanData(day: _day, counter: _counter, entries: [..._items]);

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
    _changed();
  }

  void _start() {
    if (_items.isEmpty) _day = planDay(app.now.wall);
  }

  // ---- Adding --------------------------------------------------------------

  /// Puts the entry's place in the plan at the end, dropping the first one
  /// already shown (else the first) when the plan is full.
  PlanEntry _append(PlanEntry Function(int number) make) {
    _start();
    if (_items.length >= planLimit) {
      final shown = _items.indexWhere((e) => e.shown);
      _items.removeAt(shown < 0 ? 0 : shown);
    }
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
      if (!e.inLibrary &&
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
    // Entries of deleted Library items keep their place among the rest.
    final moving = shown[from];
    final ordered = [...shown]..removeAt(from);
    ordered.insert(target, moving);
    final hidden = [
      for (final e in _items)
        if (!shown.contains(e)) e,
    ];
    _items
      ..clear()
      ..addAll(ordered)
      ..addAll(hidden);
    _changed();
  }

  /// Empties the plan; returns it as it was, for Undo.
  TodaysPlanData? clear() {
    final before = _data();
    _items.clear();
    _changed();
    return before;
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
    if (on == null) return false;
    if (on.id == entry.screenId) return true;
    return !entry.inLibrary &&
        isShownPassage(on) &&
        on.title == entry.reference &&
        on.version == entry.version;
  }

  /// The entry Next in plan would send: the first one after what is on the
  /// screens that has not been shown yet, else the first not shown yet
  /// anywhere in the plan. Null when everything has been shown, so a row is
  /// never both done and next.
  PlanEntry? nextUp() {
    final shown = items;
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
    if (e == null) return;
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
    if (p == null || p.inLibrary) return null;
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
    if (p == null || p.inLibrary)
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
