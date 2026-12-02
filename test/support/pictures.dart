import 'dart:math' as math;
import 'dart:typed_data';

import 'package:church_service_timer/app/platform.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/slide_pictures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

// Pictures for tests, drawn like the approved mockup's: a church front
// (wide, 3:2), Pastor Samuel (upright, 2:3) and a youth camp poster
// (square, with words). Made here so the tests carry no photo files.

img.ColorRgb8 _c(int rgb) =>
    img.ColorRgb8((rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255);

void _gradient(img.Image im, List<int> stops) {
  for (var y = 0; y < im.height; y++) {
    final t = y / (im.height - 1) * (stops.length - 1);
    final i = math.min(stops.length - 2, t.floor());
    final f = t - i;
    int mix(int a, int b, int shift) =>
        (((a >> shift) & 255) * (1 - f) + ((b >> shift) & 255) * f).round();
    final col = img.ColorRgb8(
      mix(stops[i], stops[i + 1], 16),
      mix(stops[i], stops[i + 1], 8),
      mix(stops[i], stops[i + 1], 0),
    );
    img.drawLine(im, x1: 0, y1: y, x2: im.width - 1, y2: y, color: col);
  }
}

void _triangle(
  img.Image im,
  num x1,
  num y1,
  num x2,
  num y2,
  num x3,
  num y3,
  int rgb,
) {
  img.fillPolygon(
    im,
    vertices: [img.Point(x1, y1), img.Point(x2, y2), img.Point(x3, y3)],
    color: _c(rgb),
  );
}

/// The church front: 1200 × 800 (3:2).
Uint8List churchPicture() {
  final w = 1200, h = 800;
  final im = img.Image(width: w, height: h);
  _gradient(im, [0x2a2f6b, 0x6a4c8c, 0xe9946a]);
  img.fillCircle(
    im,
    x: (w * .17).round(),
    y: (h * .57).round(),
    radius: (w * .045).round(),
    color: _c(0xffd27a),
  );
  img.fillCircle(
    im,
    x: w ~/ 2,
    y: (h * 2.2).round(),
    radius: (h * 1.48).round(),
    color: _c(0x2f5d3a),
  );
  img.fillRect(
    im,
    x1: (w * .50).round(),
    y1: (h * .50).round(),
    x2: (w * .77).round(),
    y2: (h * .80).round(),
    color: _c(0xf1e6d6),
  );
  _triangle(
    im,
    w * .48,
    h * .51,
    w * .635,
    h * .36,
    w * .79,
    h * .51,
    0x7a3b32,
  );
  img.fillRect(
    im,
    x1: (w * .40).round(),
    y1: (h * .27).round(),
    x2: (w * .49).round(),
    y2: (h * .80).round(),
    color: _c(0xf1e6d6),
  );
  _triangle(
    im,
    w * .39,
    h * .28,
    w * .445,
    h * .14,
    w * .50,
    h * .28,
    0x7a3b32,
  );
  img.fillRect(
    im,
    x1: (w * .441).round(),
    y1: (h * .05).round(),
    x2: (w * .450).round(),
    y2: (h * .14).round(),
    color: _c(0xf1e6d6),
  );
  img.fillRect(
    im,
    x1: (w * .43).round(),
    y1: (h * .074).round(),
    x2: (w * .461).round(),
    y2: (h * .088).round(),
    color: _c(0xf1e6d6),
  );
  img.fillRect(
    im,
    x1: (w * .61).round(),
    y1: (h * .63).round(),
    x2: (w * .66).round(),
    y2: (h * .80).round(),
    color: _c(0x3b2a24),
  );
  img.fillRect(
    im,
    x1: (w * .53).round(),
    y1: (h * .57).round(),
    x2: (w * .56).round(),
    y2: (h * .64).round(),
    color: _c(0x3b2a24),
  );
  img.fillRect(
    im,
    x1: (w * .71).round(),
    y1: (h * .57).round(),
    x2: (w * .74).round(),
    y2: (h * .64).round(),
    color: _c(0x3b2a24),
  );
  return img.encodeJpg(im, quality: 88);
}

/// Pastor Samuel: 800 × 1200 (2:3).
Uint8List pastorPicture() {
  final w = 800, h = 1200;
  final im = img.Image(width: w, height: h);
  _gradient(im, [0x5a4436, 0x2e2420, 0x1c1614]);
  img.fillCircle(
    im,
    x: w ~/ 2,
    y: (h * 1.05).round(),
    radius: (w * .45).round(),
    color: _c(0x2f4f8a),
  );
  img.fillRect(
    im,
    x1: (w * .42).round(),
    y1: (h * .48).round(),
    x2: (w * .58).round(),
    y2: (h * .63).round(),
    color: _c(0xc98a5f),
  );
  img.fillCircle(
    im,
    x: w ~/ 2,
    y: (h * .39).round(),
    radius: (w * .19).round(),
    color: _c(0xc98a5f),
  );
  img.fillRect(
    im,
    x1: (w * .30).round(),
    y1: (h * .21).round(),
    x2: (w * .70).round(),
    y2: (h * .30).round(),
    color: _c(0x2a1d18),
  );
  img.fillCircle(
    im,
    x: (w * .42).round(),
    y: (h * .37).round(),
    radius: 12,
    color: _c(0x2a1d18),
  );
  img.fillCircle(
    im,
    x: (w * .58).round(),
    y: (h * .37).round(),
    radius: 12,
    color: _c(0x2a1d18),
  );
  return img.encodeJpg(im, quality: 88);
}

/// The youth camp poster: 1000 × 1000 (square), with its words.
Uint8List posterPicture() {
  final w = 1000, h = 1000;
  final im = img.Image(width: w, height: h);
  img.fill(im, color: _c(0x1f6f6b));
  img.fillCircle(
    im,
    x: w ~/ 2,
    y: (h * .52).round(),
    radius: (w * .22).round(),
    color: _c(0xf08a3c),
  );
  _triangle(im, w * .06, h * .86, w * .26, h * .56, w * .46, h * .86, 0xf3d9a4);
  _triangle(im, w * .48, h * .86, w * .71, h * .50, w * .94, h * .86, 0xe0b878);
  img.fillRect(
    im,
    x1: 0,
    y1: (h * .86).round(),
    x2: w - 1,
    y2: h - 1,
    color: _c(0x2f5d3a),
  );
  img.drawString(
    im,
    'YOUTH CAMP',
    font: img.arial48,
    x: 330,
    y: 70,
    color: _c(0xfff3dc),
  );
  img.drawString(
    im,
    '12 - 15 AUGUST',
    font: img.arial24,
    x: 410,
    y: 905,
    color: _c(0xfff3dc),
  );
  return img.encodeJpg(im, quality: 88);
}

/// A picture of [width] × [height] full of fine detail, for size checks:
/// [noise] makes every pixel its own (a file that hardly compresses).
Uint8List plainPicture(
  int width,
  int height, {
  bool png = false,
  bool noise = false,
}) {
  final im = img.Image(width: width, height: height);
  var seed = 7;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      if (noise) {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        im.setPixelRgb(x, y, seed & 255, (seed >> 8) & 255, (seed >> 16) & 255);
      } else {
        im.setPixelRgb(x, y, (x * 7 + y) & 255, (y * 3) & 255, (x ^ y) & 255);
      }
    }
  }
  return png ? img.encodePng(im) : img.encodeJpg(im, quality: 90);
}

/// The test pictures kept in a store on [port] (in memory), as the app
/// keeps a picked one: run inside [WidgetTester.runAsync].
Future<({SlidePicture church, SlidePicture pastor, SlidePicture poster})>
keepTestPictures(DevicePort port) async {
  final store = SlidePictureStore(port);
  return (
    church: await store.keep(churchPicture()),
    pastor: await store.keep(pastorPicture()),
    poster: await store.keep(posterPicture()),
  );
}

/// Forgets every picture held in memory, between tests.
void forgetTestPictures() {
  SlidePictureImages.memory.clear();
  SlidePictureImages.folder = null;
  SlidePictureImages.refresh();
}

/// Lets pictures decode, then draws.
Future<void> letPicturesDecode(WidgetTester t) async {
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await t.pump(const Duration(milliseconds: 400));
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  // And a cross-fade that started with them, done.
  await t.pump(const Duration(milliseconds: 400));
}
