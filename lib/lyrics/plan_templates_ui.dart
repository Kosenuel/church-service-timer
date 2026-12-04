import 'dart:async';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/app/lyrics_controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/plan_panel.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:church_service_timer/shared/app_menu.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/finish_widgets.dart';
import 'package:church_service_timer/shared/ui_tools.dart';
import 'package:church_service_timer/shared/home_widgets.dart';
import 'package:flutter/material.dart';

// Service templates, filling a template's slots, stage notes, who leads and
// a row's program segment: the boxes Today's plan opens, and the Service
// templates page. See docs/LYRICS-DESIGN.md, "Service templates, stage
// notes and printing".

/// "Choose a song": what an empty slot of [kind] asks for.
String chooseWords(String kind) =>
    'Choose ${kind == 'announcement' ? 'an' : 'a'} ${planKindName(kind).toLowerCase()}';

/// Changes the templates, with Undo, and says so.
Future<bool> _changeTemplates(
  BuildContext context,
  AppController app,
  List<PlanTemplate> next,
  String what,
) async {
  final before = app.state.lyrics.templates;
  final undo = LibraryUndo(what, (now) => now.withTemplates(before));
  final ok = await app.lyrics.changeLibrary(
    (now) => now.withTemplates(next),
    undo: undo,
  );
  if (!context.mounted) return ok;
  planSay(
    context,
    ok ? what : (app.error ?? 'That could not be saved. Try again.'),
    undo: ok ? () => unawaited(app.lyrics.undo(undo)) : null,
  );
  return ok;
}

/// Replaces Today's plan with one started from [template], with Undo.
void startPlanFrom(BuildContext context, AppController app, PlanTemplate t) {
  final plan = TodaysPlan.of(app);
  final before = plan.startFrom(t);
  final empty = plan.emptySlots.length;
  planSay(
    context,
    'Started from “${t.name}”.${empty == 0 ? '' : ' ${empty == 1 ? '1 slot is' : '$empty slots are'} ready to fill.'}',
    undo: () => plan.restore(before),
  );
}

/// The kind's icon and the row's words, as a template lists them: a fixed
/// item's title or a slot's label.
String _slotTitle(TemplateSlot s, LyricsLibrary library) => s.fixed
    ? (library.byId(s.itemId)?.title ?? planKindName(s.kind))
    : s.slotLabel;

// ---- Start from a template ------------------------------------------------------

/// Lists the templates to start today's plan from. Choosing one replaces
/// the plan (with Undo when there was one).
Future<void> showStartTemplateDialog(BuildContext context, AppController app) {
  final messenger = Navigator.of(context);
  return showDialog<void>(
    context: context,
    builder: (ctx) {
      final colors = appColors(ctx);
      final library = app.state.lyrics;
      final templates = library.templates;
      final hasPlan = !TodaysPlan.of(app).isEmpty;
      return AlertDialog(
        key: const ValueKey('template-start-dialog'),
        title: const Text('Start from a template'),
        scrollable: true,
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hasPlan)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    'This replaces today’s plan. You can undo it.',
                    key: const ValueKey('template-start-replaces'),
                    style: TextStyle(color: colors.warning, fontSize: 13),
                  ),
                ),
              if (templates.isEmpty)
                Text(
                  'No templates yet. Use “Save this plan as a template” in the plan’s menu.',
                  style: TextStyle(color: colors.muted),
                ),
              for (final t in templates)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: _TemplateCard(
                    key: ValueKey('template-start-${t.id}'),
                    template: t,
                    line: t.slots
                        .map((s) => _slotTitle(s, library))
                        .join(' · '),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      if (context.mounted) startPlanFrom(context, app, t);
                    },
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('template-start-manage'),
            onPressed: () {
              Navigator.of(ctx).pop();
              unawaited(
                messenger.push(
                  MaterialPageRoute<void>(
                    builder: (_) => ServiceTemplatesPage(app: app),
                  ),
                ),
              );
            },
            child: const Text('Service templates…'),
          ),
          TextButton(
            key: const ValueKey('template-start-cancel'),
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
        ],
      );
    },
  );
}

/// A template to tap: its name (DEFAULT beside the default) over a line.
class _TemplateCard extends StatelessWidget {
  final PlanTemplate template;
  final String line;
  final VoidCallback onTap;
  const _TemplateCard({
    super.key,
    required this.template,
    required this.line,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: colors.input,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      template.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (template.isDefault) ...[
                    const SizedBox(width: 8),
                    const DefaultPill(),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                line,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colors.muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The small DEFAULT tag beside the default template.
class DefaultPill extends StatelessWidget {
  const DefaultPill({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: colors.accent),
      ),
      child: Text(
        'DEFAULT',
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
        style: TextStyle(
          color: colors.accent,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: .8,
        ),
      ),
    );
  }
}

// ---- Save this plan as a template ---------------------------------------------------

/// Asks for a name and, for each row, whether it is the same every week or
/// a slot chosen each week (with its label), then saves the template.
Future<void> showSaveTemplateDialog(BuildContext context, AppController app) =>
    showDialog<void>(
      context: context,
      builder: (_) => _SaveTemplateDialog(app: app, outer: context),
    );

class _SaveTemplateDialog extends StatefulWidget {
  final AppController app;

  /// Where to say it was saved, once the box has closed.
  final BuildContext outer;
  const _SaveTemplateDialog({required this.app, required this.outer});

  @override
  State<_SaveTemplateDialog> createState() => _SaveTemplateDialogState();
}

class _SaveTemplateDialogState extends State<_SaveTemplateDialog> {
  late final TodaysPlan plan = TodaysPlan.of(widget.app);
  late final List<PlanEntry> rows = plan.items;
  late final LyricsLibrary library = widget.app.state.lyrics;
  late final _name = TextEditingController(
    text: plan.from.isNotEmpty ? plan.from : 'My service',
  );
  late final List<bool> _fixed = [
    for (final r in rows) templateSuggestion(r, library).fixed,
  ];
  late final List<TextEditingController> _labels = [
    for (final r in rows)
      TextEditingController(text: templateSuggestion(r, library).label),
  ];
  bool _default = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _default = library.templates.isEmpty;
  }

  @override
  void dispose() {
    _name.dispose();
    for (final c in _labels) {
      c.dispose();
    }
    super.dispose();
  }

  bool _canFix(PlanEntry r) => r.inLibrary && library.byId(r.itemId) != null;

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _problem = 'Give the template a name.');
      return;
    }
    if (library.templates.any(
      (t) => t.name.toLowerCase() == name.toLowerCase(),
    )) {
      setState(
        () => _problem =
            'There is a template called “$name” already. Choose another name.',
      );
      return;
    }
    final template = PlanTemplate(
      id: newTemplateId(),
      name: name.length > planTemplateNameLimit
          ? name.substring(0, planTemplateNameLimit).trim()
          : name,
      isDefault: _default,
      slots: templateSlotsFrom(rows, [
        for (var i = 0; i < rows.length; i++)
          TemplateChoice(fixed: _fixed[i], label: _labels[i].text),
      ], library),
    );
    final next = [
      for (final t in library.templates)
        _default ? t.copyWith(isDefault: false) : t,
      template,
    ];
    Navigator.of(context).pop();
    final outer = widget.outer;
    if (!outer.mounted) return;
    await _changeTemplates(
      outer,
      widget.app,
      next,
      'Saved the template “${template.name}”.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final fixed = [
      for (var i = 0; i < rows.length; i++)
        if (_fixed[i] && _canFix(rows[i])) i,
    ].length;
    return AlertDialog(
      key: const ValueKey('template-save-dialog'),
      title: const Text('Save this plan as a template'),
      scrollable: true,
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'For each row, say whether it is the same every week or a slot you fill in each week.',
              style: TextStyle(color: colors.muted, fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('template-name'),
              controller: _name,
              autofocus: true,
              maxLength: planTemplateNameLimit,
              decoration: const InputDecoration(labelText: 'Template name'),
              onChanged: (_) => setState(() => _problem = null),
            ),
            for (var i = 0; i < rows.length; i++) _row(i, colors),
            const SizedBox(height: 8),
            CheckboxListTile(
              key: const ValueKey('template-default'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _default,
              onChanged: (v) => setState(() => _default = v ?? false),
              title: const Text('Make it the default for new plans'),
              subtitle: const Text(
                'An empty plan offers it first. It never fills a plan by itself.',
              ),
            ),
            Text(
              '${rows.length - fixed} to choose each week, $fixed the same every week.',
              key: const ValueKey('template-save-summary'),
              style: TextStyle(color: colors.muted, fontSize: 13),
            ),
            if (_problem != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _problem!,
                  key: const ValueKey('template-save-problem'),
                  style: TextStyle(color: colors.warning),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('template-save'),
          onPressed: _save,
          child: const Text('Save template'),
        ),
      ],
    );
  }

  Widget _row(int i, AppPalette colors) {
    final r = rows[i];
    final canFix = _canFix(r);
    final isFixed = _fixed[i] && canFix;
    final kind = templateKindOf(r, library);
    final title = r.isEmptySlot ? r.slotLabel : plan.titleOf(r);
    return Container(
      key: ValueKey('template-row-$i'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${i + 1}. $title',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    TextSpan(
                      text: ' · ${planKindName(kind).toLowerCase()}',
                      style: TextStyle(color: colors.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              // Two chips rather than a segmented button: a dialog measures
              // its content's width first, which a segmented button cannot
              // answer.
              Wrap(
                key: ValueKey('template-choice-$i'),
                spacing: 6,
                children: [
                  Tooltip(
                    message: canFix
                        ? ''
                        : 'Only a Library item can be the same every week',
                    child: ChoiceChip(
                      key: ValueKey('template-fixed-$i'),
                      label: const Text('Same every week'),
                      selected: isFixed,
                      showCheckmark: false,
                      onSelected: canFix
                          ? (_) => setState(() => _fixed[i] = true)
                          : null,
                    ),
                  ),
                  ChoiceChip(
                    key: ValueKey('template-slot-$i'),
                    label: const Text('Choose each week'),
                    selected: !isFixed,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _fixed[i] = false),
                  ),
                ],
              ),
            ],
          ),
          if (!isFixed)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: TextField(
                key: ValueKey('template-label-$i'),
                controller: _labels[i],
                maxLength: planSlotLimit,
                decoration: const InputDecoration(
                  labelText: 'Slot label',
                  isDense: true,
                  counterText: '',
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---- Choosing what fills a slot, or what is added ---------------------------------

/// The word on a kind's button in the chooser.
String _kindButton(String kind) => switch (kind) {
  'scripture' => 'Bible',
  _ => '${planKindName(kind)}s',
};

/// What the Library's items of [kind] are called in the chooser's words.
String _kindsWords(String kind) => switch (kind) {
  'scripture' => 'saved Bible readings',
  _ => '${planKindName(kind).toLowerCase()}s',
};

/// "Choose a song": the Library's items of the slot's kind, last used
/// first, with a search box; one already in the plan is shown but cannot be
/// chosen. Choosing one fills the slot (or changes what fills it), with
/// Undo.
Future<void> showChooseForSlotDialog(
  BuildContext context,
  AppController app,
  PlanEntry entry,
) => showDialog<void>(
  context: context,
  builder: (_) => _ChooseDialog(app: app, entry: entry, outer: context),
);

/// "Add from the Library": the same list for every kind, last used first,
/// with the search box and a row of kinds to narrow it. Choosing an item
/// puts it at the end of Today's plan, with Undo; one already in the plan
/// is shown but cannot be added twice.
Future<void> showAddFromLibraryDialog(
  BuildContext context,
  AppController app,
) => showDialog<void>(
  context: context,
  builder: (_) => _ChooseDialog(app: app, outer: context),
);

class _ChooseDialog extends StatefulWidget {
  final AppController app;

  /// The slot being filled; null when an item is added to the plan.
  final PlanEntry? entry;
  final BuildContext outer;
  const _ChooseDialog({required this.app, this.entry, required this.outer});

  @override
  State<_ChooseDialog> createState() => _ChooseDialogState();
}

class _ChooseDialogState extends State<_ChooseDialog> {
  final _search = TextEditingController();

  /// The kind the added items are narrowed to; null for every kind.
  String? _narrowed;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// The kind of a slot; null when adding, which offers every kind.
  String? get _kind => widget.entry?.slotKind;

  /// The Library items that can be chosen, last used first.
  List<LyricItem> _found() {
    final library = widget.app.state.lyrics;
    final today = planDay(widget.app.now.wall);
    final kind = _kind ?? _narrowed;
    final q = _search.text.trim().toLowerCase();
    final list = [
      for (final i in library.items)
        if ((kind == null || i.kind == kind) &&
            !i.hiddenOn(today) &&
            (q.isEmpty ||
                i.title.toLowerCase().contains(q) ||
                i.by.toLowerCase().contains(q) ||
                i.words.toLowerCase().contains(q)))
          i,
    ];
    list.sort((a, b) {
      final used = (library.lastUsed[b.id] ?? 0).compareTo(
        library.lastUsed[a.id] ?? 0,
      );
      return used != 0
          ? used
          : a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return list.take(200).toList();
  }

  void _choose(LyricItem item) {
    final plan = TodaysPlan.of(widget.app);
    final slot = widget.entry;
    final outer = widget.outer;
    if (slot == null) {
      final added = plan.addLibraryWithUndo(item);
      if (added == null) return;
      Navigator.of(context).pop();
      if (!outer.mounted) return;
      final gone = added.letGo == null ? '' : plan.titleOf(added.letGo!);
      planSay(
        outer,
        gone.isEmpty
            ? 'Added “${item.title}” to today’s plan.'
            : 'Added “${item.title}” to today’s plan. It holds $planLimit things, so “$gone” was let go.',
        undo: added.undo,
      );
      return;
    }
    final before = plan.byNumber(slot.number);
    if (!plan.fill(slot.number, item.id)) return;
    Navigator.of(context).pop();
    if (!outer.mounted || before == null) return;
    planSay(
      outer,
      before.isEmptySlot
          ? '${item.title} goes in “${before.slotLabel}”.'
          : '${item.title} is in “${before.slotLabel}” now.',
      undo: () => plan.restoreRow(before),
    );
  }

  /// The kinds the Library holds, in the order the Library lists them.
  List<String> get _kinds => [
    for (final k in const [
      'song',
      'scripture',
      'announcement',
      'sermon',
      'picture',
    ])
      if (widget.app.state.lyrics.items.any((i) => i.kind == k)) k,
  ];

  /// "Songs", "Bible readings": the kinds that narrow the list. A phone has
  /// no room to stack them above the list, so there they are one row that
  /// scrolls sideways.
  Widget _kindChips() {
    final kinds = _kinds;
    if (kinds.length < 2) return const SizedBox.shrink();
    Widget chip(String? kind, String label) => ChoiceChip(
      key: ValueKey('plan-add-kind-${kind ?? 'all'}'),
      label: Text(label),
      selected: _narrowed == kind,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: const StadiumBorder(),
      onSelected: (_) => setState(() => _narrowed = kind),
    );
    final chips = [
      chip(null, 'All'),
      for (final k in kinds) chip(k, _kindButton(k)),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: MediaQuery.sizeOf(context).width < 480
          ? SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (i, c) in chips.indexed) ...[
                    if (i > 0) const SizedBox(width: 6),
                    c,
                  ],
                ],
              ),
            )
          : Wrap(spacing: 6, runSpacing: 6, children: chips),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final plan = TodaysPlan.of(widget.app);
    final slot = widget.entry;
    final inPlan = {
      for (final e in plan.items)
        if (e.number != slot?.number && e.itemId != null) e.itemId!,
    };
    final look = widget.app.lyrics.look;
    final height = MediaQuery.sizeOf(context).height;
    final short = height < 520;
    // Large text on a short window has no room for the kinds either; the
    // search still narrows the list.
    final squeezed = height / MediaQuery.textScalerOf(context).scale(1) < 300;
    final what = _kind ?? _narrowed;
    final kinds = what == null ? 'everything' : _kindsWords(what);
    final showing =
        'Showing $kinds${what == null ? '' : ' only'}, last used first.';
    final nothing = what == null
        ? 'There is nothing in the Library yet.'
        : 'There are no $kinds in the Library yet.';
    // A full plan lets go of its first shown item for one more: said before
    // the choice, as well as after.
    final letGo = slot == null ? plan.letGo : null;
    final letGoTitle = letGo == null ? '' : plan.titleOf(letGo);
    return ListenableBuilder(
      listenable: _search,
      builder: (context, _) {
        final found = _found();
        return AlertDialog(
          key: ValueKey(
            slot == null ? 'plan-add-dialog' : 'slot-choose-dialog',
          ),
          title: Text(
            slot == null ? 'Add from the Library' : chooseWords(_kind!),
          ),
          content: SizedBox(
            // Wide enough for the kinds in one row; the slot's has none.
            width: slot == null ? 512 : 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // A phone held sideways has no room for the explanation.
                if (!short)
                  Text(
                    slot == null
                        ? '$showing It goes at the end of today’s plan.'
                        : 'For the slot “${slot.slotLabel}”. $showing',
                    style: TextStyle(color: colors.muted, fontSize: 13),
                  ),
                if (letGoTitle.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Today’s plan holds $planLimit things. Adding one lets go of “$letGoTitle”.',
                    key: const ValueKey('plan-add-full'),
                    style: TextStyle(color: colors.warning, fontSize: 13),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('slot-choose-search'),
                  controller: _search,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  // Enter takes the first one that can be chosen.
                  onSubmitted: (_) {
                    for (final i in _found()) {
                      if (!inPlan.contains(i.id)) return _choose(i);
                    }
                  },
                  decoration: const InputDecoration(
                    hintText: 'Search the Library',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                ),
                if (slot == null && !squeezed) _kindChips(),
                const SizedBox(height: 8),
                Flexible(
                  child: found.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            _search.text.trim().isEmpty
                                ? nothing
                                : 'Nothing matches.',
                            style: TextStyle(color: colors.muted),
                          ),
                        )
                      : ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 380),
                          child: ListView(
                            shrinkWrap: true,
                            children: [
                              for (final i in found)
                                ListTile(
                                  key: ValueKey('slot-choose-${i.id}'),
                                  dense: true,
                                  enabled: !inPlan.contains(i.id),
                                  leading: Icon(planKindIcon(i.kind), size: 20),
                                  title: Text(
                                    i.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    i.summaryFor(look.cutModeFor(i)),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: Text(
                                    inPlan.contains(i.id)
                                        ? 'In the plan'
                                        : slot == null
                                        ? 'Add'
                                        : 'Choose',
                                    style: TextStyle(
                                      color: inPlan.contains(i.id)
                                          ? colors.muted
                                          : colors.accent,
                                      fontSize: 12,
                                    ),
                                  ),
                                  onTap: () => _choose(i),
                                ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    );
  }
}

// ---- Stage notes -------------------------------------------------------------------

/// The stage notes of a row: one for the whole item and one for each of
/// its slides, each a line. Private: shown on Slides and timer screens and
/// in the operator's pane while the item is on the screens.
Future<void> showStageNotesDialog(
  BuildContext context,
  AppController app,
  PlanEntry entry,
) => showDialog<void>(
  context: context,
  builder: (_) => _NotesDialog(app: app, entry: entry, outer: context),
);

class _NotesDialog extends StatefulWidget {
  final AppController app;
  final PlanEntry entry;
  final BuildContext outer;
  const _NotesDialog({
    required this.app,
    required this.entry,
    required this.outer,
  });

  @override
  State<_NotesDialog> createState() => _NotesDialogState();
}

class _NotesDialogState extends State<_NotesDialog> {
  late final TodaysPlan plan = TodaysPlan.of(widget.app);
  late final LyricItem? item = plan.itemOf(widget.entry);

  /// The slides as the operator's cards count them: a point shown one at a
  /// time is a step of its slide.
  late final List<LyricSlide> cards = () {
    final i = item;
    if (i == null) return const <LyricSlide>[];
    final slides = widget.app.lyrics.slidesOf(i);
    return [for (final s in LyricsController.slideStarts(slides)) slides[s]];
  }();
  late final _item = TextEditingController(text: widget.entry.note);
  late final List<TextEditingController> _slides = [
    for (var i = 0; i < cards.length; i++)
      TextEditingController(text: widget.entry.slideNote(i)),
  ];

  @override
  void dispose() {
    _item.dispose();
    for (final c in _slides) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final before = plan.byNumber(widget.entry.number);
    plan.setNotes(widget.entry.number, _item.text, {
      for (var i = 0; i < _slides.length; i++) i: _slides[i].text,
    });
    Navigator.of(context).pop();
    final outer = widget.outer;
    if (!outer.mounted || before == null) return;
    planSay(
      outer,
      'Saved the stage notes.',
      undo: () => plan.restoreRow(before),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final title = plan.titleOf(widget.entry);
    return AlertDialog(
      key: const ValueKey('stage-notes-dialog'),
      title: Text('Stage notes · $title', maxLines: 2),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_outline, size: 16, color: colors.success),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Private. Shown on Slides and timer screens and in your pane while it is on the screens, never on the screens the congregation sees.',
                    style: TextStyle(color: colors.success, fontSize: 12),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('stage-note-item'),
              controller: _item,
              autofocus: true,
              maxLength: planNoteLimit,
              decoration: const InputDecoration(
                labelText: 'Note for the whole item',
                hintText: 'For example: Band: key of G, repeat the chorus',
              ),
            ),
            if (cards.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'NOTE FOR ONE SLIDE (OPTIONAL)',
                style: sectionLabelStyle(context),
              ),
              const SizedBox(height: 6),
              for (var i = 0; i < cards.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: TextField(
                    key: ValueKey('stage-note-slide-$i'),
                    controller: _slides[i],
                    maxLength: planNoteLimit,
                    decoration: InputDecoration(
                      labelText: cards[i].label.isEmpty
                          ? 'Slide ${i + 1}'
                          : cards[i].label,
                      isDense: true,
                      counterText: '',
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('stage-notes-save'),
          onPressed: _save,
          child: const Text('Save notes'),
        ),
      ],
    );
  }
}

// ---- Who leads, and the program segment ------------------------------------------

/// Asks who leads a row, for the printed order of service and the shared
/// text only. Empty clears it.
Future<void> showWhoLeadsDialog(
  BuildContext context,
  AppController app,
  PlanEntry entry,
) async {
  final plan = TodaysPlan.of(app);
  final field = TextEditingController(text: entry.lead);
  final save = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const ValueKey('who-leads-dialog'),
      title: Text('Who leads · ${plan.titleOf(entry)}', maxLines: 2),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Only on the printed order of service and the shared text. Leave it empty for none.',
              style: TextStyle(color: appColors(ctx).muted, fontSize: 13),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('who-leads-field'),
              controller: field,
              autofocus: true,
              maxLength: planLeadLimit,
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'For example: Deacon Ruth',
              ),
              onSubmitted: (_) => Navigator.of(ctx).pop(true),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('who-leads-save'),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  final text = field.text;
  field.dispose();
  if (save == true) plan.setLead(entry.number, text);
}

/// Puts a row under one of the program's segments ("Worship"), or none: a
/// label on the row, and the time on paper.
Future<void> showSegmentDialog(
  BuildContext context,
  AppController app,
  PlanEntry entry,
) async {
  final plan = TodaysPlan.of(app);
  final names = [
    ...programSegmentNames(app.state.session),
    if (entry.segment.isNotEmpty &&
        !programSegmentNames(app.state.session).contains(entry.segment))
      entry.segment,
  ];
  final times = segmentStartTimes(app.state.session, app.state.clockFormat);
  final chosen = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      key: const ValueKey('segment-dialog'),
      title: Text('Program segment · ${plan.titleOf(entry)}', maxLines: 2),
      children: [
        for (final n in ['', ...names])
          RadioListTile<String>(
            key: ValueKey('segment-${n.isEmpty ? 'none' : n}'),
            value: n,
            // ignore: deprecated_member_use
            groupValue: entry.segment,
            // ignore: deprecated_member_use
            onChanged: (v) => Navigator.of(ctx).pop(v),
            title: Text(n.isEmpty ? 'None' : n),
            subtitle: times[n] == null ? null : Text('Starts at ${times[n]}'),
          ),
      ],
    ),
  );
  if (chosen != null) plan.setSegment(entry.number, chosen);
}

// ---- The Service templates page ---------------------------------------------------

/// Service templates: the list (each with how many rows are chosen each
/// week, the default marked, and a menu to start a plan from it, rename,
/// duplicate, set as the default or delete), and the shape of the one
/// chosen. Side by side on a computer; one under the other on a phone.
class ServiceTemplatesPage extends StatefulWidget {
  final AppController app;
  const ServiceTemplatesPage({super.key, required this.app});

  @override
  State<ServiceTemplatesPage> createState() => _ServiceTemplatesPageState();
}

class _ServiceTemplatesPageState extends State<ServiceTemplatesPage> {
  String? _chosen;
  AppController get app => widget.app;

  List<PlanTemplate> get _templates => app.state.lyrics.templates;

  PlanTemplate? get _shown {
    final all = _templates;
    if (all.isEmpty) return null;
    return all.where((t) => t.id == _chosen).firstOrNull ??
        all.where((t) => t.isDefault).firstOrNull ??
        all.first;
  }

  Future<void> _act(String action, PlanTemplate t) async {
    final all = _templates;
    switch (action) {
      case 'use':
        startPlanFrom(context, app, t);
        Navigator.of(context).pop();
      case 'rename':
        final name = await _askName(t.name);
        if (name == null || name == t.name || !mounted) return;
        if (all.any(
          (x) => x.id != t.id && x.name.toLowerCase() == name.toLowerCase(),
        )) {
          planSay(context, 'There is a template called “$name” already.');
          return;
        }
        await _changeTemplates(context, app, [
          for (final x in all) x.id == t.id ? x.copyWith(name: name) : x,
        ], 'Renamed to “$name”.');
      case 'copy':
        var name = '${t.name} (copy)';
        for (var n = 2; all.any((x) => x.name == name); n++) {
          name = '${t.name} (copy $n)';
        }
        if (name.length > planTemplateNameLimit) {
          name = name.substring(0, planTemplateNameLimit).trim();
        }
        final copy = t.copyWith(
          id: newTemplateId(),
          name: name,
          isDefault: false,
        );
        final at = all.indexWhere((x) => x.id == t.id);
        final ok = await _changeTemplates(context, app, [
          ...all.take(at + 1),
          copy,
          ...all.skip(at + 1),
        ], 'Duplicated “${t.name}”.');
        if (ok && mounted) setState(() => _chosen = copy.id);
      case 'default':
        await _changeTemplates(context, app, [
          for (final x in all) x.copyWith(isDefault: x.id == t.id),
        ], '“${t.name}” is now the default.');
      case 'undefault':
        await _changeTemplates(context, app, [
          for (final x in all) x.copyWith(isDefault: false),
        ], '“${t.name}” is no longer the default.');
      case 'delete':
        await _changeTemplates(context, app, [
          for (final x in all)
            if (x.id != t.id) x,
        ], 'Deleted “${t.name}”.');
    }
    if (mounted) setState(() {});
  }

  Future<String?> _askName(String initial) async {
    final field = TextEditingController(text: initial)
      ..selection = TextSelection(baseOffset: 0, extentOffset: initial.length);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename the template'),
        content: SizedBox(
          width: 400,
          child: TextField(
            key: const ValueKey('template-rename-field'),
            controller: field,
            autofocus: true,
            maxLength: planTemplateNameLimit,
            decoration: const InputDecoration(labelText: 'Template name'),
            onSubmitted: (_) => Navigator.of(ctx).pop(true),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('template-rename-save'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    final name = field.text.trim();
    field.dispose();
    return ok == true && name.isNotEmpty ? name : null;
  }

  Widget _menu(PlanTemplate t) => PopupMenuButton<String>(
    key: ValueKey('template-menu-${t.id}'),
    tooltip: 'More for “${t.name}”',
    icon: const Icon(Icons.more_vert, size: 20),
    onSelected: (v) => unawaited(_act(v, t)),
    itemBuilder: (ctx) => appMenuEntries<String>(ctx, [
      AppMenuAction(
        'use',
        'Start a plan from it',
        key: ValueKey('template-use-${t.id}'),
      ),
      AppMenuAction(
        'rename',
        'Rename…',
        key: ValueKey('template-rename-${t.id}'),
      ),
      AppMenuAction(
        'copy',
        'Duplicate',
        key: ValueKey('template-copy-${t.id}'),
      ),
      if (t.isDefault)
        AppMenuAction(
          'undefault',
          'Not the default',
          key: ValueKey('template-undefault-${t.id}'),
        )
      else
        AppMenuAction(
          'default',
          'Set as the default',
          key: ValueKey('template-default-${t.id}'),
        ),
      AppMenuAction(
        'delete',
        'Delete',
        destructive: true,
        key: ValueKey('template-delete-${t.id}'),
      ),
    ]),
  );

  Widget _list(AppPalette colors) {
    final shown = _shown;
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('SERVICE TEMPLATES', style: sectionLabelStyle(context)),
          const SizedBox(height: 10),
          if (_templates.isEmpty)
            Text(
              'No templates yet. Build a plan on the Slides page, then use “Save this plan as a template” in the plan’s menu.',
              key: const ValueKey('templates-empty'),
              style: TextStyle(color: colors.muted),
            ),
          for (final t in _templates)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: ValueKey('template-${t.id}'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() => _chosen = t.id),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    decoration: BoxDecoration(
                      color: colors.input,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: t.id == shown?.id
                            ? colors.accent
                            : colors.border,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${t.slots.length} ${t.slots.length == 1 ? 'item' : 'items'} · ${t.toChoose} to choose each week',
                                style: TextStyle(
                                  color: colors.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (t.isDefault) const DefaultPill(),
                        _menu(t),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            'An empty plan offers the default template first; it never fills a plan by itself. Templates are kept with your other data and travel in backups.',
            style: TextStyle(color: colors.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _shape(AppPalette colors) {
    final t = _shown;
    if (t == null) return const SizedBox.shrink();
    final library = app.state.lyrics;
    final times = segmentStartTimes(app.state.session, app.state.clockFormat);
    final narrow = MediaQuery.sizeOf(context).width < 600;
    Widget detail(TemplateSlot s, TextAlign align) => Text(
      [
        s.fixed ? 'Same every week' : 'Choose each week',
        if (s.segment.isNotEmpty) [s.segment, ?times[s.segment]].join(' · '),
      ].join(' · '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      style: TextStyle(color: colors.muted, fontSize: 12),
    );
    return AppPanel(
      key: const ValueKey('template-shape'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'THE SHAPE OF “${t.name.toUpperCase()}”',
            maxLines: 2,
            style: sectionLabelStyle(context),
          ),
          const SizedBox(height: 10),
          for (final (i, s) in t.slots.indexed)
            Container(
              key: ValueKey('template-shape-$i'),
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
              decoration: BoxDecoration(
                color: colors.input,
                borderRadius: BorderRadius.circular(8),
                border: s.fixed ? null : Border.all(color: colors.border),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 22,
                    child: Text(
                      '${i + 1}',
                      textAlign: TextAlign.right,
                      style: TextStyle(color: colors.muted),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Icon(planKindIcon(s.kind), size: 18, color: colors.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _slotTitle(s, library),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: s.fixed ? colors.text : colors.accent,
                          ),
                        ),
                        // On a phone the detail goes under the name.
                        if (narrow) detail(s, TextAlign.left),
                      ],
                    ),
                  ),
                  if (!narrow) ...[
                    const SizedBox(width: 8),
                    Flexible(child: detail(s, TextAlign.right)),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              key: const ValueKey('template-shape-use'),
              onPressed: () => unawaited(_act('use', t)),
              icon: const Icon(Icons.playlist_play, size: 20),
              label: const Text('Start a plan from it'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    return Scaffold(
      key: const ValueKey('service-templates-page'),
      appBar: AppBar(
        flexibleSpace: finishBar(context),
        title: const Text('Service templates'),
      ),
      body: ListenableBuilder(
        listenable: app,
        builder: (context, _) => LayoutBuilder(
          builder: (context, space) {
            if (space.maxWidth >= 900) {
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 400,
                      child: SingleChildScrollView(child: _list(colors)),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: SingleChildScrollView(child: _shape(colors)),
                    ),
                  ],
                ),
              );
            }
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _list(colors),
                const SizedBox(height: 12),
                _shape(colors),
              ],
            );
          },
        ),
      ),
    );
  }
}
