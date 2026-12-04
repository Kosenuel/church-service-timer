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

  /// The files found to be there. Only those: a file not there yet (the
  /// copy of a picture just cropped, which the other copy of the app makes)
  /// is looked for again the next time the screen is drawn.
  static final Set<String> _exists = {};
  static bool _file(String path) {
    if (_exists.contains(path)) return true;
    if (!File(path).existsSync()) return false;
    _exists.add(path);
    return true;
  }

  /// Forgets what was learnt about the files, after one is added or
  /// removed.
  static void refresh() => _exists.clear();

  /// The picture of `pic` [pic] (a slide's or a standby's field), or its
  /// soft copy, or null when this screen has neither. The picture is the
  /// kept copy as it was added, which the screen turns and crops as it
  /// draws it; the soft copy is of the part that shows, made once when it
  /// was cropped (until it is there, the whole picture's, blurred alike).
  static ImageProvider? of(Json pic, {bool soft = false}) {
    final id = pic['id'];
    if (!slidePictureIdValid(id)) return null;
    final path = pic[soft ? 'softPath' : 'path'];
    if (path is String && path.isNotEmpty && _file(path)) {
      return FileImage(File(path));
    }
    if (soft) {
      final shown = SlidePicture.tryRead(pic);
      if (shown != null && shown.cropped) {
        final own = _named(slidePictureSoftFile(shown.shownId));
        if (own != null) return own;
      }
    }
    final name = soft
        ? slidePictureSoftFile(id as String)
        : slidePictureFile(id as String);
    final named = _named(name);
    if (named != null) return named;
    if (!soft) {
      final sent = memory[slidePicturePairFile(id)];
      if (sent != null) return MemoryImage(sent);
    }
    return null;
  }

  /// The copy kept as [name], in memory or in the data folder.
  static ImageProvider? _named(String name) {
    final held = memory[name];
    if (held != null) return MemoryImage(held);
    final dir = folder;
    if (dir != null) {
      final file = '$dir${Platform.pathSeparator}$name';
      if (_file(file)) return FileImage(File(file));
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
          turn: picture.turn,
          crop: picture.crop,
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
        await _keepAs(id, bytes, image);
      } else {
        SlidePictureImages.memory[slidePictureFile(id)] ??= bytes;
      }
      return picture;
    } finally {
      image.dispose();
    }
  }

  /// Keeps [bytes] (of [image]) as picture [id], with its soft copy and,
  /// when it is too large for one pairing message, a copy for paired
  /// screens.
  Future<void> _keepAs(String id, Uint8List bytes, ui.Image image) async {
    final soft = await _softOf(image);
    final pair = base64Encode(bytes).length > slidePicturePairLimit
        ? await _pairOf(image)
        : null;
    await _save(slidePictureFile(id), bytes);
    await _save(slidePictureSoftFile(id), soft);
    if (pair != null) await _save(slidePicturePairFile(id), pair);
  }

  /// The turned or cropped pictures a screen may be sent the copy of the
  /// part that shows of, by [SlidePicture.shownId].
  final Map<String, SlidePicture> _shown = {};
  final Map<String, Future<bool>> _making = {};

  /// Makes, once, the copy of the part of [picture] that shows (turned and
  /// cropped) under [SlidePicture.shownId], with its soft copy and a copy
  /// for paired screens, as a picture added is kept: this computer's
  /// screens draw the soft copy on the sides, and paired phones and web
  /// screens (of any version) are sent the copy, so they show the picture
  /// as it is. Made when the crop is saved, not while a service runs. True
  /// when it is there; false when the picture's file is not on this
  /// device. A picture neither turned nor cropped has nothing to make.
  Future<bool> makeShown(SlidePicture picture) async {
    if (!picture.cropped) return true;
    final id = picture.shownId;
    _shown[id] = picture;
    if (await _has(slidePictureFile(id)) &&
        await _has(slidePictureSoftFile(id))) {
      return true;
    }
    // The callback returns nothing: given the future it removed, the
    // future would wait for itself.
    return _making[id] ??= _makeShown(picture).whenComplete(() {
      _making.remove(id);
    });
  }

  Future<bool> _makeShown(SlidePicture picture) async {
    final bytes = await read(slidePictureFile(picture.id));
    if (bytes == null) return false;
    ui.Image? image, cut;
    try {
      image = await _decode(bytes);
      cut = await _cutOf(image, picture);
      // PNG stays PNG, so see-through parts stay so on the sides.
      final png = _isPng(bytes)
          ? await cut.toByteData(format: ui.ImageByteFormat.png)
          : null;
      final shown = png != null
          ? png.buffer.asUint8List()
          : await _jpegOf(cut, cut.width, cut.height, 90);
      await _keepAs(picture.shownId, shown, cut);
      return true;
    } catch (_) {
      return false;
    } finally {
      image?.dispose();
      cut?.dispose();
    }
  }

  /// Makes the copies of the part that shows of [pictures] that are not on
  /// this device yet (after a restore or an import, which carry the
  /// pictures as they were added), one at a time.
  Future<void> makeShownAll(Iterable<SlidePicture> pictures) async {
    for (final p in pictures.toList()) {
      if (p.cropped) await makeShown(p);
    }
  }

  /// Makes sure the copy [id] is here when it is the part that shows of a
  /// turned or cropped picture this app has met: a screen asks for it.
  Future<void> _ensure(String id) async {
    final p = _shown[id];
    if (p != null) await makeShown(p);
  }

  /// Notes [picture]'s copy of the part that shows, so a screen asking for
  /// it is given it (made then if it is not here yet).
  void noteShown(SlidePicture picture) {
    if (picture.cropped) _shown[picture.shownId] = picture;
  }

  /// The soft copy of the part of [picture] that shows, held in memory for
  /// the editor's screens while a crop is chosen (no file is written until
  /// it is saved): made once for each crop, never per frame.
  Future<void> softPreview(SlidePicture picture) async {
    if (!picture.cropped) return;
    final name = slidePictureSoftFile(picture.shownId);
    if (SlidePictureImages.memory.containsKey(name) || await _has(name)) {
      return;
    }
    final bytes = await read(slidePictureFile(picture.id));
    if (bytes == null) return;
    ui.Image? image, cut;
    try {
      image = await _decode(bytes);
      cut = await _cutOf(image, picture, longest: slidePictureSoftLongest * 4);
      SlidePictureImages.memory[name] = await _softOf(cut);
    } catch (_) {
      // The whole picture's soft copy shows until it is saved.
    } finally {
      image?.dispose();
      cut?.dispose();
    }
  }

  /// Whether the copy [name] is here, without reading it.
  Future<bool> _has(String name) async {
    if (SlidePictureImages.memory.containsKey(name)) return true;
    final dir = SlidePictureImages.folder;
    if (dir != null) {
      return File('$dir${Platform.pathSeparator}$name').exists();
    }
    return await read(name) != null;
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
    await _ensure(id);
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

  /// A copy a web screen asks for by its id ([slidePictureFile] or
  /// [slidePictureSoftFile]): made first when it is the part that shows of
  /// a turned or cropped picture and is not here yet.
  Future<Uint8List?> readShown(String id, {bool soft = false}) async {
    await _ensure(id);
    return read(soft ? slidePictureSoftFile(id) : slidePictureFile(id));
  }

  /// The file paths of [picture]'s copies for the second screen (another
  /// copy of the app on this computer), or empty where they are not files:
  /// the picture as it was added, which the screen turns and crops, and the
  /// soft copy of the part that shows.
  Map<String, String> paths(SlidePicture picture) {
    final dir = SlidePictureImages.folder;
    if (dir == null) return const {};
    final sep = Platform.pathSeparator;
    return {
      'path': '$dir$sep${slidePictureFile(picture.id)}',
      'softPath': '$dir$sep${slidePictureSoftFile(picture.shownId)}',
    };
  }
}

bool _isPng(Uint8List b) => b.length > 3 && b[0] == 0x89 && b[1] == 0x50;

/// The part of [image] that [picture] shows, turned, at its own size in
/// the kept copy's pixels (at most [longest] on its longer side).
Future<ui.Image> _cutOf(
  ui.Image image,
  SlidePicture picture, {
  int? longest,
}) async {
  final full = (width: picture.shownWidth, height: picture.shownHeight);
  final size = longest == null
      ? full
      : slidePictureFitWithin(full.width, full.height, longest);
  final scale = size.width / full.width;
  final tw = picture.turn.isOdd ? image.height : image.width;
  final th = picture.turn.isOdd ? image.width : image.height;
  final c = picture.crop;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..scale(scale)
    ..translate(-c.left * tw, -c.top * th);
  // The picture turned clockwise into the box of its turned size.
  switch (picture.turn) {
    case 1:
      canvas
        ..translate(tw.toDouble(), 0)
        ..rotate(math.pi / 2);
    case 2:
      canvas
        ..translate(tw.toDouble(), th.toDouble())
        ..rotate(math.pi);
    case 3:
      canvas
        ..translate(0, th.toDouble())
        ..rotate(math.pi * 3 / 2);
  }
  canvas.drawImage(
    image,
    ui.Offset.zero,
    ui.Paint()..filterQuality = ui.FilterQuality.medium,
  );
  final drawn = recorder.endRecording();
  try {
    return await drawn.toImage(size.width, size.height);
  } finally {
    drawn.dispose();
  }
}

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
