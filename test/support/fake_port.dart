import 'dart:async';
import 'dart:typed_data';

import 'package:church_service_timer/app/platform.dart';
import 'package:church_service_timer/domain/domain.dart';

/// A fixed boot clock and a quick three-segment program for timing tests.

const start = Stamp(100000, 10000000, 'boot-1');
Stamp after(int seconds, {int wallShift = 0, String boot = 'boot-1'}) => Stamp(
  start.mono + seconds * 1000,
  start.wall + seconds * 1000 + wallShift,
  boot,
);
Timeline timeline() => Timeline('Sunday', const [
  Segment('First', 10),
  Segment('Second', 5),
  Segment('Last', 1),
], DisplaySettings());
Session loaded() => transition(
  Session(id: 'idle', anchor: start),
  'load',
  start,
  value: timeline(),
);
Session running() => transition(loaded(), 'start', start);

class FakePort extends DevicePort {
  Stamp at = start;
  String? data;
  bool fail = false;
  Completer<void>? saveGate;
  @override
  Future<Stamp> clock() async => at;
  // A fixed installed version keeps screenshots stable across releases.
  @override
  Future<String> installedVersion() async => '0.0.0 (test)';
  @override
  Future<String?> load() async => data;
  @override
  Future<void> save(String state) async {
    await saveGate?.future;
    if (fail) throw Exception('Disk full');
    data = state;
  }

  @override
  Future<Map<String, dynamic>?> pickFile() async => null;

  /// The files Import songs and files is handed: null as if none was
  /// chosen.
  List<PickedFile>? songFiles;
  @override
  Future<List<PickedFile>?> pickSongFiles() async => songFiles;

  /// What the picture picker hands back: null as if no file was chosen.
  Json? slidePicture;
  @override
  Future<Json?> pickSlidePicture() async => slidePicture;
  @override
  Future<void> exportFile(String filename, String content) async {}

  /// What the picture-or-video picker hands back: [slidePicture] when
  /// this is null.
  Json? slideMedia;
  @override
  Future<Json?> pickSlideMedia() async => slideMedia ?? slidePicture;

  /// Videos by path, read from memory as a file would be.
  final Map<String, Uint8List> videoBytes = {};

  /// The first frame the decoder hands back: null as if it could not.
  Uint8List? videoFrame;

  /// The folder the video files are said to be in.
  String? videos;

  /// What the first-frame reader was asked to turn.
  int? frameRotation;

  @override
  Future<Mp4Source?> openVideo(String path) async {
    final bytes = videoBytes[path];
    return bytes == null ? super.openVideo(path) : BytesMp4Source(bytes);
  }

  @override
  Future<Uint8List?> videoFirstFrame(
    String path, {
    int rotation = 0,
    int width = 0,
    int height = 0,
  }) async {
    frameRotation = rotation;
    return videoFrame;
  }

  @override
  Future<String?> videoFolder() async => videos;
}
