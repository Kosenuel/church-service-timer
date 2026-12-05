import 'dart:async';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/row_drag.dart';
import 'package:flutter/material.dart';

// The pre-service loop on the Slides page: the loop's list and its
// choices in the Standby section, and the bar on the "On the screens now"
// pane that says whether it runs, with Start the loop and Stop. See
// docs/LYRICS-DESIGN.md, "The pre-service loop".

/// The icon of a kind of item the loop plays.
IconData loopKindIcon(LyricItem? item) => item?.video != null
    ? Icons.videocam_outlined
    : item?.kind == 'picture'
    ? Icons.image_outlined
    : Icons.campaign_outlined;

/// A small heading in capitals, as the pane's sections have.
Widget loopLabel(BuildContext context, String text, {Key? key}) => Text(
  text.toUpperCase(),
  key: key,
  style: TextStyle(
    fontSize: 11,
    letterSpacing: 1.1,
    fontWeight: FontWeight.w600,
    color: appColors(context).muted,
  ),
);

/// The gold bar of the pane while the screens are before the service and
/// set to A loop: whether it runs ("Running · ends when the service
/// starts", "Not running · starts at 10:00") and Stop or Start the loop.
class LoopBar extends StatelessWidget {
  final bool running, enabled;
  final String line;
  final VoidCallback onStart, onStop;
  const LoopBar({
    super.key,
    required this.running,
    required this.line,
    required this.enabled,
    required this.onStart,
    required this.onStop,
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final gold = colors.warning;
    final button = running
        ? OutlinedButton(
            key: const ValueKey('loop-stop'),
            style: _small,
            onPressed: enabled ? onStop : null,
            child: const Text('Stop'),
          )
        : FilledButton(
            key: const ValueKey('loop-start'),
            style: _small,
            onPressed: enabled ? onStart : null,
            child: const Text('Start the loop'),
          );
    return Semantics(
      container: true,
      label: 'Pre-service loop. $line',
      child: Container(
        key: const ValueKey('loop-bar'),
        padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
        decoration: BoxDecoration(
          color: running ? gold.withValues(alpha: .1) : null,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: running ? gold.withValues(alpha: .45) : colors.border,
          ),
        ),
        child: LayoutBuilder(
          builder: (context, space) {
            // Narrow (a phone with large text): the button under the words.
            final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
            final narrow = space.maxWidth < 300 * scale;
            final words = Row(
              children: [
                ExcludeSemantics(
                  child: Icon(
                    Icons.autorenew,
                    size: 20,
                    color: running ? gold : colors.muted,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PRE-SERVICE LOOP',
                          style: TextStyle(
                            fontSize: 10,
                            letterSpacing: 1.1,
                            fontWeight: FontWeight.w700,
                            color: running ? gold : colors.muted,
                          ),
                        ),
                        Text(
                          line,
                          key: const ValueKey('loop-bar-line'),
                          maxLines: narrow ? 3 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
            final action = MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: button,
            );
            if (narrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  words,
                  const SizedBox(height: 6),
                  Align(alignment: Alignment.centerRight, child: action),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: words),
                const SizedBox(width: 8),
                action,
              ],
            );
          },
        ),
      ),
    );
  }

  static final _small = ButtonStyle(
    visualDensity: VisualDensity.compact,
    minimumSize: const WidgetStatePropertyAll(Size(0, 32)),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );
}

/// The pane's note after the loop ended because the service started.
class LoopEndedNote extends StatelessWidget {
  final String text;
  const LoopEndedNote({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    return Container(
      key: const ValueKey('loop-ended'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colors.accent.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(text, style: TextStyle(fontSize: 13, color: colors.text)),
    );
  }
}

/// The loop's list and its choices, in the Standby section while Before
/// the service is A loop: the items in the order they play (drag, or the
/// row's menu), the seconds of each, Add from the Library, how long a round
/// takes, the countdown, when it starts, videos, and the groups it shows
/// on.
class LoopBuilder extends StatefulWidget {
  final AppController controller;
  final bool enabled;
  const LoopBuilder({
    super.key,
    required this.controller,
    required this.enabled,
  });

  @override
  State<LoopBuilder> createState() => _LoopBuilderState();
}

class _LoopBuilderState extends State<LoopBuilder> {
  AppController get c => widget.controller;
  bool get enabled => widget.enabled;
  bool _adding = false;
  final _filter = TextEditingController();

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  void _set(PreServiceLoop next) => unawaited(c.lyrics.loop.setConfig(next));

  @override
  Widget build(BuildContext context) {
    final l = c.lyrics.loop, config = l.config;
    final muted = TextStyle(fontSize: 12, color: appColors(context).muted);
    final missing = l.missing;
    return Column(
      key: const ValueKey('loop-builder'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        loopLabel(context, 'The loop'),
        const SizedBox(height: 6),
        if (config.entries.length > missing.length)
          _rows(context)
        else
          Text(
            'Nothing in the loop yet. Add announcements, pictures and videos '
            'from the Library. Until then the screens show the Standby of the '
            'service.',
            key: const ValueKey('loop-empty'),
            style: muted,
          ),
        if (missing.isNotEmpty) ...[
          const SizedBox(height: 6),
          _missing(context, missing, muted),
        ],
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            key: const ValueKey('loop-add'),
            style: LoopBar._small,
            onPressed: enabled && config.entries.length < loopItemLimit
                ? () => setState(() => _adding = !_adding)
                : null,
            child: const Text('+ Add from the Library'),
          ),
        ),
        if (_adding) ...[const SizedBox(height: 6), _addList(context, muted)],
        const SizedBox(height: 8),
        Text(
          'One round takes ${loopLength(l.roundSeconds)}, then it starts again.',
          key: const ValueKey('loop-round'),
          style: muted,
        ),
        _section(context, 'The countdown', [
          _check(
            'loop-corner',
            config.corner,
            (v) => config.copyWith(corner: v),
            const [Text('In the corner of every slide')],
          ),
          _check('loop-every', config.every, (v) => config.copyWith(every: v), [
            const Text('A countdown slide after every'),
            _choice(
              'loop-every-n',
              config.everyN,
              loopEveryChoices,
              (v) => config.copyWith(everyN: v),
            ),
            const Text('items'),
          ]),
          _check('loop-last', config.last, (v) => config.copyWith(last: v), [
            const Text('The last'),
            _choice(
              'loop-last-m',
              config.lastMinutes,
              loopLastChoices,
              (v) => config.copyWith(lastMinutes: v),
            ),
            const Text('minutes: only the countdown'),
          ]),
          if (l.startsAt == null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'The countdown counts to the start time set on Live. With none '
                'set, the loop shows no countdown.',
                key: const ValueKey('loop-no-start-time'),
                style: muted,
              ),
            ),
        ]),
        _section(context, 'Starts and ends', [
          RadioGroup<bool>(
            groupValue: config.auto,
            onChanged: (v) {
              if (enabled && v != null) _set(config.copyWith(auto: v));
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _radio('loop-auto', true, [
                  const Text('By itself'),
                  _choice(
                    'loop-auto-m',
                    config.autoMinutes,
                    loopAutoChoices,
                    (v) => config.copyWith(autoMinutes: v, auto: true),
                  ),
                  const Text('minutes before the start time'),
                ]),
                _radio('loop-manual', false, const [
                  Text('Only when I press Start the loop'),
                ]),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'It ends when Start is pressed on Live; the app never starts the '
            'service by itself. A slide you send takes over, and Clear brings '
            'the loop back.',
            key: const ValueKey('loop-ends-note'),
            style: muted,
          ),
        ]),
        _section(context, 'Videos', [
          _check(
            'loop-videos',
            config.videos,
            (v) => config.copyWith(videos: v),
            const [Text('Play videos in the loop (try this on your PC first)')],
          ),
          Text(
            config.videos
                ? 'A video plays to its end with no sound, on the screen the '
                      'congregation sees; the previews show its first frame.'
                : 'Off: a video shows its first frame, still, for its seconds.',
            key: const ValueKey('loop-videos-note'),
            style: muted,
          ),
        ]),
        _section(context, 'Shows on', [
          for (final g in c.screens.setup.groups) _group(context, g, muted),
        ]),
      ],
    );
  }

  // ---- The items -------------------------------------------------------------

  Widget _rows(BuildContext context) {
    final l = c.lyrics.loop, config = l.config;
    final showing = l.showing && !l.countOnly ? l.current : null;
    final entries = config.entries;
    // Countdown slides fall after every so many items that play.
    final playing = [
      for (final e in entries)
        if (loopKinds.contains(c.state.lyrics.byId(e.id)?.kind)) e.id,
    ];
    final countAfter = <String>{
      if (config.every)
        for (var n = 0; n < playing.length; n++)
          if ((n + 1) % config.everyN == 0 || n == playing.length - 1)
            playing[n],
    };
    return ReorderableListView.builder(
      key: const ValueKey('loop-rows'),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      proxyDecorator: dragProxy,
      itemCount: entries.length,
      onReorderItem: (from, to) => unawaited(l.move(from, to)),
      itemBuilder: (context, i) {
        final e = entries[i];
        final item = c.state.lyrics.byId(e.id);
        if (!loopKinds.contains(item?.kind)) {
          // Deleted from the Library: passed over, and said once below.
          return SizedBox.shrink(key: ValueKey('loop-row-${e.id}'));
        }
        final now = showing != null && showing.itemId == e.id;
        // The countdown slide that follows this item, lit while it shows.
        final countIndex = countAfter.contains(e.id)
            ? playing.indexOf(e.id) ~/ config.everyN
            : -1;
        final countNow =
            countIndex >= 0 &&
            l.showing &&
            (l.countOnly ||
                (showing != null &&
                    showing.countdown &&
                    showing.count == countIndex));
        return Padding(
          key: ValueKey('loop-row-${e.id}'),
          padding: const EdgeInsets.only(bottom: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _LoopRow(
                index: i,
                count: entries.length,
                number: playing.indexOf(e.id) + 1,
                entry: e,
                item: item!,
                showing: now,
                plays: l.plays(item),
                videosOn: config.videos,
                enabled: enabled,
                onSeconds: (s) => unawaited(l.setSeconds(e.id, s)),
                onMove: (to) => unawaited(l.move(i, to)),
                onRemove: () => unawaited(l.remove(e.id)),
              ),
              if (countIndex >= 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: _CountRow(
                    key: ValueKey('loop-count-row-$countIndex'),
                    showing: countNow,
                    last: e.id == playing.last,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _missing(
    BuildContext context,
    List<LoopEntry> missing,
    TextStyle muted,
  ) {
    final names = [
      for (final e in missing) e.title.isEmpty ? 'An item' : '“${e.title}”',
    ];
    final what = names.length == 1
        ? '${names.single} was deleted from the Library, so the loop leaves it out.'
        : '${names.length} items were deleted from the Library (${names.join(', ')}), so the loop leaves them out.';
    return Row(
      key: const ValueKey('loop-missing'),
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: Text(what, style: muted)),
        TextButton(
          key: const ValueKey('loop-missing-ok'),
          onPressed: enabled ? () => unawaited(c.lyrics.loop.tidy()) : null,
          child: const Text('OK'),
        ),
      ],
    );
  }

  Widget _addList(BuildContext context, TextStyle muted) {
    final colors = appColors(context);
    final all = c.lyrics.loop.candidates;
    final q = _filter.text.trim().toLowerCase();
    final found = [
      for (final i in all)
        if (q.isEmpty || i.title.toLowerCase().contains(q)) i,
    ];
    const most = 8;
    return Container(
      key: const ValueKey('loop-add-list'),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (all.length > most)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
              child: TextField(
                key: const ValueKey('loop-add-filter'),
                controller: _filter,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  isDense: true,
                  prefixIcon: Icon(Icons.search, size: 18),
                  hintText: 'Find in the Library',
                ),
              ),
            ),
          if (all.isEmpty)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                'Everything the loop can play is in it. Add announcements, '
                'pictures and videos to the Library to add more.',
                style: muted,
              ),
            )
          else if (found.isEmpty)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text('Nothing called that.', style: muted),
            ),
          for (final i in found.take(most))
            InkWell(
              key: ValueKey('loop-add-${i.id}'),
              borderRadius: BorderRadius.circular(8),
              onTap: enabled
                  ? () {
                      setState(() {
                        _adding = false;
                        _filter.clear();
                      });
                      unawaited(c.lyrics.loop.add(i));
                    }
                  : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: Row(
                  children: [
                    Icon(loopKindIcon(i), size: 18, color: colors.muted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        lyricShownLine(i.title.trim()),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      i.video != null
                          ? 'Video'
                          : i.kind == 'picture'
                          ? 'Picture'
                          : 'Announcement',
                      style: muted,
                    ),
                  ],
                ),
              ),
            ),
          if (found.length > most)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
              child: Text(
                '${found.length - most} more: type to find them.',
                style: muted,
              ),
            ),
        ],
      ),
    );
  }

  // ---- The choices -----------------------------------------------------------

  Widget _section(BuildContext context, String name, List<Widget> children) {
    final colors = appColors(context);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          loopLabel(context, name),
          const SizedBox(height: 4),
          ...children,
        ],
      ),
    );
  }

  /// A tick and what it says, which may hold a choice of a number.
  Widget _check(
    String key,
    bool value,
    PreServiceLoop Function(bool v) change,
    List<Widget> words,
  ) => _line(
    Checkbox(
      key: ValueKey(key),
      value: value,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onChanged: enabled ? (v) => _set(change(v ?? false)) : null,
    ),
    words,
    onTap: enabled ? () => _set(change(!value)) : null,
  );

  Widget _radio(String key, bool value, List<Widget> words) => _line(
    Radio<bool>(
      key: ValueKey(key),
      value: value,
      enabled: enabled,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    words,
    onTap: enabled
        ? () => _set(c.lyrics.loop.config.copyWith(auto: value))
        : null,
  );

  Widget _line(Widget box, List<Widget> words, {VoidCallback? onTap}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            box,
            const SizedBox(width: 4),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: DefaultTextStyle.merge(
                  style: const TextStyle(fontSize: 13),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: words,
                  ),
                ),
              ),
            ),
          ],
        ),
      );

  /// A small choice of a number, inside a line.
  Widget _choice(
    String key,
    int value,
    List<int> choices,
    PreServiceLoop Function(int v) change,
  ) {
    final colors = appColors(context);
    return Container(
      padding: const EdgeInsets.only(left: 8, right: 2),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.border),
      ),
      child: DropdownButton<int>(
        key: ValueKey(key),
        value: value,
        isDense: true,
        underline: const SizedBox.shrink(),
        style: DefaultTextStyle.of(
          context,
        ).style.copyWith(fontSize: 13, color: colors.text),
        onChanged: enabled
            ? (v) {
                if (v != null) _set(change(v));
              }
            : null,
        items: [
          for (final n in choices)
            DropdownMenuItem(value: n, child: Text('$n')),
        ],
      ),
    );
  }

  /// A group and whether the loop shows on it: only a group showing
  /// Slides can; Slides and timer keeps its countdown.
  Widget _group(BuildContext context, ScreenGroup g, TextStyle muted) {
    final l = c.lyrics.loop, config = l.config;
    final slides = g.show == 'slides';
    final on = slides && !config.leftOut.contains(g.id);
    final why = switch (g.show) {
      'slides' => 'Slides',
      'monitor' => 'Slides and timer: keeps its countdown',
      _ => '${screenShows[g.show] ?? 'Countdown'}: shows no slides',
    };
    // A group that shows no slides is greyed by its colours (no layer).
    return _line(
      Checkbox(
        key: ValueKey('loop-group-${g.id}'),
        value: on,
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        onChanged: enabled && slides ? (v) => _leaveOut(g, v != true) : null,
      ),
      [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: g.name),
              TextSpan(text: '  ·  $why', style: muted),
            ],
          ),
          style: TextStyle(fontSize: 13, color: slides ? null : muted.color),
        ),
      ],
      onTap: enabled && slides ? () => _leaveOut(g, on) : null,
    );
  }

  void _leaveOut(ScreenGroup g, bool out) {
    final config = c.lyrics.loop.config;
    _set(
      config.copyWith(
        leftOut: out
            ? {...config.leftOut, g.id}
            : ({...config.leftOut}..remove(g.id)),
      ),
    );
  }
}

/// One item of the loop: where to drag it, its number, kind, name and
/// what it is, its seconds (or "To its end" for a video that plays), and
/// a menu with Move up, Move down and Take out of the loop.
class _LoopRow extends StatelessWidget {
  final int index, count, number;
  final LoopEntry entry;
  final LyricItem item;
  final bool showing, plays, videosOn, enabled;
  final ValueChanged<int> onSeconds, onMove;
  final VoidCallback onRemove;
  const _LoopRow({
    required this.index,
    required this.count,
    required this.number,
    required this.entry,
    required this.item,
    required this.showing,
    required this.plays,
    required this.videosOn,
    required this.enabled,
    required this.onSeconds,
    required this.onMove,
    required this.onRemove,
  });

  /// "Announcement · 3 slides, 8 s each", "Picture", "Video · 0:24, no
  /// sound", and " · showing" while it is on the screens.
  String get _detail {
    final video = item.video;
    final slides = loopWholeSlides(item.slidesFor('fill')).length;
    final what = video != null
        ? plays
              ? 'Video · ${video.length}, no sound'
              : videosOn
              ? 'Video · file not here: its first frame'
              : 'Video · its first frame, still'
        : item.kind == 'picture'
        ? 'Picture'
        : slides > 1
        ? 'Announcement · $slides slides, ${entry.seconds} s each'
        : 'Announcement';
    if (!showing) return what;
    return '$what · ${video != null && plays ? 'playing' : 'showing'}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final title = lyricShownLine(item.title.trim());
    final gold = colors.warning;
    return Semantics(
      container: true,
      label:
          '$number of $count in the loop, $title, $_detail${plays ? ', to its end' : ', ${entry.seconds} seconds'}',
      child: RowDrag(
        index: index,
        enabled: enabled,
        child: Container(
          key: ValueKey('loop-item-${entry.id}'),
          padding: const EdgeInsets.fromLTRB(2, 4, 2, 4),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: showing ? gold : Colors.transparent,
              width: 1.2,
            ),
          ),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: LayoutBuilder(
              builder: (context, space) {
                // Narrow (a phone, large text): the seconds go under the
                // words, so the name keeps a readable width.
                final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
                final narrow = space.maxWidth < 330 * scale;
                final words = ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: narrow ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        _detail,
                        key: ValueKey('loop-detail-${entry.id}'),
                        maxLines: narrow ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: showing ? gold : colors.muted,
                        ),
                      ),
                    ],
                  ),
                );
                final control = NoRowDrag(
                  child: plays
                      ? Container(
                          key: ValueKey('loop-to-end-${entry.id}'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: ShapeDecoration(
                            shape: StadiumBorder(
                              side: BorderSide(color: colors.border),
                            ),
                          ),
                          child: Text(
                            'To its end',
                            style: TextStyle(fontSize: 11, color: colors.muted),
                          ),
                        )
                      : _seconds(context, title),
                );
                return Row(
                  crossAxisAlignment: narrow
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(top: narrow ? 2 : 0),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: _lead(colors, title),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: narrow
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                words,
                                const SizedBox(height: 4),
                                control,
                              ],
                            )
                          : words,
                    ),
                    if (!narrow) ...[const SizedBox(width: 6), control],
                    NoRowDrag(child: _menu(title)),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// Where to drag the row, its number and its kind.
  List<Widget> _lead(AppPalette colors, String title) => [
    NoRowDrag(
      child: ReorderableDragStartListener(
        index: index,
        enabled: enabled,
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: Tooltip(
            message: 'Drag to move “$title”',
            excludeFromSemantics: true,
            child: Icon(
              Icons.drag_indicator,
              size: 18,
              color: colors.muted.withValues(alpha: .6),
            ),
          ),
        ),
      ),
    ),
    SizedBox(
      width: 18,
      child: Text(
        '$number',
        textAlign: TextAlign.right,
        style: TextStyle(
          fontSize: 12,
          color: colors.muted,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ),
    const SizedBox(width: 6),
    ExcludeSemantics(
      child: Icon(loopKindIcon(item), size: 18, color: colors.muted),
    ),
  ];

  Widget _seconds(BuildContext context, String title) {
    final colors = appColors(context);
    Widget step(IconData icon, String key, String tip, int to) => IconButton(
      key: ValueKey('loop-$key-${entry.id}'),
      tooltip: tip,
      icon: Icon(icon, size: 16),
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        minimumSize: const Size(28, 28),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: enabled && to >= loopSecondsLeast && to <= loopSecondsMost
          ? () => onSeconds(to)
          : null,
    );
    return Container(
      decoration: ShapeDecoration(
        shape: StadiumBorder(side: BorderSide(color: colors.border)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          step(
            Icons.remove,
            'fewer',
            'Fewer seconds for “$title”',
            entry.seconds - 1,
          ),
          SizedBox(
            width: 34,
            child: Text(
              '${entry.seconds} s',
              key: ValueKey('loop-seconds-${entry.id}'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          step(
            Icons.add,
            'more',
            'More seconds for “$title”',
            entry.seconds + 1,
          ),
        ],
      ),
    );
  }

  Widget _menu(String title) => PopupMenuButton<String>(
    key: ValueKey('loop-menu-${entry.id}'),
    tooltip: 'Move or take out “$title”',
    enabled: enabled,
    padding: EdgeInsets.zero,
    icon: const Icon(Icons.more_vert, size: 18),
    style: IconButton.styleFrom(
      visualDensity: VisualDensity.compact,
      minimumSize: const Size(28, 30),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    onSelected: (v) => switch (v) {
      'up' => onMove(index - 1),
      'down' => onMove(index + 1),
      _ => onRemove(),
    },
    itemBuilder: (context) => [
      PopupMenuItem(
        key: const ValueKey('loop-move-up'),
        value: 'up',
        enabled: index > 0,
        child: const Text('Move up'),
      ),
      PopupMenuItem(
        key: const ValueKey('loop-move-down'),
        value: 'down',
        enabled: index < count - 1,
        child: const Text('Move down'),
      ),
      PopupMenuItem(
        key: const ValueKey('loop-take-out'),
        value: 'out',
        child: Text(
          'Take out of the loop',
          style: TextStyle(color: appColors(context).error),
        ),
      ),
    ],
  );
}

/// Where a countdown slide falls between the items.
class _CountRow extends StatelessWidget {
  final bool showing, last;
  const _CountRow({super.key, required this.showing, required this.last});

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final gold = colors.warning;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: showing ? gold : colors.border,
          width: showing ? 1.2 : 1,
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.timer_outlined, size: 15, color: gold),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Countdown slide · $loopCountdownSeconds s${last ? ' · then round again' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: gold),
            ),
          ),
        ],
      ),
    );
  }
}
