import 'dart:math' as math;

import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/picture_stage.dart';
import 'package:church_service_timer/lyrics/slide_pictures.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The shapes a crop can be held to: Free, or the shape of a screen.
/// Width over height; null is Free.
const pictureCropShapes = <String, double?>{
  'free': null,
  'screen': 16 / 9,
  'four-three': 4 / 3,
  'square': 1,
};
const pictureCropShapeNames = {
  'free': 'Free',
  'screen': '16:9',
  'four-three': '4:3',
  'square': 'Square',
};

/// The shape of [crop] of [picture] (turned) when it is one of
/// [pictureCropShapes] to within a percent, else Free.
String pictureCropShapeOf(SlidePicture picture) {
  final r = picture.aspect;
  for (final e in pictureCropShapes.entries) {
    final want = e.value;
    if (want != null && (r - want).abs() / want < .01) return e.key;
  }
  return 'free';
}

/// The largest crop of [ratio] (width over height, in pixels) of a picture
/// [width] × [height] (turned), centred where [around] is centred and then
/// moved inside the picture.
SlidePictureCrop pictureCropOfShape(
  double ratio,
  int width,
  int height,
  SlidePictureCrop around,
) {
  // In pixels, where the shape is a shape.
  var w = math.min(width.toDouble(), height * ratio), h = w / ratio;
  final cx = (around.left + around.width / 2) * width;
  final cy = (around.top + around.height / 2) * height;
  final left = (cx - w / 2).clamp(0.0, width - w);
  final top = (cy - h / 2).clamp(0.0, height - h);
  return slidePictureCropWithin(
    (
      left: left / width,
      top: top / height,
      width: w / width,
      height: h / height,
    ),
    width,
    height,
  );
}

/// What a drag on the crop box changes: the box's place, or one of its
/// edges or corners (each of `l`, `t`, `r`, `b` named is moved).
typedef PictureCropGrip = ({bool l, bool t, bool r, bool b});

const PictureCropGrip _move = (l: true, t: true, r: true, b: true);

/// [crop] of a picture [width] × [height] (turned) with [grip] moved by
/// [dx], [dy] (in the picture's pixels): the box moved whole, or its edges
/// moved, held to [ratio] (width over height) when it is not Free; never
/// outside the picture, never smaller than a crop may be.
SlidePictureCrop pictureCropDragged(
  SlidePictureCrop crop,
  PictureCropGrip grip,
  double dx,
  double dy,
  int width,
  int height, {
  double? ratio,
}) {
  final tw = width.toDouble(), th = height.toDouble();
  var l = crop.left * tw, t = crop.top * th;
  var r = l + crop.width * tw, b = t + crop.height * th;
  final least = math.max(
    slidePictureCropLeast * tw,
    slidePictureCropPixels * 1.0,
  );
  final leastH = math.max(
    slidePictureCropLeast * th,
    slidePictureCropPixels * 1.0,
  );
  SlidePictureCrop out(double l, double t, double r, double b) =>
      slidePictureCropWithin(
        (left: l / tw, top: t / th, width: (r - l) / tw, height: (b - t) / th),
        width,
        height,
      );
  if (grip == _move) {
    final w = r - l, h = b - t;
    l = (l + dx).clamp(0.0, tw - w);
    t = (t + dy).clamp(0.0, th - h);
    return out(l, t, l + w, t + h);
  }
  if (ratio == null) {
    if (grip.l) l = (l + dx).clamp(0.0, r - least);
    if (grip.r) r = (r + dx).clamp(l + least, tw);
    if (grip.t) t = (t + dy).clamp(0.0, b - leastH);
    if (grip.b) b = (b + dy).clamp(t + leastH, th);
    return out(l, t, r, b);
  }
  // Held to a shape: the edge or corner opposite stays where it is (the
  // middle of it, for an edge), and the box grows or shrinks about it.
  final across = grip.l || grip.r, down = grip.t || grip.b;
  final ax = grip.l ? r : (grip.r ? l : (l + r) / 2);
  final ay = grip.t ? b : (grip.b ? t : (t + b) / 2);
  var w = across ? (grip.l ? r - (l + dx) : (r + dx) - l) : 0.0;
  var h = down ? (grip.t ? b - (t + dy) : (b + dy) - t) : 0.0;
  // A corner follows whichever way the pointer moved the box most.
  w = math.max(w, h * ratio);
  // The room there is from where the box is held.
  final roomW = grip.l ? ax : (grip.r ? tw - ax : 2 * math.min(ax, tw - ax));
  final roomH = grip.t ? ay : (grip.b ? th - ay : 2 * math.min(ay, th - ay));
  final most = math.min(roomW, roomH * ratio);
  final fewest = math.min(most, math.max(least, leastH * ratio));
  w = w.clamp(fewest, most).toDouble();
  h = w / ratio;
  final nl = grip.l ? ax - w : (grip.r ? ax : ax - w / 2);
  final nt = grip.t ? ay - h : (grip.b ? ay : ay - h / 2);
  return out(nl, nt, nl + w, nt + h);
}

/// Rotate and crop a picture, as the picture editor shows them: the whole
/// picture (turned) with the part that shows outlined and the rest
/// dimmed, Rotate left and Rotate right, the shapes a crop can be held to,
/// and Reset. Nothing is cut from the picture: the turn and the crop are
/// saved with it, and Reset brings it all back. A drag is handed to
/// [onChanged] when it ends (the box follows it as it moves); everything
/// else at once.
class PictureCropControls extends StatefulWidget {
  final SlidePicture picture;
  final ValueChanged<SlidePicture>? onChanged;

  /// The widest and tallest the box with the picture may be.
  final double width, height;
  const PictureCropControls({
    super.key,
    required this.picture,
    required this.onChanged,
    this.width = 372,
    this.height = 240,
  });

  @override
  State<PictureCropControls> createState() => _PictureCropControlsState();
}

class _PictureCropControlsState extends State<PictureCropControls> {
  /// The crop while it is dragged, before it is handed over.
  SlidePictureCrop? _dragging;

  /// What the drag under way moves, and what the pointer is over.
  PictureCropGrip? _grip, _hover;

  /// The shape chosen; Free unless the crop is a screen's shape.
  late String _shape = pictureCropShapeOf(widget.picture);

  final _focus = FocusNode(debugLabel: 'Crop box');

  SlidePicture get p => widget.picture;
  bool get _on => widget.onChanged != null;
  double? get _ratio => pictureCropShapes[_shape];

  @override
  void didUpdateWidget(PictureCropControls old) {
    super.didUpdateWidget(old);
    // Another picture, or Reset: the shape is what the crop now is.
    if (old.picture.id != p.id ||
        (p.crop == slidePictureWhole && old.picture.crop != p.crop)) {
      _shape = pictureCropShapeOf(p);
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _set(SlidePicture next) {
    if (next != p) widget.onChanged?.call(next);
  }

  void _turn(int quarters) {
    var next = p.turned(quarters);
    // A crop held to a shape keeps its shape the new way up.
    final ratio = _ratio;
    if (ratio != null) {
      next = next.copyWith(
        crop: pictureCropOfShape(
          ratio,
          next.turnedWidth,
          next.turnedHeight,
          next.crop,
        ),
      );
    }
    _set(next);
  }

  void _chooseShape(String shape) {
    setState(() => _shape = shape);
    final ratio = pictureCropShapes[shape];
    if (ratio == null) return;
    _set(
      p.copyWith(
        crop: pictureCropOfShape(ratio, p.turnedWidth, p.turnedHeight, p.crop),
      ),
    );
  }

  void _reset() {
    setState(() => _shape = 'free');
    _set(p.copyWith(turn: 0, crop: slidePictureWhole));
  }

  /// What a pointer at [at] (in the box, [box] the crop's rect in it)
  /// would move: a corner or an edge near it, the box inside it, or
  /// nothing outside it.
  PictureCropGrip? _gripAt(Offset at, Rect box) {
    const reach = 14.0;
    final nearL = (at.dx - box.left).abs() <= reach,
        nearR = (at.dx - box.right).abs() <= reach,
        nearT = (at.dy - box.top).abs() <= reach,
        nearB = (at.dy - box.bottom).abs() <= reach;
    final withinX = at.dx >= box.left - reach && at.dx <= box.right + reach;
    final withinY = at.dy >= box.top - reach && at.dy <= box.bottom + reach;
    if (!withinX || !withinY) return null;
    // The nearer of two edges, where a small box puts both in reach.
    final l = nearL && (!nearR || at.dx < box.center.dx);
    final r = nearR && !l;
    final t = nearT && (!nearB || at.dy < box.center.dy);
    final b = nearB && !t;
    if (l || r || t || b) return (l: l, t: t, r: r, b: b);
    return box.contains(at) ? _move : null;
  }

  MouseCursor _cursorFor(PictureCropGrip? g) {
    if (g == null || !_on) return SystemMouseCursors.basic;
    if (g == _move) {
      return _grip == null
          ? SystemMouseCursors.grab
          : SystemMouseCursors.grabbing;
    }
    if ((g.l && g.t) || (g.r && g.b)) {
      return SystemMouseCursors.resizeUpLeftDownRight;
    }
    if ((g.r && g.t) || (g.l && g.b)) {
      return SystemMouseCursors.resizeUpRightDownLeft;
    }
    return g.l || g.r
        ? SystemMouseCursors.resizeLeftRight
        : SystemMouseCursors.resizeUpDown;
  }

  KeyEventResult _keys(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final big = HardwareKeyboard.instance.isShiftPressed;
    // A hundredth of the picture, or a tenth with Shift.
    final sx = p.turnedWidth * (big ? .1 : .01);
    final sy = p.turnedHeight * (big ? .1 : .01);
    final d = switch (e.logicalKey) {
      LogicalKeyboardKey.arrowLeft => Offset(-sx, 0),
      LogicalKeyboardKey.arrowRight => Offset(sx, 0),
      LogicalKeyboardKey.arrowUp => Offset(0, -sy),
      LogicalKeyboardKey.arrowDown => Offset(0, sy),
      _ => null,
    };
    if (d == null || !_on) return KeyEventResult.ignored;
    _set(
      p.copyWith(
        crop: pictureCropDragged(
          p.crop,
          _move,
          d.dx,
          d.dy,
          p.turnedWidth,
          p.turnedHeight,
        ),
      ),
    );
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final muted = TextStyle(fontSize: 12, color: colors.muted);
    return Column(
      key: const ValueKey('picture-crop'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: _box(context)),
        const SizedBox(height: 8),
        _row(
          'Rotate',
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _turnButton(
                key: const ValueKey('picture-rotate-left'),
                tooltip: 'Turn a quarter left',
                icon: Icons.rotate_90_degrees_ccw,
                label: 'Left',
                onPressed: _on ? () => _turn(-1) : null,
              ),
              const SizedBox(width: 8),
              _turnButton(
                key: const ValueKey('picture-rotate-right'),
                tooltip: 'Turn a quarter right',
                icon: Icons.rotate_90_degrees_cw,
                label: 'Right',
                onPressed: _on ? () => _turn(1) : null,
              ),
            ],
          ),
        ),
        _row(
          'Crop',
          SegmentedButton<String>(
            key: const ValueKey('picture-crop-shape'),
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: [
              for (final e in pictureCropShapeNames.entries)
                ButtonSegment(
                  value: e.key,
                  tooltip: e.key == 'screen' ? 'The shape of a screen' : null,
                  label: Text(e.value, key: ValueKey('picture-crop-${e.key}')),
                ),
            ],
            selected: {_shape},
            onSelectionChanged: _on ? (v) => _chooseShape(v.single) : null,
          ),
        ),
        const SizedBox(height: 2),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                'Drag the box, or its corners and edges; the arrow keys move '
                'it. Nothing is cut from the picture: Reset brings it all '
                'back.',
                key: const ValueKey('picture-crop-note'),
                style: muted,
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              key: const ValueKey('picture-crop-reset'),
              onPressed: _on && p.cropped ? _reset : null,
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              child: const Text('Reset'),
            ),
          ],
        ),
      ],
    );
  }

  /// A Rotate button: as tall as the Crop shapes under it, so the two
  /// rows read as one group, its arrow turning the way it turns.
  Widget _turnButton({
    required Key key,
    required String tooltip,
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) => Tooltip(
    message: tooltip,
    child: OutlinedButton.icon(
      key: key,
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        // Compact takes 8 off: 32 tall, as the segmented Crop shapes are,
        // in the same 40 of room for a finger.
        visualDensity: VisualDensity.compact,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      icon: Icon(icon, size: 18),
      label: Text(label),
    ),
  );

  /// A name on the left and its control on the right, as Shape on the
  /// screens lays out its rows; the control goes under the name where
  /// there is no room beside it.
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

  /// The whole picture, turned, at the most the room allows, with the part
  /// that shows outlined, its corners and edges marked, and the rest
  /// dimmed.
  Widget _box(BuildContext context) {
    final colors = appColors(context);
    final tw = p.turnedWidth.toDouble(), th = p.turnedHeight.toDouble();
    final scale = math.min(widget.width / tw, widget.height / th);
    final w = (tw * scale).floorToDouble(), h = (th * scale).floorToDouble();
    final crop = _dragging ?? p.crop;
    final box = Rect.fromLTWH(
      crop.left * w,
      crop.top * h,
      crop.width * w,
      crop.height * h,
    );
    final image = SlidePictureImages.of(p.toJson());
    // Pixels of the picture for each pixel of the box: the same both ways,
    // as the box is the picture's shape.
    final per = tw / w;

    void start(Offset at) {
      final g = _gripAt(at, box);
      if (g == null) return;
      _focus.requestFocus();
      setState(() {
        _grip = g;
        _dragging = p.crop;
      });
    }

    void update(Offset delta) {
      final g = _grip, now = _dragging;
      if (g == null || now == null) return;
      setState(
        () => _dragging = pictureCropDragged(
          now,
          g,
          delta.dx * per,
          delta.dy * per,
          p.turnedWidth,
          p.turnedHeight,
          ratio: _ratio,
        ),
      );
    }

    void end() {
      final now = _dragging;
      setState(() {
        _grip = null;
        _dragging = null;
      });
      if (now != null) _set(p.copyWith(crop: now));
    }

    final shown =
        (crop.width * 100).round() == 100 && (crop.height * 100).round() == 100
        ? 'the whole picture'
        : '${(crop.width * 100).round()}% across and ${(crop.height * 100).round()}% down, '
              '${(crop.left * 100).round()}% from the left and ${(crop.top * 100).round()}% from the top';
    return Semantics(
      label: 'Crop',
      value: 'Showing $shown',
      child: Focus(
        focusNode: _focus,
        onKeyEvent: _keys,
        child: Builder(
          builder: (context) {
            final focused = Focus.of(context).hasFocus;
            return MouseRegion(
              cursor: _cursorFor(_grip ?? _hover),
              onHover: (e) {
                final g = _gripAt(e.localPosition, box);
                if (g != _hover) setState(() => _hover = g);
              },
              onExit: (_) {
                if (_hover != null) setState(() => _hover = null);
              },
              child: GestureDetector(
                key: const ValueKey('picture-crop-box'),
                behavior: HitTestBehavior.opaque,
                onPanStart: _on ? (d) => start(d.localPosition) : null,
                onPanUpdate: _on ? (d) => update(d.delta) : null,
                onPanEnd: _on ? (_) => end() : null,
                onPanCancel: _on ? end : null,
                child: Container(
                  width: w + 2,
                  height: h + 2,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: focused ? colors.accent : colors.border,
                    ),
                  ),
                  child: ClipRect(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        const ColoredBox(color: Colors.black),
                        if (image != null)
                          SlidePictureCut(
                            picture: p.copyWith(crop: slidePictureWhole),
                            size: Size(w, h),
                            image: ResizeImage(
                              image,
                              width: 512,
                              height: 512,
                              policy: ResizeImagePolicy.fit,
                              allowUpscaling: false,
                            ),
                          ),
                        CustomPaint(
                          key: const ValueKey('picture-crop-frame'),
                          painter: PictureCropPainter(
                            box,
                            colors.accent,
                            thirds: _grip != null,
                          ),
                        ),
                      ],
                    ),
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

/// The crop box on the picture: the rest dimmed, the box outlined, short
/// bars at its corners and the middles of its edges to take hold of, and
/// while it is dragged the lines of thirds. Plain rectangles only, drawn
/// only while the box changes.
class PictureCropPainter extends CustomPainter {
  final Rect box;
  final Color color;
  final bool thirds;
  const PictureCropPainter(this.box, this.color, {this.thirds = false});

  @override
  void paint(Canvas canvas, Size size) {
    final shade = Paint()..color = const Color(0x99000000);
    final r = box.intersect(Offset.zero & size);
    canvas
      ..drawRect(Rect.fromLTRB(0, 0, size.width, r.top), shade)
      ..drawRect(Rect.fromLTRB(0, r.bottom, size.width, size.height), shade)
      ..drawRect(Rect.fromLTRB(0, r.top, r.left, r.bottom), shade)
      ..drawRect(Rect.fromLTRB(r.right, r.top, size.width, r.bottom), shade);
    if (thirds) {
      final line = Paint()..color = const Color(0x66ffffff);
      for (var i = 1; i < 3; i++) {
        final x = r.left + r.width * i / 3, y = r.top + r.height * i / 3;
        canvas
          ..drawRect(Rect.fromLTWH(x - .5, r.top, 1, r.height), line)
          ..drawRect(Rect.fromLTWH(r.left, y - .5, r.width, 1), line);
      }
    }
    // The outline, inside the box so it is never cut at the picture's
    // edge.
    final edge = Paint()..color = color;
    const e = 1.5;
    canvas
      ..drawRect(Rect.fromLTWH(r.left, r.top, r.width, e), edge)
      ..drawRect(Rect.fromLTWH(r.left, r.bottom - e, r.width, e), edge)
      ..drawRect(Rect.fromLTWH(r.left, r.top, e, r.height), edge)
      ..drawRect(Rect.fromLTWH(r.right - e, r.top, e, r.height), edge);
    // The grips: white bars, on a dark edge so they show on a pale
    // picture too.
    final grip = Paint()..color = Colors.white;
    final rim = Paint()..color = const Color(0xb3000000);
    const t = 4.0;
    final arm = math.min(16.0, math.min(r.width, r.height) / 3);
    void bar(Rect b) => canvas
      ..drawRect(b.inflate(1), rim)
      ..drawRect(b, grip);
    for (final (x, y, dx, dy) in [
      (r.left, r.top, 1.0, 1.0),
      (r.right, r.top, -1.0, 1.0),
      (r.left, r.bottom, 1.0, -1.0),
      (r.right, r.bottom, -1.0, -1.0),
    ]) {
      final x0 = dx > 0 ? x : x - arm, y0 = dy > 0 ? y : y - t;
      bar(Rect.fromLTWH(x0, y0, arm, t));
      final x1 = dx > 0 ? x : x - t, y1 = dy > 0 ? y : y - arm;
      bar(Rect.fromLTWH(x1, y1, t, arm));
    }
    final mid = r.center;
    bar(Rect.fromLTWH(mid.dx - arm / 2, r.top, arm, t));
    bar(Rect.fromLTWH(mid.dx - arm / 2, r.bottom - t, arm, t));
    bar(Rect.fromLTWH(r.left, mid.dy - arm / 2, t, arm));
    bar(Rect.fromLTWH(r.right - t, mid.dy - arm / 2, t, arm));
  }

  @override
  bool shouldRepaint(PictureCropPainter old) =>
      old.box != box || old.color != color || old.thirds != thirds;
}
