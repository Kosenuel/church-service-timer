import 'dart:async';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/library_list.dart';
import 'package:church_service_timer/lyrics/plan_paste.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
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
  _ => Icons.music_note_outlined,
};

String _kindWords(String kind) => switch (kind) {
  'scripture' => 'Bible passage',
  'announcement' => 'Announcement',
  _ => 'Song',
};

/// Today's plan on the Slides page: the items of this service in order,
/// each with Send, up and down (and a drag handle on a computer) and
/// remove; Bible passages found by search also have a way to take in the
/// next verse or the whole chapter, and Save to Library. Under them Paste
/// the preacher's references and Clear the plan.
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

  /// The plan's Bible passages, in order, as a set's passages are: those
  /// found by search, saved ones from the Library and the passages of a
  /// set. Pasted text from another translation has no verses to keep and
  /// is left out.
  static List<LyricItem> planPassages(TodaysPlan plan) => [
    for (final e in plan.items)
      if (!e.inLibrary)
        e.passage
      else if (plan.libraryItem(e) case final i?)
        if (i.kind == 'set')
          ...i.passages
        else if (i.kind == 'scripture' && i.verses.isNotEmpty)
          i,
  ];

  Future<void> _saveSet(BuildContext context, TodaysPlan plan) async {
    await LibraryActions(context, controller).saveSet(planPassages(plan));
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
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                items.isEmpty
                    ? 'TODAY’S PLAN'
                    : 'TODAY’S PLAN · ${items.length}',
                key: const ValueKey('plan-heading'),
                style: sectionLabelStyle(context),
              ),
            ),
            if (plan.offersClear) _StaleNote(plan: plan, enabled: enabled),
            if (showNext && upNext != null) ...[
              PlanNextButton(
                controller: controller,
                enabled: enabled,
                keyHint: drag,
                gap: 10,
              ),
            ],
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  'Nothing in today’s plan yet. Add songs and announcements with the plus button on their Library rows, and Bible passages from the search box. Or paste the preacher’s references.',
                  key: const ValueKey('plan-empty'),
                  style: TextStyle(color: colors.muted, fontSize: 13),
                ),
              )
            else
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
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('plan-paste'),
                    onPressed: enabled ? () => _paste(context) : null,
                    icon: const Icon(Icons.content_paste, size: 18),
                    label: const Text('Paste the preacher’s references'),
                  ),
                  if (planPassages(plan).isNotEmpty)
                    TextButton(
                      key: const ValueKey('plan-save-set'),
                      onPressed: enabled ? () => _saveSet(context, plan) : null,
                      child: const Text('Save as a set'),
                    ),
                  if (items.isNotEmpty)
                    TextButton(
                      key: const ValueKey('plan-clear'),
                      onPressed: enabled ? () => _clear(context, plan) : null,
                      child: const Text('Clear the plan'),
                    ),
                ],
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

/// One item of the plan.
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

  /// The second line: what it is, or the first words of a passage.
  String _detail(LyricItem? item) {
    final mode = controller.lyrics.look.versesPerSlide;
    if (entry.inLibrary) return item?.summaryFor(mode) ?? '';
    return entry.preview;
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
    final from = switch (entry.source) {
      'search' => null,
      'listening' => 'Suggested while listening',
      final other => 'From $other',
    };
    final small = TextStyle(fontSize: 12, color: colors.muted);
    final compactButtons = ButtonStyle(
      visualDensity: VisualDensity.compact,
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      ),
      textStyle: WidgetStatePropertyAll(
        Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 13),
      ),
    );
    final sendButton = NoRowDrag(
      child: FilledButton(
        key: ValueKey('plan-send-${entry.number}'),
        style: FilledButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 14),
        ),
        onPressed: enabled ? () => plan.send(entry.number) : null,
        child: const Text('Send'),
      ),
    );
    // Up and down: side by side under the words on a phone, one above the
    // other beside them where there is room.
    List<Widget> moves({required bool stacked}) {
      final size = stacked ? 26.0 : 34.0;
      final box = BoxConstraints.tightFor(
        width: stacked ? 30 : size,
        height: size,
      );
      return [
        NoRowDrag(
          child: IconButton(
            key: ValueKey('plan-up-${entry.number}'),
            tooltip: 'Move “$title” up',
            visualDensity: VisualDensity.compact,
            constraints: box,
            padding: EdgeInsets.zero,
            icon: Icon(Icons.keyboard_arrow_up, size: stacked ? 20 : 22),
            onPressed: enabled && index > 0
                ? () => plan.move(entry.number, -1)
                : null,
          ),
        ),
        NoRowDrag(
          child: IconButton(
            key: ValueKey('plan-down-${entry.number}'),
            tooltip: 'Move “$title” down',
            visualDensity: VisualDensity.compact,
            constraints: box,
            padding: EdgeInsets.zero,
            icon: Icon(Icons.keyboard_arrow_down, size: stacked ? 20 : 22),
            onPressed: enabled && index < count - 1
                ? () => plan.move(entry.number, 1)
                : null,
          ),
        ),
      ];
    }

    final remove = NoRowDrag(
      child: IconButton(
        key: ValueKey('plan-remove-${entry.number}'),
        tooltip: 'Remove “$title” from the plan',
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints.tightFor(width: 30, height: 34),
        padding: EdgeInsets.zero,
        icon: const Icon(Icons.close, size: 18),
        onPressed: enabled ? () => _remove(context, title) : null,
      ),
    );
    Widget lead() => SizedBox(
      width: 22,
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
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: entry.inLibrary ? colors.text : colors.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (isNext && !onScreens)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  'NEXT',
                  key: ValueKey('plan-next-tag-${entry.number}'),
                  style: TextStyle(
                    fontSize: 10,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w700,
                    color: colors.accent,
                  ),
                ),
              ),
          ],
        ),
        Text(
          [?status, _detail(item)].where((s) => s.isNotEmpty).join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            color: onScreens ? colors.accent : colors.muted,
          ),
        ),
        if (entry.heardAs != null || from != null)
          Text(
            [
              ?from,
              if (entry.heardAs != null) 'heard as “${entry.heardAs}”',
            ].join(' · '),
            key: ValueKey('plan-source-${entry.number}'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: small.copyWith(fontStyle: FontStyle.italic),
          ),
      ],
    );
    return _ScrollIntoView(
      active: scrollIntoView && onScreens,
      child: Semantics(
        container: true,
        label:
            '${index + 1} of $count, ${_kindWords(kind)}, $title${status == null ? '' : ', $status'}',
        child: Opacity(
          opacity: done ? .62 : 1,
          child: RowDrag(
            index: index,
            enabled: enabled,
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(8, 8, 4, 6),
              decoration: BoxDecoration(
                color: onScreens ? colors.accent.withValues(alpha: .14) : null,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: onScreens
                      ? colors.accent
                      : isNext
                      ? colors.accent.withValues(alpha: .5)
                      : colors.border,
                ),
              ),
              child: LayoutBuilder(
                builder: (context, space) {
                  // A phone, or large text: the buttons go under the words.
                  final narrow = space.maxWidth < 340;
                  final head = Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (drag)
                        NoRowDrag(
                          child: ReorderableDragStartListener(
                            index: index,
                            child: Tooltip(
                              message: 'Drag to move “$title”',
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
                      const SizedBox(width: 6),
                      Icon(
                        planKindIcon(kind),
                        size: 18,
                        color: colors.muted,
                        semanticLabel: _kindWords(kind),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: words),
                      if (!narrow) ...[
                        const SizedBox(width: 8),
                        sendButton,
                        const SizedBox(width: 2),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: moves(stacked: true),
                        ),
                        remove,
                      ],
                    ],
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      head,
                      if (narrow)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            sendButton,
                            ...moves(stacked: false),
                            remove,
                          ],
                        ),
                      if (!entry.inLibrary)
                        NoRowDrag(
                          child: Wrap(
                            children: [
                              TextButton(
                                key: ValueKey('plan-next-${entry.number}'),
                                style: compactButtons,
                                onPressed: enabled
                                    ? () => _extend(context)
                                    : null,
                                child: const Text('+ next verse'),
                              ),
                              TextButton(
                                key: ValueKey('plan-chapter-${entry.number}'),
                                style: compactButtons,
                                onPressed: enabled
                                    ? () => _extend(context, whole: true)
                                    : null,
                                child: const Text('Whole chapter'),
                              ),
                              TextButton(
                                key: ValueKey('plan-save-${entry.number}'),
                                style: compactButtons,
                                onPressed: enabled && !entry.saved
                                    ? () => _save(context)
                                    : null,
                                child: Text(
                                  entry.saved
                                      ? 'In Library'
                                      : 'Save to Library',
                                ),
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
      ),
    );
  }
}

/// "Next in plan: Amazing Grace": puts the next item of the plan on the
/// screens. Draws nothing when there is no next item. The N key does the
/// same.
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
        if (next == null) return const SizedBox.shrink();
        final title = plan.titleOf(next);
        return Padding(
          padding: EdgeInsets.only(bottom: gap),
          child: FilledButton.tonalIcon(
            key: const ValueKey('plan-next-in-plan'),
            style: FilledButton.styleFrom(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            ),
            onPressed: enabled ? () => plan.send(next.number) : null,
            icon: const Icon(Icons.skip_next, size: 20),
            label: Row(
              children: [
                Expanded(
                  child: Text(
                    'Next in plan: $title',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (keyHint) ...[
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
