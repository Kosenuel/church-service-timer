import 'dart:async';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/library_list.dart';
import 'package:church_service_timer/lyrics/slide_editor.dart';
import 'package:church_service_timer/lyrics/plan_paste.dart';
import 'package:church_service_timer/lyrics/plan_print_page.dart';
import 'package:church_service_timer/lyrics/plan_templates_ui.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:church_service_timer/shared/app_menu.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/home_widgets.dart';
import 'package:church_service_timer/shared/row_drag.dart';
import 'package:church_service_timer/shared/ui_tools.dart';
import 'package:church_service_timer/shared/row_menu.dart';
import 'package:flutter/material.dart';

/// Says something short at the foot of the page, in place of any message
/// still showing, with Undo when there is something to undo.
void planSay(
  BuildContext context,
  String message, {
  VoidCallback? undo,
  Duration duration = appSnackDuration,
}) => showAppSnack(
  ScaffoldMessenger.of(context),
  appSnackBar(
    content: Text(message),
    duration: duration,
    action: undo == null
        ? null
        : SnackBarAction(
            key: const ValueKey('plan-undo'),
            label: 'Undo',
            onPressed: undo,
          ),
  ),
);

/// The icon of a kind of item, as the Library rows draw it.
IconData planKindIcon(String kind) => switch (kind) {
  'scripture' => Icons.menu_book_outlined,
  'announcement' => Icons.campaign_outlined,
  'sermon' => Icons.record_voice_over_outlined,
  'picture' => Icons.image_outlined,
  _ => Icons.music_note_outlined,
};

String _kindWords(String kind) => switch (kind) {
  'scripture' => 'Bible passage',
  'announcement' => 'Announcement',
  'sermon' => 'Sermon',
  'picture' => 'Picture',
  _ => 'Song',
};

/// How much room "Add from the Library" takes under the rows: the button
/// and the gap above it. The wide page takes it off the rows' own box, so
/// the slides under the plan stay where they were.
const planAddRowHeight = 48.0;

/// Asks the plan to put the keyboard on its first empty slot's Choose
/// button: from "Fill them first" when starting the service. If the page is
/// not showing, the next plan built answers.
class PlanFocus {
  PlanFocus._();
  static final requests = ValueNotifier<int>(0);
  static var _pending = false;

  static void request({bool pageShowing = true}) {
    _pending = !pageShowing;
    requests.value++;
  }

  static bool takePending() {
    final p = _pending;
    _pending = false;
    return p;
  }
}

/// Today's plan on the Slides page: the items of this service in order, one
/// line each, with up, down, a "more" menu and Send (and a drag handle on a
/// computer). A row's menu holds what is done less often: for a Bible
/// passage the next verse, the whole chapter and Save to Library, for the
/// rest Edit, and for all Remove. The panel's own menu, at the top right,
/// holds Paste the preacher's references, Save as a sermon and Clear the plan;
/// an empty plan keeps a Paste button in view for someone new to it. Under the
/// rows, "Add from the Library" chooses an item to put at the end.
class TodaysPlanPanel extends StatelessWidget {
  final AppController controller;

  /// Whether the controls are live (not locked, not paired away).
  final bool enabled;

  /// Draws the heading and the rows without a card around them, for use
  /// inside another card.
  final bool bare;

  /// Whether rows can be dragged (a computer with a mouse); the up and
  /// down buttons are always there.
  final bool drag;

  /// Whether the Next in plan button is part of the panel (the wide page);
  /// on a phone it is in the bar along the bottom.
  final bool showNext;

  /// The most height the rows take before they scroll inside the panel, so
  /// a long plan does not push the slides out of reach on a wide page. Null:
  /// all the rows show (a phone, whose page scrolls).
  final double? maxListHeight;
  const TodaysPlanPanel({
    super.key,
    required this.controller,
    this.enabled = true,
    this.bare = false,
    this.drag = false,
    this.showNext = false,
    this.maxListHeight,
  });

  /// The rows in a box of their own when the panel has a height limit.
  Widget _capped(Widget rows) => maxListHeight == null
      ? rows
      : ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxListHeight!),
          child: rows,
        );

  Future<void> _paste(BuildContext context) =>
      showPlanPasteDialog(context, controller);

  /// The plan's Bible passages, in order, each a Bible passage slide of a
  /// sermon: those found by search, saved ones from the Library and the
  /// Bible passage slides of a sermon in the plan. Pasted text from another
  /// translation has no verses to keep and is left out.
  static List<DeckSlide> planPassages(TodaysPlan plan) => [
    for (final e in plan.items)
      if (e.isPassage)
        DeckSlide.verse(e.passage)
      else if (plan.libraryItem(e) case final i?)
        if (i.kind == 'sermon')
          ...i.deck.where((s) => s.layout == 'verse')
        else if (i.kind == 'scripture' && i.verses.isNotEmpty)
          DeckSlide.verse(i),
  ];

  Future<void> _saveSermon(BuildContext context, TodaysPlan plan) async {
    await LibraryActions(context, controller).saveSermon(planPassages(plan));
  }

  Future<void> _templates(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ServiceTemplatesPage(app: controller),
    ),
  );

  /// The panel's menu: Start from a template, Save this plan as a template,
  /// Service templates, Paste the preacher's references, Save as a sermon
  /// (while the plan has a Bible passage to keep), Print or share the plan
  /// and Clear the plan.
  Widget _planMenu(BuildContext context, TodaysPlan plan) {
    final templates = controller.state.lyrics.templates;
    return PopupMenuButton<String>(
      key: const ValueKey('plan-menu'),
      tooltip: 'The plan’s menu',
      enabled: enabled,
      padding: EdgeInsets.zero,
      icon: const Icon(Icons.more_vert, size: 20),
      style: IconButton.styleFrom(
        visualDensity: VisualDensity.compact,
        minimumSize: const Size(32, 32),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onSelected: (v) {
        switch (v) {
          case 'start':
            unawaited(showStartTemplateDialog(context, controller));
          case 'save-template':
            unawaited(showSaveTemplateDialog(context, controller));
          case 'templates':
            unawaited(_templates(context));
          case 'print':
            unawaited(openPlanPrint(context, controller));
          case 'paste':
            unawaited(_paste(context));
          case 'sermon':
            unawaited(_saveSermon(context, plan));
          case 'clear':
            _clear(context, plan);
        }
      },
      itemBuilder: (ctx) => appMenuEntries<String>(ctx, [
        if (templates.isNotEmpty)
          const AppMenuAction(
            'start',
            'Start from a template…',
            key: ValueKey('plan-start-template'),
          ),
        const AppMenuAction(
          'save-template',
          'Save this plan as a template…',
          key: ValueKey('plan-save-template'),
        ),
        if (templates.isNotEmpty)
          const AppMenuAction(
            'templates',
            'Service templates…',
            key: ValueKey('plan-templates'),
          ),
        const AppMenuAction(
          'paste',
          'Paste the preacher’s references…',
          key: ValueKey('plan-paste'),
        ),
        if (planPassages(plan).isNotEmpty)
          const AppMenuAction(
            'sermon',
            'Save as a sermon…',
            key: ValueKey('plan-save-sermon'),
          ),
        const AppMenuAction(
          'print',
          'Print or share the plan…',
          key: ValueKey('plan-print'),
        ),
        const AppMenuAction(
          'clear',
          'Clear the plan',
          destructive: true,
          key: ValueKey('plan-clear'),
        ),
      ]),
    );
  }

  void _clear(BuildContext context, TodaysPlan plan) {
    final before = plan.clear();
    planSay(context, 'The plan is cleared.', undo: () => plan.restore(before));
  }

  @override
  Widget build(BuildContext context) => _PlanFocusScope(builder: _plan);

  /// The plan, with [firstEmpty] on the Choose button of its first empty
  /// slot.
  Widget _plan(BuildContext context, FocusNode firstEmpty) {
    final plan = TodaysPlan.of(controller);
    return ListenableBuilder(
      listenable: Listenable.merge([plan, controller]),
      builder: (context, _) {
        final colors = appColors(context);
        final items = plan.items;
        final firstEmptyNumber = plan.emptySlots.firstOrNull?.number;
        final upNext = plan.nextUp();
        final templates = controller.state.lyrics;
        final body = Column(
          key: const ValueKey('todays-plan'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      items.isEmpty
                          ? 'TODAY’S PLAN'
                          : 'TODAY’S PLAN · ${items.length}',
                      key: const ValueKey('plan-heading'),
                      style: sectionLabelStyle(context),
                    ),
                  ),
                  if (items.isNotEmpty) _planMenu(context, plan),
                ],
              ),
            ),
            if (plan.offersClear) _StaleNote(plan: plan, enabled: enabled),
            if (items.isNotEmpty &&
                (plan.from.isNotEmpty || plan.emptySlots.isNotEmpty))
              _FromLine(plan: plan),
            if (showNext && items.isNotEmpty) ...[
              PlanNextButton(
                controller: controller,
                enabled: enabled,
                keyHint: drag,
                gap: 10,
              ),
            ],
            if (items.isEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  templates.isEmpty
                      ? 'Nothing in today’s plan yet. Add songs and announcements with the plus button on their Library rows, and Bible passages from the search box. Or paste the preacher’s references.'
                      : 'Nothing in today’s plan yet. Start from a template, add songs with the plus button on their Library rows, or paste the preacher’s references.',
                  key: const ValueKey('plan-empty'),
                  style: TextStyle(color: colors.muted, fontSize: 13),
                ),
              ),
              // Once there is a plan the menu at the top right has these; an
              // empty plan keeps them in view, for someone who has not found
              // the menu yet. The default template is offered first, never
              // applied by itself.
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (templates.defaultTemplate case final t?)
                    FilledButton(
                      key: const ValueKey('plan-start-default'),
                      onPressed: enabled
                          ? () => startPlanFrom(context, controller, t)
                          : null,
                      child: Text(
                        'Start from ${t.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (templates.templates.isNotEmpty)
                    OutlinedButton(
                      key: const ValueKey('plan-start-template'),
                      onPressed: enabled
                          ? () => showStartTemplateDialog(context, controller)
                          : null,
                      child: Text(
                        templates.defaultTemplate == null
                            ? 'Start from a template…'
                            : 'Other templates…',
                      ),
                    ),
                  OutlinedButton.icon(
                    key: const ValueKey('plan-paste'),
                    onPressed: enabled ? () => _paste(context) : null,
                    icon: const Icon(Icons.content_paste, size: 18),
                    label: const Text('Paste the preacher’s references'),
                  ),
                ],
              ),
            ] else
              _capped(
                ReorderableListView.builder(
                  key: const ValueKey('plan-list'),
                  shrinkWrap: true,
                  physics: maxListHeight == null
                      ? const NeverScrollableScrollPhysics()
                      : null,
                  buildDefaultDragHandles: false,
                  proxyDecorator: dragProxy,
                  itemCount: items.length,
                  onReorderItem: plan.reorder,
                  itemBuilder: (context, i) {
                    final e = items[i];
                    return PlanRow(
                      key: ValueKey('plan-${e.number}'),
                      plan: plan,
                      entry: e,
                      index: i,
                      count: items.length,
                      isNext: upNext?.number == e.number,
                      controller: controller,
                      enabled: enabled,
                      drag: drag && enabled,
                      scrollIntoView: maxListHeight != null,
                      chooseFocus: e.number == firstEmptyNumber
                          ? firstEmpty
                          : null,
                    );
                  },
                ),
              ),
            const SizedBox(height: 8),
            _AddFromLibrary(controller: controller, enabled: enabled),
          ],
        );
        return bare ? body : AppPanel(child: body);
      },
    );
  }
}

/// Holds the focus node of the first empty slot's Choose button, and moves
/// the keyboard to it when [PlanFocus] asks.
class _PlanFocusScope extends StatefulWidget {
  final Widget Function(BuildContext context, FocusNode firstEmpty) builder;
  const _PlanFocusScope({required this.builder});

  @override
  State<_PlanFocusScope> createState() => _PlanFocusScopeState();
}

class _PlanFocusScopeState extends State<_PlanFocusScope> {
  final _firstEmpty = FocusNode(debugLabel: 'first empty slot');

  @override
  void initState() {
    super.initState();
    PlanFocus.requests.addListener(_requested);
    if (PlanFocus.takePending()) _focusSoon();
  }

  @override
  void dispose() {
    PlanFocus.requests.removeListener(_requested);
    _firstEmpty.dispose();
    super.dispose();
  }

  void _requested() {
    if (!mounted) return;
    PlanFocus.takePending();
    _focusSoon();
  }

  /// Once the page has been laid out: scroll the button into view and put
  /// the keyboard on it. A plan with no empty slot has nothing to focus.
  void _focusSoon() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final at = _firstEmpty.context;
    if (!mounted || at == null) return;
    unawaited(Scrollable.ensureVisible(at).catchError((_) {}));
    _firstEmpty.requestFocus();
  });

  @override
  Widget build(BuildContext context) => widget.builder(context, _firstEmpty);
}

/// "Add from the Library": opens the chooser of every kind of item, to put
/// one at the end of the plan. Under the rows, or under the buttons of the
/// empty plan.
class _AddFromLibrary extends StatelessWidget {
  final AppController controller;
  final bool enabled;
  const _AddFromLibrary({required this.controller, required this.enabled});

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    key: const ValueKey('plan-add'),
    // A little lower than the other buttons, so the empty plan, whose box
    // does not scroll, still fits a laptop screen with the slides under it.
    style: OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(40),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    onPressed: enabled
        ? () => showAddFromLibraryDialog(context, controller)
        : null,
    icon: const Icon(Icons.add, size: 18),
    label: const Text('Add from the Library'),
  );
}

/// "From Sunday morning · 2 slots are still empty": the template the plan
/// was started from, and the slots not filled yet (which are skipped by
/// Next in plan, as there is nothing to show).
class _FromLine extends StatelessWidget {
  final TodaysPlan plan;
  const _FromLine({required this.plan});

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final empty = plan.emptySlots.length;
    return Padding(
      key: const ValueKey('plan-from'),
      padding: const EdgeInsets.only(bottom: 8),
      child: Text.rich(
        TextSpan(
          style: TextStyle(color: colors.muted, fontSize: 12),
          children: [
            if (plan.from.isNotEmpty) ...[
              const TextSpan(text: 'From '),
              TextSpan(
                text: plan.from,
                style: TextStyle(
                  color: colors.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (plan.from.isNotEmpty && empty > 0) const TextSpan(text: ' · '),
            if (empty > 0)
              TextSpan(
                text: empty == 1
                    ? '1 slot is still empty'
                    : '$empty slots are still empty',
                style: TextStyle(color: colors.warning),
              ),
          ],
        ),
        maxLines: 2,
      ),
    );
  }
}

/// "This plan is from Sunday 22 Nov": offered once a service starts on a
/// later day than the plan was made for. Nothing is cleared without a tap.
class _StaleNote extends StatelessWidget {
  final TodaysPlan plan;
  final bool enabled;
  const _StaleNote({required this.plan, required this.enabled});

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    return Container(
      key: const ValueKey('plan-stale'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.warning.withValues(alpha: .6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'This plan is from ${planDayName(plan.day)}. Start fresh for today’s service?',
            style: TextStyle(color: colors.text, fontSize: 13),
          ),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                key: const ValueKey('plan-stale-clear'),
                onPressed: enabled
                    ? () {
                        final before = plan.clear();
                        planSay(
                          context,
                          'The plan is cleared.',
                          undo: () => plan.restore(before),
                        );
                      }
                    : null,
                child: const Text('Clear the plan'),
              ),
              TextButton(
                key: const ValueKey('plan-stale-keep'),
                onPressed: enabled ? plan.keepForToday : null,
                child: const Text('Keep it for today'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One item of the plan, on one line: the drag dots (a computer), its number
/// (a tick once done), the kind's icon, the title over one grey line, NEXT
/// when it is the one Next in plan would send, then up, down, "more" and
/// Send. The buttons never wrap under the words: when the row is tight the
/// title gives way (with the whole title as a tooltip), and on a narrow
/// phone up and down move into the "more" menu (a press and hold still
/// drags the row).
class PlanRow extends StatelessWidget {
  final TodaysPlan plan;
  final PlanEntry entry;

  /// Its place (from 0) among [count] items.
  final int index, count;

  /// Whether Next in plan would send it.
  final bool isNext;
  final AppController controller;
  final bool enabled, drag;

  /// Whether the row scrolls itself into view in a box of its own when it
  /// goes on the screens.
  final bool scrollIntoView;

  /// The focus of the Choose button of an empty slot, for "Fill them first"
  /// to put the keyboard on.
  final FocusNode? chooseFocus;
  const PlanRow({
    super.key,
    required this.plan,
    required this.entry,
    required this.index,
    required this.count,
    required this.isNext,
    required this.controller,
    required this.enabled,
    required this.drag,
    this.scrollIntoView = false,
    this.chooseFocus,
  });

  Future<void> _extend(BuildContext context, {bool whole = false}) async {
    final messenger = ScaffoldMessenger.of(context);
    final problem = await plan.extend(entry.number, wholeChapter: whole);
    if (problem != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(problem)));
    }
  }

  Future<void> _save(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final message = await plan.saveToLibrary(entry.number);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _remove(BuildContext context, String title) {
    final at = plan.remove(entry.number);
    if (at == null) return;
    planSay(
      context,
      'Removed “$title” from the plan.',
      undo: () => plan.putBack(entry, at),
    );
  }

  /// Opens the Library item's editor, as Edit on the Slides page does.
  Future<void> _edit(BuildContext context, LyricItem item) async {
    final saved = await openLyricEditor(context, controller, item: item);
    if (saved != null) {
      controller.lyrics.selectedId = saved.id;
      controller.notifyChanged();
    }
  }

  /// The grey line: what it is, or the first words of a passage; for a
  /// suggestion from the listener, why it is there instead.
  String _detail(LyricItem? item) {
    final look = controller.lyrics.look;
    if (entry.isEmptySlot) return '${entry.slotLabel} · not chosen yet';
    // A filled slot says which: "Worship song 2 · Joseph Scriven · 3 slides".
    final slot = entry.slot.isEmpty ? '' : '${entry.slot} · ';
    if (entry.inLibrary) {
      // A sermon says what it is: "Sermon · Pastor Samuel · 9 slides".
      return slot +
          (item?.kind == 'sermon'
              ? 'Sermon · ${item!.summaryFor(look.cutModeFor(item))}'
              : item?.summaryFor(look.cutModeFor(item)) ?? '');
    }
    return entry.preview;
  }

  Future<void> _choose(BuildContext context) =>
      showChooseForSlotDialog(context, controller, entry);

  void _emptySlot(BuildContext context) {
    final before = entry;
    plan.emptySlot(entry.number);
    planSay(
      context,
      'Emptied the slot “${entry.slotLabel}”.',
      undo: () => plan.restoreRow(before),
    );
  }

  /// Why a passage is in the plan, when it was not just searched for.
  String? get _source {
    final from = switch (entry.source) {
      'search' => null,
      'listening' => 'Suggested while listening',
      final other => 'From $other',
    };
    if (entry.heardAs == null && from == null) return null;
    return [
      ?from,
      if (entry.heardAs != null) 'heard as “${entry.heardAs}”',
    ].join(' · ');
  }

  /// The text scale of the buttons and the tag: the reader's, up to 1.3, so a
  /// button never takes the row from the words.
  TextScaler _capped(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);

  /// The entries of the three-dot menu, which a right-click on the row
  /// opens too. [moves] puts Move up and Move down in it (a narrow row).
  List<PopupMenuEntry<String>> _menuEntries(
    BuildContext ctx, {
    required LyricItem? item,
    required bool moves,
  }) {
    final segments = programSegmentNames(controller.state.session).isNotEmpty;
    return appMenuEntries<String>(ctx, [
      if (moves) ...[
        AppMenuAction(
          'up',
          'Move up',
          enabled: index > 0,
          key: ValueKey('plan-up-${entry.number}'),
        ),
        AppMenuAction(
          'down',
          'Move down',
          enabled: index < count - 1,
          key: ValueKey('plan-down-${entry.number}'),
        ),
      ],
      if (entry.isEmptySlot)
        AppMenuAction(
          'choose',
          '${chooseWords(entry.slotKind)}…',
          key: ValueKey('plan-choose-menu-${entry.number}'),
        )
      else if (entry.slotKind.isNotEmpty) ...[
        AppMenuAction(
          'choose',
          'Change ${planKindName(entry.slotKind).toLowerCase()}…',
          key: ValueKey('plan-change-${entry.number}'),
        ),
        AppMenuAction(
          'unfill',
          'Empty this slot',
          key: ValueKey('plan-unfill-${entry.number}'),
        ),
      ],
      if (entry.isPassage) ...[
        AppMenuAction(
          'next',
          '+ next verse',
          key: ValueKey('plan-next-${entry.number}'),
        ),
        AppMenuAction(
          'chapter',
          'Whole chapter',
          key: ValueKey('plan-chapter-${entry.number}'),
        ),
        AppMenuAction(
          'save',
          entry.saved ? 'In Library' : 'Save to Library',
          enabled: !entry.saved,
          key: ValueKey('plan-save-${entry.number}'),
        ),
      ] else if (item != null)
        AppMenuAction(
          'edit',
          'Edit',
          key: ValueKey('plan-edit-${entry.number}'),
        ),
      AppMenuAction(
        'notes',
        entry.hasNotes ? 'Stage notes…' : 'Stage note…',
        enabled: !entry.isEmptySlot,
        key: ValueKey('plan-notes-${entry.number}'),
      ),
      AppMenuAction(
        'lead',
        'Who leads…',
        key: ValueKey('plan-lead-${entry.number}'),
      ),
      if (segments || entry.segment.isNotEmpty)
        AppMenuAction(
          'segment',
          'Program segment…',
          key: ValueKey('plan-segment-${entry.number}'),
        ),
      AppMenuAction(
        'remove',
        'Remove from the plan',
        destructive: true,
        key: ValueKey('plan-remove-${entry.number}'),
      ),
    ]);
  }

  /// What the menu's [v] does, from the button or from a right-click.
  void _selected(
    BuildContext context,
    String v, {
    required String title,
    required LyricItem? item,
  }) {
    switch (v) {
      case 'up':
        plan.move(entry.number, -1);
      case 'down':
        plan.move(entry.number, 1);
      case 'next':
        unawaited(_extend(context));
      case 'chapter':
        unawaited(_extend(context, whole: true));
      case 'save':
        unawaited(_save(context));
      case 'edit':
        if (item != null) unawaited(_edit(context, item));
      case 'choose':
        unawaited(_choose(context));
      case 'unfill':
        _emptySlot(context);
      case 'notes':
        unawaited(showStageNotesDialog(context, controller, entry));
      case 'lead':
        unawaited(showWhoLeadsDialog(context, controller, entry));
      case 'segment':
        unawaited(showSegmentDialog(context, controller, entry));
      case 'remove':
        _remove(context, title);
    }
  }

  Widget _menu(
    BuildContext context, {
    required String title,
    required LyricItem? item,
    required bool moves,
  }) {
    return PopupMenuButton<String>(
      key: ValueKey('plan-more-${entry.number}'),
      tooltip: 'More for “$title”',
      enabled: enabled,
      padding: EdgeInsets.zero,
      icon: const Icon(Icons.more_vert, size: 20),
      style: IconButton.styleFrom(
        visualDensity: VisualDensity.compact,
        minimumSize: const Size(30, 32),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onSelected: (v) => _selected(context, v, title: title, item: item),
      itemBuilder: (ctx) => _menuEntries(ctx, item: item, moves: moves),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final item = plan.itemOf(entry);
    final title = plan.titleOf(entry);
    final onScreens = plan.isOnScreens(entry);
    final done = entry.shown && !onScreens;
    final empty = entry.isEmptySlot;
    final kind =
        item?.kind ??
        (entry.slotKind.isNotEmpty ? entry.slotKind : 'scripture');
    final status = onScreens
        ? 'On the screens'
        : done
        ? 'Done'
        : null;
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    // Large text: the words may take two lines, so the row grows, not the
    // buttons.
    final lines = scale > 1.3 ? 2 : 1;
    final source = _source;
    final grey = [
      ?status,
      source ?? _detail(item),
    ].where((s) => s.isNotEmpty).join(' · ');

    final showTag = isNext && !onScreens;
    final tag = showTag
        ? Text(
            'NEXT',
            key: ValueKey('plan-next-tag-${entry.number}'),
            textScaler: _capped(context),
            style: TextStyle(
              fontSize: 10,
              letterSpacing: 1,
              fontWeight: FontWeight.w700,
              color: colors.accent,
            ),
          )
        : null;
    // Large text: the tag goes in front of the grey line instead of taking a
    // share of the title's width, and the kind's icon is left out (the row
    // still says what it is to a screen reader).
    final big = scale > 1.3;
    final tagInGrey = tag != null && big;

    Widget lead() => ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 22),
      child: done
          ? Icon(
              Icons.check_circle_outline,
              size: 18,
              color: colors.success,
              semanticLabel: 'Done',
            )
          : Text(
              '${index + 1}',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: onScreens ? colors.accent : colors.muted,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
    );

    // In front of the grey line: the program segment (with its time when
    // the program loaded has it) and a mark when the row has a stage note.
    final time = entry.segment.isEmpty
        ? null
        : segmentStartTimes(
            controller.state.session,
            controller.state.clockFormat,
          )[entry.segment];
    final greyStyle = TextStyle(
      fontSize: 12,
      color: onScreens ? colors.accent : colors.muted,
    );
    final greyKey = source == null
        ? null
        : ValueKey('plan-source-${entry.number}');
    // Plain words when there is nothing in front of them.
    final greyText = entry.segment.isEmpty && !entry.hasNotes
        ? Text(
            grey,
            key: greyKey,
            maxLines: lines,
            overflow: TextOverflow.ellipsis,
            style: greyStyle,
          )
        : Text.rich(
            TextSpan(
              children: [
                if (entry.segment.isNotEmpty)
                  TextSpan(
                    text: '${[entry.segment, ?time].join(' · ')} · ',
                    style: TextStyle(
                      color: colors.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                if (entry.hasNotes)
                  TextSpan(
                    text: '✎ Note · ',
                    style: TextStyle(color: colors.warning),
                  ),
                TextSpan(text: grey),
              ],
            ),
            key: greyKey,
            maxLines: lines,
            overflow: TextOverflow.ellipsis,
            style: greyStyle,
          );

    Widget moveButton({required bool up}) => IconButton(
      key: ValueKey('plan-${up ? 'up' : 'down'}-${entry.number}'),
      tooltip: 'Move “$title” ${up ? 'up' : 'down'}',
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 28, height: 32),
      padding: EdgeInsets.zero,
      icon: Icon(
        up ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
        size: 22,
      ),
      onPressed: enabled && (up ? index > 0 : index < count - 1)
          ? () => plan.move(entry.number, up ? -1 : 1)
          : null,
    );

    final sendStyle = FilledButton.styleFrom(
      visualDensity: VisualDensity.compact,
      minimumSize: const Size(0, 32),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    final send = empty
        ? OutlinedButton(
            key: ValueKey('plan-choose-${entry.number}'),
            focusNode: chooseFocus,
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 32),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: enabled ? () => _choose(context) : null,
            child: Text('Choose', semanticsLabel: chooseWords(entry.slotKind)),
          )
        : done
        ? FilledButton.tonal(
            key: ValueKey('plan-send-${entry.number}'),
            style: sendStyle,
            onPressed: enabled ? () => plan.send(entry.number) : null,
            child: const Text('Send'),
          )
        : FilledButton(
            key: ValueKey('plan-send-${entry.number}'),
            style: sendStyle,
            onPressed: enabled ? () => plan.send(entry.number) : null,
            child: const Text('Send'),
          );

    return _ScrollIntoView(
      active: scrollIntoView && onScreens,
      child: Semantics(
        container: true,
        label:
            '${index + 1} of $count, ${_kindWords(kind)}, $title${empty ? ', not chosen yet' : ''}${status == null ? '' : ', $status'}${isNext ? ', next in the plan' : ''}',
        // Room for up and down beside the words; below this they go into
        // the menu, and the title keeps a readable share. The row's own
        // padding and border (16) are not room.
        child: LayoutBuilder(
          builder: (context, space) {
            final moves =
                space.maxWidth - 16 >=
                (drag ? 350 : 340) + 130 * (scale - 1).clamp(0, 1);
            return RightClickMenu<String>(
              enabled: enabled,
              itemBuilder: (ctx) =>
                  _menuEntries(ctx, item: item, moves: !moves),
              onSelected: (v) =>
                  _selected(context, v, title: title, item: item),
              semanticLabel: 'More for “$title”',
              child: RowDrag(
                index: index,
                enabled: enabled,
                child: Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  padding: const EdgeInsets.fromLTRB(8, 5, 6, 5),
                  decoration: BoxDecoration(
                    color: onScreens
                        ? colors.accent.withValues(alpha: .14)
                        : null,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: onScreens
                          ? colors.accent
                          : empty
                          ? colors.accent.withValues(alpha: .45)
                          : colors.border,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (drag)
                        NoRowDrag(
                          child: ReorderableDragStartListener(
                            index: index,
                            child: Tooltip(
                              message: 'Drag to move “$title”',
                              excludeFromSemantics: true,
                              child: MouseRegion(
                                cursor: SystemMouseCursors.grab,
                                child: Icon(
                                  Icons.drag_indicator,
                                  key: ValueKey('plan-drag-${entry.number}'),
                                  size: 20,
                                  color: colors.muted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      lead(),
                      const SizedBox(width: 4),
                      if (!big || moves) ...[
                        Icon(
                          planKindIcon(kind),
                          size: 18,
                          color: colors.muted,
                          semanticLabel: _kindWords(kind),
                        ),
                        const SizedBox(width: 8),
                      ] else
                        const SizedBox(width: 4),
                      Expanded(
                        child: Tooltip(
                          message: title,
                          excludeFromSemantics: true,
                          triggerMode: TooltipTriggerMode.manual,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                empty ? chooseWords(entry.slotKind) : title,
                                maxLines: lines,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: done
                                      ? colors.muted
                                      : entry.inLibrary
                                      ? colors.text
                                      : colors.accent,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (tagInGrey)
                                Row(
                                  children: [
                                    tag,
                                    const SizedBox(width: 6),
                                    Expanded(child: greyText),
                                  ],
                                )
                              else
                                greyText,
                            ],
                          ),
                        ),
                      ),
                      if (tag != null && !tagInGrey) ...[
                        const SizedBox(width: 6),
                        tag,
                      ],
                      const SizedBox(width: 4),
                      NoRowDrag(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (moves) ...[
                              moveButton(up: true),
                              moveButton(up: false),
                            ],
                            _menu(
                              context,
                              title: title,
                              item: item,
                              moves: !moves,
                            ),
                            const SizedBox(width: 2),
                            MediaQuery(
                              data: MediaQuery.of(
                                context,
                              ).copyWith(textScaler: _capped(context)),
                              child: send,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// "Next in plan: Amazing Grace": puts the next item of the plan that has not
/// been shown yet on the screens. When everything has been shown it says
/// "End of the plan" and is off; an empty plan draws nothing. The N key does
/// the same.
class PlanNextButton extends StatelessWidget {
  final AppController controller;
  final bool enabled;

  /// Whether to show the key beside it (a computer).
  final bool keyHint;

  /// Space left under it while it shows.
  final double gap;
  const PlanNextButton({
    super.key,
    required this.controller,
    this.enabled = true,
    this.keyHint = false,
    this.gap = 0,
  });

  @override
  Widget build(BuildContext context) {
    final plan = TodaysPlan.of(controller);
    return ListenableBuilder(
      listenable: Listenable.merge([plan, controller]),
      builder: (context, _) {
        final next = plan.nextUp();
        if (plan.items.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: EdgeInsets.only(bottom: gap),
          child: FilledButton.tonalIcon(
            key: const ValueKey('plan-next-in-plan'),
            style: FilledButton.styleFrom(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            ),
            onPressed: enabled && next != null
                ? () => plan.send(next.number)
                : null,
            icon: const Icon(Icons.skip_next, size: 20),
            label: Row(
              children: [
                Expanded(
                  child: Text(
                    next == null
                        ? 'End of the plan'
                        : 'Next in plan: ${plan.titleOf(next)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (keyHint && next != null) ...[
                  const SizedBox(width: 8),
                  ExcludeSemantics(
                    child: Text(
                      'N',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: DefaultTextStyle.of(
                          context,
                        ).style.color?.withValues(alpha: .66),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Scrolls its child into view in the scrolling box it is in, when [active]
/// turns on: the row of the plan that has just gone on the screens, so it
/// is not left out of sight in a long plan.
class _ScrollIntoView extends StatefulWidget {
  final bool active;
  final Widget child;
  const _ScrollIntoView({required this.active, required this.child});

  @override
  State<_ScrollIntoView> createState() => _ScrollIntoViewState();
}

class _ScrollIntoViewState extends State<_ScrollIntoView> {
  @override
  void didUpdateWidget(_ScrollIntoView old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _show();
  }

  @override
  void initState() {
    super.initState();
    if (widget.active) _show();
  }

  void _show() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    unawaited(
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 200),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ).catchError((_) {}),
    );
  });

  @override
  Widget build(BuildContext context) => widget.child;
}
