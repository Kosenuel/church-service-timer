import 'dart:math' as math;

import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/lyric_photos.dart';
import 'package:church_service_timer/lyrics/lyric_stage.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:flutter/material.dart';

// The pieces of the Slides page's output pane and Library that are laid
// out on their own: the four buttons, the rows that fold open, the Add
// row and the line of keys. See docs/LYRICS-DESIGN.md, "The Slides page".

/// A background's name as the picker and the Background row call it.
String lyricBackgroundName(String id) {
  if (id.startsWith('custom:')) return 'Your picture';
  if (id.startsWith('photo:')) {
    return lyricPhotoById(id.substring(6))?.title ?? 'Photo';
  }
  return lyricDrawnBackgrounds[id] ?? id;
}

/// The background picker's group for [id]: designs, nature, people or
/// yours.
String lyricBackgroundGroup(String id) {
  if (id.startsWith('custom:')) return 'yours';
  if (id.startsWith('photo:')) {
    return lyricPhotoById(id.substring(6))?.kind ?? 'nature';
  }
  return 'designs';
}

/// The closed Look row: "Dim 70% · Medium · Centre · Gentle", and the
/// corner countdown when it is on. Built from the look as it is, so it
/// never says something the screens do not show. With the look different
/// for songs and Bible passages, [kind]'s look ("Songs: …", "Bible: …").
String lyricLookSummary(LyricsLook look, {LookKind kind = LookKind.songs}) {
  final k = look.of(kind);
  final words = [
    // The bottom band first, as the biggest change to how the words look.
    if (k.usesBand)
      'Bottom band · ${k.band.height == 'quarter' ? 'a quarter' : 'a third'}'
          '${look.bandOnGreen ? ' · green' : ''}',
    k.darkInk ? 'Not dimmed' : 'Dim ${k.dim}%',
    switch (k.size) {
      's' => 'Small',
      'l' => 'Large',
      _ => 'Medium',
    },
    k.align == 'left' ? 'Left' : 'Centre',
    look.moving ? 'Gentle' : 'Still',
    // Said only when it is not the usual, and only of a look Bible
    // passages use.
    if (k.versesPerSlide != 'fill' && (!look.perKind || kind == LookKind.bible))
      switch (k.versesPerSlide) {
        '1' => 'One verse',
        '2' => 'Two verses',
        _ => 'Three verses',
      },
    if (!k.shadow) 'No shadow',
    if (look.chip) 'Countdown',
  ].join(' · ');
  return look.perKind ? '${lookKindShort(kind)}: $words' : words;
}

/// "Songs" or "Bible", as the strip's cells name a look.
String lookKindShort(LookKind kind) =>
    kind == LookKind.bible ? 'Bible' : 'Songs';

/// "Songs look" or "Bible look", as the pane's tag names the look in force.
String lookKindName(LookKind kind) =>
    kind == LookKind.bible ? 'Bible look' : 'Songs look';

/// Marks a cell of the strip of settings, so the page's keys can leave Space
/// to it: Space opens and closes a focused cell instead of moving on a
/// slide.
class SlidesFoldHeader extends StatelessWidget {
  final Widget child;
  const SlidesFoldHeader({super.key, required this.child});
  @override
  Widget build(BuildContext context) => child;
}

/// Whether the keyboard is on a cell of the strip of settings.
bool slidesFoldHasFocus() =>
    FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<SlidesFoldHeader>() !=
    null;

/// A hairline between the rows of the output pane.
class SlidesHairline extends StatelessWidget {
  const SlidesHairline({super.key});
  @override
  Widget build(BuildContext context) =>
      Divider(height: 1, thickness: 1, color: appColors(context).border);
}

/// One of the four buttons: its words and, under them, its key.
class _Transport {
  final String key, label, tooltip;
  final String? hint;
  final IconData? arrow;
  final int flex;
  final VoidCallback? onPressed;
  final bool primary, on;
  const _Transport(
    this.key,
    this.label,
    this.tooltip, {
    this.hint,
    this.arrow,
    this.flex = 10,
    this.onPressed,
    this.primary = false,
    this.on = false,
  });
}

/// Previous, Next, Clear and Black in one row at one height, Next the
/// widest and filled. They never wrap: when the row is narrow (a phone,
/// large text) the keys under the words go first, then the words get
/// smaller together, so the four still read as one set.
class SlidesTransport extends StatelessWidget {
  final bool enabled, showing, black, keyHints;
  final VoidCallback onPrevious, onNext, onClear, onBlack;
  const SlidesTransport({
    super.key,
    required this.enabled,
    required this.showing,
    required this.black,
    required this.keyHints,
    required this.onPrevious,
    required this.onNext,
    required this.onClear,
    required this.onBlack,
  });

  static const gap = 6.0;
  static const _inset = 6.0;

  @override
  Widget build(BuildContext context) {
    final buttons = [
      _Transport(
        'lyrics-previous',
        'Previous',
        'Previous slide',
        arrow: Icons.arrow_back,
        onPressed: enabled ? onPrevious : null,
      ),
      _Transport(
        'lyrics-next',
        'Next',
        'Next slide',
        arrow: Icons.arrow_forward,
        hint: 'or Space',
        flex: 16,
        primary: true,
        onPressed: enabled ? onNext : null,
      ),
      _Transport(
        'lyrics-clear',
        'Clear',
        'Clear the slide',
        hint: 'Esc',
        onPressed: enabled && showing ? onClear : null,
      ),
      _Transport(
        'lyrics-black',
        'Black',
        black ? 'Bring the slide back' : 'Black screens',
        hint: 'B',
        on: black,
        onPressed: enabled ? onBlack : null,
      ),
    ];
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    double measure(String text, TextStyle style) {
      final p = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: dir,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final w = p.width;
      p.dispose();
      return w;
    }

    const label = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      fontFamily: appFontFamily,
    );
    const hintStyle = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w500,
      fontFamily: appFontFamily,
    );
    return LayoutBuilder(
      builder: (context, space) {
        final flexes = buttons.fold<int>(0, (a, b) => a + b.flex);
        final room = space.maxWidth - gap * (buttons.length - 1);
        double inner(_Transport b) => room * b.flex / flexes - _inset * 2 - 2;
        // The keys show only when every one fits under its words.
        final hints =
            keyHints &&
            buttons.every((b) {
              final arrow = b.arrow == null ? 0 : scaler.scale(12) + 3;
              final words = b.hint == null ? 0 : measure(b.hint!, hintStyle);
              return arrow + words <= inner(b);
            });
        // One size for all four words, as large as fits.
        var factor = 1.0;
        for (final b in buttons) {
          factor = math.min(factor, inner(b) / measure(b.label, label));
        }
        final size = 14 * factor.clamp(.6, 1.0);
        return IntrinsicHeight(
          child: Row(
            key: const ValueKey('lyrics-transport'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < buttons.length; i++) ...[
                if (i > 0) const SizedBox(width: gap),
                Expanded(
                  flex: buttons[i].flex,
                  child: _button(context, buttons[i], size, hints),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _button(BuildContext context, _Transport b, double size, bool hints) {
    final colors = appColors(context);
    final content = FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            b.label,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(fontSize: size, fontWeight: FontWeight.w500),
          ),
          if (hints && (b.hint != null || b.arrow != null)) ...[
            const SizedBox(height: 2),
            _KeyUnder(arrow: b.arrow, words: b.hint),
          ],
        ],
      ),
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    const padding = EdgeInsets.symmetric(horizontal: _inset, vertical: 10);
    const minimum = Size(0, 48);
    final Widget button;
    if (b.primary) {
      button = FilledButton(
        key: ValueKey(b.key),
        style: FilledButton.styleFrom(
          padding: padding,
          minimumSize: minimum,
          shape: shape,
        ),
        onPressed: b.onPressed,
        child: content,
      );
    } else if (b.on) {
      // Black is on: the button is black, as the screens are.
      button = FilledButton(
        key: ValueKey(b.key),
        style: FilledButton.styleFrom(
          padding: padding,
          minimumSize: minimum,
          shape: shape.copyWith(side: BorderSide(color: colors.text)),
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
        ),
        onPressed: b.onPressed,
        child: content,
      );
    } else {
      button = OutlinedButton(
        key: ValueKey(b.key),
        style: OutlinedButton.styleFrom(
          padding: padding,
          minimumSize: minimum,
          shape: shape,
        ),
        onPressed: b.onPressed,
        child: content,
      );
    }
    return MergeSemantics(
      child: Semantics(
        toggled: b.key == 'lyrics-black' ? b.on : null,
        child: Tooltip(message: b.tooltip, child: button),
      ),
    );
  }
}

/// A key as a small cap beside a button's words.
class _Kbd extends StatelessWidget {
  final String text;
  const _Kbd(this.text);
  @override
  Widget build(BuildContext context) {
    final color = DefaultTextStyle.of(
      context,
    ).style.color?.withValues(alpha: .7);
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
          border: Border.all(color: color ?? Colors.grey),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: color,
          ),
        ),
      ),
    );
  }
}

/// Go back and Panic under the four buttons: one row, each with its key on
/// a computer. Panic puts the safe screen on every screen; Go back returns
/// to what was on them before the last change.
class SlidesSafetyRow extends StatelessWidget {
  final bool enabled, canGoBack, keyHints;
  final VoidCallback onBack, onPanic;

  /// Holding Panic, or a right-click on it, opens the choice of what it
  /// shows.
  final VoidCallback? onPanicChoose;

  /// Panic's screen is the one showing.
  final bool panicking;
  const SlidesSafetyRow({
    super.key,
    required this.enabled,
    required this.canGoBack,
    required this.keyHints,
    required this.onBack,
    required this.onPanic,
    this.onPanicChoose,
    this.panicking = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    Widget button({
      required String key,
      required String label,
      required String keyName,
      required String tooltip,
      required VoidCallback? onPressed,
      Color? color,
      VoidCallback? onChoose,
      bool lit = false,
    }) {
      final style = OutlinedButton.styleFrom(
        backgroundColor: lit ? color?.withValues(alpha: .18) : null,
        minimumSize: const Size(0, 40),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        foregroundColor: color,
        side: color == null || onPressed == null
            ? null
            : BorderSide(color: color.withValues(alpha: .7)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      );
      final pressed = OutlinedButton(
        key: ValueKey(key),
        style: style,
        onPressed: onPressed,
        onLongPress: onChoose,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (keyHints) ...[const SizedBox(width: 8), _Kbd(keyName)],
            ],
          ),
        ),
      );
      return MergeSemantics(
        child: Semantics(
          toggled: key == 'lyrics-panic' ? lit : null,
          child: Tooltip(
            message: tooltip,
            child: onChoose == null
                ? pressed
                : GestureDetector(onSecondaryTap: onChoose, child: pressed),
          ),
        ),
      );
    }

    return Row(
      key: const ValueKey('lyrics-safety'),
      children: [
        Expanded(
          child: button(
            key: 'lyrics-back',
            label: 'Go back',
            keyName: 'Backspace',
            tooltip: 'Back to what was on the screens before the last change',
            onPressed: enabled && canGoBack ? onBack : null,
          ),
        ),
        const SizedBox(width: SlidesTransport.gap),
        Expanded(
          child: button(
            key: 'lyrics-panic',
            label: 'Panic',
            keyName: 'P',
            tooltip:
                'Put the safe screen on every screen at once. Press and hold, or right-click, to choose what it shows',
            onPressed: enabled ? onPanic : null,
            onChoose: enabled ? onPanicChoose : null,
            lit: panicking,
            color: colors.error,
          ),
        ),
      ],
    );
  }
}

/// A small box by the controls showing what Next will put up: the slide,
/// drawn small as the screens will draw it, and its name. With nothing to
/// show it says so plainly.
class SlidesNextBox extends StatelessWidget {
  /// The next slide's picture field, or null.
  final Json? field;

  /// Under the name: the song or passage it belongs to, or a note.
  final String title, detail;

  /// What the box says when there is nothing next.
  final String empty;
  const SlidesNextBox({
    super.key,
    required this.field,
    required this.title,
    required this.detail,
    required this.empty,
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final field = this.field;
    final label = TextStyle(
      fontSize: 11,
      letterSpacing: 1.1,
      fontWeight: FontWeight.w600,
      color: colors.muted,
    );
    return Semantics(
      container: true,
      label: field == null ? empty : 'Next: $title. $detail',
      child: ExcludeSemantics(
        child: Material(
          key: const ValueKey('lyrics-next-box'),
          color: colors.input,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: colors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Row(
              children: [
                if (field != null) ...[
                  SizedBox(
                    width: 84,
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: ColoredBox(
                          color: Colors.black,
                          child: LyricStage(data: field),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: ConstrainedBox(
                    // The picture's height, so the box is the same height
                    // with or without one.
                    constraints: const BoxConstraints(minHeight: 47),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'NEXT',
                          key: const ValueKey('lyrics-next-label'),
                          style: label,
                        ),
                        if (field == null)
                          Text(
                            empty,
                            key: const ValueKey('lyrics-next-empty'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: colors.muted),
                          )
                        else ...[
                          Text(
                            title,
                            key: const ValueKey('lyrics-next-title'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            detail,
                            key: const ValueKey('lyrics-next-detail'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: colors.muted),
                          ),
                        ],
                      ],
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
}

/// A key under a button's words: an arrow (Roboto has none, so it is
/// drawn) and words such as "or Space".
class _KeyUnder extends StatelessWidget {
  final IconData? arrow;
  final String? words;
  const _KeyUnder({this.arrow, this.words});
  @override
  Widget build(BuildContext context) {
    final color = DefaultTextStyle.of(
      context,
    ).style.color?.withValues(alpha: .66);
    // One height whether it is an arrow or words, so the four buttons'
    // words line up.
    return ExcludeSemantics(
      child: SizedBox(
        height: MediaQuery.textScalerOf(context).scale(14),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (arrow != null)
              Icon(
                arrow,
                size: MediaQuery.textScalerOf(context).scale(12),
                color: color,
              ),
            if (arrow != null && words != null) const SizedBox(width: 3),
            if (words != null)
              Text(
                words!,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The keys of the Slides page as one quiet line under the slides.
class SlidesKeysLine extends StatelessWidget {
  const SlidesKeysLine({super.key});
  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final style = TextStyle(fontSize: 12, color: colors.muted);
    InlineSpan key(String text, {IconData? icon}) => WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.symmetric(horizontal: 5),
        decoration: BoxDecoration(
          border: Border.all(color: colors.border),
          borderRadius: BorderRadius.circular(4),
        ),
        child: icon != null
            ? Icon(
                icon,
                size: MediaQuery.textScalerOf(context).scale(12),
                color: colors.muted,
                semanticLabel: text,
              )
            : Text(text, style: style),
      ),
    );
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          key('Right arrow', icon: Icons.arrow_forward),
          const TextSpan(text: ' next · '),
          key('Left arrow', icon: Icons.arrow_back),
          const TextSpan(text: ' previous · '),
          key('Esc'),
          const TextSpan(text: ' clear · '),
          key('B'),
          const TextSpan(text: ' black · '),
          key('N'),
          const TextSpan(text: ' next in plan · '),
          key('P'),
          const TextSpan(text: ' panic · '),
          key('Backspace'),
          const TextSpan(text: ' go back · '),
          key('Up and down arrows', icon: Icons.swap_vert),
          const TextSpan(text: ' library · '),
          key('F2'),
          const TextSpan(text: ' edit'),
        ],
      ),
      key: const ValueKey('lyrics-tip'),
    );
  }
}

/// What one Add button says, in full and shortened.
class SlidesAdd {
  final String key, full, short, tooltip;
  final VoidCallback? onPressed;

  /// Whether this button takes its short words before the others do, when
  /// the full words do not fit (the longest, newest one).
  final bool shortensFirst;
  const SlidesAdd(
    this.key,
    this.full,
    this.short,
    this.tooltip,
    this.onPressed, {
    this.shortensFirst = false,
  });
}

/// The Add buttons as one quiet row. They keep their full words when those
/// fit on one row; when they do not, the button that shortens first takes
/// its short words, then all of them, and last they wrap onto a second row
/// rather than cut a word.
class SlidesAddRow extends StatelessWidget {
  final List<SlidesAdd> buttons;
  const SlidesAddRow({super.key, required this.buttons});

  static const gap = 6.0, _inset = 6.0;
  static const _style = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    fontFamily: appFontFamily,
  );

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    double measure(String text) {
      final p = TextPainter(
        text: TextSpan(text: text, style: _style),
        textDirection: dir,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final w = p.width;
      p.dispose();
      // A little over, so a word never ends at the very edge.
      return w + _inset * 2 + 2;
    }

    return LayoutBuilder(
      builder: (context, space) {
        final room = space.maxWidth - gap * (buttons.length - 1);
        double sum(List<double> w) => w.fold(0, (a, b) => a + b);
        // 0: every full word, 1: only the first to shorten, 2: all short.
        bool isShort(SlidesAdd b, int step) =>
            step == 2 || (step == 1 && b.shortensFirst);
        List<double> widths(int step) => [
          for (final b in buttons) measure(isShort(b, step) ? b.short : b.full),
        ];
        var step = 0;
        while (step < 2 && sum(widths(step)) > room) {
          step++;
        }
        final w = widths(step);
        Widget button(int i, {bool expand = true}) {
          final b = buttons[i];
          final child = Tooltip(
            message: b.tooltip,
            child: OutlinedButton(
              key: ValueKey(b.key),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: _inset,
                  vertical: 8,
                ),
                minimumSize: const Size(0, 40),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
                textStyle: _style,
              ),
              onPressed: b.onPressed,
              child: Text(
                isShort(b, step) ? b.short : b.full,
                maxLines: 1,
                softWrap: false,
                semanticsLabel: b.tooltip,
              ),
            ),
          );
          return expand
              ? Expanded(flex: (w[i] * 10).round(), child: child)
              : child;
        }

        if (sum(w) <= room) {
          return Row(
            key: const ValueKey('lyrics-add-row'),
            children: [
              for (var i = 0; i < buttons.length; i++) ...[
                if (i > 0) const SizedBox(width: gap),
                button(i),
              ],
            ],
          );
        }
        return Wrap(
          key: const ValueKey('lyrics-add-row'),
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var i = 0; i < buttons.length; i++) button(i, expand: false),
          ],
        );
      },
    );
  }
}
