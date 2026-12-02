import 'dart:async';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/library_list.dart';
import 'package:church_service_timer/lyrics/slide_editor.dart';
import 'package:church_service_timer/lyrics/plan_paste.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:church_service_timer/shared/app_menu.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/home_widgets.dart';
import 'package:church_service_timer/shared/row_drag.dart';
import 'package:church_service_timer/shared/ui_tools.dart';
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
  _ => Icons.music_note_outlined,
};

String _kindWords(String kind) => switch (kind) {
  'scripture' => 'Bible passage',
  'announcement' => 'Announcement',
  'sermon' => 'Sermon',
  _ => 'Song',
};

/// Today's plan on the Slides page: the items of this service in order, one
/// line each, with up, down, a "more" menu and Send (and a drag handle on a
/// computer). A row's menu holds what is done less often: for a Bible
/// passage the next verse, the whole chapter and Save to Library, for the
/// rest Edit, and for all Remove. The panel's own menu, at the top right,
/// holds Paste the preacher's references, Save as a sermon and Clear the plan;
/// an empty plan keeps a Paste button in view for someone new to it.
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
      if (!e.inLibrary)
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

  /// The panel's menu: Paste the preacher's references, Save as a sermon
  /// (while the plan has a Bible passage to keep) and Clear the plan.
  Widget _planMenu(BuildContext context, TodaysPlan plan) {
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
          case 'paste':
            unawaited(_paste(context));
          case 'sermon':
            unawaited(_saveSermon(context, plan));
          case 'clear':
            _clear(context, plan);
        }
      },
      itemBuilder: (ctx) => appMenuEntries<String>(ctx, [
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
  Widget build(BuildContext context) {
    final plan = TodaysPlan.of(controller);
    return ListenableBuilder(
      listenable: Listenable.merge([plan, controller]),
      builder: (context, _) {
        final colors = appColors(context);
        final items = plan.items;
        final upNext = plan.nextUp();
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
                  'Nothing in today’s plan yet. Add songs and announcements with the plus button on their Library rows, and Bible passages from the search box. Or paste the preacher’s references.',
                  key: const ValueKey('plan-empty'),
                  style: TextStyle(color: colors.muted, fontSize: 13),
                ),
              ),
              // Once there is a plan the menu at the top right has this; an
              // empty plan keeps it in view, for someone who has not found
              // the menu yet.
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const ValueKey('plan-paste'),
                  onPressed: enabled ? () => _paste(context) : null,
                  icon: const Icon(Icons.content_paste, size: 18),
                  label: const Text('Paste the preacher’s references'),
                ),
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
                    );
                  },
                ),
              ),
          ],
        );
        return bare ? body : AppPanel(child: body);
      },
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
    final mode = controller.lyrics.look.versesPerSlide;
    if (entry.inLibrary) {
      // A sermon says what it is: "Sermon · Pastor Samuel · 9 slides".
      return item?.kind == 'sermon'
          ? 'Sermon · ${item!.summaryFor(mode)}'
          : item?.summaryFor(mode) ?? '';
    }
    return entry.preview;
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
      onSelected: (v) {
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
          case 'remove':
            _remove(context, title);
        }
      },
      itemBuilder: (ctx) => appMenuEntries<String>(ctx, [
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
        if (!entry.inLibrary) ...[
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
          'remove',
          'Remove from the plan',
          destructive: true,
          key: ValueKey('plan-remove-${entry.number}'),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final item = plan.itemOf(entry);
    final title = plan.titleOf(entry);
    final onScreens = plan.isOnScreens(entry);
    final done = entry.shown && !onScreens;
    final kind = item?.kind ?? 'scripture';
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

    final greyText = Text(
      grey,
      key: source == null ? null : ValueKey('plan-source-${entry.number}'),
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12,
        color: onScreens ? colors.accent : colors.muted,
      ),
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
    final send = done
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
            '${index + 1} of $count, ${_kindWords(kind)}, $title${status == null ? '' : ', $status'}${isNext ? ', next in the plan' : ''}',
        child: RowDrag(
          index: index,
          enabled: enabled,
          child: Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.fromLTRB(8, 5, 6, 5),
            decoration: BoxDecoration(
              color: onScreens ? colors.accent.withValues(alpha: .14) : null,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: onScreens ? colors.accent : colors.border,
              ),
            ),
            child: LayoutBuilder(
              builder: (context, space) {
                // Room for up and down beside the words; below this they
                // go into the menu, and the title keeps a readable share.
                final moves =
                    space.maxWidth >=
                    (drag ? 350 : 340) + 130 * (scale - 1).clamp(0, 1);
                return Row(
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
                              title,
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
                );
              },
            ),
          ),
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
