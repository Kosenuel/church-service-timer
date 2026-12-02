import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:church_service_timer/app/platform.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;

/// Where the screens drawn by this copy of the app find a picture's
/// copies: the app's data folder on the host, files the second screen is
/// told the path of, or bytes held in memory (copies a paired phone was
/// sent, and every copy in tests, where there are no files). One for the
/// whole app, as [LyricPictureSource] is for Your picture.
class SlidePictureImages {
  SlidePictureImages._();

  /// The folder the host keeps the picture files in, or null.
  static String? folder;

  /// Copies by file name ([slidePictureFile] and the like): read or made
  /// in this run, or sent by the host to this paired screen.
  static final Map<String, Uint8List> memory = {};

  /// Counts up when a copy arrives, so a screen waiting for it draws it.
  static final ValueNotifier<int> arrived = ValueNotifier(0);

  /// Copies a paired screen keeps: the most recent ones only.
  static const _receivedLimit = 12;
  static final List<String> _received = [];

  /// Keeps a copy sent by the host to this paired screen.
  static void receive(String id, Uint8List picture, Uint8List? soft) {
    memory[slidePicturePairFile(id)] = picture;
    if (soft != null) memory[slidePictureSoftFile(id)] = soft;
    _received
      ..remove(id)
      ..add(id);
    while (_received.length > _receivedLimit) {
      final old = _received.removeAt(0);
      memory.remove(slidePicturePairFile(old));
      memory.remove(slidePictureSoftFile(old));
    }
    arrived.value++;
  }

  /// Whether this screen has a paired copy of [id] already.
  static bool received(String id) =>
      memory.containsKey(slidePicturePairFile(id));

  static final Map<String, bool> _exists = {};
  static bool _file(String path) => _exists[path] ??= File(path).existsSync();

  /// Forgets what was learnt about the files, after one is added or
  /// removed.
  static void refresh() => _exists.clear();

  /// The picture of `pic` [pic] (a slide's or a standby's field), or its
  /// soft copy, or null when this screen has neither.
  static ImageProvider? of(Json pic, {bool soft = false}) {
    final id = pic['id'];
    if (!slidePictureIdValid(id)) return null;
    final path = pic[soft ? 'softPath' : 'path'];
    if (path is String && path.isNotEmpty && _file(path)) {
      return FileImage(File(path));
    }
    final name = soft
        ? slidePictureSoftFile(id as String)
        : slidePictureFile(id as String);
    final held = memory[name];
    if (held != null) return MemoryImage(held);
    final dir = folder;
    if (dir != null) {
      final file = '$dir${Platform.pathSeparator}$name';
      if (_file(file)) return FileImage(File(file));
    }
    if (!soft) {
      final sent = memory[slidePicturePairFile(id)];
      if (sent != null) return MemoryImage(sent);
    }
    return null;
  }
}

/// A picture just picked and kept: what it is, and what the operator is
/// told about the file.
class AddedPicture {
  final SlidePicture picture;

  /// The picked file's name without its extension, for the item's name.
  final String name;

  /// The size of the kept copy in bytes, and whether it is PNG.
  final int bytes;
  final bool png;

  /// The size of the file it came from.
  final int sourceWidth, sourceHeight, sourceBytes;
  const AddedPicture({
    required this.picture,
    this.name = '',
    required this.bytes,
    this.png = false,
    this.sourceWidth = 0,
    this.sourceHeight = 0,
    this.sourceBytes = 0,
  });

  /// A heavy file: it shows the same on the screens, but each backup
  /// carries it and phones get a smaller copy.
  bool get heavy => bytes > slidePictureHeavyBytes;
}

/// The picture files on this device: kept in the app's data folder (one
/// copy at most [slidePictureLongest] px on its longer side, its soft
/// copy, and a smaller copy for paired screens when it is too large for
/// one pairing message), made once when a picture is added, so nothing is
/// blurred or shrunk while a service runs.
class SlidePictureStore {
  final DevicePort port;
  SlidePictureStore(this.port);

  /// Reads where the files are, and removes the files of pictures nothing
  /// shows any more ([keep]: every picture the library, its earlier
  /// versions and the Standby picture show). Null [keep] removes nothing.
  Future<void> load({Set<String>? keep}) async {
    try {
      SlidePictureImages.folder = await port.pictureFolder();
      SlidePictureImages.refresh();
      if (keep == null) return;
      for (final name in await port.pictureFiles()) {
        final id = name.split(RegExp(r'[-.]')).first;
        if (slidePictureIdValid(id) && !keep.contains(id)) {
          await port.deletePictureFile(name);
        }
      }
    } catch (_) {
      // The pictures that are there still show.
    }
  }

  /// Keeps the picture [picked] (what [DevicePort.pickSlidePicture]
  /// returns) and makes its copies.
  Future<AddedPicture> addPicked(Json picked) async {
    final data = picked['data'];
    require(data is String && data.isNotEmpty, 'Choose the picture again.');
    final Uint8List bytes;
    try {
      bytes = base64Decode(data as String);
    } catch (_) {
      throw RuleError('This picture could not be read. Choose another.');
    }
    final picture = await keep(bytes);
    int n(String key) => picked[key] is int ? picked[key] as int : 0;
    final name = picked['name'];
    return AddedPicture(
      picture: picture,
      name: name is String ? name.trim() : '',
      bytes: bytes.length,
      png: _isPng(bytes),
      sourceWidth: n('sourceWidth'),
      sourceHeight: n('sourceHeight'),
      sourceBytes: n('sourceBytes'),
    );
  }

  /// A lighter copy of the heavy picture [picture]: JPEG, see-through
  /// parts on black. Its choices are kept; it is a new file and id.
  Future<AddedPicture> lighter(SlidePicture picture) async {
    final bytes = await read(slidePictureFile(picture.id));
    require(bytes != null, 'The picture is not on this device any more.');
    final image = await _decode(bytes!);
    try {
      final jpeg = await _jpegOf(image, image.width, image.height, 85);
      final kept = await keep(jpeg);
      return AddedPicture(
        picture: kept.copyWith(
          fit: picture.fit,
          sides: picture.sides,
          fx: picture.fx,
          fy: picture.fy,
        ),
        bytes: jpeg.length,
      );
    } finally {
      image.dispose();
    }
  }

  /// Keeps [bytes] (a copy as the picker makes it) under its id, with its
  /// soft copy and a copy for paired screens, unless it is kept already.
  Future<SlidePicture> keep(Uint8List bytes) async {
    require(
      bytes.length <= slidePictureFileLimit,
      'This picture is too large. Choose a smaller one.',
    );
    final id = slidePictureId(bytes);
    final ui.Image image;
    try {
      image = await _decode(bytes);
    } catch (_) {
      throw RuleError('This picture could not be read. Choose another.');
    }
    try {
      final picture = SlidePicture(
        id: id,
        width: image.width,
        height: image.height,
      );
      if (await read(slidePictureSoftFile(id)) == null) {
        final soft = await _softOf(image);
        final pair = base64Encode(bytes).length > slidePicturePairLimit
            ? await _pairOf(image)
            : null;
        await _save(slidePictureFile(id), bytes);
        await _save(slidePictureSoftFile(id), soft);
        if (pair != null) await _save(slidePicturePairFile(id), pair);
      } else {
        SlidePictureImages.memory[slidePictureFile(id)] ??= bytes;
      }
      return picture;
    } finally {
      image.dispose();
    }
  }

  /// Keeps the pictures a backup or a library file carried (id to the
  /// kept copy). One whose bytes are not its id is left out. Returns how
  /// many were kept.
  Future<int> adopt(Map<String, Uint8List> pictures) async {
    var count = 0;
    for (final e in pictures.entries) {
      if (slidePictureId(e.value) != e.key) continue;
      try {
        await keep(e.value);
        count++;
      } catch (_) {
        // Its slide shows its words, as with a missing file.
      }
    }
    return count;
  }

  Future<void> _save(String name, Uint8List bytes) async {
    await port.savePictureFile(name, bytes);
    // Held for the screens drawn here only where there are no files.
    if (SlidePictureImages.folder == null) {
      SlidePictureImages.memory[name] = bytes;
    }
    SlidePictureImages.refresh();
  }

  /// A copy by file name, from memory or the data folder.
  Future<Uint8List?> read(String name) async {
    final held = SlidePictureImages.memory[name];
    if (held != null) return held;
    try {
      return await port.loadPictureFile(name);
    } catch (_) {
      return null;
    }
  }

  /// The kept copies of [ids] as base64, for a backup or a library file.
  /// A picture whose file is missing is left out.
  Future<Map<String, String>> base64For(Iterable<String> ids) async => {
    for (final id in ids)
      if (await read(slidePictureFile(id)) case final bytes?)
        id: base64Encode(bytes),
  };

  final Map<String, Json> _pairCopies = {};

  /// What a paired screen is sent of [id]: `{data, soft}` as base64, the
  /// picture small enough for one pairing message; null when the picture
  /// is not here.
  Future<Json?> pairCopy(String id) async {
    if (_pairCopies[id] case final c?) return c;
    final picture =
        await read(slidePicturePairFile(id)) ??
        await read(slidePictureFile(id));
    if (picture == null) return null;
    final data = base64Encode(picture);
    if (data.length > slidePicturePairLimit) return null;
    final soft = await read(slidePictureSoftFile(id));
    final softData = soft == null ? null : base64Encode(soft);
    // Both in one message, which holds half a megabyte; without the soft
    // copy the sides are black.
    final copy = {
      'data': data,
      if (softData != null && data.length + softData.length <= 460000)
        'soft': softData,
    };
    _pairCopies[id] = copy;
    if (_pairCopies.length > 12) _pairCopies.remove(_pairCopies.keys.first);
    return copy;
  }

  /// The file paths of [id]'s copies for the second screen (another copy
  /// of the app on this computer), or empty where they are not files.
  Map<String, String> paths(String id) {
    final dir = SlidePictureImages.folder;
    if (dir == null) return const {};
    final sep = Platform.pathSeparator;
    return {
      'path': '$dir$sep${slidePictureFile(id)}',
      'softPath': '$dir$sep${slidePictureSoftFile(id)}',
    };
  }
}

bool _isPng(Uint8List b) => b.length > 3 && b[0] == 0x89 && b[1] == 0x50;

Future<ui.Image> _decode(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// The soft copy: the picture at most [slidePictureSoftLongest] px,
/// blurred and darkened (to 55%, as the mockup's), made once. A screen only
/// ever draws it stretched over the empty sides, which costs no more than
/// any picture.
Future<Uint8List> _softOf(ui.Image image) async {
  final size = slidePictureFitWithin(
    image.width,
    image.height,
    slidePictureSoftLongest,
  );
  final w = size.width, h = size.height;
  final sigma = math.max(w, h) * .03;
  final recorder = ui.PictureRecorder();
  const k = .55;
  ui.Canvas(recorder).drawImageRect(
    image,
    ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    ui.Paint()
      ..filterQuality = ui.FilterQuality.medium
      ..colorFilter = const ui.ColorFilter.matrix([
        k, 0, 0, 0, 0, //
        0, k, 0, 0, 0, //
        0, 0, k, 0, 0, //
        0, 0, 0, 1, 0,
      ])
      ..imageFilter = ui.ImageFilter.blur(
        sigmaX: sigma,
        sigmaY: sigma,
        tileMode: ui.TileMode.clamp,
      ),
  );
  final picture = recorder.endRecording();
  final soft = await picture.toImage(w, h);
  picture.dispose();
  try {
    final png = await soft.toByteData(format: ui.ImageByteFormat.png);
    require(png != null, 'Could not prepare the picture.');
    return png!.buffer.asUint8List();
  } finally {
    soft.dispose();
  }
}

/// A copy for paired screens: at most [slidePicturePairLongest] px, JPEG,
/// at the best quality that fits one pairing message, smaller still for a
/// picture of very fine detail; null when none does.
Future<Uint8List?> _pairOf(ui.Image image) async {
  for (final longest in const [slidePicturePairLongest, 960]) {
    final size = slidePictureFitWithin(image.width, image.height, longest);
    for (final quality in const [82, 70, 55]) {
      final jpeg = await _jpegOf(image, size.width, size.height, quality);
      if (base64Encode(jpeg).length <= slidePicturePairLimit) return jpeg;
    }
  }
  return null;
}

/// [image] drawn at [w] × [h] on black (so see-through parts are black,
/// as on a screen), as JPEG of [quality].
Future<Uint8List> _jpegOf(ui.Image image, int w, int h, int quality) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..drawRect(
      ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      ui.Paint()..color = const ui.Color(0xff000000),
    )
    ..drawImageRect(
      image,
      ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.high,
    );
  final picture = recorder.endRecording();
  final drawn = await picture.toImage(w, h);
  picture.dispose();
  try {
    final pixels = await drawn.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    require(pixels != null, 'Could not prepare the picture.');
    return await compute(_jpeg, (pixels!.buffer.asUint8List(), w, h, quality));
  } finally {
    drawn.dispose();
  }
}

Uint8List _jpeg((Uint8List rgba, int width, int height, int quality) job) =>
    img.encodeJpg(
      img.Image.fromBytes(
        width: job.$2,
        height: job.$3,
        bytes: job.$1.buffer,
        numChannels: 4,
      ),
      quality: job.$4,
    );
