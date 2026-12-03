import 'dart:math' as math;

import 'package:church_service_timer/lyrics/slides_parts.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/ui_tools.dart';
import 'package:flutter/material.dart';

// The pieces of the "On the screens now" pane that are laid out on their
// own: the state pill, the bar of slide marks, the status line, Previous
// and Next, the strip of Clear, Black, Panic and Go back, and the strip of
// settings. The page (lyrics_page.dart) puts them together and holds what
// they open. See docs/LYRICS-DESIGN.md, "The Slides page".

/// What the screens showing Slides are doing: a slide is up, they are on a
/// standby screen (cleared, Panic, or nothing chosen yet), or black.
enum PaneState { live, standby, black }

/// The colour a [PaneState] is drawn in, from the theme's tokens, so it
/// reads in every theme. The words say it too: colour is never alone.
Color paneStateColor(AppPalette colors, PaneState state) => switch (state) {
  PaneState.live => colors.error,
  PaneState.standby => colors.warning,
  PaneState.black => colors.muted,
};

/// LIVE, STANDBY or BLACK in a small outlined pill.
class SlidesStatePill extends StatelessWidget {
  final PaneState state;
  const SlidesStatePill({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final color = paneStateColor(colors, state);
    final word = switch (state) {
      PaneState.live => 'LIVE',
      PaneState.standby => 'STANDBY',
      PaneState.black => 'BLACK',
    };
    return Semantics(
      container: true,
      label: 'The screens are $word',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: ShapeDecoration(
            shape: StadiumBorder(side: BorderSide(color: color)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                word,
                key: const ValueKey('lyrics-state-text'),
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The header of the pane: its name, the state pill, and a compact button
/// naming the screens that show slides, which opens the Screens choice.
class SlidesPaneHeader extends StatelessWidget {
  final PaneState state;

  /// "Church Auditorium", "2 groups" or "No screens".
  final String where;
  final bool noScreens, open;
  final VoidCallback? onWhere;
  const SlidesPaneHeader({
    super.key,
    required this.state,
    required this.where,
    required this.noScreens,
    required this.open,
    required this.onWhere,
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final label = Text(
      'ON THE SCREENS NOW',
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: sectionLabelStyle(context),
    );
    final button = Tooltip(
      message: 'Choose which screens show slides',
      child: Semantics(
        button: true,
        label:
            'Screens showing slides: $where. Choose which screens show slides',
        expanded: open,
        child: ExcludeSemantics(
          child: OutlinedButton(
            key: const ValueKey('lyrics-where'),
            onPressed: onWhere,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: const StadiumBorder(),
              foregroundColor: noScreens ? colors.warning : colors.muted,
              side: BorderSide(
                color: noScreens
                    ? colors.warning
                    : open
                    ? colors.accent
                    : colors.border,
              ),
            ),
            child: Text(
              where,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ),
      ),
    );
    final pill = SlidesStatePill(state: state);
    return LayoutBuilder(
      builder: (context, space) {
        // A narrow card (a phone, large text): the screens button goes
        // under the name so none of the three is cut.
        final narrow =
            space.maxWidth < MediaQuery.textScalerOf(context).scale(420);
        if (narrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              label,
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [pill, button],
              ),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: label),
            const SizedBox(width: 8),
            pill,
            const SizedBox(width: 8),
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: space.maxWidth * .45),
                child: button,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A round outline of the pane's state round the preview picture, drawn
/// only while LIVE; the room is kept otherwise so the picture never moves.
class SlidesPreviewFrame extends StatelessWidget {
  final bool live;

  /// The pre-service loop is showing: a gold frame, the colour of Standby.
  final bool loop;
  final Widget child;
  const SlidesPreviewFrame({
    super.key,
    required this.live,
    this.loop = false,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    return Container(
      key: const ValueKey('lyrics-preview-frame'),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: live
              ? colors.error
              : loop
              ? colors.warning
              : Colors.transparent,
          width: 2,
        ),
      ),
      child: child,
    );
  }
}

/// One mark per slide of the item, under the picture: the one showing lit,
/// earlier ones dimmer, a click or tap goes to that slide. An item with
/// more than [maxMarks] slides is grouped, so each mark stays wide enough
/// to hit: each mark then stands for a run of slides and goes to the first
/// of them.
class SlideMarks extends StatelessWidget {
  /// The most marks the bar draws.
  static const maxMarks = 24;

  /// Each slide's name, for its tooltip and screen reader label.
  final List<String> names;

  /// The slide showing, or null: nothing is lit.
  final int? lit;

  /// Every slide is behind: the screens are past the end of a passage.
  final bool allPast;

  /// Goes to a slide; null while the controls are locked.
  final ValueChanged<int>? onGo;

  /// The lit mark's colour, when not the LIVE red (the pre-service loop's
  /// gold), and what the bar is called to a screen reader.
  final Color? litColor;
  final String label;
  const SlideMarks({
    super.key,
    required this.names,
    required this.lit,
    this.allPast = false,
    this.onGo,
    this.litColor,
    this.label = 'Slides of this item',
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final n = names.length;
    if (n == 0) return const SizedBox(height: 16);
    final per = n > maxMarks ? (n / maxMarks).ceil() : 1;
    final marks = (n / per).ceil();
    return Semantics(
      container: true,
      label: label,
      child: SizedBox(
        key: const ValueKey('lyrics-marks'),
        height: 16,
        child: Row(
          children: [
            for (var m = 0; m < marks; m++) ...[
              if (m > 0) const SizedBox(width: 3),
              Expanded(child: _mark(context, colors, m, per)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _mark(BuildContext context, AppPalette colors, int m, int per) {
    final start = m * per, end = math.min(names.length, start + per) - 1;
    final on = !allPast && lit != null && lit! >= start && lit! <= end;
    final past = allPast || (lit != null && end < lit!);
    final name = per == 1 ? names[start] : 'Slides ${start + 1} to ${end + 1}';
    final color = on
        ? litColor ?? colors.error
        : past
        ? colors.muted
        : colors.track;
    return Tooltip(
      message: name,
      waitDuration: const Duration(milliseconds: 400),
      child: Semantics(
        button: onGo != null,
        selected: on,
        label: 'Go to $name',
        excludeSemantics: true,
        onTap: onGo == null ? null : () => onGo!(start),
        child: MouseRegion(
          cursor: onGo == null ? MouseCursor.defer : SystemMouseCursors.click,
          child: GestureDetector(
            key: ValueKey('lyrics-mark-$m'),
            behavior: HitTestBehavior.opaque,
            onTap: onGo == null ? null : () => onGo!(start),
            child: Center(
              child: Container(
                // The lit mark is also taller, so it is not told by colour
                // alone.
                height: on ? 8 : 6,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The pane's one status line: what is on the screens at the left, where
/// in it at the right, and past the end of a passage a small tag.
class SlidesStatusLine extends StatelessWidget {
  final String text, position;

  /// Past the end of the passage that was asked for.
  final bool beyond;
  const SlidesStatusLine({
    super.key,
    required this.text,
    this.position = '',
    this.beyond = false,
  });

  /// The tag's full sentence, kept as its tooltip.
  static const beyondNote =
      'Beyond the passage you asked for. Next and Previous carry on one verse at a time.';

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            text,
            key: const ValueKey('lyrics-status'),
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
        ),
        if (beyond) ...[
          const SizedBox(width: 8),
          Tooltip(
            message: beyondNote,
            triggerMode: TooltipTriggerMode.tap,
            child: Semantics(
              label: beyondNote,
              excludeSemantics: true,
              child: Container(
                key: const ValueKey('lyrics-beyond'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                decoration: ShapeDecoration(
                  shape: StadiumBorder(side: BorderSide(color: colors.warning)),
                ),
                child: Text(
                  'Beyond the passage',
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(fontSize: 11, color: colors.warning),
                ),
              ),
            ),
          ),
        ],
        if (position.isNotEmpty) ...[
          const SizedBox(width: 8),
          Text(
            position,
            key: const ValueKey('lyrics-position'),
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontSize: 12,
              color: colors.muted,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }
}

/// A key as a small cap beside a button's words.
class PaneKey extends StatelessWidget {
  final String? text;
  final IconData? icon;
  const PaneKey({super.key, this.text, this.icon});
  @override
  Widget build(BuildContext context) {
    final color = DefaultTextStyle.of(
      context,
    ).style.color?.withValues(alpha: .7);
    final scaler = MediaQuery.textScalerOf(context);
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
          border: Border.all(color: color ?? Colors.grey),
          borderRadius: BorderRadius.circular(5),
        ),
        child: icon != null
            ? Icon(icon, size: scaler.scale(11), color: color)
            : Text(
                text!,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
      ),
    );
  }
}

/// Previous, smaller, and Next, the big primary button, about 1 : 2.2.
class SlidesGoRow extends StatelessWidget {
  final bool enabled, keyHints;
  final VoidCallback onPrevious, onNext;
  const SlidesGoRow({
    super.key,
    required this.enabled,
    required this.keyHints,
    required this.onPrevious,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    Widget words(String label, double size, Widget? hint) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(fontSize: size, fontWeight: FontWeight.w600),
          ),
          if (keyHints && hint != null) ...[const SizedBox(width: 8), hint],
        ],
      ),
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    return IntrinsicHeight(
      child: Row(
        key: const ValueKey('lyrics-transport'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 10,
            child: MergeSemantics(
              child: Tooltip(
                message: 'Previous slide (left arrow)',
                child: OutlinedButton(
                  key: const ValueKey('lyrics-previous'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    shape: shape,
                  ),
                  onPressed: enabled ? onPrevious : null,
                  child: words(
                    'Previous',
                    14,
                    const PaneKey(icon: Icons.arrow_back),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 22,
            child: MergeSemantics(
              child: Tooltip(
                message: 'Next slide (right arrow or Space)',
                child: FilledButton(
                  key: const ValueKey('lyrics-next'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    shape: shape,
                  ),
                  onPressed: enabled ? onNext : null,
                  child: words('Next', 16, const PaneKey(text: 'Space')),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One cell of the strip of four.
class _OffCell {
  final String key, label, keyName, tooltip;
  final VoidCallback? onPressed, onLongPress, onSecondary;
  final bool lit;
  final Color? color;
  const _OffCell(
    this.key,
    this.label,
    this.keyName,
    this.tooltip, {
    this.onPressed,
    this.onLongPress,
    this.onSecondary,
    this.lit = false,
    this.color,
  });
}

/// Clear, Black, Panic and Go back: one strip of four equal, quiet buttons.
/// The one in force (cleared, black or panic) stays lit, and says so to a
/// screen reader; Panic is in the warning colour; Go back is off with
/// nothing to go back to. Holding Panic, or a right-click on it, chooses
/// what it shows ([onPanicChoose]) without putting the panic screen up.
class SlidesOffStrip extends StatelessWidget {
  final bool enabled, keyHints, canGoBack, canClear;
  final bool cleared, black, panicking;
  final VoidCallback onClear, onBlack, onPanic, onPanicChoose, onBack;
  const SlidesOffStrip({
    super.key,
    required this.enabled,
    required this.keyHints,
    required this.canGoBack,
    required this.canClear,
    required this.cleared,
    required this.black,
    required this.panicking,
    required this.onClear,
    required this.onBlack,
    required this.onPanic,
    required this.onPanicChoose,
    required this.onBack,
  });

  /// What Panic's tooltip says: it can be held.
  static const panicTip =
      'Put the safe screen on every screen at once. Press and hold, or right-click, to choose what it shows';

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final cells = [
      _OffCell(
        'lyrics-clear',
        'Clear',
        'Esc',
        'Clear the slide',
        onPressed: enabled && canClear ? onClear : null,
        lit: cleared,
      ),
      _OffCell(
        'lyrics-black',
        'Black',
        'B',
        black ? 'Bring the slide back' : 'Black screens',
        onPressed: enabled ? onBlack : null,
        lit: black,
      ),
      _OffCell(
        'lyrics-panic',
        'Panic',
        'P',
        panicTip,
        onPressed: enabled ? onPanic : null,
        onLongPress: enabled ? onPanicChoose : null,
        onSecondary: enabled ? onPanicChoose : null,
        lit: panicking,
        color: colors.error,
      ),
      _OffCell(
        'lyrics-back',
        'Go back',
        'Backspace',
        'Back to what was on the screens before the last change',
        onPressed: enabled && canGoBack ? onBack : null,
      ),
    ];
    return Container(
      key: const ValueKey('lyrics-safety'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < cells.length; i++) ...[
              if (i > 0) VerticalDivider(width: 1, color: colors.border),
              Expanded(child: _cell(context, colors, cells[i])),
            ],
          ],
        ),
      ),
    );
  }

  Widget _cell(BuildContext context, AppPalette colors, _OffCell cell) {
    final fg = cell.color ?? colors.text;
    final button = TextButton(
      key: ValueKey(cell.key),
      onPressed: cell.onPressed,
      onLongPress: cell.onLongPress,
      style: TextButton.styleFrom(
        foregroundColor: fg,
        disabledForegroundColor: cell.lit
            ? fg
            : colors.muted.withValues(alpha: .55),
        backgroundColor: cell.lit
            ? (cell.color ?? colors.warning).withValues(alpha: .18)
            : null,
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const RoundedRectangleBorder(),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              cell.label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 13,
                fontWeight: cell.lit ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
            if (keyHints) ...[
              const SizedBox(height: 2),
              PaneKey(text: cell.keyName),
            ],
          ],
        ),
      ),
    );
    return MergeSemantics(
      child: Semantics(
        // A lit cell is the state in force, said to a screen reader too.
        toggled: cell.key == 'lyrics-back' ? null : cell.lit,
        child: Tooltip(
          message: cell.tooltip,
          child: cell.onSecondary == null
              ? button
              : GestureDetector(
                  onSecondaryTap: cell.onSecondary,
                  child: button,
                ),
        ),
      ),
    );
  }
}

/// One cell of the strip of settings: its name and what is chosen now.
class SlidesSettingCell extends StatelessWidget {
  final String name, value;
  final bool open;
  final VoidCallback onTap;
  final Color? valueColor;
  final Key? headerKey;
  const SlidesSettingCell({
    super.key,
    this.headerKey,
    required this.name,
    required this.value,
    required this.open,
    required this.onTap,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    return SlidesFoldHeader(
      child: MergeSemantics(
        child: Semantics(
          button: true,
          expanded: open,
          child: Material(
            color: open ? colors.track : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(
                color: open ? colors.border : Colors.transparent,
              ),
            ),
            child: InkWell(
              key: headerKey,
              customBorder: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name.toUpperCase(),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w700,
                        color: open ? colors.accent : colors.muted,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      value,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: valueColor ?? colors.text,
                      ),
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

/// The four settings as one strip of cells; on a narrow card (a phone, large
/// text) two rows of two.
class SlidesSettingsStrip extends StatelessWidget {
  final List<SlidesSettingCell> cells;
  const SlidesSettingsStrip({super.key, required this.cells});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, space) {
        final two =
            space.maxWidth < MediaQuery.textScalerOf(context).scale(440);
        Widget row(List<SlidesSettingCell> some) => IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < some.length; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                Expanded(child: some[i]),
              ],
            ],
          ),
        );
        return Column(
          key: const ValueKey('lyrics-settings-strip'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: two
              ? [
                  row(cells.sublist(0, 2)),
                  const SizedBox(height: 4),
                  row(cells.sublist(2)),
                ]
              : [row(cells)],
        );
      },
    );
  }
}
