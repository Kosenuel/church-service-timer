/// A picture shown as a slide (a Library item of its own, or the picture
/// of a Picture with caption slide) or as the Standby screen: which file it
/// is, its shape, and how it meets a screen of another shape. Plain Dart;
/// see docs/LYRICS-DESIGN.md, "Pictures as slides".
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:church_service_timer/domain/core.dart';
import 'package:pointycastle/digests/sha256.dart';

/// How a picture meets a screen of another shape. Fit shows the whole
/// picture (the default: nothing is cut, so a poster stays readable);
/// Fill covers the screen and cuts the edges.
const slidePictureFits = {'fit': 'Fit', 'fill': 'Fill'};

/// What fills the empty sides of a picture shown with Fit: a soft,
/// darkened copy of the same picture (the default), or black.
const slidePictureSides = {'soft': 'Soft copy', 'black': 'Black'};

/// The longer side of the copy the app keeps of a picture, in pixels: a
/// 1920 × 1080 screen shows it at its own size.
const slidePictureLongest = 1920;

/// The longer side of the soft copy, which is blurred and darkened once,
/// when the picture is added, and only ever drawn stretched: nothing is
/// blurred while a service runs.
const slidePictureSoftLongest = 160;

/// Paired phones and tablets are sent a copy of at most this many
/// characters (base64) in one pairing message, which holds half a
/// megabyte with room for the rest; it is at most this many pixels on its
/// longer side.
const slidePicturePairLimit = 360000;
const slidePicturePairLongest = 1280;

/// A kept copy larger than this is a heavy file: it shows the same on the
/// screens, but each backup carries it and phones get a smaller copy, so
/// the app says so and offers to make it lighter.
const slidePictureHeavyBytes = 1200000;

/// The largest picture file the app takes: a phone camera's photos are
/// well within it. The picture is decoded at screen size, never in full.
const slidePictureSourceBytes = 30000000;
const slidePictureSourcePixels = 100000000;

/// The most pictures a backup or library file carries is what fits in it;
/// one picture's copy is never more than this.
const slidePictureFileLimit = 8000000;

/// A picture's id: `p` and 16 letters of the SHA-256 of the kept copy, so
/// the same picture added twice is kept once, and a new picture is always
/// a new name to every screen.
String slidePictureId(Uint8List bytes) {
  final digest = SHA256Digest().process(bytes);
  final hex = StringBuffer('p');
  for (final b in digest.take(8)) {
    hex.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return hex.toString();
}

/// Whether [id] can be a picture's id (as [slidePictureId] makes them).
bool slidePictureIdValid(Object? id) =>
    id is String && RegExp(r'^p[0-9a-f]{16}$').hasMatch(id);

/// The names the copies of picture [id] are kept under in the app's data
/// folder: the picture, its soft copy and the copy for paired screens.
String slidePictureFile(String id) => '$id.img';
String slidePictureSoftFile(String id) => '$id-soft.img';
String slidePicturePairFile(String id) => '$id-pair.img';

/// The shape of a picture in words, as the Library row says it: "wide
/// (3:2)", "upright (2:3)", "square", or "wide" when it is no common shape.
String slidePictureShape(int width, int height) {
  if (width <= 0 || height <= 0) return 'picture';
  final r = width / height;
  if ((r - 1).abs() < .03) return 'square';
  const shapes = [(16, 9), (3, 2), (4, 3), (5, 4), (2, 1), (21, 9)];
  final wide = r > 1;
  final q = wide ? r : 1 / r;
  for (final (a, b) in shapes) {
    if ((q - a / b).abs() / (a / b) < .02) {
      return wide ? 'wide ($a:$b)' : 'upright ($b:$a)';
    }
  }
  return wide ? 'wide' : 'upright';
}

/// Where a picture of [pictureAspect] (width over height) is drawn on a
/// screen of [stageAspect], as fractions of the screen: with [fill] it
/// covers the screen and [fx], [fy] (0 to 1 across and down) choose what
/// stays in view; otherwise the whole picture shows, centred. The same
/// sums as the mockup's, and as CSS's `object-fit` with `object-position`.
({double left, double top, double width, double height}) slidePicturePlace(
  double pictureAspect,
  double stageAspect, {
  required bool fill,
  double fx = .5,
  double fy = .5,
}) {
  final r = pictureAspect / stageAspect;
  final double w, h;
  if (fill ? r < 1 : r > 1) {
    w = 1;
    h = 1 / r;
  } else {
    h = 1;
    w = r;
  }
  final x = fill ? fx.clamp(0.0, 1.0) : .5, y = fill ? fy.clamp(0.0, 1.0) : .5;
  return (left: (1 - w) * x, top: (1 - h) * y, width: w, height: h);
}

/// One picture as a slide or a Standby screen shows it.
class SlidePicture {
  /// Its id ([slidePictureId]): which file it is.
  final String id;

  /// The size of the kept copy, in pixels.
  final int width, height;

  /// A key of [slidePictureFits].
  final String fit;

  /// A key of [slidePictureSides]: what fills the sides with Fit.
  final String sides;

  /// With Fill, the point that stays in view, 0 to 1 across and down.
  final double fx, fy;

  const SlidePicture({
    required this.id,
    required this.width,
    required this.height,
    this.fit = 'fit',
    this.sides = 'soft',
    this.fx = .5,
    this.fy = .5,
  });

  double get aspect => height <= 0 ? 1 : width / height;
  bool get fills => fit == 'fill';

  /// "wide (3:2)", "upright (2:3)", "square".
  String get shape => slidePictureShape(width, height);

  SlidePicture copyWith({
    String? id,
    int? width,
    int? height,
    String? fit,
    String? sides,
    double? fx,
    double? fy,
  }) => SlidePicture(
    id: id ?? this.id,
    width: width ?? this.width,
    height: height ?? this.height,
    fit: fit ?? this.fit,
    sides: sides ?? this.sides,
    fx: fx ?? this.fx,
    fy: fy ?? this.fy,
  );

  void validate() {
    require(slidePictureIdValid(id), 'Choose the picture again.');
    require(
      width > 0 && height > 0 && width <= 8000 && height <= 8000,
      'Choose the picture again.',
    );
    require(slidePictureFits.containsKey(fit), 'Choose Fit or Fill.');
    require(slidePictureSides.containsKey(sides), 'Choose Soft copy or Black.');
    require(
      fx >= 0 && fx <= 1 && fy >= 0 && fy <= 1,
      'Choose what stays in view again.',
    );
  }

  /// Saved, and on the wire as a slide's or a standby's `pic`. Each choice
  /// is left out at its default.
  Json toJson() => {
    'id': id,
    'w': width,
    'h': height,
    if (fit != 'fit') 'fit': fit,
    if (sides != 'soft') 'sides': sides,
    if (fills && fx != .5) 'fx': _round(fx),
    if (fills && fy != .5) 'fy': _round(fy),
  };

  static double _round(double v) => (v * 1000).round() / 1000;

  /// Reads a saved picture or a `pic` field, or null where it is not one:
  /// a screen draws the words in its place.
  static SlidePicture? tryRead(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], w = raw['w'], h = raw['h'];
    if (!slidePictureIdValid(id) || w is! int || h is! int) return null;
    double at(String key) {
      final v = raw[key];
      return v is num && v >= 0 && v <= 1 ? v.toDouble() : .5;
    }

    final p = SlidePicture(
      id: id as String,
      width: w,
      height: h,
      fit: slidePictureFits.containsKey(raw['fit'])
          ? raw['fit'] as String
          : 'fit',
      sides: slidePictureSides.containsKey(raw['sides'])
          ? raw['sides'] as String
          : 'soft',
      fx: at('fx'),
      fy: at('fy'),
    );
    try {
      p.validate();
    } catch (_) {
      return null;
    }
    return p;
  }

  @override
  bool operator ==(Object other) =>
      other is SlidePicture &&
      other.id == id &&
      other.width == width &&
      other.height == height &&
      other.fit == fit &&
      other.sides == sides &&
      other.fx == fx &&
      other.fy == fy;
  @override
  int get hashCode => Object.hash(id, width, height, fit, sides, fx, fy);
}

/// A picture file as it travels in a backup or a library file: its id to
/// its kept copy as base64. Only ids that are pictures' and copies that
/// decode are taken; anything else is left out (the slide then shows its
/// words, as when a file is missing).
Map<String, Uint8List> readSlidePictures(Object? raw) {
  final out = <String, Uint8List>{};
  if (raw is! Map) return out;
  for (final e in raw.entries) {
    if (!slidePictureIdValid(e.key) || e.value is! String) continue;
    final v = e.value as String;
    if (v.length > slidePictureFileLimit * 4 ~/ 3 + 4) continue;
    try {
      out[e.key as String] = base64Decode(v);
    } catch (_) {
      // Left out.
    }
  }
  return out;
}

/// [pictures] (id to base64) cut to fit in [room] characters: the
/// smallest first, so as many as can travel do. Returns the ones kept and
/// how many were left out.
({Map<String, String> kept, int leftOut}) slidePicturesWithin(
  Map<String, String> pictures,
  int room,
) {
  final order = pictures.keys.toList()
    ..sort((a, b) => pictures[a]!.length.compareTo(pictures[b]!.length));
  final kept = <String, String>{};
  var used = 0;
  for (final id in order) {
    // Its id, quotes, colon and comma, and the indent of a pretty file.
    final cost = pictures[id]!.length + id.length + 12;
    if (used + cost > room) continue;
    used += cost;
    kept[id] = pictures[id]!;
  }
  return (kept: kept, leftOut: pictures.length - kept.length);
}

/// The larger of a picture's sides at most [longest], keeping its shape.
({int width, int height}) slidePictureFitWithin(
  int width,
  int height,
  int longest,
) {
  final most = math.max(width, height);
  if (most <= longest) return (width: width, height: height);
  final f = longest / most;
  return (
    width: math.max(1, (width * f).round()),
    height: math.max(1, (height * f).round()),
  );
}
