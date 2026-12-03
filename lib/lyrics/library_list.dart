import 'dart:async';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/app/lyrics_controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/slide_videos.dart';
import 'package:church_service_timer/lyrics/plan_panel.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/ui_tools.dart';
import 'package:church_service_timer/shared/row_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// The Library list of the Slides page and the ways to manage it: sort,
// tags, archived and expired items, ticking several rows and changing them
// together, each with Undo, and moving the library to another computer.
// See docs/LYRICS-DESIGN.md, "Managing the Library".

/// How the Library list is being browsed: the tags chosen, whether archived
/// and expired items show, the rows ticked, and the row the keyboard is on.
/// One per app controller, so the wide column and the phone's sheet agree;
/// kept in memory only, except the sort, which this device remembers.
class LibraryBrowse extends ChangeNotifier {
  static final _browse = Expando<LibraryBrowse>('LibraryBrowse');
  static LibraryBrowse of(AppController app) =>
      _browse[app] ??= LibraryBrowse._(app);

  final AppController app;
  LibraryBrowse._(this.app);

  /// Tags the list is narrowed to; an item must have all of them.
  final Set<String> tags = {};

  /// Whether archived items and announcements outside their dates show.
  bool showHidden = false;

  /// Whether rows have tick boxes, and which are ticked.
  bool selecting = false;
  final Set<String> ticked = {};

  /// The last row ticked or unticked, where Shift+click starts its range.
  String? _anchor;

  /// The row the arrow keys are on, and whether its ring shows (it does
  /// once the keys are used, not after a click).
  String? cursor;
  bool cursorShown = false;

  /// The sort this device chose; see [librarySorts].
  late String _sort = app.state.slidesSort;
  String get sort => _sort;

  /// Today, for the dates of announcements.
  String get today => planDay(app.now.wall);

  LyricsLibrary? _forLibrary;
  LibraryQuery? _forQuery;
  List<LyricItem> _view = const [];

  /// What the list shows for [kind] and [text], worked out again only when
  /// the library or what is asked changes (the page is built every second
  /// while a service runs).
  List<LyricItem> view(String kind, String text) {
    final q = LibraryQuery(
      kind: kind,
      text: text,
      tags: {...tags},
      sort: _sort,
      showHidden: showHidden,
      today: today,
    );
    final library = app.state.lyrics;
    if (!identical(library, _forLibrary) || q != _forQuery) {
      _forLibrary = library;
      _forQuery = q;
      _view = libraryView(library, q);
    }
    return _view;
  }

  void _changed() => notifyListeners();

  Future<void> setSort(String value) async {
    if (value == _sort || !librarySorts.containsKey(value)) return;
    _sort = value;
    _changed();
    for (var i = 0; i < 50 && app.busy; i++) {
      await (app.pendingWrite ??
          Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await app.commit((draft, _) => draft.slidesSort = value);
  }

  void toggleTag(String tag) {
    final had = tags.any((t) => t.toLowerCase() == tag.toLowerCase());
    if (had) {
      tags.removeWhere((t) => t.toLowerCase() == tag.toLowerCase());
    } else {
      tags.add(tag);
    }
    _changed();
  }

  void setShowHidden(bool value) {
    showHidden = value;
    _changed();
  }

  void startSelecting() {
    selecting = true;
    _changed();
  }

  /// Leaves select mode, unticking everything.
  void stopSelecting() {
    selecting = false;
    ticked.clear();
    _anchor = null;
    _changed();
  }

  /// Ticks or unticks [id]; with [range] every row from the last one
  /// ticked to it in [shown] is ticked (Shift+click).
  void tick(String id, List<LyricItem> shown, {bool range = false}) {
    selecting = true;
    final from = shown.indexWhere((i) => i.id == _anchor);
    final to = shown.indexWhere((i) => i.id == id);
    if (range && from >= 0 && to >= 0) {
      final a = from < to ? from : to, b = from < to ? to : from;
      for (var n = a; n <= b; n++) {
        ticked.add(shown[n].id);
      }
    } else if (!ticked.remove(id)) {
      ticked.add(id);
    }
    _anchor = id;
    _changed();
  }

  /// Ticks every row shown (Ctrl+A).
  void tickAll(List<LyricItem> shown) {
    selecting = true;
    ticked.addAll(shown.map((i) => i.id));
    _changed();
  }

  /// The ticked items still in the library, in the order [shown] has them
  /// (ticked rows hidden by a filter since come last).
  List<LyricItem> tickedIn(List<LyricItem> shown) {
    final library = app.state.lyrics;
    final seen = <String>{};
    return [
      for (final i in shown)
        if (ticked.contains(i.id) && seen.add(i.id)) i,
      for (final id in ticked)
        if (!seen.contains(id) && library.byId(id) != null) library.byId(id)!,
    ];
  }

  /// Moves the keyboard's row by [by] in [shown] (to the first or last with
  /// [end]); returns the row it is on.
  String? moveCursor(List<LyricItem> shown, int by, {bool end = false}) {
    if (shown.isEmpty) return null;
    final at = shown.indexWhere((i) => i.id == cursor);
    final int to;
    if (end) {
      to = by < 0 ? 0 : shown.length - 1;
    } else if (at < 0) {
      to = by < 0 ? shown.length - 1 : 0;
    } else {
      to = (at + by).clamp(0, shown.length - 1);
    }
    cursor = shown[to].id;
    cursorShown = true;
    _changed();
    return cursor;
  }

  void placeCursor(String id, {bool shown = false}) {
    cursor = id;
    cursorShown = shown;
    _changed();
  }
}

// ---- A row ------------------------------------------------------------------

IconData libraryKindIcon(String kind) => planKindIcon(kind);

/// One row of the Library: the kind's icon, the title, a line saying what
/// it is and when it was last used, and its tags; with the plus button for
/// Today's plan and a menu. In select mode a tick box leads the row.
class LibraryRow extends StatelessWidget {
  final AppController controller;
  final LyricItem item;
  final bool chosen, enabled, ticking, ticked, ring;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final ValueChanged<String> onMenu;
  const LibraryRow({
    super.key,
    required this.controller,
    required this.item,
    required this.chosen,
    required this.enabled,
    required this.ticking,
    required this.ticked,
    required this.ring,
    required this.onTap,
    required this.onMenu,
    this.onLongPress,
  });

  /// The three-dot menu's entries; a right-click opens the same ones.
  List<PopupMenuEntry<String>> menuEntries(BuildContext _) => [
    const PopupMenuItem(value: 'edit', child: Text('Edit')),
    const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
    PopupMenuItem(
      value: item.archived ? 'unarchive' : 'archive',
      child: Text(item.archived ? 'Unarchive' : 'Archive'),
    ),
    const PopupMenuItem(value: 'delete', child: Text('Delete…')),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final c = controller;
    final today = planDay(c.now.wall);
    final live = c.lyrics.item?.id == item.id && c.lyrics.slide != null;
    final used = c.state.lyrics.lastUsed[item.id];
    final window = item.kind == 'announcement'
        ? libraryWindowLine(item, today)
        : '';
    final state = item.windowOn(today);
    final line = [
      if (live) 'On the screens',
      // An announcement with dates says them rather than "Announcement".
      if (window.isEmpty || state != null || item.detail.isNotEmpty)
        item.summaryFor(c.lyrics.look.cutMode),
      if (window.isNotEmpty && state == null) window,
      if (used != null) 'used ${libraryDayShort(used, today)}',
    ].join(' · ');
    final marks = [
      if (item.archived) 'Archived',
      // A video restored from another device's backup: its first frame
      // only, until its file is chosen again.
      if (item.video != null && !SlideVideoFiles.has(item.video!.id))
        'File not here',
      if (state == 'expired') libraryWindowLine(item, today),
      if (state == 'later') libraryWindowLine(item, today),
    ];
    final faded = item.hiddenOn(today);
    Widget tag(String text, {bool strong = false}) => Container(
      margin: const EdgeInsets.only(right: 4, top: 3),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: strong ? colors.warning : colors.border),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10.5,
          height: 1.4,
          color: strong ? colors.warning : colors.muted,
        ),
      ),
    );
    final body = Row(
      children: [
        if (ticking)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Checkbox(
              key: ValueKey('lyrics-item-tick-${item.id}'),
              value: ticked,
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              semanticLabel: 'Select ${item.title}',
              onChanged: enabled ? (_) => onTap() : null,
            ),
          )
        else ...[
          Icon(
            item.video != null
                ? Icons.smart_display_outlined
                : libraryKindIcon(item.kind),
            size: 18,
            color: colors.muted,
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Opacity(
            opacity: faded ? .6 : 1,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                Text(
                  line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: live ? colors.accent : colors.muted,
                  ),
                ),
                if (item.tags.isNotEmpty || marks.isNotEmpty)
                  Wrap(
                    children: [
                      for (final m in marks) tag(m, strong: true),
                      for (final t in item.tags) tag(t),
                    ],
                  ),
              ],
            ),
          ),
        ),
        if (!ticking) ...[
          LibraryPlanButton(controller: c, item: item, enabled: enabled),
          PopupMenuButton<String>(
            key: ValueKey('lyrics-item-menu-${item.id}'),
            tooltip: 'Edit, archive or delete',
            enabled: enabled,
            onSelected: onMenu,
            itemBuilder: menuEntries,
          ),
        ] else
          const SizedBox(width: 8),
      ],
    );
    return RightClickMenu<String>(
      enabled: enabled && !ticking,
      itemBuilder: menuEntries,
      onSelected: onMenu,
      semanticLabel: 'Edit, archive or delete',
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Material(
          // A tint over whatever the panel is made of, so it reads on a
          // finish as on the plain card.
          color: chosen || ticked
              ? colors.accent.withValues(alpha: .14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            key: ValueKey('lyrics-item-${item.id}'),
            // The list is one stop for Tab; the arrow keys move in it.
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            onLongPress: onLongPress,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: ring
                    ? Border.all(color: colors.accent, width: 2)
                    : Border(
                        left: BorderSide(
                          color: chosen ? colors.accent : Colors.transparent,
                          width: 3,
                        ),
                      ),
              ),
              padding: EdgeInsets.fromLTRB(ticking ? 2 : 10, 8, 0, 8),
              child: body,
            ),
          ),
        ),
      ),
    );
  }
}

/// The button on a Library row that puts it on the end of today's plan; a
/// sermon goes there whole, as a song does.
class LibraryPlanButton extends StatelessWidget {
  final AppController controller;
  final LyricItem item;
  final bool enabled;
  const LibraryPlanButton({
    super.key,
    required this.controller,
    required this.item,
    required this.enabled,
  });

  @override
  Widget build(BuildContext context) {
    final plan = TodaysPlan.of(controller);
    final inPlan = plan.hasLibrary(item.id);
    return IconButton(
      key: ValueKey('lyrics-item-plan-${item.id}'),
      tooltip: inPlan ? 'In today’s plan' : 'Add to today’s plan',
      visualDensity: VisualDensity.compact,
      icon: Icon(inPlan ? Icons.playlist_add_check : Icons.playlist_add),
      color: inPlan ? appColors(context).accent : null,
      onPressed: enabled && !inPlan
          ? () {
              final added = addToPlan(controller, [item]);
              if (added.isEmpty) return;
              planSay(
                context,
                'Added “${item.title}” to today’s plan.',
                undo: () {
                  for (final n in added) {
                    plan.remove(n);
                  }
                },
              );
            }
          : null,
    );
  }
}

String _count(int n, String one) => n == 1 ? '1 $one' : '$n ${one}s';

/// Puts [items] on the end of today's plan in order, each once. Returns
/// the plan numbers added, for Undo.
List<int> addToPlan(AppController app, List<LyricItem> items) {
  final plan = TodaysPlan.of(app);
  return [
    for (final i in items)
      if (plan.addLibrary(i) case final e?) e.number,
  ];
}

// ---- The tools over the list -------------------------------------------------

/// Sort, Select, and the menu with Export and Import, in one quiet row; the
/// tag chips; and the switch for archived and expired items, which shows
/// only when there are some.
class LibraryTools extends StatelessWidget {
  final AppController controller;
  final bool enabled;

  /// Export the library, or the ticked rows; import a library file.
  final VoidCallback onExport, onImport;
  const LibraryTools({
    super.key,
    required this.controller,
    required this.enabled,
    required this.onExport,
    required this.onImport,
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final browse = LibraryBrowse.of(controller);
    final library = controller.state.lyrics;
    final tags = libraryTags(library);
    final hidden = libraryHiddenCount(library, browse.today);
    final small = TextStyle(fontSize: 13, color: colors.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            PopupMenuButton<String>(
              key: const ValueKey('lyrics-sort'),
              tooltip: 'Sort the list',
              onSelected: (v) => unawaited(browse.setSort(v)),
              itemBuilder: (_) => [
                for (final e in librarySorts.entries)
                  CheckedPopupMenuItem(
                    key: ValueKey('lyrics-sort-${e.key}'),
                    value: e.key,
                    checked: e.key == browse.sort,
                    child: Text(e.value),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.sort, size: 18, color: colors.muted),
                    const SizedBox(width: 6),
                    Text(
                      'Sort: ${librarySorts[browse.sort]}',
                      key: const ValueKey('lyrics-sort-label'),
                      style: small,
                    ),
                  ],
                ),
              ),
            ),
            const Spacer(),
            // Undo, where the change was made: on a phone the message at
            // the foot of the page is under the Library sheet.
            if (controller.lyrics.canUndo)
              IconButton(
                key: const ValueKey('lyrics-library-undo'),
                tooltip: 'Undo: ${controller.lyrics.undoWhat}',
                visualDensity: VisualDensity.compact,
                onPressed: enabled
                    ? () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final what = await controller.lyrics.undo();
                        if (what != null) {
                          messenger
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(content: Text('Undone: $what')),
                            );
                        }
                      }
                    : null,
                icon: const Icon(Icons.undo, size: 20),
              ),
            TextButton(
              key: const ValueKey('lyrics-select'),
              onPressed: library.items.isEmpty && !browse.selecting
                  ? null
                  : browse.selecting
                  ? browse.stopSelecting
                  : browse.startSelecting,
              child: Text(browse.selecting ? 'Done' : 'Select'),
            ),
            PopupMenuButton<String>(
              key: const ValueKey('lyrics-library-menu'),
              tooltip: 'Export or import the library',
              enabled: enabled,
              icon: const Icon(Icons.more_vert, size: 20),
              onSelected: (v) => v == 'export' ? onExport() : onImport(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  key: const ValueKey('lyrics-library-export'),
                  value: 'export',
                  enabled: library.items.isNotEmpty,
                  child: const Text('Export the library…'),
                ),
                const PopupMenuItem(
                  key: ValueKey('lyrics-library-import'),
                  value: 'import',
                  child: Text('Import a library file…'),
                ),
              ],
            ),
          ],
        ),
        // One quiet row: whether archived and expired items show (only
        // when there are some), then the tags, each a tap to narrow the
        // list. It scrolls sideways when they do not fit.
        if (tags.isNotEmpty || hidden > 0 || browse.showHidden)
          SizedBox(
            height: 30,
            child: ListView(
              key: const ValueKey('lyrics-tags'),
              scrollDirection: Axis.horizontal,
              children: [
                if (hidden > 0 || browse.showHidden)
                  LibraryPill(
                    key: const ValueKey('lyrics-show-hidden'),
                    label: 'Archived and expired · $hidden',
                    icon: browse.showHidden
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    selected: browse.showHidden,
                    tooltip: browse.showHidden
                        ? 'Hide archived items and announcements outside their dates'
                        : 'Show archived items and announcements outside their dates',
                    onTap: () => browse.setShowHidden(!browse.showHidden),
                  ),
                for (final t in tags)
                  LibraryPill(
                    key: ValueKey('lyrics-tag-$t'),
                    label: t,
                    selected: browse.tags.any(
                      (x) => x.toLowerCase() == t.toLowerCase(),
                    ),
                    tooltip: 'Show only items tagged $t',
                    onTap: () => browse.toggleTag(t),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A small round button that is on or off: a tag to narrow the list by,
/// or whether archived and expired items show.
class LibraryPill extends StatelessWidget {
  final String label, tooltip;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;
  const LibraryPill({
    super.key,
    required this.label,
    required this.tooltip,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final ink = selected ? colors.text : colors.muted;
    return Padding(
      padding: const EdgeInsets.only(right: 6, top: 2, bottom: 2),
      child: Semantics(
        button: true,
        toggled: selected,
        child: Tooltip(
          message: tooltip,
          child: Material(
            color: selected
                ? colors.accent.withValues(alpha: .22)
                : Colors.transparent,
            shape: StadiumBorder(
              side: BorderSide(color: selected ? colors.accent : colors.border),
            ),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 15, color: ink),
                      const SizedBox(width: 5),
                    ],
                    Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(fontSize: 12, color: ink),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What can be done to the ticked rows, each with Undo: Duplicate,
/// Archive (or Unarchive), Delete, Add tag, Add to plan, Save as a sermon
/// (for Bible verses and sermons) and Export.
class LibraryBulkBar extends StatelessWidget {
  final int count;
  final bool enabled, allArchived, canSet;
  final void Function(String action) onAction;
  const LibraryBulkBar({
    super.key,
    required this.count,
    required this.enabled,
    required this.allArchived,
    required this.canSet,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final on = enabled && count > 0;
    Widget button(String action, String label, {bool danger = false}) =>
        TextButton(
          key: ValueKey('lyrics-bulk-$action'),
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            foregroundColor: danger ? colors.error : null,
          ),
          onPressed: on ? () => onAction(action) : null,
          child: Text(label),
        );
    return Container(
      key: const ValueKey('lyrics-bulk'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
      decoration: BoxDecoration(
        color: colors.accent.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            count == 0
                ? 'Tick rows to change them together'
                : '$count selected',
            key: const ValueKey('lyrics-bulk-count'),
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: colors.text,
            ),
          ),
          Wrap(
            children: [
              button('plan', 'Add to plan'),
              button('tag', 'Add tag'),
              button('duplicate', 'Duplicate'),
              button(
                allArchived ? 'unarchive' : 'archive',
                allArchived ? 'Unarchive' : 'Archive',
              ),
              if (canSet) button('sermon', 'Save as a sermon…'),
              button('export', 'Export'),
              button('delete', 'Delete', danger: true),
            ],
          ),
        ],
      ),
    );
  }
}

// ---- Changing several at once ---------------------------------------------------

/// The changes the bulk bar, the row menus and the keys make, each saved
/// in one go and said with Undo. [context] is where the question and the
/// message show.
class LibraryActions {
  final BuildContext context;
  final AppController app;
  LibraryActions(this.context, this.app);

  LyricsController get l => app.lyrics;

  void _say(String message, [LibraryUndo? undo]) {
    if (!context.mounted) return;
    planSay(
      context,
      message,
      undo: undo == null ? null : () => unawaited(l.undo(undo)),
    );
  }

  void _failed() {
    if (!context.mounted) return;
    planSay(context, app.error ?? 'That could not be saved. Try again.');
  }

  Future<bool> duplicate(List<LyricItem> items) async {
    if (items.isEmpty) return false;
    final ids = <String>{};
    final made = <LyricItem>[];
    var library = app.state.lyrics;
    for (final i in items) {
      final copy = i.copyWith(
        id: newLyricId(),
        title: libraryCopyTitle(library, i.title),
        archived: false,
        updated: app.now.wall,
      );
      ids.add(copy.id);
      made.add(copy);
      library = library.savedAll([copy]);
    }
    final what = items.length == 1
        ? 'Duplicated “${items.single.title}”.'
        : 'Duplicated ${_count(items.length, 'item')}.';
    final undo = LibraryUndo(what, (now) => now.withoutAll(ids));
    final ok = await l.changeLibrary((now) => now.savedAll(made), undo: undo);
    ok ? _say(what, undo) : _failed();
    return ok;
  }

  Future<bool> archive(List<LyricItem> items, bool archived) async {
    final change = [
      for (final i in items)
        if (i.archived != archived) i,
    ];
    if (change.isEmpty) return false;
    final what = archived
        ? '${change.length == 1 ? 'Archived “${change.single.title}”' : 'Archived ${_count(change.length, 'item')}'}. Archived items stay safe and out of the way.'
        : change.length == 1
        ? 'Unarchived “${change.single.title}”.'
        : 'Unarchived ${_count(change.length, 'item')}.';
    final undo = LibraryUndo(
      what,
      (now) => now.savedAll([
        for (final i in change)
          if (now.byId(i.id) case final n?) n.copyWith(archived: i.archived),
      ]),
    );
    final ok = await l.changeLibrary(
      (now) => now.savedAll([
        for (final i in change)
          if (now.byId(i.id) case final n?) n.copyWith(archived: archived),
      ]),
      undo: undo,
    );
    ok ? _say(what, undo) : _failed();
    return ok;
  }

  /// Asks, then deletes; Undo puts them back with when each was last used.
  Future<bool> delete(List<LyricItem> items) async {
    if (items.isEmpty) return false;
    final one = items.length == 1;
    final ok =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              one
                  ? 'Delete “${items.single.title}”?'
                  : 'Delete ${_count(items.length, 'item')}?',
            ),
            content: Text(
              one
                  ? 'This removes it from the library. You can undo this straight after.'
                  : 'This removes them from the library. You can undo this straight after.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const ValueKey('confirm-action'),
                style: destructiveFilled(),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Delete'),
              ),
            ],
          ),
        ) ??
        false;
    if (!ok) return false;
    final lastUsed = app.state.lyrics.lastUsed;
    final used = {
      for (final i in items)
        if (lastUsed.containsKey(i.id)) i.id: lastUsed[i.id]!,
    };
    final ids = {for (final i in items) i.id};
    final what = one
        ? 'Deleted “${items.single.title}”.'
        : 'Deleted ${_count(items.length, 'item')}.';
    final undo = LibraryUndo(what, (now) => now.savedAll(items).withUsed(used));
    final saved = await l.changeLibrary(
      (now) => now.withoutAll(ids),
      undo: undo,
    );
    saved ? _say(what, undo) : _failed();
    return saved;
  }

  /// Asks for a tag (offering those already used) and adds it to each.
  Future<bool> addTag(List<LyricItem> items) async {
    if (items.isEmpty) return false;
    final tag = await showLibraryTagDialog(context, app);
    if (tag == null) return false;
    final change = [
      for (final i in items)
        if (!i.hasTag(tag)) i,
    ];
    if (change.isEmpty) {
      _say('They all have “$tag” already.');
      return false;
    }
    if (change.any((i) => i.tags.length >= lyricTagsLimit)) {
      _say('An item can have $lyricTagsLimit tags. Remove some first.');
      return false;
    }
    final what = 'Tagged ${_count(change.length, 'item')} “$tag”.';
    final undo = LibraryUndo(
      what,
      (now) => now.savedAll([
        for (final i in change)
          if (now.byId(i.id) case final n?)
            n.copyWith(
              tags: [
                for (final t in n.tags)
                  if (t.toLowerCase() != tag.toLowerCase()) t,
              ],
            ),
      ]),
    );
    final ok = await l.changeLibrary(
      (now) => now.savedAll([
        for (final i in change)
          if (now.byId(i.id) case final n?) n.copyWith(tags: [...n.tags, tag]),
      ]),
      undo: undo,
    );
    ok ? _say(what, undo) : _failed();
    return ok;
  }

  bool toPlan(List<LyricItem> items) {
    final plan = TodaysPlan.of(app);
    final added = addToPlan(app, items);
    if (added.isEmpty) {
      _say('They are in today’s plan already.');
      return false;
    }
    final undo = LibraryUndo.only('Added to today’s plan', () {
      for (final n in added) {
        plan.remove(n);
      }
    });
    l.keepUndo(undo);
    _say('Added ${_count(added.length, 'item')} to today’s plan.', undo);
    return true;
  }

  /// A sermon of [slides], in order, under a title asked for: Save as a
  /// sermon in the plan's menu (each Bible passage a slide), Make a sermon
  /// from the preacher's references, and the ticked rows of the Library.
  /// Returns the sermon saved, or null.
  Future<LyricItem?> saveSermon(
    List<DeckSlide> slides, {
    String? suggested,
  }) async {
    if (slides.isEmpty) {
      _say('Choose some Bible verses first.');
      return null;
    }
    if (slides.length > deckSlidesLimit) {
      _say('A sermon holds $deckSlidesLimit slides. Choose fewer.');
      return null;
    }
    final passages = slides.where((s) => s.layout == 'verse').length;
    final name = await showLibraryNameDialog(
      context,
      title: 'Save as a sermon',
      label: 'Sermon title',
      initial: suggested ?? '${planDayName(planDay(app.now.wall))} sermon',
      action: 'Save the sermon',
      note: passages == slides.length
          ? '${_count(passages, 'Bible passage')}, each a slide, in order. The sermon is kept under Sermons, where you can add more slides.'
          : '${_count(slides.length, 'slide')}, in order. The sermon is kept under Sermons.',
    );
    if (name == null) return null;
    var n = 0;
    final sermon = LyricItem(
      id: newLyricId(),
      kind: 'sermon',
      title: name,
      deck: [
        for (final s in slides)
          if (s.passage case final p?)
            s.copyWith(
              passage: LyricItem(
                id: 'p${n++}',
                kind: 'scripture',
                title: p.title,
                version: p.version,
                verses: p.verses,
                words: p.words,
              ),
            )
          else
            s,
      ],
      updated: app.now.wall,
    );
    final what = 'Saved the sermon “$name”. Find it under Sermons.';
    final undo = LibraryUndo(what, (now) => now.without(sermon.id));
    final ok = await l.changeLibrary((now) => now.saved(sermon), undo: undo);
    if (!ok) {
      _failed();
      return null;
    }
    _say(what, undo);
    return sermon;
  }

  /// Exports [items] (the whole library when null) to one file.
  Future<void> export([List<LyricItem>? items]) async {
    final all = items ?? app.state.lyrics.items;
    if (all.isEmpty) return;
    try {
      final today = planDay(app.now.wall);
      await app.port.exportFile(
        libraryFileName(today, count: items == null ? null : all.length),
        // The whole library carries the service templates too.
        exportLibraryFile(
          all,
          app.now.wall,
          templates: items == null ? app.state.lyrics.templates : const [],
          // The pictures the items show travel with them.
          pictures: await l.pictures.base64For({
            for (final i in all) ...i.pictureIds,
          }),
        ),
      );
    } catch (e) {
      if (context.mounted)
        planSay(context, 'The library could not be exported: $e');
    }
  }

  /// Picks a library file, asks what to do about titles already here, and
  /// merges it in, with Undo.
  Future<bool> import() async {
    final Map<String, dynamic>? file;
    try {
      file = await app.port.pickFile();
    } catch (e) {
      _say('The file could not be opened: $e');
      return false;
    }
    if (file == null || !context.mounted) return false;
    final ({
      List<LyricItem> items,
      int skipped,
      List<PlanTemplate> templates,
      Map<String, Uint8List> pictures,
    })
    read;
    try {
      read = readLibraryFile('${file['content'] ?? ''}');
    } on RuleError catch (e) {
      _say(e.message);
      return false;
    }
    // The pictures the file carries are kept first, so the items that show
    // them do as soon as they are added.
    if (read.pictures.isNotEmpty) {
      await l.pictures.adopt(read.pictures);
      // A turned or cropped one travels as it was added: the copy of the
      // part that shows is made here, once.
      await l.pictures.makeShownAll([
        for (final i in read.items)
          for (final p in i.pictures)
            if (p.cropped) p,
      ]);
    }
    if (!context.mounted) return false;
    final library = app.state.lyrics;
    final clashes = libraryClashes(library, read.items);
    var choice = LibraryClash.keepBoth;
    if (clashes.isNotEmpty) {
      final picked = await showLibraryClashDialog(
        context,
        clashes: clashes,
        total: read.items.length,
      );
      if (picked == null) return false;
      choice = picked;
    }
    final ({
      LyricsLibrary library,
      List<String> added,
      List<LyricItem> replaced,
      Map<String, String> ids,
    })
    merged;
    try {
      merged = mergeLibrary(
        library,
        read.items,
        choice,
        newId: newLyricId,
        wall: app.now.wall,
      );
    } on RuleError catch (e) {
      _say(e.message);
      return false;
    }
    final added = merged.added.toSet();
    final replaced = merged.replaced;
    final templates = importedTemplates(
      merged.library,
      read.templates,
      merged.ids,
      newId: newTemplateId,
    );
    if (added.isEmpty && replaced.isEmpty && templates.isEmpty) {
      _say('Nothing new to import: every item is here already.');
      return false;
    }
    final parts = [
      if (added.isNotEmpty) 'added ${_count(added.length, 'item')}',
      if (replaced.isNotEmpty) 'replaced ${replaced.length}',
      if (templates.isNotEmpty)
        'added ${_count(templates.length, 'service template')}',
      if (read.skipped > 0) '${read.skipped} could not be read',
    ];
    final what = 'Imported: ${parts.join(', ')}.';
    final newTemplates = {for (final t in templates) t.id};
    final undo = LibraryUndo(
      what,
      (now) => now
          .withoutAll(added)
          .savedAll([
            for (final r in replaced)
              if (now.byId(r.id) != null) r,
          ])
          .withTemplates([
            for (final t in now.templates)
              if (!newTemplates.contains(t.id)) t,
          ]),
    );
    final byId = {for (final i in merged.library.items) i.id: i};
    final ok = await l.changeLibrary(
      (now) => now
          .savedAll([
            for (final id in [...merged.added, ...replaced.map((r) => r.id)])
              ?byId[id],
          ])
          .withTemplates([...now.templates, ...templates]),
      undo: undo,
    );
    ok ? _say(what, undo) : _failed();
    return ok;
  }
}

// ---- Questions -------------------------------------------------------------------

/// Asks for one line of text (a set's name).
Future<String?> showLibraryNameDialog(
  BuildContext context, {
  required String title,
  required String label,
  required String initial,
  required String action,
  String? note,
}) => showDialog<String>(
  context: context,
  builder: (_) => _LineDialog(
    title: title,
    label: label,
    initial: initial,
    action: action,
    note: note,
    fieldKey: const ValueKey('library-name-field'),
    saveKey: const ValueKey('library-name-save'),
    limit: lyricTitleLimit,
  ),
);

/// Asks for a tag to add, offering the tags already in the library.
Future<String?> showLibraryTagDialog(BuildContext context, AppController app) =>
    showDialog<String>(
      context: context,
      builder: (_) => _LineDialog(
        title: 'Add a tag',
        label: 'Tag',
        hint: 'hymn, Christmas, youth…',
        initial: '',
        action: 'Add tag',
        fieldKey: const ValueKey('library-tag-field'),
        saveKey: const ValueKey('library-tag-save'),
        limit: lyricTagLength,
        picks: libraryTags(app.state.lyrics),
        tidy: (raw) {
          final tags = lyricTagsFrom([raw.replaceAll(',', ' ')]);
          return tags.isEmpty ? '' : tags.single;
        },
      ),
    );

/// A question with one line to type, and choices to tap under it.
class _LineDialog extends StatefulWidget {
  final String title, label, initial, action;
  final String? note, hint;
  final Key fieldKey, saveKey;
  final int limit;
  final List<String> picks;
  final String Function(String raw)? tidy;
  const _LineDialog({
    required this.title,
    required this.label,
    required this.initial,
    required this.action,
    required this.fieldKey,
    required this.saveKey,
    required this.limit,
    this.note,
    this.hint,
    this.picks = const [],
    this.tidy,
  });

  @override
  State<_LineDialog> createState() => _LineDialogState();
}

class _LineDialogState extends State<_LineDialog> {
  late final _field = TextEditingController(text: widget.initial)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _done(String raw) {
    final v = (widget.tidy?.call(raw) ?? raw).trim();
    if (v.isEmpty) return;
    Navigator.pop(
      context,
      v.runes.length > widget.limit
          ? String.fromCharCodes(v.runes.take(widget.limit))
          : v,
    );
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(fontSize: 13, color: appColors(context).muted);
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: widget.fieldKey,
              controller: _field,
              autofocus: true,
              maxLength: widget.limit,
              onSubmitted: _done,
              decoration: InputDecoration(
                labelText: widget.label,
                hintText: widget.hint,
                counterText: '',
              ),
            ),
            if (widget.note != null) ...[
              const SizedBox(height: 10),
              Text(widget.note!, style: muted),
            ],
            if (widget.picks.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final t in widget.picks)
                    ActionChip(
                      key: ValueKey('library-tag-pick-$t'),
                      label: Text(t),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _done(t),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: widget.saveKey,
          onPressed: () => _done(_field.text),
          child: Text(widget.action),
        ),
      ],
    );
  }
}

/// Asks what to do with imported items whose titles are here already:
/// keep both, replace the ones here, or skip them.
Future<LibraryClash?> showLibraryClashDialog(
  BuildContext context, {
  required List<({LyricItem incoming, LyricItem existing})> clashes,
  required int total,
}) {
  final names = [for (final c in clashes.take(5)) '“${c.existing.title}”'];
  final more = clashes.length - names.length;
  return showDialog<LibraryClash>(
    context: context,
    builder: (context) {
      final muted = TextStyle(fontSize: 13, color: appColors(context).muted);
      return AlertDialog(
        key: const ValueKey('library-clash'),
        title: Text(
          clashes.length == 1
              ? '1 item is in the library already'
              : '${clashes.length} items are in the library already',
        ),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'The file has ${_count(total, 'item')}. ${clashes.length == 1 ? 'This one has' : 'These have'} the same title as one here: ${names.join(', ')}${more > 0 ? ' and $more more' : ''}.',
              ),
              const SizedBox(height: 12),
              Text(
                'Keep both adds them beside the ones here. Replace puts the file’s in their place; the ones here are kept as earlier versions. Skip leaves them out. Everything else in the file is added.',
                style: muted,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('library-clash-cancel'),
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const ValueKey('library-clash-skip'),
            onPressed: () => Navigator.pop(context, LibraryClash.skip),
            child: const Text('Skip them'),
          ),
          TextButton(
            key: const ValueKey('library-clash-replace'),
            onPressed: () => Navigator.pop(context, LibraryClash.replace),
            child: const Text('Replace'),
          ),
          FilledButton(
            key: const ValueKey('library-clash-both'),
            onPressed: () => Navigator.pop(context, LibraryClash.keepBoth),
            child: const Text('Keep both'),
          ),
        ],
      );
    },
  );
}

/// Whether [event] is a library key the list acts on: the arrows up and
/// down, Home and End, Enter, F2, Delete, Ctrl+A and Ctrl+Z.
bool isLibraryKey(LogicalKeyboardKey key, {required bool control}) => control
    ? key == LogicalKeyboardKey.keyA || key == LogicalKeyboardKey.keyZ
    : _libraryKeys.contains(key);

final _libraryKeys = {
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.home,
  LogicalKeyboardKey.end,
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.f2,
  LogicalKeyboardKey.delete,
};
