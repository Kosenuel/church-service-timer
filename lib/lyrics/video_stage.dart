import 'dart:async';
import 'dart:math' as math;

import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/picture_stage.dart';
import 'package:church_service_timer/lyrics/slide_pictures.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// What plays a video on a screen: the platform's own player
/// (`video_player`: ExoPlayer on Android, Media Foundation on Windows),
/// behind this port so the screens can be tested, and drawn in goldens,
/// without one. The picture itself is the player's texture, which the
/// engine draws: nothing about a frame passes through Dart.
abstract class StageVideoPlayer {
  /// Opens the file; false when this device cannot play it.
  Future<bool> open();
  Future<void> play();
  Future<void> pause();
  Future<void> seek(int ms);
  Future<void> setLooping(bool loop);
  Future<void> setVolume(double volume);

  /// Where it is, in milliseconds.
  Future<int> position();

  /// Whether a frame has been drawn yet: until then the first frame, kept
  /// as a picture, shows in its place, so there is no flash of black.
  ValueListenable<bool> get showing;

  /// The video, filling the box it is given.
  Widget view();
  Future<void> dispose();
}

/// Opens a player for the video at [path], whose screens' shape is
/// [aspect] (width over height, turned upright).
typedef StageVideoOpener =
    StageVideoPlayer Function(String path, {required double aspect});

/// The player of this copy of the app, and the one video it plays.
class StageVideo {
  StageVideo._();

  /// Set at start where the device has a player (Windows and Android);
  /// null in tests, where a screen shows the video's first frame.
  static StageVideoOpener? opener;

  /// The clock a playing screen works out its place by: the computer's
  /// own, to the millisecond, which the host counts by too (it is the same
  /// computer). Tests set it.
  static int Function() clock = _wall;
  static int _wall() => DateTime.now().millisecondsSinceEpoch;

  /// The screen playing a video now. One video at a time: a second one
  /// (a video Standby waiting while a video slide fades out) shows its
  /// first frame, still, until the first lets go.
  static final ValueNotifier<Object?> holder = ValueNotifier(null);

  static bool take(Object who) {
    if (holder.value != null && holder.value != who) return false;
    holder.value = who;
    return true;
  }

  static void release(Object who) {
    if (holder.value == who) holder.value = null;
  }
}

/// Whether the screens under it play videos. Only the screen the
/// congregation sees does: this computer's second screen (another copy of
/// the app), or host full screen when there is no second screen. Every
/// preview, card and simulator shows the first frame, so the computer
/// decodes the video once.
class StageVideoPlayback extends InheritedWidget {
  final bool enabled;
  const StageVideoPlayback({
    super.key,
    required this.enabled,
    required super.child,
  });

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<StageVideoPlayback>()
          ?.enabled ??
      false;

  @override
  bool updateShouldNotify(StageVideoPlayback old) => old.enabled != enabled;
}

/// Where a playing screen should be, at [now] (its own clock: the host is
/// this same computer), for the `vid` field [v]: playing on from where the
/// host last started it, or stopped where it was; round again when it
/// loops, on its last frame when it played once.
({int at, bool ended}) stageVidPlace(StageVid v, int now) {
  final int raw = v.play ? v.at + math.max(0, now - v.t) : v.at;
  if (v.loop) return (at: raw % v.ms, ended: false);
  return (at: math.min<int>(raw, v.ms), ended: raw >= v.ms);
}

/// A video as the screen the congregation sees plays it: the first frame
/// (with its soft copy on the sides, as a picture is drawn) until the
/// player has a frame, then the video in the same place, with Fit or Fill.
/// Play, pause and restart follow the host's `vid` field; the player plays
/// on by itself between them, so nothing is done per frame or per second.
class StageVideoView extends StatefulWidget {
  /// The first frame (`pic`) and the video (`vid`).
  final Json pic;
  final StageVid vid;
  const StageVideoView({super.key, required this.pic, required this.vid});

  @override
  State<StageVideoView> createState() => _StageVideoViewState();
}

class _StageVideoViewState extends State<StageVideoView> {
  /// How far into the video a screen must be when it opens to start there
  /// rather than at the beginning.
  static const _late = 1500;

  StageVideoPlayer? _player;
  bool _failed = false, _waiting = false;

  /// A moment before the end of [v], which is its last frame: a player
  /// put at the very end may show black.
  static int _lastFrame(StageVid v) => math.max(0, v.ms - 200);

  int get _now => StageVideo.clock();

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    if (StageVideo.opener == null || _failed) return;
    if (!StageVideo.take(this)) {
      // Another screen of this copy of the app is playing: wait for it.
      if (!_waiting) {
        _waiting = true;
        StageVideo.holder.addListener(_free);
      }
      return;
    }
    if (_waiting) {
      _waiting = false;
      StageVideo.holder.removeListener(_free);
    }
    unawaited(_open());
  }

  void _free() {
    if (StageVideo.holder.value == null && mounted) _start();
  }

  Future<void> _open() async {
    final p = SlidePicture.tryRead(widget.pic);
    final player = StageVideo.opener!(
      widget.vid.path,
      aspect: p?.aspect ?? 16 / 9,
    );
    _player = player;
    var ok = false;
    try {
      ok = await player.open();
    } catch (_) {}
    // Taken down while it opened: [dispose] has let it go.
    if (!mounted || _player != player) return;
    if (!ok) {
      // The first frame stays, as on a screen that cannot play.
      setState(() => _failed = true);
      _player = null;
      StageVideo.release(this);
      await player.dispose();
      return;
    }
    final v = widget.vid;
    await player.setLooping(v.loop);
    await player.setVolume(v.sound ? 1 : 0);
    final place = stageVidPlace(v, _now);
    // Opened during the video (the second screen opened late): where the
    // host is. At its end, a moment before it, which is its last frame. A
    // video just put up starts at its start, though opening it took a
    // moment: the first second is not skipped. One the operator has paused
    // or moved (`at` past the start) is put exactly where it is.
    if (place.ended) {
      await player.seek(_lastFrame(v));
    } else if (place.at > _late || (v.at > 0 && place.at > 0)) {
      await player.seek(place.at);
    }
    if (v.play && !place.ended) await player.play();
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(StageVideoView old) {
    super.didUpdateWidget(old);
    final player = _player, a = old.vid, b = widget.vid;
    if (player == null) return;
    if (a.loop != b.loop) unawaited(player.setLooping(b.loop));
    if (a.sound != b.sound) unawaited(player.setVolume(b.sound ? 1 : 0));
    if (a.n != b.n) {
      // Restart: from the beginning, playing.
      unawaited(() async {
        await player.seek(0);
        await player.play();
      }());
      return;
    }
    if (a.play == b.play && a.at == b.at && a.t == b.t) return;
    final place = stageVidPlace(b, _now);
    unawaited(() async {
      if (place.ended) {
        // Moved to its end, or paused there: its last frame, still.
        await player.pause();
        await player.seek(_lastFrame(b));
      } else if (!b.play) {
        // Paused, or moved while paused: still, where the operator's time
        // says.
        await player.pause();
        await player.seek(place.at);
      } else {
        // Playing on, or moved while playing: from where the host says.
        final at = await player.position();
        if ((at - place.at).abs() > 400) await player.seek(place.at);
        await player.play();
      }
    }());
  }

  @override
  void dispose() {
    if (_waiting) StageVideo.holder.removeListener(_free);
    StageVideo.release(this);
    final player = _player;
    _player = null;
    if (player != null) unawaited(player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    final still = SlidePictureView(pic: widget.pic);
    if (player == null) return still;
    final p = SlidePicture.tryRead(widget.pic);
    if (p == null) return still;
    return ValueListenableBuilder<bool>(
      valueListenable: player.showing,
      builder: (context, showing, _) {
        return LayoutBuilder(
          builder: (context, space) {
            final size = space.biggest;
            if (size.isEmpty || !size.isFinite) return still;
            final place = slidePicturePlace(
              p.aspect,
              size.width / size.height,
              fill: p.fills,
              fx: p.fx,
              fy: p.fy,
            );
            final soft = !p.fills && p.sides == 'soft'
                ? SlidePictureImages.of(widget.pic, soft: true)
                : null;
            return ClipRect(
              key: ValueKey('stage-video-${widget.vid.id}'),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // The first frame under the video, until it has a
                  // frame of its own; the soft sides stay.
                  if (!showing)
                    still
                  else ...[
                    const ColoredBox(color: Colors.black),
                    if (soft != null)
                      Image(
                        image: soft,
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.low,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                  ],
                  Positioned(
                    left: place.left * size.width,
                    top: place.top * size.height,
                    width: place.width * size.width,
                    height: place.height * size.height,
                    child: Opacity(
                      opacity: showing ? 1 : 0,
                      child: player.view(),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
