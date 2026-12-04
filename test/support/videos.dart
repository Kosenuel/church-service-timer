import 'dart:typed_data';

import 'package:church_service_timer/lyrics/slide_videos.dart';
import 'package:church_service_timer/lyrics/video_stage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'fake_port.dart';
import 'pictures.dart';

// Videos for tests: tiny MP4 files made here, box by box, with only the
// table of contents the app's check reads (and a few bytes of "video"),
// and a player that plays nothing but says what it was asked.

Uint8List _box(String type, List<int> body) {
  final b = BytesBuilder()
    ..add(_u32(8 + body.length))
    ..add(type.codeUnits)
    ..add(body);
  return b.toBytes();
}

Uint8List _full(String type, int version, List<int> body) =>
    _box(type, [version, 0, 0, 0, ...body]);

List<int> _u32(int v) => [v >> 24 & 255, v >> 16 & 255, v >> 8 & 255, v & 255];
List<int> _u16(int v) => [v >> 8 & 255, v & 255];
List<int> _i32(int v) => _u32(v & 0xffffffff);

/// The 3 × 3 matrix of a track header that turns it by [rotation].
List<int> _matrix(int rotation) {
  const one = 0x10000, w = 0x40000000;
  final (a, b, c, d) = switch (rotation) {
    90 => (0, one, -one, 0),
    180 => (-one, 0, 0, -one),
    270 => (0, -one, one, 0),
    _ => (one, 0, 0, one),
  };
  return [
    ..._i32(a), ..._i32(b), ..._u32(0), //
    ..._i32(c), ..._i32(d), ..._u32(0),
    ..._u32(0), ..._u32(0), ..._u32(w),
  ];
}

Uint8List _track({
  required String handler,
  required String codec,
  required int width,
  required int height,
  required int rotation,
  required int scale,
  required int frames,
  required int delta,
  required int profile,
}) {
  final duration = frames * delta;
  final vide = handler == 'vide';
  final tkhd = _full('tkhd', 0, [
    ..._u32(0),
    ..._u32(0),
    ..._u32(1),
    ..._u32(0),
    ..._u32(duration),
    ...List.filled(8, 0),
    ..._u16(0),
    ..._u16(0),
    ..._u16(vide ? 0 : 0x0100),
    ..._u16(0),
    ..._matrix(rotation),
    ..._u32(vide ? width << 16 : 0),
    ..._u32(vide ? height << 16 : 0),
  ]);
  final mdhd = _full('mdhd', 0, [
    ..._u32(0),
    ..._u32(0),
    ..._u32(scale),
    ..._u32(duration),
    ..._u16(0x55c4),
    ..._u16(0),
  ]);
  final hdlr = _full('hdlr', 0, [
    ..._u32(0),
    ...handler.codeUnits,
    ...List.filled(12, 0),
    0,
  ]);
  final entry = vide
      ? _box(codec, [
          ...List.filled(6, 0), ..._u16(1), // data reference
          ...List.filled(16, 0),
          ..._u16(width), ..._u16(height),
          ..._u32(0x00480000), ..._u32(0x00480000), ..._u32(0),
          ..._u16(1), ...List.filled(32, 0), ..._u16(0x18), ..._u16(0xffff),
          if (codec == 'avc1' || codec == 'avc3')
            ..._box('avcC', [1, profile, 0, 40, 0xff, 0xe0]),
        ])
      : _box('mp4a', [...List.filled(6, 0), ..._u16(1), ...List.filled(20, 0)]);
  final stsd = _full('stsd', 0, [..._u32(1), ...entry]);
  final stts = _full('stts', 0, [..._u32(1), ..._u32(frames), ..._u32(delta)]);
  final stbl = _box('stbl', [...stsd, ...stts]);
  final minf = _box('minf', [...stbl]);
  final mdia = _box('mdia', [...mdhd, ...hdlr, ...minf]);
  return _box('trak', [...tkhd, ...mdia]);
}

/// A tiny MP4: H.264 at [width] × [height] (as filmed; [rotation] turns
/// it on the screen), [fps] frames a second for [seconds], with a sound
/// track when [audio]. The table of contents goes at the end when
/// [moovLast], as phones often write it.
Uint8List testMp4({
  String codec = 'avc1',
  int width = 1920,
  int height = 1080,
  double fps = 30,
  double seconds = 24,
  int rotation = 0,
  int profile = 100,
  bool audio = true,
  bool moovLast = false,
  int padding = 2048,
  bool ftyp = true,
  bool largeMdat = false,
  bool video = true,
}) {
  // 30000 ticks a second, as cameras count 29.97.
  const scale = 30000;
  final delta = (scale / fps).round();
  final frames = (seconds * fps).round();
  final mvhd = _full('mvhd', 0, [
    ..._u32(0),
    ..._u32(0),
    ..._u32(1000),
    ..._u32((seconds * 1000).round()),
    ..._u32(0x00010000),
    ..._u16(0x0100),
    ...List.filled(10, 0),
    ..._matrix(0),
    ...List.filled(24, 0),
    ..._u32(3),
  ]);
  final moov = _box('moov', [
    ...mvhd,
    if (video)
      ..._track(
        handler: 'vide',
        codec: codec,
        width: width,
        height: height,
        rotation: rotation,
        scale: scale,
        frames: frames,
        delta: delta,
        profile: profile,
      ),
    if (audio)
      ..._track(
        handler: 'soun',
        codec: 'mp4a',
        width: 0,
        height: 0,
        rotation: 0,
        scale: 48000,
        frames: (seconds * 48000 / 1024).round(),
        delta: 1024,
        profile: 0,
      ),
  ]);
  final head = ftyp
      ? _box('ftyp', [
          ...'isom'.codeUnits,
          ..._u32(512),
          ...'isomavc1'.codeUnits,
        ])
      : Uint8List(0);
  // The "video": bytes that differ with the settings, so each file is its
  // own id. A 64-bit size is used when asked, as large files do.
  final body = List<int>.generate(
    padding,
    (i) => (i * 31 + width + height + frames + rotation) & 255,
  );
  final mdat = largeMdat
      ? Uint8List.fromList([
          ..._u32(1),
          ...'mdat'.codeUnits,
          ..._u32(0),
          ..._u32(16 + body.length),
          ...body,
        ])
      : _box('mdat', body);
  return Uint8List.fromList(
    moovLast ? [...head, ...mdat, ...moov] : [...head, ...moov, ...mdat],
  );
}

/// Picks [bytes] as a video at [path] on [port], the decoder handing back
/// the church picture as its first frame.
void pickTestVideo(
  FakePort port,
  Uint8List bytes, {
  String path = '/videos/Sunrise.mp4',
  String name = 'Sunrise',
  Uint8List? frame,
}) {
  port.videoBytes[path] = bytes;
  port.videoFrame = frame ?? churchPicture();
  port.slideMedia = {'video': path, 'name': name, 'sourceBytes': bytes.length};
}

/// Forgets the videos kept, between tests.
void forgetTestVideos() {
  SlideVideoFiles.kept.clear();
  SlideVideoFiles.folder = null;
  StageVideo.opener = null;
  StageVideo.clock = () => DateTime.now().millisecondsSinceEpoch;
  StageVideo.holder.value = null;
}

/// A player that plays nothing, for tests: it says what it was asked, and
/// draws a plain box where the video would be.
class FakeStageVideoPlayer implements StageVideoPlayer {
  final String path;
  final bool opens;
  FakeStageVideoPlayer(this.path, {this.opens = true});

  final List<String> calls = [];
  int at = 0;
  bool playing = false, looping = false, disposed = false;
  double volume = 1;

  @override
  final ValueNotifier<bool> showing = ValueNotifier(false);

  @override
  Future<bool> open() async {
    calls.add('open');
    if (opens) showing.value = true;
    return opens;
  }

  @override
  Future<void> play() async {
    calls.add('play');
    playing = true;
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    playing = false;
  }

  @override
  Future<void> seek(int ms) async {
    calls.add('seek $ms');
    at = ms;
  }

  @override
  Future<void> setLooping(bool loop) async {
    calls.add('loop $loop');
    looping = loop;
  }

  @override
  Future<void> setVolume(double v) async {
    calls.add('volume $v');
    volume = v;
  }

  @override
  Future<int> position() async => at;

  @override
  Widget view() => const ColoredBox(
    key: ValueKey('fake-video'),
    color: Color(0xff2a6f97),
    child: SizedBox.expand(),
  );

  @override
  Future<void> dispose() async {
    calls.add('dispose');
    disposed = true;
  }
}

/// The players opened while a test runs, newest last.
final List<FakeStageVideoPlayer> openedPlayers = [];

/// Lets screens under [StageVideoPlayback] play with fake players.
void useFakePlayers({bool opens = true}) {
  openedPlayers.clear();
  StageVideo.opener = (path, {required aspect}) {
    final p = FakeStageVideoPlayer(path, opens: opens);
    openedPlayers.add(p);
    return p;
  };
}
