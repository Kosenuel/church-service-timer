import 'dart:async';
import 'dart:io';

import 'package:church_service_timer/lyrics/video_stage.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

/// The platform's own player: ExoPlayer on Android, and on Windows Media
/// Foundation (`video_player_win`), which decodes H.264 in the graphics
/// chip and hands each frame to the engine as a texture. Nothing about a
/// frame passes through Dart. The only plugin calls for playing videos are
/// here.
class PlatformStageVideoPlayer implements StageVideoPlayer {
  final String path;

  /// The screens' shape of the video, upright (width over height).
  final double aspect;
  PlatformStageVideoPlayer(this.path, {required this.aspect});

  late final VideoPlayerController _c = VideoPlayerController.file(
    File(path),
    // The stage window plays on whatever the operator does with the main
    // window; it never pauses by itself and never stops other sound.
    videoPlayerOptions: VideoPlayerOptions(
      mixWithOthers: true,
      allowBackgroundPlayback: true,
    ),
  );

  @override
  final ValueNotifier<bool> showing = ValueNotifier(false);

  /// The player's size and turn, which change once, when it opens: the
  /// view is built again for them only, not for each position the
  /// controller reports while it plays.
  final ValueNotifier<(Size, int)> _shape = ValueNotifier((Size.zero, 0));

  void _seen() {
    final v = _c.value;
    _shape.value = (v.size, v.rotationCorrection);
    // A frame is drawn once it has played or been put somewhere.
    if (v.isInitialized &&
        (v.isPlaying || v.position > Duration.zero || v.isCompleted)) {
      showing.value = true;
    }
  }

  @override
  Future<bool> open() async {
    try {
      await _c.initialize();
    } catch (_) {
      return false;
    }
    if (!_c.value.isInitialized || _c.value.hasError) return false;
    _c.addListener(_seen);
    _seen();
    return true;
  }

  @override
  Future<void> play() => _c.play();
  @override
  Future<void> pause() => _c.pause();
  @override
  Future<void> seek(int ms) async {
    await _c.seekTo(Duration(milliseconds: ms));
    _seen();
  }

  @override
  Future<void> setLooping(bool loop) => _c.setLooping(loop);
  @override
  Future<void> setVolume(double volume) => _c.setVolume(volume);
  @override
  Future<int> position() async =>
      (await _c.position ?? Duration.zero).inMilliseconds;

  @override
  Widget view() => ValueListenableBuilder<(Size, int)>(
    valueListenable: _shape,
    builder: (context, shape, _) => _Turned(
      size: shape.$1,
      turn: shape.$2,
      aspect: aspect,
      child: VideoPlayer(_c),
    ),
  );

  bool _disposed = false;

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _c.removeListener(_seen);
    await _c.dispose();
    showing.dispose();
    _shape.dispose();
  }
}

/// The player's picture the screens' way up. Android's player turns a
/// video filmed on its side itself ([turn]); a player that reports the
/// sides swapped and no turn (Media Foundation on Windows may) is turned a
/// quarter here. Built again only when that changes.
class _Turned extends StatelessWidget {
  final Size size;
  final int turn;
  final double aspect;
  final Widget child;
  const _Turned({
    required this.size,
    required this.turn,
    required this.aspect,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (turn != 0 || size.isEmpty || aspect == 1) return child;
    final reported = size.width / size.height;
    final swapped = (reported > 1) != (aspect > 1);
    if (!swapped) return child;
    return RotatedBox(quarterTurns: 1, child: child);
  }
}

/// Opens [PlatformStageVideoPlayer]s: set as [StageVideo.opener] at start
/// on Windows and Android.
StageVideoPlayer openPlatformVideo(String path, {required double aspect}) =>
    PlatformStageVideoPlayer(path, aspect: aspect);
