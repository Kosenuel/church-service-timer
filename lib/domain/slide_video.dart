/// A video shown as a slide (a picture of the Library that is a video) or
/// as the Standby screen: which file it is, what the check found when it
/// was added, how it plays, and where it is in its playing. Plain Dart;
/// see docs/LYRICS-DESIGN.md, "Videos as slides".
///
/// A video is always a picture as well: its first frame, kept as a
/// [SlidePicture] when the file is added. Every screen that cannot play it
/// (paired phones, web screens, the operator's previews) draws that
/// picture, so the computer decodes the video once, on the screen that
/// plays it, and the Wi-Fi never carries video.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:church_service_timer/domain/core.dart';
import 'package:pointycastle/digests/sha256.dart';

/// The largest video a 3rd-gen Core i5 with HD 4000 graphics plays
/// smoothly: 1920 × 1080 (either way up) at 30 frames a second, H.264.
/// The kinds of file a video is taken from, by their endings, and the
/// pictures and videos the Library takes together (the file window, and
/// files dropped on the Slides page).
const slideVideoExtensions = ['mp4', 'm4v'];
const slideMediaExtensions = [
  'jpg',
  'jpeg',
  'png',
  'webp',
  ...slideVideoExtensions,
];

/// What a file dropped on the Slides page is, by its ending: `picture`,
/// `video`, `folder` (a path ending in a separator), or null for any other
/// kind of file.
String? slideMediaKind(String path) {
  if (path.isEmpty) return null;
  if (path.endsWith('/') || path.endsWith(r'\')) return 'folder';
  final dot = path.lastIndexOf('.');
  final end = dot < 0 ? '' : path.substring(dot + 1).toLowerCase();
  if (slideVideoExtensions.contains(end)) return 'video';
  if (slideMediaExtensions.contains(end)) return 'picture';
  return null;
}

const slideVideoSmoothLong = 1920, slideVideoSmoothShort = 1080;
const slideVideoSmoothFps = 30.5;

/// The largest video file the app takes. It is copied once into the app's
/// data folder, so the screens never read it from a stick that is pulled
/// out during the service.
const slideVideoSourceBytes = 4000000000;

/// The most of a file's start and end that goes into its id.
const slideVideoIdSample = 1 << 20;

/// The most of the `moov` box (the file's table of contents) the check
/// reads: a two-hour video's is a few megabytes.
const slideVideoMoovLimit = 64 << 20;

/// A video's id: `v` and 16 letters of the SHA-256 of its length, its
/// first and its last megabyte, so the same file added twice is kept once
/// and a new file is a new name to every screen, without reading a large
/// file whole.
String slideVideoId(int length, Uint8List head, Uint8List tail) {
  final d = SHA256Digest();
  final size = ByteData(8)..setUint64(0, length);
  d.update(size.buffer.asUint8List(), 0, 8);
  d.update(head, 0, head.length);
  d.update(tail, 0, tail.length);
  final out = Uint8List(d.digestSize);
  d.doFinal(out, 0);
  final hex = StringBuffer('v');
  for (final b in out.take(8)) {
    hex.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return hex.toString();
}

/// Whether [id] can be a video's id (as [slideVideoId] makes them).
bool slideVideoIdValid(Object? id) =>
    id is String && RegExp(r'^v[0-9a-f]{16}$').hasMatch(id);

/// The name a video is kept under in the app's data folder.
String slideVideoFile(String id) => '$id.mp4';

/// A length of time as the pane says it: "0:24", "4:05", "1:02:09".
String slideVideoTime(int ms) {
  final s = (math.max(0, ms) / 1000).round();
  final h = s ~/ 3600, m = s % 3600 ~/ 60, r = s % 60;
  final two = r.toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$two' : '$m:$two';
}

/// The size of a video in words: "4K", "1440p", "1920 × 1080".
String slideVideoSize(int width, int height) {
  final long = math.max(width, height), short = math.min(width, height);
  if (long >= 3800 && short >= 2100) return '4K';
  if (long == 2560 && short == 1440) return '1440p';
  return '$width × $height';
}

// ---- The MP4 check --------------------------------------------------------

/// Where the check reads a file from: a file on disk, or bytes in tests.
abstract class Mp4Source {
  int get length;

  /// Up to [count] bytes from [offset] (fewer at the end of the file).
  Future<Uint8List> read(int offset, int count);

  /// Lets the file go.
  Future<void> close() async {}
}

/// An MP4 held in memory.
class BytesMp4Source extends Mp4Source {
  final Uint8List bytes;
  BytesMp4Source(this.bytes);
  @override
  int get length => bytes.length;
  @override
  Future<Uint8List> read(int offset, int count) async {
    final start = offset.clamp(0, bytes.length);
    final end = math.min(bytes.length, start + count);
    return Uint8List.sublistView(bytes, start, end);
  }
}

/// What the MP4 check found in a file's table of contents (its `moov`
/// box): no frame is decoded for it. Sizes are what a screen shows, turned
/// upright when the file says the video was filmed on its side.
class Mp4Info {
  /// Whether it is an MP4 (or QuickTime) file with a table of contents.
  final bool mp4;

  /// The first video track's format: `avc1` or `avc3` for H.264, `hvc1`
  /// or `hev1` for H.265, `av01`, `vp09`, `mp4v`, `encv` (protected), or
  /// empty when there is no video track.
  final String codec;

  /// The H.264 profile (66 Baseline, 77 Main, 100 High, 110 High 10…), or
  /// 0 when it is not said.
  final int profile;

  /// The size the screens show, and the turn (0, 90, 180 or 270 degrees)
  /// a player makes to show it upright.
  final int width, height, rotation;

  /// Frames a second, or 0 when the file does not say.
  final double fps;

  /// How long it plays, in milliseconds.
  final int ms;

  /// Whether it has a sound track.
  final bool audio;

  /// Whether it is cut into fragments for streaming, with no ordinary
  /// table of contents.
  final bool fragmented;

  const Mp4Info({
    this.mp4 = false,
    this.codec = '',
    this.profile = 0,
    this.width = 0,
    this.height = 0,
    this.rotation = 0,
    this.fps = 0,
    this.ms = 0,
    this.audio = false,
    this.fragmented = false,
  });

  bool get h264 => codec == 'avc1' || codec == 'avc3';
}

/// What the check says about a file: refused, with the reason in plain
/// words; or taken, with what makes it heavy for an older computer (empty
/// when it plays smoothly).
class Mp4Check {
  final String? refused;
  final List<String> heavy;
  const Mp4Check({this.refused, this.heavy = const []});
  bool get ok => refused == null;
  bool get smooth => ok && heavy.isEmpty;
}

/// The H.264 profiles every computer and phone of the last ten years
/// decodes in its graphics chip: Baseline, Main, Extended and High.
const _h264Profiles = {66, 77, 88, 100};

String _codecName(String codec) => switch (codec) {
  'hvc1' || 'hev1' => 'H.265 (HEVC)',
  'av01' => 'AV1',
  'vp09' || 'vp08' => 'VP9',
  'mp4v' => 'MPEG-4 Part 2',
  _ => codec.trim().isEmpty ? 'an unknown kind' : codec.trim(),
};

/// Checks a video the way the owner's PC needs it: an ordinary MP4 with
/// H.264 is taken; above 1920 × 1080 or 30 frames a second it is taken
/// with a warning (it may stutter); anything else is refused with what to
/// do instead.
Mp4Check mp4Check(Mp4Info info) {
  const again =
      'Save it as an MP4 with H.264 ("Most compatible" on an iPhone, or the MP4 or H.264 choice of a video app) and add that.';
  if (!info.mp4) {
    return const Mp4Check(
      refused:
          'This is not an MP4 video the app can read. Choose an MP4 file, as phones and most video apps save.',
    );
  }
  if (info.codec.isEmpty) {
    return const Mp4Check(
      refused: 'This file has no picture, only sound. Choose a video.',
    );
  }
  if (info.codec == 'encv') {
    return const Mp4Check(
      refused:
          'This video is protected against copying, so the app cannot show it.',
    );
  }
  if (!info.h264) {
    return Mp4Check(
      refused:
          'This video is ${_codecName(info.codec)}, which an older computer cannot play smoothly, or at all. $again',
    );
  }
  if (info.profile != 0 && !_h264Profiles.contains(info.profile)) {
    return Mp4Check(
      refused:
          'This video uses a kind of H.264 (${info.profile == 110 ? 'High 10' : 'profile ${info.profile}'}) that most computers cannot play. $again',
    );
  }
  if (info.ms <= 0) {
    return Mp4Check(
      refused:
          'This video does not say how long it is (it was saved for streaming). $again',
    );
  }
  if (info.width <= 0 || info.height <= 0) {
    return Mp4Check(refused: 'This video does not say its size. $again');
  }
  final long = math.max(info.width, info.height);
  final short = math.min(info.width, info.height);
  return Mp4Check(
    heavy: [
      if (long > slideVideoSmoothLong || short > slideVideoSmoothShort)
        slideVideoSize(info.width, info.height),
      if (info.fps > slideVideoSmoothFps) '${info.fps.round()} frames a second',
    ],
  );
}

/// Reads what [mp4Check] needs from [src]: the boxes at the top of the
/// file, then the `moov` box alone (wherever it is: phones often write it
/// at the end). Never throws: what cannot be read is not an MP4.
Future<Mp4Info> readMp4(Mp4Source src) async {
  try {
    return await _readMp4(src);
  } catch (_) {
    return const Mp4Info();
  }
}

Future<Mp4Info> _readMp4(Mp4Source src) async {
  var at = 0, ftyp = false, fragmented = false;
  Uint8List? moov;
  // At most a few hundred boxes at the top: a file of more is not one.
  for (var n = 0; n < 400 && at + 8 <= src.length; n++) {
    final head = await src.read(at, 16);
    if (head.length < 8) break;
    final h = ByteData.sublistView(head);
    var size = h.getUint32(0);
    final type = String.fromCharCodes(head, 4, 8);
    var header = 8;
    if (size == 1) {
      if (head.length < 16) break;
      size = h.getUint64(8);
      header = 16;
    } else if (size == 0) {
      size = src.length - at;
    }
    if (size < header) break;
    if (type == 'ftyp') ftyp = true;
    if (type == 'moof') fragmented = true;
    if (type == 'moov') {
      if (size > slideVideoMoovLimit) return const Mp4Info();
      final body = await src.read(at + header, size - header);
      if (body.length < size - header) return const Mp4Info();
      moov = body;
    }
    at += size;
  }
  // A QuickTime file of an older camera may have no `ftyp`; one with
  // neither box is no video at all.
  if (moov == null || (!ftyp && moov.length < 16)) return const Mp4Info();
  return _readMoov(moov, fragmented);
}

/// The child boxes of [body] (offset of each body, its length, its type).
Iterable<({int start, int length, String type})> _boxes(
  Uint8List body, [
  int from = 0,
  int? to,
]) sync* {
  final end = to ?? body.length;
  final d = ByteData.sublistView(body);
  var at = from;
  while (at + 8 <= end) {
    var size = d.getUint32(at);
    final type = String.fromCharCodes(body, at + 4, at + 8);
    var header = 8;
    if (size == 1) {
      if (at + 16 > end) return;
      size = d.getUint64(at + 8);
      header = 16;
    } else if (size == 0) {
      size = end - at;
    }
    if (size < header || at + size > end) return;
    yield (start: at + header, length: size - header, type: type);
    at += size;
  }
}

({int start, int length, String type})? _child(
  Uint8List body,
  int start,
  int length,
  String type,
) {
  for (final b in _boxes(body, start, start + length)) {
    if (b.type == type) return b;
  }
  return null;
}

Mp4Info _readMoov(Uint8List moov, bool fragmented) {
  final d = ByteData.sublistView(moov);
  var movieScale = 0, movieDuration = 0;
  var codec = '', profile = 0, width = 0, height = 0, rotation = 0;
  var fps = 0.0, ms = 0, audio = false, video = false;
  for (final box in _boxes(moov)) {
    if (box.type == 'mvhd') {
      final v = moov[box.start];
      if (v == 1) {
        movieScale = d.getUint32(box.start + 20);
        movieDuration = d.getUint64(box.start + 24);
      } else {
        movieScale = d.getUint32(box.start + 12);
        movieDuration = d.getUint32(box.start + 16);
      }
    }
    if (box.type == 'mvex') fragmented = true;
    if (box.type != 'trak') continue;
    final mdia = _child(moov, box.start, box.length, 'mdia');
    if (mdia == null) continue;
    final hdlr = _child(moov, mdia.start, mdia.length, 'hdlr');
    if (hdlr == null || hdlr.length < 12) continue;
    final handler = String.fromCharCodes(moov, hdlr.start + 8, hdlr.start + 12);
    if (handler == 'soun') audio = true;
    if (handler != 'vide' || video) continue;
    video = true;
    // The track's header: its size on the screen and its turn.
    final tkhd = _child(moov, box.start, box.length, 'tkhd');
    var shownW = 0, shownH = 0;
    if (tkhd != null) {
      final v = moov[tkhd.start];
      final m = tkhd.start + (v == 1 ? 52 : 40);
      if (m + 44 <= tkhd.start + tkhd.length) {
        final a = d.getInt32(m), b = d.getInt32(m + 4);
        final c = d.getInt32(m + 12), e = d.getInt32(m + 16);
        rotation = switch ((a, b, c, e)) {
          (0, 65536, -65536, 0) => 90,
          (-65536, 0, 0, -65536) => 180,
          (0, -65536, 65536, 0) => 270,
          _ => 0,
        };
        shownW = d.getUint32(m + 36) >> 16;
        shownH = d.getUint32(m + 40) >> 16;
      }
    }
    // How time is counted in the track, and how long it is.
    final mdhd = _child(moov, mdia.start, mdia.length, 'mdhd');
    var scale = 0, duration = 0;
    if (mdhd != null) {
      final v = moov[mdhd.start];
      if (v == 1) {
        scale = d.getUint32(mdhd.start + 20);
        duration = d.getUint64(mdhd.start + 24);
      } else {
        scale = d.getUint32(mdhd.start + 12);
        duration = d.getUint32(mdhd.start + 16);
      }
    }
    if (scale > 0 && duration > 0) ms = duration * 1000 ~/ scale;
    final minf = _child(moov, mdia.start, mdia.length, 'minf');
    final stbl = minf == null
        ? null
        : _child(moov, minf.start, minf.length, 'stbl');
    if (stbl == null) continue;
    // The format, and the coded size of the first sample description.
    final stsd = _child(moov, stbl.start, stbl.length, 'stsd');
    var codedW = 0, codedH = 0;
    if (stsd != null && stsd.length >= 16) {
      final entry = _boxes(
        moov,
        stsd.start + 8,
        stsd.start + stsd.length,
      ).firstOrNull;
      if (entry != null) {
        codec = entry.type;
        if (entry.length >= 78) {
          codedW = d.getUint16(entry.start + 24);
          codedH = d.getUint16(entry.start + 26);
          final avcC = _child(
            moov,
            entry.start + 78,
            entry.length - 78,
            'avcC',
          );
          if (avcC != null && avcC.length >= 4) profile = moov[avcC.start + 1];
        }
      }
    }
    // Frames a second: how many samples, over how long they last.
    final stts = _child(moov, stbl.start, stbl.length, 'stts');
    if (stts != null && stts.length >= 8 && scale > 0) {
      final count = d.getUint32(stts.start + 4);
      var samples = 0, ticks = 0;
      for (var i = 0; i < count; i++) {
        final at = stts.start + 8 + i * 8;
        if (at + 8 > stts.start + stts.length) break;
        final n = d.getUint32(at), delta = d.getUint32(at + 4);
        samples += n;
        ticks += n * delta;
      }
      if (samples > 0 && ticks > 0) fps = samples * scale / ticks;
    }
    // The size on the screen: the track header's, else the coded size
    // turned as the track says.
    if (shownW > 0 && shownH > 0) {
      final turned = rotation == 90 || rotation == 270;
      width = turned ? shownH : shownW;
      height = turned ? shownW : shownH;
    } else {
      final turned = rotation == 90 || rotation == 270;
      width = turned ? codedH : codedW;
      height = turned ? codedW : codedH;
    }
  }
  if (ms <= 0 && movieScale > 0 && movieDuration > 0) {
    ms = movieDuration * 1000 ~/ movieScale;
  }
  return Mp4Info(
    mp4: true,
    codec: codec,
    profile: profile,
    width: width,
    height: height,
    rotation: rotation,
    fps: (fps * 100).round() / 100,
    ms: ms,
    audio: audio,
    fragmented: fragmented,
  );
}

// ---- A video ----------------------------------------------------------------

/// A video as a slide or the Standby screen plays it. Its first frame is
/// the picture beside it (the item's `picture`, or the Standby picture),
/// which carries Fit or Fill.
class SlideVideo {
  /// Its id ([slideVideoId]): which file it is.
  final String id;

  /// How long it plays, in milliseconds.
  final int ms;

  /// Its size on the screens, and frames a second (0 when not said).
  final int width, height;
  final double fps;

  /// Whether it plays again from the start when it ends (the Standby video
  /// always does); otherwise it stops on its last frame.
  final bool loop;

  /// Whether its sound plays, through this computer's sound output. Off
  /// by default, so a video never surprises the sound desk.
  final bool sound;

  /// Taken although the check said it may stutter on an older computer.
  final bool heavy;

  /// Whether the file has a sound track at all.
  final bool audio;

  const SlideVideo({
    required this.id,
    required this.ms,
    required this.width,
    required this.height,
    this.fps = 0,
    this.loop = false,
    this.sound = false,
    this.heavy = false,
    this.audio = true,
  });

  /// The time it plays, as the Library row says it: "0:24".
  String get length => slideVideoTime(ms);

  /// What the Library row says of the check.
  String get checked {
    if (!heavy) return 'checked: plays smoothly';
    final why = [
      if (math.max(width, height) > slideVideoSmoothLong ||
          math.min(width, height) > slideVideoSmoothShort)
        slideVideoSize(width, height),
      if (fps > slideVideoSmoothFps) '${fps.round()} frames a second',
    ];
    return [if (why.isNotEmpty) why.join(', '), 'may stutter here'].join(' · ');
  }

  SlideVideo copyWith({bool? loop, bool? sound}) => SlideVideo(
    id: id,
    ms: ms,
    width: width,
    height: height,
    fps: fps,
    loop: loop ?? this.loop,
    sound: sound ?? this.sound,
    heavy: heavy,
    audio: audio,
  );

  void validate() {
    require(slideVideoIdValid(id), 'Choose the video again.');
    require(ms > 0 && ms < 24 * 3600 * 1000, 'Choose the video again.');
    require(
      width > 0 && height > 0 && width <= 8192 && height <= 8192,
      'Choose the video again.',
    );
    require(fps >= 0 && fps <= 1000, 'Choose the video again.');
  }

  /// Saved with the item or the look. Each choice is left out at its
  /// default.
  Json toJson() => {
    'id': id,
    'ms': ms,
    'w': width,
    'h': height,
    if (fps > 0) 'fps': fps,
    if (loop) 'loop': true,
    if (sound) 'sound': true,
    if (heavy) 'heavy': true,
    if (!audio) 'audio': false,
  };

  /// Reads a saved video, or null where it is not one: the item then
  /// shows its first frame as a picture.
  static SlideVideo? tryRead(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], ms = raw['ms'], w = raw['w'], h = raw['h'];
    if (!slideVideoIdValid(id) || ms is! int || w is! int || h is! int) {
      return null;
    }
    final fps = raw['fps'];
    final v = SlideVideo(
      id: id as String,
      ms: ms,
      width: w,
      height: h,
      fps: fps is num ? fps.toDouble() : 0,
      loop: raw['loop'] == true,
      sound: raw['sound'] == true,
      heavy: raw['heavy'] == true,
      audio: raw['audio'] != false,
    );
    try {
      v.validate();
    } catch (_) {
      return null;
    }
    return v;
  }

  @override
  bool operator ==(Object other) =>
      other is SlideVideo &&
      other.id == id &&
      other.ms == ms &&
      other.width == width &&
      other.height == height &&
      other.fps == fps &&
      other.loop == loop &&
      other.sound == sound &&
      other.heavy == heavy &&
      other.audio == audio;
  @override
  int get hashCode =>
      Object.hash(id, ms, width, height, fps, loop, sound, heavy, audio);
}

// ---- Where it is in its playing -------------------------------------------

/// Where the video on the screens is in its playing, kept by the host, so
/// the operator's Play, Pause and Restart and the time left are the same
/// on every screen that plays it, and a screen that starts late (the
/// second screen opened during the video) starts at the right place. Only
/// the changes travel; nothing is counted per frame.
class VideoRun {
  /// Whether it is playing (it may have ended, when it plays once).
  final bool playing;

  /// Where it was when it last started or stopped, in milliseconds.
  final int at;

  /// The host's wall time when it last started.
  final int since;

  /// Counts the restarts, so a screen starts again from the beginning.
  final int restarts;

  const VideoRun({
    this.playing = true,
    this.at = 0,
    this.since = 0,
    this.restarts = 0,
  });

  /// A video just put up: playing from the start.
  factory VideoRun.start(int now, [int restarts = 0]) =>
      VideoRun(at: 0, since: now, restarts: restarts);

  int _raw(int now) => playing ? at + math.max(0, now - since) : at;

  /// Where it is at [now], for a video [ms] long: at its end once it has
  /// played once, round again when it loops.
  int position(int now, int ms, {required bool loop}) {
    final p = _raw(now);
    if (ms <= 0) return p;
    return loop ? p % ms : math.min(p, ms);
  }

  /// Whether a video played once has reached its end (it shows its last
  /// frame).
  bool ended(int now, int ms, {required bool loop}) =>
      !loop && ms > 0 && _raw(now) >= ms;

  /// Play: from where it stopped, or from the start once it has ended.
  VideoRun play(int now, int ms, {required bool loop}) {
    if (ended(now, ms, loop: loop)) return restart(now);
    if (playing) return this;
    return VideoRun(at: at, since: now, restarts: restarts);
  }

  VideoRun pause(int now, int ms, {required bool loop}) => playing
      ? VideoRun(
          playing: false,
          at: position(now, ms, loop: loop),
          since: now,
          restarts: restarts,
        )
      : this;

  VideoRun restart(int now) => VideoRun.start(now, restarts + 1);

  /// Moved to [to] milliseconds into a video [ms] long (the position
  /// slider let go, or an arrow key): playing on from there if it was
  /// playing, still there if it was paused or had ended. A place past the
  /// end is the end (its last frame, when it plays once; a loop goes round
  /// to its start).
  VideoRun seek(int now, int ms, int to, {required bool loop}) {
    final going = playing && !ended(now, ms, loop: loop);
    var place = math.max(0, to);
    if (ms > 0) place = loop ? place % ms : math.min(place, ms);
    return VideoRun(
      playing: going,
      at: place,
      since: now,
      restarts: restarts,
    );
  }

  /// The same place, counted from [now]: when Loop is turned on or off,
  /// so the time already played is not counted again.
  VideoRun rebase(int now, int ms, {required bool loop}) => VideoRun(
    playing: playing && !ended(now, ms, loop: loop),
    at: position(now, ms, loop: loop),
    since: now,
    restarts: restarts,
  );

  /// The playing part of the `vid` field a screen that plays is sent: it
  /// changes only when the operator plays, pauses or restarts, so the
  /// screen is not sent something new each second. The screen works out
  /// where it is from it ([position], with its own clock: the host is the
  /// same computer).
  Json toJson() => {'play': playing, 'at': at, 't': since, 'n': restarts};

  @override
  bool operator ==(Object other) =>
      other is VideoRun &&
      other.playing == playing &&
      other.at == at &&
      other.since == since &&
      other.restarts == restarts;
  @override
  int get hashCode => Object.hash(playing, at, since, restarts);
}

/// The `vid` field as a playing screen reads it: the video, where its file
/// is, and where it is in its playing; null where it is not one, and the
/// screen draws the first frame.
typedef StageVid = ({
  String id,
  String path,
  int ms,
  bool loop,
  bool sound,
  bool play,
  int at,
  int t,
  int n,
});

StageVid? stageVid(Object? raw) {
  if (raw is! Map) return null;
  final id = raw['id'], path = raw['path'], ms = raw['ms'];
  if (!slideVideoIdValid(id) || path is! String || path.isEmpty) return null;
  if (ms is! int || ms <= 0) return null;
  int n(String key) => raw[key] is int ? raw[key] as int : 0;
  return (
    id: id as String,
    path: path,
    ms: ms,
    loop: raw['loop'] == true,
    sound: raw['sound'] == true,
    play: raw['play'] != false,
    at: n('at'),
    t: n('t'),
    n: n('n'),
  );
}
