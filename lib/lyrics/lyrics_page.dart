import 'dart:async';
import 'dart:math' as math;

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/app/lyrics_controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/live/desktop_live.dart';
import 'package:church_service_timer/lyrics/library_list.dart';
import 'package:church_service_timer/lyrics/library_tabs.dart';
import 'package:church_service_timer/lyrics/media_drop.dart';
import 'package:church_service_timer/lyrics/picture_editor.dart';
import 'package:church_service_timer/lyrics/lyric_backgrounds.dart';
import 'package:church_service_timer/lyrics/lyric_editors.dart';
import 'package:church_service_timer/lyrics/lyric_photos.dart';
import 'package:church_service_timer/lyrics/lyric_stage.dart';
import 'package:church_service_timer/lyrics/live_note_parts.dart';
import 'package:church_service_timer/lyrics/loop_parts.dart';
import 'package:church_service_timer/lyrics/percent_slider.dart';
import 'package:church_service_timer/lyrics/picture_controls.dart';
import 'package:church_service_timer/lyrics/picture_stage.dart';
import 'package:church_service_timer/lyrics/slide_videos.dart';
import 'package:church_service_timer/lyrics/video_controls.dart';
import 'package:church_service_timer/shared/device_words.dart';
import 'package:church_service_timer/lyrics/plan_panel.dart';
import 'package:church_service_timer/lyrics/screens_now_parts.dart';
import 'package:church_service_timer/screens/notice_bar.dart';
import 'package:church_service_timer/lyrics/scripture_search.dart';
import 'package:church_service_timer/lyrics/scripture_search_ui.dart';
import 'package:church_service_timer/lyrics/slide_editor.dart';
import 'package:church_service_timer/lyrics/slides_parts.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:church_service_timer/main.dart';
import 'package:church_service_timer/screens/screens_entry.dart';
import 'package:church_service_timer/screens/screens_panel.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/finish.dart';
import 'package:church_service_timer/shared/finish_widgets.dart';
import 'package:church_service_timer/shared/ui_tools.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// What a key does on the Lyrics page.
enum LyricsKey { next, previous, clear, black, panic, back, nextInPlan }

/// The Lyrics page's keys: → Space Page Down next, ← Page Up previous,
/// Esc clear, B black, P panic, Backspace go back, N the next item of
/// today's plan. They work only on the Lyrics page, so Live's own
/// meanings of Space, B and → (pause, next segment) never clash.
LyricsKey? lyricsKeyFor(LogicalKeyboardKey key, {required bool control}) {
  if (control) return null;
  if (key == LogicalKeyboardKey.arrowRight ||
      key == LogicalKeyboardKey.space ||
      key == LogicalKeyboardKey.pageDown) {
    return LyricsKey.next;
  }
  if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.pageUp) {
    return LyricsKey.previous;
  }
  if (key == LogicalKeyboardKey.escape) return LyricsKey.clear;
  if (key == LogicalKeyboardKey.keyB) return LyricsKey.black;
  if (key == LogicalKeyboardKey.keyP) return LyricsKey.panic;
  if (key == LogicalKeyboardKey.backspace) return LyricsKey.back;
  if (key == LogicalKeyboardKey.keyN) return LyricsKey.nextInPlan;
  return null;
}

/// The Lyrics page, its keys and the Lyrics button on Live.
extension LyricsPageViews on HomeState {
  /// The Lyrics page fills the window: on a wide screen its three columns
  /// each scroll on their own; on a narrow one the controls stay along
  /// the bottom.
  bool get lyricsFillsWindow => c.ready && page == lyricsPage;

  Widget lyricsPanel() => LyricsPanel(
    controller: c,
    locked: controlsLocked,
    keyHints: showKeyHints,
    desktop: c.port.isDesktop,
  );

  /// A key pressed on the Lyrics page: true when it changed the slides.
  /// Nothing while a field has the keyboard, a window is open on top, or
  /// the controls are locked.
  bool lyricsKey(KeyEvent event) {
    // `/` or Ctrl+F: the search box (Ctrl+F also from inside it).
    if (!controlsLocked &&
        isScriptureSearchKey(
          event.logicalKey,
          control: HardwareKeyboard.instance.isControlPressed,
          typing: typingInField,
        ) &&
        ModalRoute.of(context)?.isCurrent == true) {
      ScriptureSearchFocus.request();
      return true;
    }
    final action = lyricsKeyFor(
      event.logicalKey,
      control: HardwareKeyboard.instance.isControlPressed,
    );
    if (action == null ||
        typingInField ||
        // Space opens and closes a row that folds open, as Enter does.
        (event.logicalKey == LogicalKeyboardKey.space &&
            slidesFoldHasFocus()) ||
        controlsLocked ||
        !c.pairing.localControl ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    final l = c.lyrics;
    switch (action) {
      case LyricsKey.next:
        l.next(selected: l.selectedId);
      case LyricsKey.previous:
        l.previous(selected: l.selectedId);
      case LyricsKey.clear:
        // Esc first closes the section of settings that is open.
        if (l.paneSection != null) {
          l.setPaneSection(null);
          return true;
        }
        if (!l.showing && !l.panicking) return false;
        l.clear();
      case LyricsKey.black:
        l.toggleBlack();
      case LyricsKey.panic:
        l.panic();
      case LyricsKey.back:
        if (!l.canGoBack) return false;
        l.goBack();
      case LyricsKey.nextInPlan:
        if (TodaysPlan.of(c).sendNext() == null) return false;
    }
    return true;
  }

  /// The Lyrics button under the display preview on Live, and while
  /// lyrics are on the screens, what they show with Clear lyrics.
  Widget lyricsButton() => OutlinedButton.icon(
    key: const ValueKey('live-lyrics-button'),
    onPressed: controlsLocked ? null : () => goToPage(lyricsPage),
    icon: const Icon(Icons.lyrics_outlined, size: 20),
    label: const Text('Slides'),
  );

  /// With [button] false the Lyrics button is placed by the caller, and
  /// only the line saying what is on the screens is added here.
  List<Widget> lyricsOnLive({bool button = true}) {
    // A desktop layout keeps its panes to the window; the button is in
    // the header there (see [lyricsHeaderButton]).
    if (!c.ready || liveFillsWindow) return const [];
    final l = c.lyrics;
    final colors = appColors(context);
    if (!button && !l.showing) return const [];
    return [
      const SizedBox(height: 12),
      Wrap(
        key: const ValueKey('live-lyrics'),
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (button) ...[lyricsButton(), screensButton()],
          if (l.showing) ...[
            Text(
              'On the screens: ${l.statusLine}',
              key: const ValueKey('live-lyrics-status'),
              style: TextStyle(color: colors.text),
            ),
            TextButton(
              key: const ValueKey('live-lyrics-clear'),
              onPressed: controlsLocked ? null : l.clear,
              child: const Text('Clear slide'),
            ),
          ],
        ],
      ),
    ];
  }
}

/// The Lyrics button in the header on Live in a desktop layout, whose
/// panes have no room for another row. Lit while lyrics are on the
/// screens.
extension LyricsHeaderButton on HomeState {
  Widget lyricsHeaderButton() {
    final l = c.lyrics;
    final on = l.showing;
    return IconButton(
      key: const ValueKey('live-lyrics-button'),
      tooltip: on ? 'Slides · on the screens: ${l.statusLine}' : 'Slides',
      isSelected: on,
      onPressed: controlsLocked ? null : () => goToPage(lyricsPage),
      icon: const Icon(Icons.lyrics_outlined),
      selectedIcon: const Icon(Icons.lyrics),
    );
  }
}

/// The operator's Lyrics panel: Stored songs, the slides, and what is on
/// the screens now with the controls and the look.
class LyricsPanel extends StatefulWidget {
  final AppController controller;
  final bool locked, keyHints, desktop;
  const LyricsPanel({
    super.key,
    required this.controller,
    this.locked = false,
    this.keyHints = false,
    this.desktop = false,
  });

  /// From this width the panel has three columns.
  static const wideWidth = 1100.0;

  @override
  State<LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends State<LyricsPanel>
    with SingleTickerProviderStateMixin {
  AppController get c => widget.controller;
  final _search = TextEditingController();

  /// The Library's tabs, in the order they show.
  static const _tabs = [
    'song',
    'scripture',
    'announcement',
    'sermon',
    'picture',
    'all',
  ];
  static const _tabNames = {
    'song': 'Songs',
    'scripture': 'Bible verses',
    'announcement': 'Announcements',
    'sermon': 'Sermons',
    'picture': 'Pictures',
    'all': 'All',
  };

  /// Which Library tab shows. Read from this
  /// device's saved state when the page opens and saved on each change,
  /// but used from here, so a tap shows at once even while a save is
  /// under way.
  late final TabController _tab = TabController(
    length: _tabs.length,
    vsync: this,
    initialIndex: math.max(0, _tabs.indexOf(c.state.slidesTab)),
  )..addListener(_tabChanged);

  /// A short window (a laptop at 1366 x 768): the output pane is set a
  /// little closer, so everything in it is in view without scrolling.
  bool _short = false;

  /// The section of settings open under the strip, and which one was seen
  /// last: a section that has just opened is scrolled into view, as it
  /// opens below the buttons, off the bottom of a short window.
  final _sectionKey = GlobalKey();
  String? _sectionSeen;

  /// Whether the page has its three columns (and so the pane has its own
  /// buttons) or is the phone's one column with the bar along the bottom.
  bool _wideNow = true;

  /// The background group shown in the picker; at first the current
  /// background's.
  String? _bgGroup;

  /// The tab Look and Background show while the look is different for
  /// songs and Bible passages: the kind on the screens when they open, and
  /// it follows what is sent; the operator can choose the other. Not saved.
  LookKind _lookTab = LookKind.songs;

  /// The look on the screens at the last build, to follow a change of it.
  LookKind? _lookSeen;

  /// The look the Look and Background sections change: the tab's, or with
  /// the switch off the one look.
  LookKind get _editing => c.lyrics.look.perKind ? _lookTab : LookKind.songs;

  /// Shows [kind]'s tab, with the picker on its background's group.
  void _showTab(LookKind kind) {
    if (kind == _lookTab) return;
    _lookTab = kind;
    _bgGroup = null;
  }

  /// Opens Look on the tab of the look in force (the status line's tag).
  void _openLook(LookKind kind) {
    setState(() => _showTab(kind));
    c.lyrics.setPaneSection('look');
  }

  /// The box also searches the Bible; see scripture_search.dart.
  late final _bible = ScriptureSearchController(c);

  /// Whether During the service is open in the Standby section while the
  /// loop folds it to one line.
  bool _duringOpen = false;

  /// The sermon title box of the Standby row, which keeps what was typed
  /// while the row is closed.
  late final _sermon = TextEditingController(text: c.lyrics.sermonTitle);

  /// Holds the keyboard on the page, so the arrow keys and Space change
  /// slides instead of moving between buttons or pressing one; the slides
  /// themselves change in [LyricsPageViews.lyricsKey].
  final _focus = FocusNode(debugLabel: 'Slides panel');

  /// The Library list as one stop for Tab, where the arrow keys move the
  /// ring; its scroll; and each row built, for scrolling the ring into view.
  final _listFocus = FocusNode(debugLabel: 'Library list');
  final _listScroll = ScrollController();
  final _rowContexts = <String, BuildContext>{};

  /// The top part of the Library list (box, tabs, tools), in the column and
  /// in the phone's sheet: a swipe on the list starts under it.
  final _headKey = GlobalKey(), _sheetHeadKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _bible.prepare();
  }

  String get _kind => _tabs[_tab.index];

  void _tabChanged() {
    if (_tab.indexIsChanging) return;
    setState(() {});
    final kind = _kind;
    unawaited(_remember((d) => d.slidesTab = kind));
  }

  /// Saves a choice kept on this device only, after any save already under
  /// way, as [LyricsController] does, so a quick tap is not lost.
  Future<void> _remember(void Function(AppState draft) change) async {
    for (var i = 0; i < 50 && c.busy; i++) {
      await (c.pendingWrite ??
          Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await c.commit((draft, _) => change(draft));
  }

  @override
  void dispose() {
    _tab.dispose();
    _bible.dispose();
    _search.dispose();
    _sermon.dispose();
    _focus.dispose();
    _listFocus.dispose();
    _listScroll.dispose();
    super.dispose();
  }

  /// Ctrl+Tab and Ctrl+Shift+Tab: the next and previous Library tab, round
  /// to the other end. Not while searching, when the tabs are away.
  KeyEventResult _tabKey(KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if (event is KeyUpEvent ||
        event.logicalKey != LogicalKeyboardKey.tab ||
        !keys.isControlPressed ||
        _search.text.trim().isNotEmpty) {
      return KeyEventResult.ignored;
    }
    final by = keys.isShiftPressed ? -1 : 1;
    _tab.index = (_tab.index + by) % _tabs.length;
    return KeyEventResult.handled;
  }

  KeyEventResult _keys(FocusNode node, KeyEvent event) {
    if (_tabKey(event) == KeyEventResult.handled) return KeyEventResult.handled;
    final focus = FocusManager.instance.primaryFocus?.context;
    final typing =
        focus != null &&
        (focus.widget is EditableText ||
            focus.findAncestorWidgetOfExactType<EditableText>() != null);
    if (event.logicalKey == LogicalKeyboardKey.space && slidesFoldHasFocus()) {
      return KeyEventResult.ignored;
    }
    // The Library's keys work from the page itself (after a click on a
    // slide or a row) as from the list; with a button or a row that folds
    // open on the keyboard, Enter and the arrows are theirs. Ctrl+Z takes
    // back the last change to the library from anywhere on the page but a
    // text box, which has its own.
    if (!typing &&
        (_focus.hasPrimaryFocus ||
            (HardwareKeyboard.instance.isControlPressed &&
                event.logicalKey == LogicalKeyboardKey.keyZ))) {
      final library = _libraryKey(event);
      if (library == KeyEventResult.handled) return library;
    }
    return !typing &&
            lyricsKeyFor(
                  event.logicalKey,
                  control: HardwareKeyboard.instance.isControlPressed,
                ) !=
                null
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  /// After a click on a slide or a song, the keys work again, even if the
  /// search box had the keyboard.
  void _takeKeys() {
    if (!_focus.hasPrimaryFocus) _focus.requestFocus();
  }

  LyricItem? get selected {
    final l = c.lyrics;
    return l.library.byId(l.selectedId) ?? l.item;
  }

  bool get enabled => !widget.locked && c.pairing.localControl && !c.corrupt;

  void _select(LyricItem item) {
    _takeKeys();
    setState(() => c.lyrics.selectedId = item.id);
  }

  Future<void> _edit([
    LyricItem? item,
    String kind = 'song',
    bool pasted = false,
  ]) async {
    final saved = await openLyricEditor(
      context,
      c,
      item: item,
      kind: kind,
      pasted: pasted,
    );
    if (saved != null && mounted)
      setState(() => c.lyrics.selectedId = saved.id);
  }

  LibraryActions get _actions => LibraryActions(context, c);

  /// A row's menu: Edit, Duplicate, Archive or Unarchive, Delete.
  void _rowMenu(LyricItem item, String action) {
    switch (action) {
      case 'edit':
        unawaited(_edit(item));
      case 'duplicate':
        unawaited(_actions.duplicate([item]));
      case 'archive':
      case 'unarchive':
        unawaited(_actions.archive([item], action == 'archive'));
      case 'delete':
        unawaited(_actions.delete([item]));
    }
  }

  /// Whether files dropped on the page are being added now: a second drop
  /// waits for the first.
  bool _dropping = false;

  /// Pictures and videos dropped on the page (a computer): see
  /// [dropOnSlides]. What was added is chosen in the Library, on a tab
  /// that shows it.
  Future<void> _dropped(List<String> paths) async {
    if (_dropping) {
      showAppSnack(
        ScaffoldMessenger.of(context),
        appSnackBar(
          content: const Text(
            'Still adding the files dropped before. Drop these again in a moment.',
          ),
        ),
      );
      return;
    }
    _dropping = true;
    try {
      final added = await dropOnSlides(
        context,
        c,
        paths,
        locked: widget.locked,
        openEditor: (pick) => openPictureEditor(context, c, pick: pick),
      );
      if (!mounted || added.isEmpty) return;
      if (_kind != 'picture' && _kind != 'all') {
        _tab.index = _tabs.indexOf('picture');
      }
      setState(() => c.lyrics.selectedId = added.last);
    } finally {
      _dropping = false;
    }
  }

  @override
  Widget build(BuildContext context) => _dropArea(
    Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _keys,
      child: AnimatedBuilder(
        animation: Listenable.merge([
          c,
          c.liveClock,
          TodaysPlan.of(c),
          LibraryBrowse.of(c),
        ]),
        builder: (context, _) => LayoutBuilder(
          builder: (context, space) => space.maxWidth >= LyricsPanel.wideWidth
              ? _wide(space)
              : _narrow(space),
        ),
      ),
    ),
  );

  /// On a computer, pictures and videos dropped on the window are added to
  /// the Library, and while files are dragged over it the page says what a
  /// drop would do.
  Widget _dropArea(Widget child) => widget.desktop
      ? MediaDropArea(
          keyPrefix: 'slides-drop',
          busy: () => _dropping,
          describe: (paths) => slidesDropWords(paths, locked: widget.locked),
          onDrop: (paths) => unawaited(_dropped(paths)),
          child: child,
        )
      : child;

  // ---- Layouts ---------------------------------------------------------------

  Widget _column(
    String name,
    List<Widget> children, {
    Key? key,
    double padding = 16,
  }) => AppPanel(
    key: key,
    padding: EdgeInsets.zero,
    child: ListView(
      key: ValueKey('lyrics-column-$name'),
      padding: EdgeInsets.all(padding),
      children: children,
    ),
  );

  /// The Library: the search box, the tabs and the tools stay at the top
  /// and the list (built only as far as it is seen, for a library of a
  /// thousand songs) scrolls under them; the Add row stays along the
  /// bottom of the card. While searching, the results take the list's
  /// place.
  Widget _libraryColumn() => AppPanel(
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _libraryScroll(
            head: [_label('Library'), ..._libraryHead()],
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          ),
        ),
        const SlidesHairline(),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: _addRow(),
        ),
      ],
    ),
  );

  Widget _wide(BoxConstraints space) {
    _bible.openSheet = null;
    return _wideLayout(space);
  }

  Widget _wideLayout(BoxConstraints space) {
    _wideNow = true;
    _short = space.maxHeight < 700;
    return _wideColumns(space);
  }

  Widget _wideColumns(BoxConstraints space) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          // Wider while searching, so verses read on a few lines; wide
          // enough for the four tabs and the Add row by their full names.
          width: _bible.active ? 400 : 328,
          child: _libraryColumn(),
        ),
        const SizedBox(width: 14),
        Expanded(
          flex: 100,
          child: _column('slides', [
            TodaysPlanPanel(
              controller: c,
              enabled: enabled,
              bare: true,
              drag: widget.desktop,
              showNext: true,
              maxListHeight:
                  (space.maxHeight * .5).clamp(190.0, 460.0) - planAddRowHeight,
            ),
            const SizedBox(height: 20),
            _slidesHeader(),
            const SizedBox(height: 12),
            _slides(columns: null),
            _tip(),
          ]),
        ),
        const SizedBox(width: 14),
        Expanded(
          flex: 115,
          child: _column(
            'screens',
            padding: _short ? 12 : 16,
            _screensNow(wide: true, space: space),
          ),
        ),
      ],
    ),
  );

  Widget _narrow(BoxConstraints space) {
    _wideNow = false;
    final columns = space.maxWidth >= 700 ? 3 : 2;
    _bible.openSheet = _openSearch;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            key: const ValueKey('lyrics-column-narrow'),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            children: [
              ScriptureSearchLauncher(query: _bible.query, onTap: _openSearch),
              ScriptureQuickRow(
                controller: _bible,
                app: c,
                enabled: enabled,
                onPicked: _takeKeys,
              ),
              const SizedBox(height: 12),
              // Cards in the finish's material, as Live and Settings have
              // on a phone: words always sit on a panel.
              AppPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _screensNow(wide: false, space: space),
                ),
              ),
              const SizedBox(height: 12),
              // Under the picture, so what is on the screens stays the first
              // thing seen, with the plan a short scroll down.
              TodaysPlanPanel(
                controller: c,
                enabled: enabled,
                showNext: !_nextInBar,
              ),
              const SizedBox(height: 12),
              AppPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _picker(),
                    if (selected case final shown? when _shownApart(shown))
                      Align(
                        alignment: Alignment.centerRight,
                        child: _addShownButton(shown),
                      ),
                    const SizedBox(height: 12),
                    _slides(columns: columns),
                    _tip(),
                  ],
                ),
              ),
            ],
          ),
        ),
        _bar(),
      ],
    );
  }

  // ---- Stored songs ------------------------------------------------------------

  Widget _label(String text, {double gap = 10}) => Padding(
    padding: EdgeInsets.only(bottom: gap),
    child: Text(text.toUpperCase(), style: sectionLabelStyle(context)),
  );

  LibraryBrowse get _browse => LibraryBrowse.of(c);

  /// What the list shows: the tab's kind, or, while searching, whatever
  /// matches whatever its kind, so a search never misses a thing because
  /// another tab was open; narrowed by the tags chosen, without archived and
  /// expired items unless asked, in the order chosen.
  List<LyricItem> get _found => _browse.view(_kind, _search.text);

  /// The Library's matches for the search box's results: every kind, most
  /// recently used first.
  List<LyricItem> _libraryFor(String q) => libraryView(
    c.lyrics.library,
    LibraryQuery(
      text: q,
      tags: {..._browse.tags},
      showHidden: _browse.showHidden,
      today: _browse.today,
    ),
  );

  /// Library or Bible line chosen in the search results.
  void _chooseLibrary(LyricItem item, {required bool send}) {
    _select(item);
    if (send && enabled) c.lyrics.show(item.id, 0);
  }

  void _chooseBible(SearchHit hit, {required bool send}) {
    _bible.choose(hit, send: send);
    // After sending, the arrow keys and Esc work on the slides again.
    if (send) _takeKeys();
  }

  /// Enter in the box (Ctrl+Enter with [control]): a passage is sent to
  /// the screens or added to today's plan, whichever the setting Enter sends to the
  /// screens says, and Ctrl does the other; a Library line is chosen, and
  /// sent with Ctrl.
  void _chooseEntry(SearchEntry e, {required bool control}) {
    if (!e.isBible) {
      _chooseLibrary(e.item!, send: control);
      return;
    }
    // The box is emptied and keeps the keyboard, ready for just a verse
    // number (see followOnReference); Esc hands the keyboard to the slides.
    _bible.choose(e.hit!, send: c.state.bibleEnterSends != control);
    _clearSearch();
    _bible.focus.requestFocus();
  }

  void _clearSearch() => setState(() {
    _search.clear();
    _bible.clear();
  });

  Future<void> _openSearch() => showScriptureSearchSheet(
    context: context,
    controller: _bible,
    app: c,
    library: _libraryFor,
    onLibrary: _chooseLibrary,
    enabled: enabled,
  ).then((_) => mounted ? setState(() {}) : null);

  Widget _searchField({required bool both}) => ScriptureSearchKeys(
    key: const ValueKey('lyrics-search-keys'),
    controller: _bible,
    onClear: _clearSearch,
    onRelease: _takeKeys,
    onChoose: _chooseEntry,
    child: TextField(
      key: const ValueKey('lyrics-search'),
      controller: _search,
      focusNode: both ? _bible.focus : null,
      onChanged: (v) {
        if (both) _bible.setQuery(v, _libraryFor(v));
        setState(() {});
      },
      decoration: InputDecoration(
        isDense: true,
        hintText: both ? 'Search songs, Bible' : 'Search the library',
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear the search',
                icon: const Icon(Icons.close, size: 18),
                onPressed: _clearSearch,
              ),
      ),
    ),
  );

  /// Over the list: the search box, the tabs (not while searching), the
  /// sort, tags and archived switch, the bar of what can be done to the
  /// ticked rows, and on the Bible verses tab Paste from another
  /// translation. [sheet] is the phone's Library sheet, whose box searches
  /// the Library only.
  List<Widget> _libraryHead({bool sheet = false}) {
    final both = !sheet;
    final searching = _search.text.trim().isNotEmpty;
    final browse = _browse;
    final ticked = browse.tickedIn(_found);
    return [
      _searchField(both: both),
      if (both)
        ScriptureQuickRow(
          controller: _bible,
          app: c,
          enabled: enabled,
          onPicked: _takeKeys,
        ),
      if (!searching) _libraryTabs() else const SizedBox(height: 10),
      if (!(both && searching)) ...[
        LibraryTools(
          controller: c,
          enabled: enabled,
          onExport: () => unawaited(_actions.export()),
          onImport: () => unawaited(_actions.openImport()),
          onPaste: () => unawaited(_actions.openImport(paste: true)),
        ),
        const SizedBox(height: 4),
        if (browse.selecting)
          LibraryBulkBar(
            count: ticked.length,
            enabled: enabled,
            allArchived: ticked.isNotEmpty && ticked.every((i) => i.archived),
            canSet: ticked.any(
              (i) =>
                  (i.kind == 'scripture' && i.verses.isNotEmpty) ||
                  i.kind == 'sermon',
            ),
            onAction: (a) => unawaited(_bulk(a, ticked)),
          ),
        if (!searching && _kind == 'scripture') _pasteButton(),
      ],
    ];
  }

  /// One of the bulk bar's buttons, for [items].
  Future<void> _bulk(String action, List<LyricItem> items) async {
    final a = _actions;
    final browse = _browse;
    final done = switch (action) {
      'duplicate' => await a.duplicate(items),
      'archive' => await a.archive(items, true),
      'unarchive' => await a.archive(items, false),
      'delete' => await a.delete(items),
      'tag' => await a.addTag(items),
      'plan' => a.toPlan(items),
      'sermon' =>
        await a.saveSermon([
              for (final i in items)
                if (i.kind == 'sermon')
                  ...i.deck
                else if (i.kind == 'scripture' && i.verses.isNotEmpty)
                  DeckSlide.verse(i),
            ]) !=
            null,
      'export' => await () async {
        await a.export(items);
        return false;
      }(),
      _ => false,
    };
    // Done with these rows: a new change starts from a clean slate. A tag
    // or the plan leaves them ticked, for another change to the same rows.
    if (done && const {'duplicate', 'delete', 'sermon'}.contains(action)) {
      browse.stopSelecting();
    }
  }

  /// The Library as one scroll: [head] (the box, the tabs and the tools)
  /// goes up with the list, and the rows are built only as far as they are
  /// seen, for a library of a thousand songs. While searching, the results
  /// of the box take the rows' place. With [picked] it is the phone's
  /// sheet.
  Widget _libraryScroll({
    required List<Widget> head,
    required EdgeInsets padding,
    VoidCallback? picked,
  }) {
    final both = picked == null;
    final searching = _search.text.trim().isNotEmpty;
    final colors = appColors(context);
    final found = _found;
    final current = selected;
    final browse = _browse;
    Widget box(Widget child) => SliverPadding(
      padding: EdgeInsets.fromLTRB(padding.left, 0, padding.right, 0),
      sliver: SliverToBoxAdapter(child: child),
    );
    final List<Widget> rows;
    if (both && searching) {
      rows = [
        box(
          ScriptureResults(
            controller: _bible,
            app: c,
            enabled: enabled,
            enterSends: c.state.bibleEnterSends,
            onLibrary: _chooseLibrary,
            onBible: _chooseBible,
            onBook: (b) {
              _search.text = '$b ';
              _search.selection = TextSelection.collapsed(
                offset: _search.text.length,
              );
              _bible.setQuery(_search.text, _libraryFor(_search.text));
              _bible.focus.requestFocus();
              setState(() {});
            },
          ),
        ),
      ];
    } else if (found.isEmpty) {
      rows = [
        box(
          Padding(
            key: const ValueKey('lyrics-library-empty'),
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              searching
                  ? 'Nothing matches “${_search.text.trim()}”.'
                  : browse.tags.isNotEmpty
                  ? 'Nothing has every tag chosen. Tap a tag again to drop it.'
                  : _emptyTab(),
              style: TextStyle(color: colors.muted),
            ),
          ),
        ),
      ];
    } else {
      rows = [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(padding.left, 0, padding.right, 0),
          sliver: SliverList.builder(
            itemCount: found.length,
            itemBuilder: (context, n) {
              final item = found[n];
              return _row(item, found, item.id == current?.id, picked: picked);
            },
          ),
        ),
      ];
    }
    final headKey = both ? _headKey : _sheetHeadKey;
    // On a touch screen a swipe along the list moves to the next or
    // previous tab; the rows follow the finger, the box, tabs and tools
    // stay where they are.
    final scroll = LibrarySwipe(
      enabled: !searching,
      listTop: () {
        final box = headKey.currentContext?.findRenderObject();
        return box is RenderBox && box.attached
            ? box.localToGlobal(Offset(0, box.size.height)).dy
            : 0;
      },
      canMove: (by) => _tab.index + by >= 0 && _tab.index + by < _tabs.length,
      onMove: (by) => _tab.index += by,
      builder: (context, shift) => CustomScrollView(
        key: const ValueKey('lyrics-column-stored'),
        controller: both ? _listScroll : null,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              padding.left,
              padding.top,
              padding.right,
              0,
            ),
            sliver: SliverToBoxAdapter(
              child: Column(
                key: headKey,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: head,
              ),
            ),
          ),
          SliverShift(
            shift: shift,
            sliver: SliverMainAxisGroup(slivers: rows),
          ),
          SliverToBoxAdapter(child: SizedBox(height: padding.bottom)),
        ],
      ),
    );
    if (!both) return scroll;
    // The list is one stop for Tab: with it on the keyboard the arrow keys
    // move the ring through the rows. A button or text box in it keeps its
    // own keys.
    return Focus(
      focusNode: _listFocus,
      onKeyEvent: (_, event) => _listFocus.hasPrimaryFocus
          ? _libraryKey(event)
          : KeyEventResult.ignored,
      child: scroll,
    );
  }

  Widget _row(
    LyricItem item,
    List<LyricItem> shown,
    bool chosen, {
    VoidCallback? picked,
  }) {
    final browse = _browse;
    final ring =
        picked == null &&
        browse.cursorShown &&
        browse.cursor == item.id &&
        (_listFocus.hasFocus || _focus.hasPrimaryFocus);
    return Builder(
      builder: (rowContext) {
        if (picked == null) _rowContexts[item.id] = rowContext;
        return LibraryRow(
          controller: c,
          item: item,
          chosen: chosen,
          enabled: enabled,
          ticking: browse.selecting,
          ticked: browse.ticked.contains(item.id),
          ring: ring,
          onMenu: (v) => _rowMenu(item, v),
          onLongPress: enabled
              ? () => browse.tick(item.id, shown, range: false)
              : null,
          onTap: () {
            final keys = HardwareKeyboard.instance;
            browse.placeCursor(item.id);
            if (browse.selecting ||
                keys.isShiftPressed ||
                keys.isControlPressed) {
              browse.tick(item.id, shown, range: keys.isShiftPressed);
              if (picked == null) _takeKeys();
              return;
            }
            _select(item);
            picked?.call();
          },
        );
      },
    );
  }

  /// The keys of the Library list, while it or the page has the keyboard
  /// and no text box does: the arrows (with Shift, ticking as they go),
  /// Home and End move the ring; Enter chooses the row (ticks it in select
  /// mode); F2 edits it; Delete asks, then deletes the ticked rows or the
  /// row with the ring; Ctrl+A ticks every row shown; Ctrl+Z takes back the
  /// last change.
  KeyEventResult _libraryKey(KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final key = event.logicalKey;
    final control = keys.isControlPressed || keys.isMetaPressed;
    if (!isLibraryKey(key, control: control) || !enabled) {
      return KeyEventResult.ignored;
    }
    if (ModalRoute.of(context)?.isCurrent != true) {
      return KeyEventResult.ignored;
    }
    final browse = _browse;
    final shown = _search.text.trim().isEmpty ? _found : const <LyricItem>[];
    if (control && key == LogicalKeyboardKey.keyZ) {
      if (!c.lyrics.canUndo) return KeyEventResult.handled;
      unawaited(
        c.lyrics.undo().then((what) {
          if (what != null && mounted) planSay(context, 'Undone: $what');
        }),
      );
      return KeyEventResult.handled;
    }
    if (shown.isEmpty) return KeyEventResult.ignored;
    if (control && key == LogicalKeyboardKey.keyA) {
      browse.tickAll(shown);
      return KeyEventResult.handled;
    }
    final at = shown.firstWhere(
      (i) => i.id == browse.cursor,
      orElse: () => selected != null && shown.contains(selected)
          ? selected!
          : shown.first,
    );
    if (event is KeyRepeatEvent &&
        !const {'Arrow Up', 'Arrow Down'}.contains(key.keyLabel)) {
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.home ||
        key == LogicalKeyboardKey.end) {
      browse.cursor ??= at.id;
      final by =
          key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.home
          ? -1
          : 1;
      final to = browse.moveCursor(
        shown,
        browse.cursorShown ? by : 0,
        end: key == LogicalKeyboardKey.home || key == LogicalKeyboardKey.end,
      );
      if (to != null && keys.isShiftPressed) browse.tick(to, shown);
      if (to != null) _scrollTo(to, shown, down: by > 0);
      return KeyEventResult.handled;
    }
    switch (key) {
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (browse.selecting) {
          browse.tick(at.id, shown);
        } else {
          _select(at);
          browse.placeCursor(at.id, shown: true);
        }
      case LogicalKeyboardKey.f2:
        unawaited(_edit(at));
      case LogicalKeyboardKey.delete:
        final ticked = browse.tickedIn(shown);
        unawaited(() async {
          final gone = await _actions.delete(
            browse.selecting && ticked.isNotEmpty ? ticked : [at],
          );
          if (gone && browse.selecting) browse.stopSelecting();
        }());
    }
    return KeyEventResult.handled;
  }

  /// Brings the row with the ring into view. A row far off is not built
  /// yet: the list jumps near it by the height of the rows that are, then
  /// the row is shown whole.
  void _scrollTo(String id, List<LyricItem> shown, {required bool down}) {
    BuildContext? row() {
      final r = _rowContexts[id];
      return r != null && r.mounted ? r : null;
    }

    final built = row();
    if (built != null) {
      unawaited(
        Scrollable.ensureVisible(
          built,
          duration: Duration.zero,
          alignmentPolicy: down
              ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
              : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ),
      );
      return;
    }
    if (!_listScroll.hasClients) return;
    final at = shown.indexWhere((i) => i.id == id);
    final p = _listScroll.position;
    final rows = shown.isEmpty ? 1 : shown.length;
    final each = (p.maxScrollExtent + p.viewportDimension) / rows;
    _listScroll.jumpTo(
      (at * each - p.viewportDimension / 3).clamp(0, p.maxScrollExtent),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final r = row();
      if (r != null) unawaited(Scrollable.ensureVisible(r, alignment: .3));
    });
  }

  /// What an empty tab says: what goes there and how to add one.
  String _emptyTab() {
    if (c.lyrics.library.items.isEmpty) {
      return switch (_kind) {
        'song' =>
          'No songs yet. Add one with + Song; it stays here for every service.',
        'scripture' =>
          'No Bible verses saved yet. Search the Bible above and send or save a passage; it stays here for every service.',
        'announcement' => 'No announcements yet. Add one with + Announcement.',
        'sermon' =>
          'No sermons yet. Add one with + Sermon, or make one from today’s plan with Save as a sermon.',
        'picture' =>
          'No pictures or videos yet. Add one with the Picture button: a poster, a photo of the church, a welcome slide, a short video.',
        _ =>
          'Nothing stored yet. Add a song, an announcement or a sermon, or find Bible verses in the search box; they stay here for every service.',
      };
    }
    return switch (_kind) {
      'song' => 'No songs yet. Add one with + Song.',
      'scripture' =>
        'No Bible verses saved yet. Search the Bible above and save a passage from today’s plan, or paste one from another translation.',
      'sermon' =>
        'No sermons yet. Add one with + Sermon, or make one from today’s plan with Save as a sermon.',
      'picture' =>
        'No pictures or videos yet. Add one with the Picture button.',
      _ => 'No announcements yet. Add one with + Announcement.',
    };
  }

  /// Songs, Bible verses, Announcements and All, by their full names.
  /// Where they do not all fit (a phone, large text) the row scrolls
  /// sideways, with an arrow at an end that has tabs out of view, and keeps
  /// the chosen tab whole in view.
  Widget _libraryTabs() {
    final colors = appColors(context);
    const style = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      fontFamily: appFontFamily,
    );
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, space) {
        var words = 0.0;
        for (final t in _tabs) {
          final p = TextPainter(
            text: TextSpan(text: _tabNames[t], style: style),
            textDirection: Directionality.of(context),
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          words += p.width + 1;
          p.dispose();
        }
        // The space left over, shared out round the names so the tabs
        // fill the row; too little, and the row scrolls instead.
        final share = (space.maxWidth - words) / (_tabs.length * 2);
        final pad = share >= 5 ? math.min(share.floorToDouble(), 16.0) : 10.0;
        return _tabBar(colors, pad);
      },
    );
  }

  Widget _tabBar(AppPalette colors, double pad) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 8),
    child: DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.border)),
      ),
      child: LibraryTabRow(
        key: const ValueKey('lyrics-tabs'),
        names: [for (final t in _tabs) _tabNames[t]!],
        selected: _tab.index,
        pad: pad,
        tabKey: (i) => ValueKey('lyrics-tab-${_tabs[i]}'),
        onSelect: (i) => _tab.index = i,
      ),
    ),
  );

  /// + Song, + Announcement and + Sermon in one quiet row. King James
  /// passages are found and saved from the search box, so there is no
  /// button for them.
  Widget _addRow() => SlidesAddRow(
    buttons: [
      SlidesAdd(
        'lyrics-add-song',
        '+ Song',
        '+ Song',
        'Add a song',
        enabled ? () => _edit() : null,
      ),
      SlidesAdd(
        'lyrics-add-announcement',
        '+ Announcement',
        '+ Announce',
        'Add an announcement',
        enabled ? () => _edit(null, 'announcement') : null,
      ),
      SlidesAdd(
        'lyrics-add-sermon',
        '+ Sermon',
        '+ Sermon',
        'Add a sermon',
        enabled ? () => _edit(null, 'sermon') : null,
      ),
      SlidesAdd(
        'lyrics-add-picture',
        '+ Picture or video',
        '+ Picture',
        'Add a picture or a video',
        enabled ? () => _edit(null, 'picture') : null,
        shortensFirst: true,
      ),
    ],
  );

  /// On the Bible verses tab: the one way to add verses by hand, for a
  /// translation that does not come with the app (the King James does, and
  /// is searched above).
  Widget _pasteButton() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Tooltip(
      message:
          'For a translation that does not come with the app, such as the NLT or NIV',
      child: OutlinedButton.icon(
        key: const ValueKey('lyrics-paste-translation'),
        onPressed: enabled ? () => _edit(null, 'scripture', true) : null,
        icon: const Icon(Icons.content_paste, size: 18),
        label: const Text('Paste from another translation'),
      ),
    ),
  );

  /// On a narrow screen: the chosen item, and a button that opens Stored
  /// songs in a sheet.
  Widget _picker() {
    final item = selected;
    final colors = appColors(context);
    return OutlinedButton(
      key: const ValueKey('lyrics-picker'),
      style: OutlinedButton.styleFrom(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sheet) => SafeArea(
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(sheet).bottom,
            ),
            // Built again as the search, the tab or the library changes:
            // the sheet is not rebuilt with the page.
            child: ListenableBuilder(
              listenable: Listenable.merge([
                c,
                _search,
                _tab,
                TodaysPlan.of(c),
                LibraryBrowse.of(c),
              ]),
              // The list is built only as far as it is seen, under the box
              // and the tools, for a library of a thousand songs.
              builder: (sheet, _) => SizedBox(
                height: MediaQuery.sizeOf(sheet).height * .85,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _libraryScroll(
                        head: [_label('Library'), ..._libraryHead(sheet: true)],
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        picked: () => Navigator.pop(sheet),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: _addRow(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ).then((_) => mounted ? setState(() {}) : null),
      child: Row(
        children: [
          Icon(Icons.library_music_outlined, size: 20, color: colors.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item?.title ?? 'Library',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  item == null
                      ? 'Choose a song, verses or an announcement'
                      : 'Library · change',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.muted),
                ),
              ],
            ),
          ),
          Icon(Icons.expand_more, color: colors.muted),
        ],
      ),
    );
  }

  // ---- Slides ------------------------------------------------------------------

  /// Whether [item] is a Bible passage on the screens that is neither in
  /// the Library nor in today's plan (shown from the search box).
  bool _shownApart(LyricItem item) {
    if (item.kind != 'scripture' || c.lyrics.library.byId(item.id) != null) {
      return false;
    }
    if (c.lyrics.item?.id != item.id) return false;
    return !TodaysPlan.of(c).hasPassage(item.title, item.version);
  }

  Widget _addShownButton(LyricItem item) => TextButton.icon(
    key: const ValueKey('lyrics-slides-add-to-plan'),
    onPressed: enabled ? () => _addShownToPlan(item) : null,
    icon: const Icon(Icons.playlist_add, size: 18),
    label: const Text('Add to plan'),
  );

  void _addShownToPlan(LyricItem item) {
    final plan = TodaysPlan.of(c);
    final entry = plan.addReady(
      BibleReading(item.title, item.version, item.verses),
    );
    // The screens keep what they show; its row says so.
    plan.markShown(entry.screenId);
    setState(() {});
  }

  /// The chosen item's title, with its line from the list under it.
  Widget _slidesHeader() {
    final item = selected;
    if (item == null) return _label('Slides');
    final colors = appColors(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.title,
                key: const ValueKey('lyrics-slides-title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: colors.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                item.summaryFor(c.lyrics.look.cutModeFor(item)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: colors.muted),
              ),
            ],
          ),
        ),
        // A passage shown from the search box that is not in the plan has a
        // way in: once there it has its row, with the next verse, the whole
        // chapter and Save to Library.
        if (_shownApart(item)) _addShownButton(item),
        // A passage found by search that is not in the Library has nothing
        // to edit.
        if (c.lyrics.library.byId(item.id) != null)
          TextButton.icon(
            key: const ValueKey('lyrics-edit-selected'),
            onPressed: enabled ? () => _edit(item) : null,
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Edit'),
          ),
      ],
    );
  }

  Widget _slides({required int? columns}) {
    final item = selected;
    final colors = appColors(context);
    if (item == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(
          c.lyrics.library.items.isEmpty
              ? 'Add a song to see its slides here.'
              : 'Choose something from the library to see its slides.',
          style: TextStyle(color: colors.muted),
        ),
      );
    }
    final l = c.lyrics;
    final slides = l.slidesOf(item);
    // One card per slide: the steps of points shown one at a time are one
    // slide, drawn with all its points; a tap starts it from its heading.
    final starts = LyricsController.slideStarts(slides);
    final at = l.item?.id == item.id ? l.index : null;
    final live = at == null ? null : LyricsController.slideStart(slides, at);
    final after = at == null ? 0 : at + 1;
    final next = after < slides.length
        ? LyricsController.slideStart(slides, after)
        : null;
    // Showing a verse beyond the passage, there is no next slide to mark.
    final beyond = l.beyond && l.item?.id == item.id;
    return LayoutBuilder(
      builder: (context, space) {
        final count = columns ?? math.max(1, (space.maxWidth / 170).floor());
        const gap = 8.0;
        final width = (space.maxWidth - gap * (count - 1)) / count;
        Widget card(int n) {
          final i = starts[n];
          final whole = n + 1 < starts.length
              ? starts[n + 1] - 1
              : slides.length - 1;
          return LyricSlideCard(
            key: ValueKey('lyrics-slide-$i'),
            slide: slides[whole],
            number: n + 1,
            live: i == live,
            next:
                i == next && i != live && !(l.black && live == null) && !beyond,
            onTap: enabled
                ? () {
                    _takeKeys();
                    l.show(item.id, i);
                  }
                : null,
          );
        }

        return LyricSlideRows(
          key: const ValueKey('lyrics-slides'),
          count: starts.length,
          columns: count,
          width: width,
          gap: gap,
          card: card,
        );
      },
    );
  }

  /// One quiet line under the slides: the keys on a computer, how to use
  /// the slides on a touch screen.
  Widget _tip() => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: widget.desktop
        ? const SlidesKeysLine()
        : Text(
            'Tap a slide to show it. The dashed slide is next.',
            key: const ValueKey('lyrics-tip'),
            style: TextStyle(fontSize: 12, color: appColors(context).muted),
          ),
  );

  // ---- On the screens now ------------------------------------------------------------

  Widget _preview() {
    final l = c.lyrics;
    // What a ticked screen shows: the slide, or the screen as it is
    // without lyrics.
    // With nothing put up, the pre-service loop where it runs.
    final field = l.previewField() ?? l.previewLoop();
    // Cleared or panicked: the standby screen, drawn by the screen's own
    // picture so the clock and countdown are the real ones.
    final standby = field == null ? l.previewStandby() : null;
    return Semantics(
      key: const ValueKey('lyrics-preview'),
      label: 'On the screens now',
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: ColoredBox(
            color: Colors.black,
            child: ExcludeSemantics(
              child: field != null
                  ? LyricStage(data: field)
                  : StageSurface(
                      data: {
                        ...c.stageWindowSnapshot()
                          ..remove('lyrics')
                          ..remove('notice')
                          ..remove('standby'),
                        'standby': ?standby,
                      },
                      stale: false,
                    ),
            ),
          ),
        ),
      ),
    );
  }

  /// The groups showing slides, as the Screens row lists them: what each
  /// group shows is set in the Screens panel.
  List<String> _targetNames() => [
    for (final g in c.screens.slideGroups)
      g.show == 'monitor' ? '${g.name} (with the timer)' : g.name,
  ];

  /// With no group showing slides, a slide would seem to do nothing: a
  /// line saying so, with one tap to show slides on this device's group.
  Widget _noGroupsFix({required Key key, required Key button}) {
    final colors = appColors(context);
    final fix = c.screens.setup.groupOf(thisScreenKey);
    return Padding(
      key: key,
      padding: const EdgeInsets.fromLTRB(18, 0, 4, 8),
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'No screens are showing slides.',
            style: TextStyle(fontSize: 12, color: colors.warning),
          ),
          TextButton(
            key: button,
            onPressed: enabled
                ? () => unawaited(c.screens.setShow(fix.id, 'slides'))
                : null,
            child: Text('Show slides in ${fix.name}'),
          ),
        ],
      ),
    );
  }

  /// What the pane's state pill says: a slide is up (LIVE), the screens
  /// are black, or they are on a standby screen (cleared, Panic, or
  /// nothing put up yet).
  PaneState get _paneState {
    final l = c.lyrics;
    if (l.black) return PaneState.black;
    return l.slide != null ? PaneState.live : PaneState.standby;
  }

  /// One line, never wrapped: what is on the screens at the left and where
  /// in it at the right; past a passage a small tag says so.
  Widget _status() {
    final l = c.lyrics;
    final on = l.showing;
    final item = l.item, index = l.index;
    final slides = item == null ? const <LyricSlide>[] : l.slidesOf(item);
    final slide = l.slide;
    // A Bible slide says what was asked for and what is showing, as the
    // screens' footer does.
    final scripture = slide != null && slide.passage.isNotEmpty;
    // Counted in slides: the steps of points shown one at a time are one.
    final starts = LyricsController.slideStarts(slides);
    final position =
        !l.black && item != null && index != null && starts.length > 1
        ? '${starts.indexOf(LyricsController.slideStart(slides, index)) + 1} of ${starts.length}'
        : '';
    // Cleared or panicked, with a standby screen drawn (Countdown is the
    // timer as it always was).
    final standby = l.standingBy && l.standbyKind != 'countdown';
    final nowhere = (on || standby || l.loop.showing) && _targetNames().isEmpty
        ? ' · on no screen'
        : '';
    final text = l.loop.showing
        ? '${l.loop.statusLine}$nowhere'
        : l.black
        ? l.panicking
              ? 'Panic · Black$nowhere'
              : 'Black on the screens$nowhere'
        : on
        ? '${scripture ? '${item!.title} · ${slide.shown}' : l.statusLine}$nowhere'
        : standby
        ? '${l.panicking ? 'Panic' : 'Standby'} · ${standbyChoices[l.standbyKind]}${l.standbyKind == 'picture' && l.look.standbyPictureName.isNotEmpty ? ' · ${l.look.standbyPictureName}' : ''}$nowhere'
        : c.state.session.active
        ? 'Showing the countdown'
        : 'No slide on the screens';
    // A video says whether its sound plays, where a slide says its place.
    final video = l.shownVideo;
    // With a look for each kind, which one the screens use now.
    final kind = l.lookOnScreens;
    final tag = !l.look.perKind
        ? null
        : kind != null
        ? lookKindName(kind)
        : l.noLookOnScreens
        ? 'No look'
        : null;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: _short ? 2 : 4),
      child: SlidesStatusLine(
        text: text,
        position: l.loop.showing
            ? l.loop.positionLine
            : video == null
            ? position
            : video.sound
            ? 'sound on'
            : 'no sound',
        beyond: l.beyond && !l.black,
        look: tag,
        lookQuiet: kind == null,
        onLook: kind == null || !enabled ? null : () => _openLook(kind),
      ),
    );
  }

  /// Under the status line while a picture is up: how it meets the
  /// screens' shapes, which opens Shape on the screens below the strip.
  Widget _shapeLink() {
    final l = c.lyrics, p = l.shownPicture!, colors = appColors(context);
    final open = l.paneSection == 'shape';
    final video = l.shownVideo;
    final what = [
      p.fills
          ? 'Fill'
          : 'Fit · ${p.sides == 'soft' ? 'soft sides' : 'black sides'}',
      if (video != null) video.loop ? 'loops' : 'plays once',
    ].join(' · ');
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        key: const ValueKey('lyrics-shape-open'),
        onPressed: enabled ? () => l.togglePaneSection('shape') : null,
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          foregroundColor: colors.text,
        ),
        icon: Icon(open ? Icons.expand_less : Icons.expand_more, size: 18),
        label: Text(
          '${video == null ? 'Shape on the screens' : 'Shape and playing'} · $what',
          style: const TextStyle(fontSize: 12),
        ),
      ),
    );
  }

  /// The slide marks under the picture: one for each slide of what is on
  /// the screens, or of what is chosen in the Library.
  Widget _marks() {
    final l = c.lyrics;
    // The pre-service loop: one mark a step of its round, lit in gold. In
    // its last minutes there is only the countdown, and no marks.
    if (l.loop.showing) {
      final loop = l.loop;
      return SlideMarks(
        names: loop.countOnly
            ? const []
            : [for (final s in loop.steps) loop.titleOf(s)],
        lit: loop.countOnly ? null : loop.position,
        litColor: appColors(context).warning,
        label: 'Steps of the pre-service loop',
        onGo: enabled ? loop.goTo : null,
      );
    }
    final item = l.item ?? selected;
    final slides = item == null ? const <LyricSlide>[] : l.slidesOf(item);
    final live = l.slide != null && !l.black;
    // One mark a slide: the steps of points shown one at a time are one.
    final starts = LyricsController.slideStarts(slides);
    final lit = live && l.index != null && l.item?.id == item?.id
        ? starts.indexOf(LyricsController.slideStart(slides, l.index!))
        : null;
    String name(int i) {
      final s = slides[i];
      final label = s.steps > 1
          ? s.label.replaceFirst(RegExp(r' · points to come$'), '')
          : s.label;
      return label.isEmpty ? 'Slide ${i + 1}' : label;
    }

    return SlideMarks(
      names: [for (final i in starts) name(i)],
      lit: live ? lit : null,
      allPast: live && l.beyond,
      onGo: item == null || !enabled
          ? null
          : (n) {
              _takeKeys();
              l.show(item.id, starts[n]);
            },
    );
  }

  /// The pane's header button: where slides go.
  ({String where, bool none}) get _where {
    final names = [for (final g in c.screens.slideGroups) g.name];
    return (
      where: names.isEmpty
          ? 'No screens'
          : names.length == 1
          ? names.first
          : '${names.length} groups',
      none: names.isEmpty,
    );
  }

  /// Everything of the "On the screens now" pane, top to bottom. On the
  /// phone the buttons are in the bar along the bottom, so they are left
  /// out here.
  List<Widget> _screensNow({
    required bool wide,
    required BoxConstraints space,
  }) {
    final l = c.lyrics;
    final gap = _short ? 6.0 : 8.0;
    final where = _where;
    // On a short window (a laptop at 1366 x 768) the preview is kept
    // narrower (400 wide up to 900 high, 256 on a laptop at 768, which
    // leaves room for the live note and the Notice bar), so the whole pane
    // is in view without scrolling.
    final maxPicture = !wide
        ? math.max(240.0, MediaQuery.sizeOf(context).height * .9)
        : _short
        ? 256.0
        : space.maxHeight < 900
        ? 400.0
        : double.infinity;
    return [
      SlidesPaneHeader(
        state: _paneState,
        where: where.where,
        noScreens: where.none,
        open: l.paneSection == 'screens',
        onWhere: () => l.togglePaneSection('screens'),
      ),
      SizedBox(height: gap),
      Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxPicture),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SlidesPreviewFrame(
                live: _paneState == PaneState.live,
                loop: l.loop.showing,
                child: _preview(),
              ),
              SizedBox(height: _short ? 2 : 4),
              _marks(),
              _status(),
              // A picture on the screens: how it meets their shapes.
              if (l.shownPicture != null) _shapeLink(),
              // A video: Play or Pause, Restart and the time left.
              if (l.shownVideo != null)
                VideoTransport(lyrics: l, enabled: enabled),
              // The stage notes of what is up, as the stage sees them.
              PaneStageNotes(notes: l.stageNotes),
            ],
          ),
        ),
      ),
      if (c.screens.slideGroups.isEmpty)
        _noGroupsFix(
          key: const ValueKey('lyrics-no-groups-top'),
          button: const ValueKey('lyrics-fix-groups-top'),
        ),
      SizedBox(height: gap),
      _nextBox(),
      if (wide) ...[
        SizedBox(height: gap),
        SlidesGoRow(
          enabled: enabled,
          keyHints: widget.keyHints,
          onPrevious: _previous,
          onNext: _next,
        ),
        SizedBox(height: _short ? 6 : 8),
        SlidesOffStrip(
          enabled: enabled,
          keyHints: widget.keyHints,
          canGoBack: l.canGoBack,
          canClear: l.showing || l.panicking,
          cleared: l.standingBy && !l.panicking,
          black: l.black,
          panicking: l.panicking,
          onClear: l.clear,
          onBlack: l.toggleBlack,
          onPanic: l.panic,
          onPanicChoose: () => l.setPaneSection('panic'),
          onBack: l.goBack,
        ),
      ],
      if (_loopBar() case final bar?) ...[
        SizedBox(height: _short ? 6 : 8),
        bar,
      ],
      SizedBox(height: _short ? 6 : 12),
      LiveNoteRow(app: c, enabled: enabled),
      // The scrolling notice, for everyone in the building: one row until it
      // is opened, under the live note, which is for the stage only. Above
      // the strip of settings, so that a section opened below stays the last
      // thing in the pane, as it was.
      SizedBox(height: _short ? 4 : 8),
      NoticeBar(controller: c, enabled: enabled),
      SizedBox(height: _short ? 4 : 12),
      ..._settings(),
    ];
  }

  void _previous() => c.lyrics.previous(selected: c.lyrics.selectedId);
  void _next() => c.lyrics.next(selected: c.lyrics.selectedId);

  /// Previous, Next, Clear and Black, in one row.
  Widget _controls({bool oneRow = false}) {
    final l = c.lyrics;
    final transport = SlidesTransport(
      enabled: enabled,
      showing: l.showing || l.panicking,
      black: l.black,
      keyHints: widget.keyHints,
      onPrevious: _previous,
      onNext: _next,
      onClear: l.clear,
      onBlack: l.toggleBlack,
    );
    final safety = SlidesSafetyRow(
      enabled: enabled,
      canGoBack: l.canGoBack,
      keyHints: widget.keyHints,
      onBack: l.goBack,
      onPanic: l.panic,
      onPanicChoose: _wideNow ? () => l.setPaneSection('panic') : _panicSheet,
      panicking: l.panicking,
    );
    // A phone on its side has no height to spare: all six in one row.
    if (oneRow) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(flex: 5, child: transport),
          const SizedBox(width: 12),
          Expanded(flex: 3, child: safety),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [transport, const SizedBox(height: 6), safety],
    );
  }

  /// What Next will put up, small, by the controls. Where Next would do
  /// nothing the box says so.
  Widget _nextBox() {
    final l = c.lyrics;
    if (l.loop.showing) return _loopNextBox();
    final n = l.upNext(l.selectedId);
    final field = l.nextField(l.selectedId);
    final String empty = l.slide != null
        ? 'Nothing comes after this. Next will not change the screens.'
        : 'Nothing is chosen yet. Pick a song or passage in the Library, then Next shows it.';
    String title = '', detail = '';
    if (n != null) {
      final s = n.slide;
      if (n.starts) {
        title = n.item.title;
        detail = s.label.isEmpty || s.label == n.item.title
            ? 'The first slide'
            : 'Starts with ${s.label}';
      } else {
        title = s.label.isEmpty ? n.item.title : s.label;
        detail = s.beyond
            ? 'After the passage you asked for'
            : n.item.kind == 'scripture'
            ? 'Next slide of ${n.item.title}'
            : n.item.title;
      }
    }
    // An announcement that moves on by itself says when.
    if (l.autoLeft case final left?) {
      detail =
          'Next slide by itself in $left s${l.autoLoops ? ' · starts again after the last' : ''}';
    }
    return SlidesNextBox(
      field: field,
      title: title,
      detail: detail,
      empty: empty,
    );
  }

  /// What comes next in the pre-service loop, and when it goes up by
  /// itself; in its last minutes, that the countdown stays until Start.
  Widget _loopNextBox() {
    final loop = c.lyrics.loop;
    if (loop.countOnly) {
      final at = loop.startsAt;
      return SlidesNextBox(
        field: loop.field(LyricTarget.second, small: true),
        title: loop.startingSoon || at == null
            ? 'Starting soon, until Start'
            : 'Countdown until ${stageClockText(at, c.state.clockFormat)}',
        detail: 'Press Start on Live to end the loop',
        empty: '',
      );
    }
    final next = loop.upNext, now = loop.current, left = loop.left;
    return SlidesNextBox(
      field: next == null
          ? null
          : loop.field(LyricTarget.second, step: next, small: true),
      title: next == null ? '' : loop.titleOf(next),
      detail: left == null
          ? ''
          : now?.video == true
          ? 'When the video ends, in $left s'
          : 'By itself in $left s',
      empty: 'Nothing else is in the loop.',
    );
  }

  /// The pre-service loop's bar on the pane, while the screens are before
  /// the service and set to A loop; after Start on Live, the note that it
  /// ended. Null otherwise.
  Widget? _loopBar() {
    final loop = c.lyrics.loop;
    if (loop.ended) {
      return LoopEndedNote(
        text:
            'The loop ended at ${stageClockText(loop.endedAt!, c.state.clockFormat)}, when the service started. The screens show the service’s Standby until you send a slide.',
      );
    }
    if (!loop.armed) return null;
    final running = loop.running;
    final starts = loop.startsAt;
    final line = running
        ? 'Running · ends when the service starts'
        : loop.config.entries.length == loop.missing.length
        ? 'Nothing in it yet · add items in Standby'
        : loop.stopped
        ? 'Stopped · it will not start by itself again'
        : loop.config.auto && starts != null
        ? 'Not running · starts at ${stageClockText(starts - loop.config.autoMinutes * 60000, c.state.clockFormat)}'
        : loop.config.auto
        ? 'Not running · set a start time on Live, or start it now'
        : 'Not running';
    return LoopBar(
      running: running,
      line: line,
      enabled:
          enabled &&
          (running || loop.config.entries.length > loop.missing.length),
      onStart: () => unawaited(loop.start()),
      onStop: () => unawaited(loop.stop()),
    );
  }

  /// Whether Next in plan is in the bar along the bottom: not on a phone on
  /// its side or with large text, where the bar has no room for a fifth
  /// button and it is the first thing in the plan instead.
  bool get _nextInBar =>
      !_shortLandscape && MediaQuery.textScalerOf(context).scale(10) < 13;

  /// A phone on its side: no height to spare.
  bool get _shortLandscape =>
      MediaQuery.sizeOf(context).height < 480 &&
      MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;

  /// On a narrow screen, the four controls along the bottom, under the
  /// thumb, with Next in plan above them while the plan has a next item.
  Widget _bar() {
    final colors = appColors(context);
    final finish = finishLook(context).active;
    final bar = Material(
      color: finish ? Colors.transparent : colors.surface,
      child: Container(
        key: const ValueKey('lyrics-bar'),
        decoration: finish
            ? null
            : BoxDecoration(
                border: Border(top: BorderSide(color: colors.border)),
              ),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_nextInBar)
              PlanNextButton(
                controller: c,
                enabled: enabled,
                keyHint: widget.desktop,
                gap: 8,
              ),
            _controls(oneRow: _shortLandscape),
          ],
        ),
      ),
    );
    // On a finish the bar is a plate of the material across the window.
    return finish
        ? FinishPane(strip: true, seams: finishSeamAbove, child: bar)
        : bar;
  }

  // ---- Send to and the look ------------------------------------------------------------

  void _setLook(LyricsLook next) => unawaited(c.lyrics.setLook(next));

  /// Screens, Background, Look and Standby as one strip of four cells,
  /// each with its name and what is chosen now. One opens in place below
  /// the strip at a time; the same cell again, or Esc, closes it. What
  /// each holds is the same as when they were rows that fold open.
  List<Widget> _settings() {
    final l = c.lyrics, look = l.look, colors = appColors(context);
    final muted = TextStyle(fontSize: 12, color: colors.muted);
    final second = c.secondScreen;
    // This computer's group shows slides, but its window is closed.
    final secondShut =
        widget.desktop &&
        second != null &&
        showsSlides(c.screens.groupOf(thisScreenKey).show) &&
        !second.host.open;
    final names = _targetNames();
    final open = l.paneSection;
    // Look and Background follow what is sent: their tab turns to the kind
    // that went up.
    final onScreens = l.lookOnScreens;
    if (onScreens != _lookSeen) {
      _lookSeen = onScreens;
      if (onScreens != null) _showTab(onScreens);
    }
    // The cells name the look of what is on the screens (the Songs look
    // with nothing that has a look up).
    final shownKind = onScreens ?? LookKind.songs;
    final shownLook = look.of(shownKind);
    SlidesSettingCell cell(
      String id,
      String key,
      String name,
      String value, {
      Color? color,
    }) => SlidesSettingCell(
      key: ValueKey(key),
      headerKey: ValueKey('$key-header'),
      name: name,
      value: value,
      open: open == id,
      valueColor: color,
      onTap: () {
        // Opening Look or Background lands on the tab of what is on the
        // screens.
        if ((id == 'look' || id == 'background') &&
            open != id &&
            onScreens != null) {
          setState(() => _showTab(onScreens));
        }
        l.togglePaneSection(id);
      },
    );
    final body = switch (open) {
      'screens' => _groupsBody(muted),
      'background' => _backgrounds(muted),
      'look' => _lookControls(muted),
      'standby' => _standbyControls(muted),
      'panic' => _panicChooser(muted, done: () => l.setPaneSection(null)),
      'shape' when l.shownPicture != null => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${l.shownVideo == null ? 'SHAPE ON THE SCREENS' : 'SHAPE AND PLAYING'} · ${(l.item?.title ?? '').toUpperCase()}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              letterSpacing: 1.1,
              fontWeight: FontWeight.w600,
              color: colors.muted,
            ),
          ),
          const SizedBox(height: 4),
          PictureShapeControls(
            picture: l.shownPicture!,
            keyPrefix: 'lyrics-shape',
            what: l.shownVideo == null ? 'picture' : 'video',
            onChanged: enabled ? (p) => unawaited(l.setShownPicture(p)) : null,
          ),
          if (l.shownVideo case final video?) ...[
            const SizedBox(height: 8),
            VideoPlayControls(
              video: video,
              keyPrefix: 'lyrics-shape-video',
              onChanged: enabled ? (v) => unawaited(l.setShownVideo(v)) : null,
            ),
          ],
        ],
      ),
      _ => null,
    };
    if (open != _sectionSeen) {
      _sectionSeen = open;
      if (open != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final shown = _sectionKey.currentContext;
          if (!mounted || shown == null || !shown.mounted) return;
          // Only the pane's own scroll moves, never the page's.
          final box = shown.findRenderObject();
          final scroll = Scrollable.maybeOf(shown);
          if (box != null && scroll != null) {
            unawaited(
              scroll.position.ensureVisible(
                box,
                duration: reduceAppMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
              ),
            );
          }
        });
      }
    }
    final bodyKey = switch (open) {
      'screens' => 'lyrics-screens-row',
      'background' => 'lyrics-background-row',
      'look' => 'lyrics-look',
      'standby' => 'lyrics-standby',
      'shape' => 'lyrics-shape',
      _ => 'lyrics-panic-chooser',
    };
    return [
      SlidesSettingsStrip(
        cells: [
          cell(
            'screens',
            'lyrics-screens-row',
            'Screens',
            names.isEmpty ? 'None showing slides' : names.join(' · '),
            color: names.isEmpty ? colors.warning : null,
          ),
          cell(
            'background',
            'lyrics-background-row',
            'Background',
            look.perKind
                ? '${lookKindShort(shownKind)}: ${lyricBackgroundName(shownLook.background)}'
                : lyricBackgroundName(shownLook.background),
          ),
          cell(
            'look',
            'lyrics-look',
            'Look',
            lyricLookSummary(look, kind: shownKind),
          ),
          cell('standby', 'lyrics-standby', 'Standby', _standbySummary()),
        ],
      ),
      // Said even with the strip closed: a slide would reach no screen.
      if (names.isEmpty)
        _noGroupsFix(
          key: const ValueKey('lyrics-no-groups'),
          button: const ValueKey('lyrics-fix-groups'),
        ),
      // Said even with the strip closed: the slides are not being seen.
      if (secondShut)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('The second screen is not showing.', style: muted),
              if (second.target case final target?)
                TextButton(
                  key: const ValueKey('lyrics-show-second'),
                  onPressed: enabled ? () => second.show(target) : null,
                  child: const Text('Show on second screen'),
                ),
            ],
          ),
        ),
      if (body != null)
        Padding(
          key: _sectionKey,
          padding: const EdgeInsets.only(top: 8),
          child: Container(
            key: ValueKey('$bodyKey-body'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.input,
              border: Border.all(color: colors.border),
              borderRadius: BorderRadius.circular(12),
            ),
            child: body,
          ),
        ),
    ];
  }

  /// A phone has no room for the Panic choice in the pane, which scrolls
  /// off while the bar stays: it opens as a sheet from the bottom.
  void _panicSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: AnimatedBuilder(
            animation: c,
            builder: (_, _) => _panicChooser(
              TextStyle(fontSize: 12, color: appColors(sheet).muted),
              done: () => Navigator.of(sheet).pop(),
            ),
          ),
        ),
      ),
    );
  }

  /// What Panic would show for the choice made, in words: and, when that
  /// choice cannot be shown, what it falls back to.
  String _panicNote() {
    final l = c.lyrics, choice = l.look.panic, shown = l.panicShown(choice);
    String name(String kind) => standbyChoices[kind] ?? 'Black';
    if (choice == 'auto') {
      return 'Automatic: the logo if one is set, otherwise the sermon title, otherwise Welcome. Panic shows ${name(shown)} now.';
    }
    if (shown == choice) {
      return 'Panic will show ${name(shown)}. Choosing here does not change the screens.';
    }
    if (choice == 'picture') {
      return 'No picture or video chosen yet. Until you choose one, Panic shows ${name(shown)}.';
    }
    final why = switch (choice) {
      'logo' => 'no logo is set',
      _ => 'no sermon title is typed',
    };
    return '${panicChoices[choice]} cannot show yet, because $why. Panic shows ${name(shown)} instead, as Automatic does.';
  }

  /// The choice of what Panic shows: Automatic, Logo, Sermon title, Welcome,
  /// Clock or Black. [prefix] keeps the keys of the two places it is shown
  /// apart.
  Widget _panicChips(String prefix) {
    final l = c.lyrics, look = l.look;
    return Wrap(
      key: ValueKey('$prefix-choices'),
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final e in panicChoices.entries)
          ChoiceChip(
            key: ValueKey('$prefix-${e.key}'),
            label: Text(e.value),
            selected: look.panic == e.key,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: const StadiumBorder(),
            onSelected: enabled
                ? (_) => _setLook(look.copyWith(panic: e.key))
                : null,
          ),
      ],
    );
  }

  /// "Panic shows", opened by holding Panic: the choice, and a note on
  /// what it will do. Choosing does not change the screens.
  Widget _panicChooser(TextStyle muted, {required VoidCallback done}) {
    return Column(
      key: const ValueKey('lyrics-panic-chooser'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Panic shows',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        _panicChips('lyrics-panic-choice'),
        const SizedBox(height: 8),
        Text(
          _panicNote(),
          key: const ValueKey('lyrics-panic-note'),
          style: muted,
        ),
        if (c.lyrics.look.panic == 'picture') ...[
          const SizedBox(height: 8),
          _panicPicture(muted),
        ],
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            key: const ValueKey('lyrics-panic-done'),
            onPressed: done,
            child: const Text('Done'),
          ),
        ),
      ],
    );
  }

  /// Choose a file… and Change…: as tall as the chips beside them, not the
  /// full-size button.
  static final _fileButtonStyle = OutlinedButton.styleFrom(
    visualDensity: VisualDensity.compact,
    minimumSize: const Size(0, 36),
    padding: const EdgeInsets.symmetric(horizontal: 14),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );

  /// The file Panic shows, chosen where the choice is made: a button to
  /// choose one, or, once there is one, its first frame, its name and
  /// Change…. It is the Standby picture, so the same picker and the same
  /// file; a line says so.
  Widget _panicPicture(TextStyle muted) {
    final look = c.lyrics.look, pic = look.standbyPicture;
    final name = look.standbyPictureName.isEmpty
        ? (look.standbyVideo == null ? 'Picture' : 'Video')
        : look.standbyPictureName;
    return Column(
      key: const ValueKey('lyrics-panic-picture'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (pic == null)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              key: const ValueKey('lyrics-panic-picture-choose'),
              style: _fileButtonStyle,
              onPressed: enabled ? _chooseStandbyPicture : null,
              child: const Text('Choose a file…'),
            ),
          )
        else
          Row(
            children: [
              SizedBox(
                width: 80,
                height: 45,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: SlidePictureView(
                    key: const ValueKey('lyrics-panic-picture-thumb'),
                    pic: pic.toJson(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  name,
                  key: const ValueKey('lyrics-panic-picture-name'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                key: const ValueKey('lyrics-panic-picture-choose'),
                style: _fileButtonStyle,
                onPressed: enabled ? _chooseStandbyPicture : null,
                child: const Text('Change…'),
              ),
            ],
          ),
        const SizedBox(height: 6),
        Text(
          'The same file as Standby’s picture.',
          key: const ValueKey('lyrics-panic-picture-shared'),
          style: muted,
        ),
      ],
    );
  }

  /// The Standby row's line: what the screens show after Clear, and when
  /// that is not the choice made, why.
  String _standbySummary() {
    final l = c.lyrics, loop = l.loop;
    if (loop.armed) {
      final at = loop.startsAt;
      return at == null
          ? 'Loop before the service'
          : 'Loop until ${stageClockText(at, c.state.clockFormat)}';
    }
    return _duringSummary();
  }

  /// What the screens show after Clear during the service, and when that
  /// is not the choice made, why.
  String _duringSummary() {
    final l = c.lyrics, choice = l.look.standby, shown = l.standbyShown(choice);
    final name = standbyChoices[shown]!;
    if (shown == choice) return name;
    return '$name · ${switch (choice) {
      'logo' => 'no logo yet',
      'picture' => 'no picture yet',
      _ => 'no title typed',
    }}';
  }

  /// The Standby section opened: what the screens showing Slides show
  /// after Clear, the sermon title, and what Panic shows.
  Widget _standbyControls(TextStyle muted) {
    final l = c.lyrics, look = l.look, loop = l.loop.config;
    // With A loop before the service, what shows during it folds to one
    // line with Change, so the loop's list is in view.
    final during = !loop.on || _duringOpen;
    return Column(
      key: const ValueKey('lyrics-standby-controls'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _standbyLine(
          'Before the service',
          SegmentedButton<bool>(
            key: const ValueKey('lyrics-standby-before'),
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            // One line each: with large text on a phone they shrink a
            // little rather than wrap inside the button.
            segments: const [
              ButtonSegment(
                value: false,
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Same as during',
                    key: ValueKey('loop-same'),
                    maxLines: 1,
                  ),
                ),
              ),
              ButtonSegment(
                value: true,
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('A loop', key: ValueKey('loop-on'), maxLines: 1),
                ),
              ),
            ],
            selected: {loop.on},
            onSelectionChanged: enabled
                ? (v) =>
                      unawaited(l.loop.setConfig(loop.copyWith(on: v.single)))
                : null,
          ),
        ),
        const SizedBox(height: 6),
        _standbyLine(
          'During the service',
          during
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        _duringSummary(),
                        key: const ValueKey('lyrics-standby-during'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: muted,
                      ),
                    ),
                    TextButton(
                      key: const ValueKey('lyrics-standby-change'),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: const Size(0, 32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => setState(() => _duringOpen = true),
                      child: const Text('Change'),
                    ),
                  ],
                ),
        ),
        if (during) ...[
          const SizedBox(height: 4),
          Text(
            'What the screens showing Slides show after Clear.',
            style: muted,
          ),
          const SizedBox(height: 8),
          Wrap(
            key: const ValueKey('lyrics-standby-choices'),
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final e in standbyChoices.entries)
                ChoiceChip(
                  key: ValueKey('lyrics-standby-${e.key}'),
                  label: Text(e.value),
                  selected: look.standby == e.key,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: const StadiumBorder(),
                  onSelected: enabled && l.standbyAvailable(e.key)
                      ? (_) => _setLook(look.copyWith(standby: e.key))
                      : null,
                ),
            ],
          ),
          if (!l.hasLogo) ...[
            const SizedBox(height: 6),
            Text(
              'To use Logo, add your church logo in Settings › Church profile. Until then Logo shows the sermon title, or Welcome.',
              key: const ValueKey('lyrics-standby-logo-hint'),
              style: muted,
            ),
          ],
          // The Standby picture, for Standby and for Panic.
          if (look.standby == 'picture' || look.panic == 'picture')
            ..._standbyPicture(muted),
          const SizedBox(height: 10),
          // A sermon in today's plan gives the line; the box is for a church
          // that keeps no sermons.
          if (l.planSermon != null)
            Text(
              'Sermon title shows “${l.sermonLine}”, from the sermon in today’s plan.',
              key: const ValueKey('lyrics-sermon-from-plan'),
              style: muted,
            )
          else
            TextField(
              key: const ValueKey('lyrics-sermon-title'),
              controller: _sermon,
              enabled: enabled,
              maxLength: standbyTitleLimit,
              maxLengthEnforcement: MaxLengthEnforcement.enforced,
              buildCounter:
                  (
                    _, {
                    required currentLength,
                    required isFocused,
                    maxLength,
                  }) => null,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Sermon title',
                helperText: 'One line, for this Sunday only. It is not saved.',
                helperMaxLines: 2,
                isDense: true,
              ),
              onChanged: l.setSermonTitle,
            ),
        ],
        if (loop.on) ...[
          const SizedBox(height: 12),
          LoopBuilder(controller: c, enabled: enabled),
          const SizedBox(height: 10),
          Divider(height: 1, color: appColors(context).border),
        ],
        const SizedBox(height: 10),
        Text('Panic (P) shows', style: muted),
        const SizedBox(height: 6),
        _panicChips('lyrics-standby-panic'),
        const SizedBox(height: 6),
        Text(
          '${_panicNote()} Screens set to Slides and timer keep their timer. The LED sign never shows slides.',
          key: const ValueKey('lyrics-standby-note'),
          style: muted,
        ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            key: const ValueKey('lyrics-standby-try'),
            onPressed: enabled ? l.showStandby : null,
            child: const Text('Show it on the screens now'),
          ),
        ),
      ],
    );
  }

  /// One line of the Standby section: its name at the left and what it
  /// shows at the right, under it where the two do not fit.
  Widget _standbyLine(String name, Widget? value) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 12,
    runSpacing: 4,
    children: [
      Text(name, style: const TextStyle(fontWeight: FontWeight.w500)),
      ?value,
    ],
  );

  /// The Standby picture: the file, chosen once and kept, and how it meets
  /// a screen of another shape.
  List<Widget> _standbyPicture(TextStyle muted) {
    final l = c.lyrics, look = l.look, pic = look.standbyPicture;
    final video = pic == null ? null : look.standbyVideo;
    return [
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: Text.rich(
              key: const ValueKey('lyrics-standby-picture-file'),
              pic == null
                  ? TextSpan(
                      text:
                          'No file chosen yet. Until one is, Picture or video shows what Automatic would.',
                      style: muted,
                    )
                  : TextSpan(
                      children: [
                        TextSpan(
                          text: look.standbyPictureName.isEmpty
                              ? 'Picture'
                              : look.standbyPictureName,
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                        TextSpan(
                          text: video == null
                              ? ' · ${pic.shape}'
                              : ' · video, ${video.length}${video.heavy ? ' · may stutter here' : ''}',
                          style: muted,
                        ),
                      ],
                    ),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            key: const ValueKey('lyrics-standby-picture-choose'),
            style: _fileButtonStyle,
            onPressed: enabled ? _chooseStandbyPicture : null,
            child: Text(pic == null ? 'Choose a file…' : 'Change…'),
          ),
        ],
      ),
      if (pic != null) ...[
        const SizedBox(height: 6),
        PictureShapeControls(
          picture: pic,
          keyPrefix: 'lyrics-standby-picture',
          what: video == null ? 'picture' : 'video',
          onChanged: enabled
              ? (p) => _setLook(look.copyWith(standbyPicture: p))
              : null,
        ),
        Text(
          video == null
              ? 'Shown as it is, not dimmed, and with no words over it. Kept on this device and in backups, and used every Sunday until it is changed.'
              : 'A video Standby plays on a loop, with no sound, until a slide goes up. Kept on this device and used every Sunday until it is changed; a backup carries only its first frame.',
          key: const ValueKey('lyrics-standby-picture-note'),
          style: muted,
        ),
        if (video != null && !SlideVideoFiles.has(video.id))
          Text(
            deviceText(
              'The video file is not on this phone, so the screens show its first frame, still. Choose the file again with Change….',
            ),
            key: const ValueKey('lyrics-standby-video-missing'),
            style: muted.copyWith(color: appColors(context).warning),
          ),
      ],
    ];
  }

  Future<void> _chooseStandbyPicture() async {
    final l = c.lyrics;
    final media = await pickAndKeepMedia(context, l, c.port.pickSlideMedia);
    if (media == null || !mounted) return;
    final before = l.look.standbyPicture;
    if (media.video case final added?) {
      // A video Standby: its first frame is the Standby picture, which
      // every screen that does not play it shows.
      await l.setLook(
        l.look.copyWith(
          standbyPicture: before == null
              ? added.picture
              : added.picture.copyWith(fit: before.fit, sides: before.sides),
          standbyPictureName: added.name.isEmpty ? 'Video' : added.name,
          standbyVideo: added.video.copyWith(loop: true),
        ),
      );
      if (added.heavy && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              deviceText(
                '${added.name.isEmpty ? 'This video' : added.name} may stutter on this phone (${added.check.heavy.join(', ')}). A copy at 1920 × 1080 and 30 frames a second will look the same.',
              ),
            ),
          ),
        );
      }
      return;
    }
    final added = media.picture!;
    await l.setLook(
      l.look.copyWith(
        standbyPicture: before == null
            ? added.picture
            : added.picture.copyWith(fit: before.fit, sides: before.sides),
        standbyPictureName: added.name.isEmpty ? 'Picture' : added.name,
        clearStandbyVideo: true,
      ),
    );
    if (added.heavy && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${added.name.isEmpty ? 'This picture' : added.name} is a heavy file (${pictureFileSize(added.bytes)}). It shows the same, but every backup carries it.',
          ),
          action: SnackBarAction(
            label: 'Make it lighter',
            onPressed: () => unawaited(_lighterStandby()),
          ),
        ),
      );
    }
  }

  Future<void> _lighterStandby() async {
    final l = c.lyrics, pic = l.look.standbyPicture;
    if (pic == null) return;
    try {
      final light = await l.pictures.lighter(pic);
      await l.setLook(l.look.copyWith(standbyPicture: light.picture));
    } catch (_) {}
  }

  /// The Screens row opened: what each group of screens shows is set in
  /// the Screens panel, opened from here, and whether cues show over the
  /// slide.
  Widget _groupsBody(TextStyle muted) {
    final groups = c.screens.slideGroups;
    final cues = [
      for (final g in groups)
        if (g.cues) g.name,
    ];
    return Column(
      key: const ValueKey('lyrics-groups'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          [
            'Each group of screens shows one thing, set in Screens.',
            if (cues.isNotEmpty)
              'Cues show over the slide on ${cues.join(', ')}.'
            else if (groups.isNotEmpty)
              'Cues never cover the slide: no group showing slides has Shows cues on.',
            'The LED sign never shows slides.',
          ].join(' '),
          key: const ValueKey('lyrics-send-note'),
          style: muted,
        ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const ValueKey('lyrics-open-screens'),
            onPressed: () => openScreensPanel(context, c),
            icon: const Icon(Icons.dashboard_customize_outlined, size: 18),
            label: const Text('Open Screens'),
          ),
        ),
      ],
    );
  }

  /// The background picker: a chip for each group, then its pictures.
  Widget _backgrounds(TextStyle muted) {
    final l = c.lyrics, look = l.look, kind = _editing, k = look.of(kind);
    final custom = k.background.startsWith('custom:');
    // Your picture, as a look in use names it: either kind can show it.
    final yours = look.backgrounds.where((b) => b.startsWith('custom:'));
    final group = _bgGroup ?? lyricBackgroundGroup(k.background);
    const groups = {
      'designs': 'Designs',
      'nature': 'Nature',
      'people': 'People',
      'yours': 'Your picture',
    };
    return Column(
      key: const ValueKey('lyrics-backgrounds'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (look.perKind) ...[
          ..._kindTabs('lyrics-bg', kind),
          Text(
            'One for each: songs on a photo, readings on a calm design.',
            key: const ValueKey('lyrics-bg-why'),
            style: muted,
          ),
          const SizedBox(height: 10),
        ],
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final g in groups.entries)
              ChoiceChip(
                key: ValueKey('lyrics-bg-group-${g.key}'),
                label: Text(g.value),
                selected: group == g.key,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                labelStyle: const TextStyle(fontSize: 12.5),
                shape: const StadiumBorder(),
                onSelected: (_) => setState(() => _bgGroup = g.key),
              ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, space) {
            final count = math.max(3, (space.maxWidth / 96).floor());
            const gap = 8.0;
            final width = (space.maxWidth - gap * (count - 1)) / count;
            Widget tile(String id, String name) => SizedBox(
              width: width,
              child: LyricBackgroundTile(
                key: ValueKey('lyrics-bg-$id'),
                id: id,
                name: name,
                selected: k.background == id,
                onTap: enabled
                    ? () => _setLook(
                        look.withKind(kind, k.copyWith(background: id)),
                      )
                    : null,
              ),
            );
            return Wrap(
              key: ValueKey('lyrics-bg-tiles-$group'),
              spacing: gap,
              runSpacing: gap,
              children: switch (group) {
                'nature' || 'people' => [
                  for (final p in lyricPhotos)
                    if (p.kind == group) tile('photo:${p.id}', p.title),
                ],
                'yours' => [
                  if (yours.isNotEmpty && l.pictureBytes != null)
                    tile(custom ? k.background : yours.first, 'Your picture'),
                  SizedBox(
                    width: width,
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: OutlinedButton(
                        key: const ValueKey('lyrics-bg-own'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.all(4),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        onPressed: enabled ? _pickPicture : null,
                        child: const FittedBox(child: Text('+ Your picture')),
                      ),
                    ),
                  ),
                ],
                _ => [
                  for (final e in lyricDrawnBackgrounds.entries)
                    tile(e.key, e.value),
                ],
              },
            );
          },
        ),
        const SizedBox(height: 6),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          children: [
            Text(
              custom
                  ? 'Your picture shows on the second screen, full screen and web screens. Stage screens show Midnight instead.'
                  : 'Photos are public domain or CC0, from Wikimedia Commons.',
              key: const ValueKey('lyrics-bg-note'),
              style: muted,
            ),
            TextButton(
              key: const ValueKey('lyrics-photo-credits'),
              onPressed: () => showLyricPhotoCredits(context),
              child: const Text('Photo credits'),
            ),
          ],
        ),
      ],
    );
  }

  /// The tabs of Look and Background, Songs and Bible passages, with what
  /// the chosen one is for under them. [kind] is the tab shown.
  List<Widget> _kindTabs(String keyPrefix, LookKind kind) => [
    LookKindTabs(
      keyPrefix: keyPrefix,
      selected: kind,
      onScreens: c.lyrics.lookOnScreens,
      onSelect: (k) => setState(() => _showTab(k)),
    ),
    const SizedBox(height: 10),
    LookKindNote(kind: kind),
    const SizedBox(height: 8),
  ];

  /// The Look row's controls: the switch for a look for each kind, then
  /// Dim, text size, alignment, motion and the countdown in the corner, one
  /// to a line, the name on the left. With the switch on, the tab's look
  /// (where the words sit, Dim, size, Verses per slide on the Bible tab,
  /// Align, Drop shadow), each with why it can differ, then what is the
  /// same for both.
  Widget _lookControls(TextStyle muted) {
    final look = c.lyrics.look, split = look.perKind;
    final kind = _editing, k = look.of(kind);
    // A change to the tab's look (the one look with the switch off).
    LyricsLook edit(KindLook next) => look.withKind(kind, next);
    Widget option(String name, Widget control) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 4,
        children: [Text(name), control],
      ),
    );
    // Why a setting can differ between the kinds, or is the same for both:
    // said only with the switch on.
    List<Widget> why(String key, String words) => [
      if (split) Text(words, key: ValueKey('lyrics-why-$key'), style: muted),
    ];
    // The sliders' names in one width, so their tracks line up.
    final sliderNames = PercentSlider.widthFor(context, const [
      'Band opacity',
      'Dim',
    ]);
    final band = k.usesBand;
    final quarter = k.band.height == 'quarter';
    final behindBand = option(
      'Behind the band',
      _chips('band-behind', look.bandOnGreen ? 'green' : 'background', const {
        'background': 'The background',
        'green': 'Plain green',
      }, (v) => look.copyWith(bandOnGreen: v == 'green')),
    );
    const greenNote =
        'For a video mixer: this computer\'s second screen shows only the words on plain green, with no panel, and the mixer puts the camera behind them (key out the green). Phones and web screens keep the background. The app takes no camera in itself. Turn off Shows cues and Shows notices for the group on that screen, or they are drawn over the green too.';
    // With a look for each kind, the note says what this tab's band holds.
    final cutNote = !split
        ? 'Verses are cut into more, shorter slides to fit the band, so the words never get smaller than the band\'s size. Songs and Bible passages go in the band; sermon and announcement layouts and pictures stay full screen.'
        : kind == LookKind.bible
        ? 'Passages are cut into more, shorter slides to fit the band, so the words never get smaller than the band\'s size. A Bible passage slide of a sermon goes in the band too; its other slides stay full screen.'
        : 'Songs are cut into more, shorter slides to fit the band, so the words never get smaller than the band\'s size. Announcements, sermon layouts and pictures stay full screen.';
    final motion = option(
      'Motion',
      _segments('motion', look.motion, const {
        'still': 'Still',
        'gentle': 'Gentle',
      }, (v) => look.copyWith(motion: v)),
    );
    final shadow = MergeSemantics(
      child: Row(
        children: [
          const Expanded(child: Text('Drop shadow')),
          Switch(
            key: const ValueKey('lyrics-shadow-toggle'),
            value: k.shadow,
            onChanged: enabled
                ? (v) => _setLook(edit(k.copyWith(shadow: v)))
                : null,
          ),
        ],
      ),
    );
    final shadowNote = Text(
      [
        k.darkInk
            ? 'A soft shadow behind the words, so they stay readable on bright pictures. Linen has dark words and no shadow.'
            : 'A soft shadow behind the words, so they stay readable on bright pictures.',
        if (split)
          'Goes with the background: needed on a bright photo, not on a dark design.',
      ].join(' '),
      key: const ValueKey('lyrics-shadow-note'),
      style: muted,
    );
    final chip = [
      MergeSemantics(
        child: Row(
          children: [
            const Expanded(child: Text('Countdown in the corner')),
            Switch(
              key: const ValueKey('lyrics-chip-toggle'),
              value: look.chip,
              onChanged: enabled
                  ? (v) => _setLook(look.copyWith(chip: v))
                  : null,
            ),
          ],
        ),
      ),
      if (look.chip || split)
        Text(
          [
            if (look.chip)
              'A small countdown stays on the slide while a service runs.',
            if (split)
              'It belongs to the service, not to a song or a reading, so it does not blink on and off.',
          ].join(' '),
          key: const ValueKey('lyrics-chip-note'),
          style: muted,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Different for songs and Bible passages',
                      style: TextStyle(fontWeight: FontWeight.w500),
                    ),
                    Text(
                      split
                          ? 'Two looks. Choose which to change with the tabs below.'
                          : 'One look for everything on the screens.',
                      key: const ValueKey('lyrics-per-kind-note'),
                      style: muted,
                    ),
                  ],
                ),
              ),
              Switch(
                key: const ValueKey('lyrics-per-kind'),
                value: split,
                onChanged: enabled
                    ? (v) {
                        // On, it opens on the tab of what is showing.
                        if (v) {
                          setState(
                            () => _showTab(
                              c.lyrics.lookOnScreens ?? LookKind.songs,
                            ),
                          );
                        }
                        _setLook(look.withPerKind(v));
                      }
                    : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (split) ..._kindTabs('lyrics-look', kind),
        option(
          'Where the words sit',
          _chips(
            'place',
            k.place,
            bandPlaceChoices,
            (v) => edit(k.copyWith(place: v)),
          ),
        ),
        ...why(
          'place',
          'For example a reading in a bottom band for the livestream while songs fill the screen. Band height, lines and how dark go with it.',
        ),
        if (band) ...[
          option(
            'Band height',
            _segments(
              'band-height',
              k.bandHeight,
              bandHeightChoices,
              (v) => edit(k.copyWith(bandHeight: v)),
            ),
          ),
          option(
            'Lines in the band',
            SegmentedButton<int>(
              key: const ValueKey('lyrics-band-lines'),
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: [
                for (final n in bandLineChoices)
                  ButtonSegment(
                    value: n,
                    label: Text('$n'),
                    // A quarter band with three lines would be smaller than
                    // the smallest size.
                    enabled: BandShape.readable(k.bandHeight, n),
                  ),
              ],
              selected: {k.band.lines},
              onSelectionChanged: enabled
                  ? (v) => _setLook(edit(k.copyWith(bandLines: v.single)))
                  : null,
            ),
          ),
          if (quarter)
            Text(
              '3 lines in a quarter band would be smaller than the smallest text size, so a quarter band holds 2.',
              key: const ValueKey('lyrics-band-lines-note'),
              style: muted,
            ),
          PercentSlider(
            sliderKey: const ValueKey('lyrics-band-opacity'),
            labelWidth: sliderNames,
            name: 'Band opacity',
            value: k.bandOpacity,
            shownWhenOff: look.bandOnGreen ? 100 : null,
            onSave: enabled
                ? (v) => c.lyrics.setLook(edit(k.copyWith(bandOpacity: v)))
                : null,
          ),
          // Plain green is how the mixer is wired: with a look for each
          // kind it is with what both share.
          if (!split) behindBand,
          Text(
            look.bandOnGreen && !split ? greenNote : cutNote,
            key: const ValueKey('lyrics-band-note'),
            style: muted,
          ),
          const SizedBox(height: 4),
        ],
        PercentSlider(
          sliderKey: const ValueKey('lyrics-dim'),
          labelWidth: sliderNames,
          name: 'Dim',
          value: k.dim,
          max: 90,
          shownWhenOff: k.darkInk ? 0 : null,
          onSave: enabled
              ? (v) => c.lyrics.setLook(edit(k.copyWith(dim: v)))
              : null,
        ),
        if (k.darkInk)
          Text('Linen has dark words and is never dimmed.', style: muted),
        ...why('dim', 'Goes with the background.'),
        option(
          'Text size',
          _segments('size', k.size, const {
            's': 'S',
            'm': 'M',
            'l': 'L',
          }, (v) => edit(k.copyWith(size: v))),
        ),
        ...why('size', 'Readings are longer than a verse of a hymn.'),
        // Only Bible passages have verses: on the Bible tab, or with one
        // look for everything where it has always been.
        if (!split || kind == LookKind.bible)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Verses per slide'),
                const SizedBox(height: 6),
                Wrap(
                  key: const ValueKey('lyrics-verses-per-slide'),
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final e in versesPerSlideChoices.entries)
                      ChoiceChip(
                        key: ValueKey('lyrics-verses-${e.key}'),
                        label: Text(
                          e.key == 'fill' && k.usesBand
                              ? 'Fill the band'
                              : e.value,
                        ),
                        selected: k.versesPerSlide == e.key,
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: const StadiumBorder(),
                        onSelected: enabled
                            ? (_) => _setLook(
                                edit(k.copyWith(versesPerSlide: e.key)),
                              )
                            : null,
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  k.usesBand
                      ? 'For Bible passages from the King James Version. Fill the band takes as many whole verses as fit the band; a verse that does not fit is split at its commas, also with One verse, Two and Three. It never goes past the passage you asked for.'
                      : 'For Bible passages from the King James Version. Fill the screen takes as many whole verses as read well; it never goes past the passage you asked for. Pasted text keeps its own slides.',
                  key: const ValueKey('lyrics-verses-note'),
                  style: muted,
                ),
                ...why('verses', 'Only Bible passages have verses.'),
              ],
            ),
          ),
        option(
          'Align',
          _segments('align', k.align, const {
            'center': 'Centre',
            'left': 'Left',
          }, (v) => edit(k.copyWith(align: v))),
        ),
        ...why(
          'align',
          'Long sentences read better from the left. Hymns look right centred.',
        ),
        if (!split) ...[
          motion,
          shadow,
          shadowNote,
          ...chip,
        ] else ...[
          shadow,
          shadowNote,
          // What both kinds share, below a line.
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 6),
            child: DashedDivider(color: appColors(context).border),
          ),
          Text(
            'SAME FOR SONGS AND BIBLE PASSAGES',
            key: const ValueKey('lyrics-look-shared'),
            style: TextStyle(
              fontSize: 11,
              letterSpacing: 1.1,
              fontWeight: FontWeight.w600,
              color: appColors(context).muted,
            ),
          ),
          const SizedBox(height: 4),
          motion,
          ...why(
            'motion',
            'One setting keeps an older computer light, and a background that started and stopped moving between items would look like a fault.',
          ),
          ...chip,
          if (look.usesBand) ...[
            behindBand,
            Text(
              look.bandOnGreen
                  ? greenNote
                  : 'It is how the video mixer is wired, which does not change between items.',
              key: const ValueKey('lyrics-band-green-note'),
              style: muted,
            ),
          ],
        ],
      ],
    );
  }

  /// Choices as chips that wrap, for names too long for a segmented button
  /// at a large text size.
  Widget _chips(
    String key,
    String value,
    Map<String, String> options,
    LyricsLook Function(String v) change,
  ) => Wrap(
    key: ValueKey('lyrics-$key'),
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final e in options.entries)
        ChoiceChip(
          key: ValueKey('lyrics-$key-${e.key}'),
          label: Text(e.value),
          selected: value == e.key,
          showCheckmark: false,
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: const StadiumBorder(),
          onSelected: enabled ? (_) => _setLook(change(e.key)) : null,
        ),
    ],
  );

  Widget _segments(
    String key,
    String value,
    Map<String, String> options,
    LyricsLook Function(String v) change,
  ) => SegmentedButton<String>(
    key: ValueKey('lyrics-$key'),
    showSelectedIcon: false,
    style: const ButtonStyle(visualDensity: VisualDensity.compact),
    segments: [
      for (final e in options.entries)
        ButtonSegment(value: e.key, label: Text(e.value)),
    ],
    selected: {value},
    onSelectionChanged: enabled ? (v) => _setLook(change(v.single)) : null,
  );

  Future<void> _pickPicture() async {
    try {
      await c.lyrics.pickPicture(_editing);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is RuleError ? e.message : 'The picture could not be used.',
            ),
          ),
        );
      }
    }
  }
}

/// Slide cards in rows. Built by hand, not with a Wrap: every card in a
/// row is as tall as the tallest one, so the gaps between rows line up.
class LyricSlideRows extends StatelessWidget {
  final int count, columns;
  final double width, gap;
  final Widget Function(int index) card;
  const LyricSlideRows({
    super.key,
    required this.count,
    required this.columns,
    required this.width,
    required this.card,
    this.gap = 8,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var r = 0; r < count; r += columns) ...[
        if (r > 0) SizedBox(height: gap),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = r; i < r + columns; i++) ...[
                if (i > r) SizedBox(width: gap),
                SizedBox(width: width, child: i < count ? card(i) : null),
              ],
            ],
          ),
        ),
      ],
    ],
  );
}

/// A slide on the operator's grid: its name, number and words, ringed
/// while it is on the screens and dashed when it is next.
class LyricSlideCard extends StatelessWidget {
  final LyricSlide slide;
  final int number;
  final bool live, next;
  final VoidCallback? onTap;
  const LyricSlideCard({
    super.key,
    required this.slide,
    required this.number,
    this.live = false,
    this.next = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final live = colors.error;
    final border = this.live
        ? live
        : next
        ? colors.accent
        : colors.border;
    const cardStyle = TextStyle(fontSize: 13, height: 1.35);
    final words = [
      if (slide.title.isNotEmpty) slide.title,
      if (slide.text.isNotEmpty) slide.text,
      if (slide.detail.isNotEmpty) slide.detail,
    ].join('\n');
    return Semantics(
      selected: this.live,
      button: true,
      label:
          '${slide.label}, slide $number${this.live
              ? ', on the screens'
              : next
              ? ', next'
              : ''}',
      child: CustomPaint(
        foregroundPainter: next && !this.live ? _DashedBorder(border) : null,
        child: Material(
          color: colors.input,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: next && !this.live
                ? BorderSide.none
                : BorderSide(color: border, width: this.live ? 2 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 104),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              slide.label.toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                letterSpacing: .8,
                                fontWeight: FontWeight.w700,
                                color: colors.muted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (this.live)
                            Container(
                              key: const ValueKey('lyrics-on-screens-badge'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: live,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                'On screens',
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: readable(live),
                                ),
                              ),
                            )
                          else
                            Text(
                              '$number',
                              style: TextStyle(
                                fontSize: 11,
                                color: colors.muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    // A picture: the picture small, as the main screen
                    // shows it, and a caption under it.
                    if (slide.pic case final pic?) ...[
                      ExcludeSemantics(
                        child: AspectRatio(
                          aspectRatio: 16 / 9,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: SlidePictureView(
                              key: const ValueKey('lyrics-card-picture'),
                              pic: pic.toJson(),
                            ),
                          ),
                        ),
                      ),
                      if (slide.deck != null && slide.text.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          slide.text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: cardStyle,
                        ),
                      ],
                    ] else
                      // A slide of several verses has their numbers as small
                      // raised digits, as the screens draw them.
                      Text.rich(
                        lyricLine(words, cardStyle, number: colors.accent),
                        maxLines: 7,
                        overflow: TextOverflow.ellipsis,
                        style: cardStyle,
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

class _DashedBorder extends CustomPainter {
  final Color color;
  _DashedBorder(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(.75),
          const Radius.circular(10),
        ),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 9) {
        canvas.drawPath(
          metric.extractPath(d, math.min(d + 5, metric.length)),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}

/// A background in the picker: a small still copy with its name.
class LyricBackgroundTile extends StatelessWidget {
  final String id, name;
  final bool selected;
  final VoidCallback? onTap;
  const LyricBackgroundTile({
    super.key,
    required this.id,
    required this.name,
    this.selected = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    return Semantics(
      button: true,
      selected: selected,
      label: '$name background',
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Material(
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(
              color: selected ? colors.accent : colors.border,
              width: selected ? 2.5 : 1,
            ),
          ),
          child: InkWell(
            onTap: onTap,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ExcludeSemantics(child: thumb(id)),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: ColoredBox(
                    color: const Color(0x8c000000),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textScaler: TextScaler.noScaling,
                        style: const TextStyle(
                          fontSize: 10,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A still copy of background [id], cut to whatever box holds it.
  static Widget thumb(String id) {
    if (id.startsWith('photo:')) {
      final photo = lyricPhotoById(id.substring(6));
      if (photo != null) {
        return Image.asset(
          photo.thumbnail,
          fit: BoxFit.cover,
          gaplessPlayback: true,
        );
      }
    }
    if (id.startsWith('custom:') && LyricPictureSource.bytes != null) {
      return Image.memory(
        LyricPictureSource.bytes!,
        fit: BoxFit.cover,
        cacheWidth: 240,
      );
    }
    return CustomPaint(painter: LyricBackgroundPainter(id));
  }
}
