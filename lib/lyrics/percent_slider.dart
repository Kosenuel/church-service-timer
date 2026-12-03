import 'package:flutter/material.dart';

/// A percentage slider that moves smoothly: a name on the left, the slider,
/// and the value on the right. It slides in 1% steps with no marks, and
/// the arrow keys move it by about 5%.
///
/// While it is dragged, the value is held here, so only this row is drawn
/// again, not the page. Nothing is saved until the knob is let go, and
/// then [onSave] is called once. The knob stays where it was let go until
/// the saved value ([value]) arrives, so it never flicks back to the old
/// value in between; whatever value arrives (what was let go, a clamped one,
/// or one changed elsewhere) is then the one shown.
class PercentSlider extends StatefulWidget {
  /// The key of the slider itself.
  final Key sliderKey;
  final String name;

  /// The saved value, in percent.
  final int value;
  final int min, max;

  /// Saves the value let go at; true when it was kept.
  final Future<bool> Function(int value)? onSave;

  /// Set when the slider does not apply to the look chosen (Dim with dark
  /// words): the knob rests here, cannot be moved, and the value is a dash.
  /// With [onSave] null and this not set, it is only switched off, and
  /// still shows the saved value.
  final int? shownWhenOff;

  /// The width of the name's column when the slider sits on one line, so
  /// that several sliders under each other start and end at the same
  /// places. Without it the name takes the width it needs.
  final double? labelWidth;
  const PercentSlider({
    super.key,
    required this.sliderKey,
    required this.name,
    required this.value,
    this.min = 0,
    this.max = 100,
    required this.onSave,
    this.shownWhenOff,
    this.labelWidth,
  });

  /// The width that fits the longest of [names] at the reader's text size,
  /// for [labelWidth].
  static double widthFor(BuildContext context, List<String> names) {
    final style = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    var most = 0.0;
    for (final name in names) {
      final p = TextPainter(
        text: TextSpan(text: name, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      most = p.width > most ? p.width : most;
      p.dispose();
    }
    // A little over, so a name never ends at the very edge.
    return most.ceilToDouble() + 8;
  }

  @override
  State<PercentSlider> createState() => _PercentSliderState();
}

class _PercentSliderState extends State<PercentSlider> {
  /// Where the knob was last moved or let go, until the saved value matches.
  double? _held;

  @override
  void didUpdateWidget(PercentSlider old) {
    super.didUpdateWidget(old);
    // A new saved value (what was let go, a clamped one, or another place
    // changed it) is the one to show, unless the knob is being dragged.
    if (widget.value != old.value && !_dragging) _held = null;
  }

  bool _dragging = false;

  /// Counts the releases, so that a late one does not clear the knob of a
  /// later one (the arrow keys, pressed quickly).
  int _releases = 0;

  Future<void> _save(double v) async {
    _dragging = false;
    final save = widget.onSave;
    if (save == null) return;
    final at = v.round(), mine = ++_releases;
    final kept = await save(at);
    if (!mounted || mine != _releases) return;
    // Not saved, or nothing to change: the knob goes back to the saved
    // value. Otherwise the saved value is on its way and replaces it; if it
    // has not come by the next frame (it was refused or left as it was),
    // the knob shows the saved value rather than keep a stale one.
    if (!kept || widget.value == at) {
      setState(() => _held = null);
      return;
    }
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted && !_dragging && mine == _releases && _held != null) {
          setState(() => _held = null);
        }
      })
      ..scheduleFrame();
  }

  @override
  Widget build(BuildContext context) {
    final off = widget.shownWhenOff;
    final on = widget.onSave != null && off == null;
    final shown = off != null
        ? off.toDouble()
        : (_held ?? widget.value.toDouble());
    final slider = Slider(
      key: widget.sliderKey,
      value: shown.clamp(widget.min.toDouble(), widget.max.toDouble()),
      min: widget.min.toDouble(),
      max: widget.max.toDouble(),
      label: '${shown.round()}%',
      semanticFormatterCallback: (v) => '${v.round()}%',
      onChangeStart: on ? (_) => _dragging = true : null,
      // Whole percents, so what is shown is what is saved.
      onChanged: on ? (v) => setState(() => _held = v.roundToDouble()) : null,
      onChangeEnd: on ? _save : null,
    );
    final readout = Text(
      off == null ? '${shown.round()}%' : '—',
      textAlign: TextAlign.right,
    );
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return LayoutBuilder(
      builder: (context, space) {
        // Little room (a phone, or large text): the name and the value on
        // one line, and the slider the whole width under them, rather than
        // a track a thumb wide.
        if (space.maxWidth < 330 || scale > 1.3) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text(widget.name)),
                  readout,
                ],
              ),
              slider,
            ],
          );
        }
        return Row(
          children: [
            widget.labelWidth == null
                ? Text(widget.name)
                : SizedBox(width: widget.labelWidth, child: Text(widget.name)),
            Expanded(child: slider),
            SizedBox(width: 48, child: readout),
          ],
        );
      },
    );
  }
}
