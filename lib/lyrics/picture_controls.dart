import 'dart:math' as math;

import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/lyric_stage.dart';
import 'package:church_service_timer/lyrics/picture_stage.dart';
import 'package:church_service_timer/lyrics/slide_pictures.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The size of a picture file in words: "410 KB", "2.4 MB".
String pictureFileSize(int bytes) => bytes >= 1000000
    ? '${(bytes / 1000000).toStringAsFixed(1)} MB'
    : '${math.max(1, (bytes / 1000).round())} KB';

/// How a picture meets a screen of another shape, as the mockup lays it
/// out: Fit or Fill; with Fit, Soft copy or Black on the sides; with Fill,
/// a small copy of the picture with the point that stays in view (drag it,
/// or use the arrow keys) and the box the main screen shows. Each change is
/// handed to [onChanged] at once, except a drag, which is handed over when
/// it ends (the picture under it follows it as it moves).
class PictureShapeControls extends StatefulWidget {
  final SlidePicture picture;
  final ValueChanged<SlidePicture>? onChanged;

  /// Keys of its parts start with this, to keep two on a page apart.
  final String keyPrefix;

  /// "picture" or "slide": what the help lines call it.
  final String what;
  const PictureShapeControls({
    super.key,
    required this.picture,
    required this.onChanged,
    this.keyPrefix = 'picture',
    this.what = 'picture',
  });

  @override
  State<PictureShapeControls> createState() => _PictureShapeControlsState();
}

class _PictureShapeControlsState extends State<PictureShapeControls> {
  /// The point while it is dragged, before it is handed over.
  Offset? _dragging;

  SlidePicture get p => widget.picture;
  String get k => widget.keyPrefix;
  bool get _on => widget.onChanged != null;

  void _set(SlidePicture next) {
    if (next != p) widget.onChanged?.call(next);
  }

  Widget _row(String name, Widget control) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 4,
      children: [Text(name), control],
    ),
  );

  Widget _segments(
    String key,
    String value,
    Map<String, String> options,
    SlidePicture Function(String v) change,
  ) => SegmentedButton<String>(
    key: ValueKey('$k-$key'),
    showSelectedIcon: false,
    style: const ButtonStyle(visualDensity: VisualDensity.compact),
    segments: [
      for (final e in options.entries)
        ButtonSegment(value: e.key, label: Text(e.value)),
    ],
    selected: {value},
    onSelectionChanged: _on ? (v) => _set(change(v.single)) : null,
  );

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(fontSize: 12, color: appColors(context).muted);
    return Column(
      key: ValueKey('$k-shape'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _row(
          'When the shape differs',
          _segments('fit', p.fit, slidePictureFits, (v) => p.copyWith(fit: v)),
        ),
        if (!p.fills) ...[
          _row(
            'Sides',
            _segments(
              'sides',
              p.sides,
              slidePictureSides,
              (v) => p.copyWith(sides: v),
            ),
          ),
          Text(
            p.sides == 'soft'
                ? 'The whole ${widget.what} shows. The empty sides get a soft, darkened copy of it.'
                : 'The whole ${widget.what} shows. The empty sides are black.',
            key: ValueKey('$k-fit-note'),
            style: muted,
          ),
        ] else ...[
          const SizedBox(height: 4),
          Text('Keep in view', style: muted),
          const SizedBox(height: 6),
          Center(child: _pad(context)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton(
                key: ValueKey('$k-centre'),
                onPressed: _on ? () => _set(p.copyWith(fx: .5, fy: .5)) : null,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Centre'),
              ),
              Text('Drag the point, or use the arrow keys.', style: muted),
            ],
          ),
        ],
        const SizedBox(height: 4),
        Text('Saved with this ${widget.what}. Never stretched.', style: muted),
      ],
    );
  }

  /// The small picture to drag the point on: the picture whole, the box
  /// a 16:9 screen shows outlined, and the point.
  Widget _pad(BuildContext context) {
    final colors = appColors(context);
    final at = _dragging ?? Offset(p.fx, p.fy);
    final w = p.aspect >= 1 ? 240.0 : math.max(80.0, 170 * p.aspect);
    final h = w / p.aspect;
    final image = SlidePictureImages.of(p.toJson());
    final crop = slidePicturePlace(
      p.aspect,
      16 / 9,
      fill: true,
      fx: at.dx,
      fy: at.dy,
    );
    void move(Offset local, {bool end = false}) {
      final next = Offset(
        (local.dx / w).clamp(0.0, 1.0),
        (local.dy / h).clamp(0.0, 1.0),
      );
      setState(() => _dragging = end ? null : next);
      if (end) _set(p.copyWith(fx: next.dx, fy: next.dy));
    }

    KeyEventResult keys(FocusNode _, KeyEvent e) {
      if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
        return KeyEventResult.ignored;
      }
      const step = .05;
      final d = switch (e.logicalKey) {
        LogicalKeyboardKey.arrowLeft => const Offset(-step, 0),
        LogicalKeyboardKey.arrowRight => const Offset(step, 0),
        LogicalKeyboardKey.arrowUp => const Offset(0, -step),
        LogicalKeyboardKey.arrowDown => const Offset(0, step),
        _ => null,
      };
      if (d == null || !_on) return KeyEventResult.ignored;
      _set(
        p.copyWith(
          fx: (p.fx + d.dx).clamp(0.0, 1.0),
          fy: (p.fy + d.dy).clamp(0.0, 1.0),
        ),
      );
      return KeyEventResult.handled;
    }

    // The box the main screen shows, in the pad's own sizes.
    final box = Rect.fromLTWH(
      -crop.left / crop.width * w,
      -crop.top / crop.height * h,
      w / crop.width,
      h / crop.height,
    );
    return Semantics(
      slider: true,
      label: 'Keep in view',
      value:
          '${(at.dx * 100).round()}% from the left, ${(at.dy * 100).round()}% from the top',
      child: Focus(
        onKeyEvent: keys,
        child: Builder(
          builder: (context) {
            final focused = Focus.of(context).hasFocus;
            return GestureDetector(
              key: ValueKey('$k-pad'),
              onTapDown: _on ? (d) => move(d.localPosition, end: true) : null,
              onPanStart: _on ? (d) => move(d.localPosition) : null,
              onPanUpdate: _on ? (d) => move(d.localPosition) : null,
              onPanEnd: _on
                  ? (_) {
                      final at = _dragging;
                      if (at == null) return;
                      move(Offset(at.dx * w, at.dy * h), end: true);
                    }
                  : null,
              child: Container(
                width: w,
                height: h,
                decoration: BoxDecoration(
                  border: Border.all(
                    color: focused ? colors.accent : colors.border,
                    width: focused ? 2 : 1,
                  ),
                ),
                child: ClipRect(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (image != null)
                        SlidePictureCut(
                          picture: p,
                          size: Size(w, h),
                          image: ResizeImage(
                            image,
                            width: 480,
                            height: 480,
                            policy: ResizeImagePolicy.fit,
                          ),
                        )
                      else
                        const ColoredBox(color: Colors.black),
                      // What is cut is dimmed; the main screen's box is
                      // outlined.
                      CustomPaint(painter: _CropPainter(box, colors.accent)),
                      Positioned(
                        left: at.dx * w - 8,
                        top: at.dy * h - 8,
                        child: Container(
                          key: ValueKey('$k-dot'),
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            color: colors.accent,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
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

class _CropPainter extends CustomPainter {
  final Rect box;
  final Color color;
  const _CropPainter(this.box, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final shade = Paint()..color = const Color(0x8c000000);
    final all = Offset.zero & size;
    final inside = box.intersect(all);
    canvas
      ..drawRect(Rect.fromLTRB(0, 0, size.width, inside.top), shade)
      ..drawRect(
        Rect.fromLTRB(0, inside.bottom, size.width, size.height),
        shade,
      )
      ..drawRect(
        Rect.fromLTRB(0, inside.top, inside.left, inside.bottom),
        shade,
      )
      ..drawRect(
        Rect.fromLTRB(inside.right, inside.top, size.width, inside.bottom),
        shade,
      )
      ..drawRect(
        inside.deflate(1),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
  }

  @override
  bool shouldRepaint(_CropPainter old) => old.box != box || old.color != color;
}

/// The picture of a slide as three screens show it, as the mockup shows
/// them: the main screen (16:9) large, an older projector (4:3) and a phone
/// upright under it.
class PictureScreensPreview extends StatelessWidget {
  /// The `lyrics` field the screens are sent.
  final Json field;

  /// The width of the main screen's picture.
  final double width;
  const PictureScreensPreview({
    super.key,
    required this.field,
    required this.width,
  });

  Widget _screen(
    BuildContext context,
    String key,
    double w,
    double ratio,
    String caption,
  ) {
    final colors = appColors(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          key: ValueKey(key),
          width: w,
          height: w / ratio,
          decoration: BoxDecoration(
            border: Border.all(color: colors.border),
            borderRadius: BorderRadius.circular(6),
          ),
          clipBehavior: Clip.antiAlias,
          child: LyricStage(data: field),
        ),
        const SizedBox(height: 4),
        Text(caption, style: TextStyle(fontSize: 11, color: colors.muted)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final small = (width - 12) * .5;
    final phone = small * 3 / 4 * 9 / 16;
    return Column(
      key: const ValueKey('picture-screens'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _screen(
          context,
          'picture-screen-16x9',
          width,
          16 / 9,
          'Main screen · 16:9',
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _screen(
              context,
              'picture-screen-4x3',
              small,
              4 / 3,
              'Older projector · 4:3',
            ),
            const SizedBox(width: 12),
            _screen(
              context,
              'picture-screen-phone',
              math.max(48, phone),
              9 / 16,
              'Phone, upright',
            ),
          ],
        ),
      ],
    );
  }
}

/// A heavy file, said as the mockup says a heavy video: what it is, what
/// it costs, and a way to make it lighter or keep it.
class HeavyPictureNote extends StatelessWidget {
  final AddedPicture added;
  final String name;
  final VoidCallback? onLighter, onKeep;
  const HeavyPictureNote({
    super.key,
    required this.added,
    required this.name,
    this.onLighter,
    this.onKeep,
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final source = added.sourceWidth > 0
        ? ' The file you chose is ${added.sourceWidth} × ${added.sourceHeight}${added.sourceBytes > 0 ? ' (${pictureFileSize(added.sourceBytes)})' : ''}; the app keeps a copy at screen size.'
        : '';
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const ValueKey('picture-heavy'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.warning.withValues(alpha: .08),
          border: Border.all(color: colors.warning),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${name.isEmpty ? 'This picture' : name} is a heavy file',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              'Even at screen size it is ${pictureFileSize(added.bytes)}${added.png ? ', because it is saved as PNG' : ''}.$source It shows the same on the screens, but every backup carries it and phones are sent a smaller copy. Made lighter (JPEG), it looks the same and is a fraction of the size.',
              style: TextStyle(fontSize: 12, color: colors.muted),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.tonal(
                  key: const ValueKey('picture-lighter'),
                  onPressed: onLighter,
                  child: const Text('Make it lighter'),
                ),
                OutlinedButton(
                  key: const ValueKey('picture-keep'),
                  onPressed: onKeep,
                  child: const Text('Keep it as it is'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Picks a picture and keeps it, saying what went wrong in a message at
/// the foot of the page. Null when nothing was picked or it failed.
Future<AddedPicture?> pickAndKeepPicture(
  BuildContext context,
  SlidePictureStore store,
  Future<Json?> Function() pick,
) async {
  try {
    final picked = await pick();
    if (picked == null) return null;
    return await store.addPicked(picked);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is RuleError ? e.message : 'The picture could not be used: $e',
          ),
        ),
      );
    }
    return null;
  }
}
