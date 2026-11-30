import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:church_service_timer/shared/finish_paint.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// What one frame asks of the GPU, counted by painting the whole render tree
/// once more into a canvas that only measures: how many draws, clips and
/// offscreen layers it has, and how many pixels it covers, as a share of the
/// window (overdraw: 1.0 is every pixel once). The finish's own share is
/// counted apart. The areas are each draw's bounds, cut to the clip and the
/// window, so a rounded corner or a glyph counts as its box; the thin bands
/// a finish draws as triangles (shadows, edges, fades) count as their own
/// area. It is a model of the work, not a timing: a weak GPU spends its
/// frame on pixels covered, offscreen layers and draws, in that order.
class FrameCost {
  int draws = 0, finishDraws = 0, clips = 0, saveLayers = 0;
  int pictureLayers = 0, clipLayers = 0, effectLayers = 0;
  double pixels = 0, finishPixels = 0;
  double screen = 1;

  double get overdraw => pixels / screen;
  double get finishOverdraw => finishPixels / screen;

  @override
  String toString() =>
      'draws $draws (finish $finishDraws), layers $pictureLayers '
      '(+$clipLayers clip, +$effectLayers effect), clips $clips, '
      'saveLayers $saveLayers, overdraw ${overdraw.toStringAsFixed(2)} '
      '(finish ${finishOverdraw.toStringAsFixed(2)})';
}

FrameCost measureFrame(WidgetTester t) {
  final view = t.binding.renderViews.first;
  final size = view.size;
  final cost = FrameCost()..screen = size.width * size.height;
  final canvas = _MeterCanvas(cost, Offset.zero & size);
  var depth = 0;
  FinishPaintCount.debugPainting = (begin) {
    depth += begin ? 1 : -1;
    canvas.finish = depth > 0;
  };
  final bands = FinishPaintCount.bandArea;
  try {
    view.child!.paint(TestRecordingPaintingContext(canvas), Offset.zero);
  } finally {
    FinishPaintCount.debugPainting = null;
  }
  final band = FinishPaintCount.bandArea - bands;
  cost
    ..pixels += band
    ..finishPixels += band;
  void walk(Layer? layer) {
    while (layer != null) {
      switch (layer) {
        case PictureLayer():
          cost.pictureLayers++;
        case ClipRectLayer() ||
            ClipRRectLayer() ||
            ClipPathLayer() ||
            ClipRSuperellipseLayer():
          cost.clipLayers++;
        case OpacityLayer() ||
            ColorFilterLayer() ||
            ImageFilterLayer() ||
            BackdropFilterLayer() ||
            ShaderMaskLayer():
          cost.effectLayers++;
      }
      if (layer is ContainerLayer) walk(layer.firstChild);
      layer = layer.nextSibling;
    }
  }

  walk(view.debugLayer);
  return cost;
}

/// The pictures that were recorded again since [before] (a list from
/// [pictures]): what a frame had to record, not only draw.
List<ui.Picture?> pictures(WidgetTester t) {
  final out = <ui.Picture?>[];
  void walk(Layer? layer) {
    while (layer != null) {
      if (layer is PictureLayer) out.add(layer.picture);
      if (layer is ContainerLayer) walk(layer.firstChild);
      layer = layer.nextSibling;
    }
  }

  walk(t.binding.renderViews.first.debugLayer);
  return out;
}

int newPictures(List<ui.Picture?> before, List<ui.Picture?> after) {
  final old = Set<ui.Picture?>.identity()..addAll(before);
  return after.where((p) => !old.contains(p)).length;
}

class _MeterCanvas implements Canvas {
  final FrameCost cost;
  final Rect window;
  _MeterCanvas(this.cost, this.window);
  bool finish = false;

  final _stack = <(Matrix4, Rect)>[];
  Matrix4 _m = Matrix4.identity();
  late Rect _clip = window;

  void _draw(Rect? local) {
    cost.draws++;
    if (finish) cost.finishDraws++;
    if (local == null) return;
    final r = MatrixUtils.transformRect(_m, local).intersect(_clip);
    if (r.width <= 0 || r.height <= 0) return;
    final a = r.width * r.height;
    cost.pixels += a;
    if (finish) cost.finishPixels += a;
  }

  void _clipTo(Rect local) {
    cost.clips++;
    final r = MatrixUtils.transformRect(_m, local);
    _clip = _clip.intersect(r);
    if (_clip.width < 0 || _clip.height < 0) _clip = Rect.zero;
  }

  @override
  void save() => _stack.add((_m.clone(), _clip));
  @override
  void saveLayer(Rect? bounds, Paint paint) {
    cost.saveLayers++;
    save();
  }

  @override
  void restore() {
    if (_stack.isEmpty) return;
    final (m, c) = _stack.removeLast();
    _m = m;
    _clip = c;
  }

  @override
  void restoreToCount(int count) {
    while (_stack.length + 1 > count && _stack.isNotEmpty) {
      restore();
    }
  }

  @override
  int getSaveCount() => _stack.length + 1;
  @override
  void translate(double dx, double dy) => _m.translateByDouble(dx, dy, 0, 1);
  @override
  void scale(double sx, [double? sy]) => _m.scaleByDouble(sx, sy ?? sx, 1, 1);
  @override
  void rotate(double radians) => _m.rotateZ(radians);
  @override
  void transform(Float64List matrix4) =>
      _m.multiply(Matrix4.fromFloat64List(matrix4));
  @override
  void skew(double sx, double sy) {}
  @override
  Float64List getTransform() => _m.storage;
  @override
  Rect getLocalClipBounds() => _clip;
  @override
  Rect getDestinationClipBounds() => _clip;

  @override
  void clipRect(
    Rect rect, {
    ui.ClipOp clipOp = ui.ClipOp.intersect,
    bool doAntiAlias = true,
  }) => _clipTo(rect);
  @override
  void clipRRect(RRect rrect, {bool doAntiAlias = true}) =>
      _clipTo(rrect.outerRect);
  @override
  void clipRSuperellipse(RSuperellipse rse, {bool doAntiAlias = true}) =>
      _clipTo(rse.outerRect);
  @override
  void clipPath(Path path, {bool doAntiAlias = true}) =>
      _clipTo(path.getBounds());

  @override
  void drawRect(Rect rect, Paint paint) => _draw(rect);
  @override
  void drawRRect(RRect rrect, Paint paint) => _draw(rrect.outerRect);
  @override
  void drawRSuperellipse(RSuperellipse rse, Paint paint) =>
      _draw(rse.outerRect);
  @override
  void drawDRRect(RRect outer, RRect inner, Paint paint) {
    // A ring: count its area, not its box.
    _draw(null);
    final o = MatrixUtils.transformRect(_m, outer.outerRect).intersect(_clip);
    final i = MatrixUtils.transformRect(_m, inner.outerRect).intersect(_clip);
    final a =
        math.max(0.0, o.width) * math.max(0.0, o.height) -
        math.max(0.0, i.width) * math.max(0.0, i.height);
    cost.pixels += math.max(0, a);
    if (finish) cost.finishPixels += math.max(0, a);
  }

  @override
  void drawOval(Rect rect, Paint paint) => _draw(rect);
  @override
  void drawCircle(Offset c, double radius, Paint paint) =>
      _draw(Rect.fromCircle(center: c, radius: radius));
  @override
  void drawArc(Rect rect, double s, double w, bool useCenter, Paint paint) =>
      _draw(rect);
  @override
  void drawPath(Path path, Paint paint) => _draw(path.getBounds());
  @override
  void drawLine(Offset p1, Offset p2, Paint paint) => _draw(
    Rect.fromPoints(p1, p2).inflate(math.max(paint.strokeWidth, 1) / 2),
  );
  @override
  void drawPaint(Paint paint) => _draw(_inverse(_clip));
  @override
  void drawColor(Color color, BlendMode blendMode) => _draw(_inverse(_clip));
  @override
  void drawImage(ui.Image image, Offset offset, Paint paint) =>
      _draw(offset & Size(image.width.toDouble(), image.height.toDouble()));
  @override
  void drawImageRect(ui.Image image, Rect src, Rect dst, Paint paint) =>
      _draw(dst);
  @override
  void drawImageNine(ui.Image image, Rect center, Rect dst, Paint paint) =>
      _draw(dst);
  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) =>
      _draw(offset & Size(paragraph.width, paragraph.height));
  @override
  void drawPicture(ui.Picture picture) => _draw(null);
  @override
  void drawVertices(ui.Vertices vertices, BlendMode blendMode, Paint paint) =>
      // A finish's bands count their own area (FinishPaintCount.bandArea).
      _draw(null);
  @override
  void drawAtlas(
    ui.Image atlas,
    List<RSTransform> transforms,
    List<Rect> rects,
    List<Color>? colors,
    BlendMode? blendMode,
    Rect? cullRect,
    Paint paint,
  ) => _draw(null);
  @override
  void drawRawAtlas(
    ui.Image atlas,
    Float32List rstTransforms,
    Float32List rects,
    Int32List? colors,
    BlendMode? blendMode,
    Rect? cullRect,
    Paint paint,
  ) => _draw(null);
  @override
  void drawPoints(ui.PointMode pointMode, List<Offset> points, Paint paint) =>
      _draw(null);
  @override
  void drawRawPoints(ui.PointMode pointMode, Float32List points, Paint paint) =>
      _draw(null);
  @override
  void drawShadow(
    Path path,
    Color color,
    double elevation,
    bool transparentOccluder,
  ) => _draw(path.getBounds().inflate(elevation * 2));

  Rect _inverse(Rect device) {
    final inv = Matrix4.tryInvert(_m);
    return inv == null ? device : MatrixUtils.transformRect(inv, device);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    cost.draws++;
    return null;
  }
}
