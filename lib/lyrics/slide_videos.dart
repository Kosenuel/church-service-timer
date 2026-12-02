import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:church_service_timer/app/platform.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/slide_pictures.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// The video files this device keeps: which are here, and where, for the
/// screens that play them (this computer's second screen is another copy
/// of the app, and opens them by path). One for the whole app, as
/// [SlidePictureImages] is for pictures.
class SlideVideoFiles {
  SlideVideoFiles._();

  /// The folder the host keeps the video files in, or null.
  static String? folder;

  /// The names of the files kept ([slideVideoFile]).
  static final Set<String> kept = {};

  /// Whether the file of video [id] is on this device. A library restored
  /// from a backup on another device has the video's first frame but not
  /// the video, which is never in a backup.
  static bool has(String id) => kept.contains(slideVideoFile(id));

  /// The path of video [id]'s file, or null when it is not here.
  static String? path(String id) {
    final dir = folder;
    if (dir == null || !has(id)) return null;
    return '$dir${Platform.pathSeparator}${slideVideoFile(id)}';
  }
}

/// A video just picked, checked and kept: the video, its first frame as a
/// picture, and what the operator is told about it.
class AddedVideo {
  final SlideVideo video;

  /// Its first frame, kept as a picture: what every screen that does not
  /// play it shows, with Fit or Fill.
  final SlidePicture picture;

  /// The picked file's name without its extension, for the item's name.
  final String name;

  /// What the check found, and the file's size in bytes.
  final Mp4Info info;
  final Mp4Check check;
  final int bytes;

  const AddedVideo({
    required this.video,
    required this.picture,
    required this.info,
    required this.check,
    this.name = '',
    this.bytes = 0,
  });

  /// It may stutter on an older computer (larger than 1920 × 1080, or more
  /// than 30 frames a second): taken, with a warning.
  bool get heavy => !check.smooth;
}

/// The video files on this device: each picked video checked (an ordinary
/// MP4 with H.264; see [mp4Check]), copied once into the app's data
/// folder, `slide-videos/`, and its first frame kept as a picture with
/// [SlidePictureStore], made once when it is added. Nothing about a video
/// is worked out while a service runs.
class SlideVideoStore {
  final DevicePort port;
  final SlidePictureStore pictures;
  SlideVideoStore(this.port, this.pictures);

  /// Reads where the files are, and removes the files of videos nothing
  /// plays any more ([keep]: every video the library, its earlier versions
  /// and the Standby screen play). Null [keep] removes nothing.
  Future<void> load({Set<String>? keep}) async {
    try {
      SlideVideoFiles.folder = await port.videoFolder();
      final names = await port.videoFiles();
      SlideVideoFiles.kept
        ..clear()
        ..addAll(names);
      if (keep == null) return;
      for (final name in names) {
        final id = name.split('.').first;
        if (!slideVideoIdValid(id) || !keep.contains(id)) {
          await port.deleteVideoFile(name);
          SlideVideoFiles.kept.remove(name);
        }
      }
    } catch (_) {
      // The videos that are there still play.
    }
  }

  /// Checks the video [picked] (what [DevicePort.pickSlideMedia] returns
  /// for one), keeps it and its first frame. Throws a [RuleError] saying
  /// why when it is refused; a heavy video is kept, and [AddedVideo.heavy]
  /// says so.
  Future<AddedVideo> addPicked(Json picked) async {
    final path = picked['video'];
    require(path is String && path.isNotEmpty, 'Choose the video again.');
    final temporary = picked['temporary'] == true;
    try {
      return await _add(path as String, picked, temporary);
    } catch (_) {
      // A copy made only to read it is not kept.
      if (temporary) {
        try {
          await File(path as String).delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<AddedVideo> _add(String path, Json picked, bool temporary) async {
    SlideVideoFiles.folder ??= await port.videoFolder();
    final src = await port.openVideo(path);
    require(src != null, 'This video could not be read. Choose another.');
    final Mp4Info info;
    final String id;
    try {
      require(
        src!.length <= slideVideoSourceBytes,
        'This video is larger than ${slideVideoSourceBytes ~/ 1000000000} GB. Choose a shorter one.',
      );
      info = await readMp4(src);
      final check = mp4Check(info);
      if (!check.ok) throw RuleError(check.refused!);
      final head = await src.read(0, slideVideoIdSample);
      final tail = await src.read(
        math.max(0, src.length - slideVideoIdSample),
        slideVideoIdSample,
      );
      id = slideVideoId(src.length, head, tail);
    } finally {
      await src?.close();
    }
    final check = mp4Check(info);
    final frame = await port.videoFirstFrame(
      path,
      rotation: info.rotation,
      width: info.width,
      height: info.height,
    );
    require(
      frame != null,
      'This device could not show the first picture of this video, so it cannot play it either. Choose another, or save it again as an MP4 with H.264.',
    );
    final picture = await pictures.keep(
      await uprightFrame(frame!, info.width, info.height, info.rotation),
    );
    final name = slideVideoFile(id);
    if (!SlideVideoFiles.kept.contains(name)) {
      await port.keepVideoFile(path, name, move: temporary);
      SlideVideoFiles.kept.add(name);
    } else if (temporary) {
      try {
        await File(path).delete();
      } catch (_) {}
    }
    final given = picked['name'];
    final bytes = picked['sourceBytes'];
    return AddedVideo(
      video: SlideVideo(
        id: id,
        ms: info.ms,
        width: info.width,
        height: info.height,
        fps: info.fps,
        heavy: !check.smooth,
        audio: info.audio,
      ),
      picture: picture,
      info: info,
      check: check,
      name: given is String ? given.trim() : '',
      bytes: bytes is int ? bytes : 0,
    );
  }

  /// The path of video [id] for the screens that play it, or null.
  String? path(String id) => SlideVideoFiles.path(id);
}

/// [frame] (the decoder's first frame) the way up the screens show the
/// video ([width] × [height]): a frame on its side, from a decoder that did
/// not turn it, is turned by [rotation] here, once. A frame already the
/// right way up is kept as it is. (Upside down cannot be told from the
/// frame; the device's [DevicePort.videoFirstFrame] turns that itself.)
Future<Uint8List> uprightFrame(
  Uint8List frame,
  int width,
  int height,
  int rotation,
) async {
  if (rotation % 180 == 0 || width == height) return frame;
  final buffer = await ui.ImmutableBuffer.fromUint8List(frame);
  final ui.ImageDescriptor d;
  try {
    d = await ui.ImageDescriptor.encoded(buffer);
  } catch (_) {
    buffer.dispose();
    return frame;
  }
  final wide = d.width > d.height;
  d.dispose();
  buffer.dispose();
  // Already the screens' way up (a quarter turn swaps the sides).
  if (wide == (width > height)) return frame;
  return compute(_turn, (frame, rotation));
}

Uint8List _turn((Uint8List frame, int rotation) job) {
  final decoded = img.decodeImage(job.$1);
  if (decoded == null) return job.$1;
  return img.encodeJpg(img.copyRotate(decoded, angle: job.$2), quality: 88);
}
