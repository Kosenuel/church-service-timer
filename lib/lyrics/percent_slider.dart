import 'package:flutter/material.dart';

/// A percentage slider that moves smoothly: a name on the left, the slider,
/// and the value on the right. It slides in 1% steps with no marks, and
/// the arrow keys move it by about 5%.
///
/// While it is dragged, the value is held here, so only this row is drawn
/// again, not the page. Nothing is saved until the knob is let go, and
/// then [onSave] is called once. The knob stays where it was let go until
/// the saved value ([value]) has caught up with it, so it never flicks back
/// to the old value in between.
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
  const PercentSlider({
    super.key,
    required this.sliderKey,
    required this.name,
    required this.value,
    this.min = 0,
    this.max = 100,
    required this.onSave,
    this.shownWhenOff,
  });

  @override
  State<PercentSlider> createState() => _PercentSliderState();
}

class _PercentSliderState extends State<PercentSlider> {
  /// Where the knob was last moved or let go, until the saved value matches.
  double? _held;

  @override
  void didUpdateWidget(PercentSlider old) {
    super.didUpdateWidget(old);
    final held = _held;
    if (held != null && !_dragging && held.round() == widget.value) {
      _held = null;
    }
  }

  bool _dragging = false;

  Future<void> _save(double v) async {
    _dragging = false;
    final save = widget.onSave;
    if (save == null) return;
    final at = v.round();
    final kept = await save(at);
    if (!mounted) return;
    // Not saved, or nothing to change: the knob goes back to the saved
    // value. Otherwise it stays until the saved value arrives.
    if (!kept || widget.value == at) setState(() => _held = null);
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
            Text(widget.name),
            Expanded(child: slider),
            SizedBox(width: 48, child: readout),
          ],
        );
      },
    );
  }
}
