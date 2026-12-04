import 'dart:async';
import 'dart:math' as math;

import 'package:church_service_timer/app/lyrics_controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/percent_slider.dart';
import 'package:church_service_timer/lyrics/picture_controls.dart';
import 'package:church_service_timer/lyrics/slide_pictures.dart';
import 'package:church_service_timer/lyrics/slide_videos.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/device_words.dart';
import 'package:flutter/material.dart';

/// How a video plays, as the mockup lays it out under Fit or Fill: Loop
/// or Play once (which stops on the last frame), and Sound off or on.
/// Each change is handed to [onChanged] at once.
class VideoPlayControls extends StatelessWidget {
  final SlideVideo video;
  final ValueChanged<SlideVideo>? onChanged;

  /// Keys of its parts start with this, to keep two on a page apart.
  final String keyPrefix;
  const VideoPlayControls({
    super.key,
    required this.video,
    required this.onChanged,
    this.keyPrefix = 'video',
  });

  Widget _row(String name, Widget control) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 4,
      children: [Text(name), control],
    ),
  );

  Widget _segments(
    String key,
    bool value,
    String on,
    String off,
    SlideVideo Function(bool v) change,
  ) => SegmentedButton<bool>(
    key: ValueKey('$keyPrefix-$key'),
    showSelectedIcon: false,
    style: const ButtonStyle(visualDensity: VisualDensity.compact),
    segments: [
      ButtonSegment(value: true, label: Text(on)),
      ButtonSegment(value: false, label: Text(off)),
    ],
    selected: {value},
    onSelectionChanged: onChanged == null
        ? null
        : (v) {
            final next = change(v.single);
            if (next != video) onChanged!(next);
          },
  );

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(fontSize: 12, color: appColors(context).muted);
    return Column(
      key: ValueKey('$keyPrefix-play'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _row(
          'Repeat',
          _segments(
            'loop',
            video.loop,
            'Loop',
            'Play once',
            (v) => video.copyWith(loop: v),
          ),
        ),
        if (!video.loop)
          Text(
            'Plays once and stays on its last frame.',
            key: ValueKey('$keyPrefix-loop-note'),
            style: muted,
          ),
        _row(
          'Sound',
          _segments(
            'sound',
            video.sound,
            'On',
            'Off',
            (v) => video.copyWith(sound: v),
          ),
        ),
        Text(
          !video.audio
              ? 'This video has no sound.'
              : video.sound
              ? deviceText(
                  'Sound plays through this phone’s sound output, the one the sound desk is on.',
                )
              : 'Off by default, so a video never surprises the sound desk.',
          key: ValueKey('$keyPrefix-sound-note'),
          style: muted,
        ),
      ],
    );
  }
}

/// Play or Pause, Restart, the position slider, and where the video on the
/// screens is, as the operator's pane shows them while a video is up. The
/// time is the host's own count (the screens that play it follow it), read
/// once a second while it plays and not at all while it is paused.
class VideoTransport extends StatefulWidget {
  final LyricsController lyrics;
  final bool enabled;
  const VideoTransport({super.key, required this.lyrics, this.enabled = true});

  @override
  State<VideoTransport> createState() => _VideoTransportState();
}

class _VideoTransportState extends State<VideoTransport> {
  Timer? _tick;

  LyricsController get l => widget.lyrics;

  void _sync() {
    final want = l.videoPlaying;
    if (want && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {});
        if (!l.videoPlaying) _sync();
      });
    } else if (!want) {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _sync();
    final v = l.shownVideo;
    if (v == null) return const SizedBox.shrink();
    final colors = appColors(context);
    final at = l.videoAt, ended = l.videoEnded, playing = l.videoPlaying;
    final left = v.ms - at;
    final on = widget.enabled;
    return Column(
      key: const ValueKey('lyrics-video'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.tonalIcon(
              key: const ValueKey('lyrics-video-play'),
              onPressed: on ? () => setState(l.toggleVideo) : null,
              icon: Icon(playing ? Icons.pause : Icons.play_arrow, size: 20),
              label: Text(playing ? 'Pause' : 'Play'),
            ),
            OutlinedButton.icon(
              key: const ValueKey('lyrics-video-restart'),
              onPressed: on ? () => setState(l.restartVideo) : null,
              icon: const Icon(Icons.replay, size: 18),
              label: const Text('Restart'),
            ),
          ],
        ),
        // Where it is: drag to a place and the screens go there when it is
        // let go (nothing is sent while it moves); the arrow keys step 5
        // seconds. Read once a second while it plays, as the time is.
        HeldSlider(
          sliderKey: const ValueKey('lyrics-video-seek'),
          value: at.clamp(0, v.ms).toDouble(),
          min: 0,
          max: math.max(1, v.ms).toDouble(),
          // Tenths of a second.
          tidy: (x) => (x / 100).roundToDouble() * 100,
          label: (x) => '${slideVideoTime(x.round())} of ${v.length}',
          keyStep: 5000,
          onSave: on
              ? (x) async {
                  l.seekVideo(x.round());
                  if (mounted) setState(() {});
                  return true;
                }
              : null,
          builder: (context, slider, shown) {
            final place = shown.round();
            final moving = place != at.clamp(0, v.ms);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    // A slim track, as the mockup's: it is a place, not a
                    // setting.
                    trackHeight: 4,
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 16,
                    ),
                    // The track's ends line up with the buttons above and
                    // the time under it; the knob may stand past them.
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Semantics(label: 'Video position', child: slider),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${slideVideoTime(place)} of ${v.length}',
                        key: const ValueKey('lyrics-video-at'),
                        style: TextStyle(fontSize: 12, color: colors.muted),
                      ),
                    ),
                    Text(
                      moving
                          ? 'Jumps there when let go'
                          : ended
                          ? 'Ended · on its last frame'
                          : v.loop
                          ? '${slideVideoTime(left)} left · loops'
                          : '${slideVideoTime(left)} left',
                      key: const ValueKey('lyrics-video-left'),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
        if (!SlideVideoFiles.has(v.id)) ...[
          const SizedBox(height: 6),
          Text(
            deviceText(
              'The video file is not on this phone (a backup or a Library file carries only its first frame), so the screens show that, still. Open the video in the Library and choose its file again.',
            ),
            key: const ValueKey('lyrics-video-missing'),
            style: TextStyle(fontSize: 12, color: colors.warning),
          ),
        ],
      ],
    );
  }
}

/// A heavy video, said as the mockup says it: what it is, what this
/// computer plays smoothly, and Use it anyway or Remove it.
class HeavyVideoNote extends StatelessWidget {
  final AddedVideo added;
  final String name;
  final VoidCallback? onUse, onRemove;
  const HeavyVideoNote({
    super.key,
    required this.added,
    required this.name,
    this.onUse,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final i = added.info;
    final fps = i.fps > 0 ? ' at ${i.fps.round()} frames a second' : '';
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const ValueKey('video-heavy'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.warning.withValues(alpha: .08),
          border: Border.all(color: colors.warning),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              deviceText(
                '${name.isEmpty ? 'This video' : name} may stutter on this phone',
              ),
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: colors.warning,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              deviceText(
                'It is ${i.width} × ${i.height}$fps. This phone plays up to 1920 × 1080 at 30 frames a second smoothly. A smaller copy, saved from a phone or a video app, will look the same on the screens.',
              ),
              style: TextStyle(fontSize: 12, color: colors.muted),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.tonal(
                  key: const ValueKey('video-heavy-use'),
                  onPressed: onUse,
                  child: const Text('Use it anyway'),
                ),
                OutlinedButton(
                  key: const ValueKey('video-heavy-remove'),
                  onPressed: onRemove,
                  child: const Text('Remove it'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A picture or a video just picked and kept.
typedef AddedMedia = ({AddedPicture? picture, AddedVideo? video});

/// Picks a picture or a video and keeps it, saying what went wrong in a
/// message at the foot of the page. A video is checked and copied while a
/// small window says so (a large file takes a few seconds). Null when
/// nothing was picked or it failed.
Future<AddedMedia?> pickAndKeepMedia(
  BuildContext context,
  LyricsController lyrics,
  Future<Json?> Function() pick,
) async {
  final Json? picked;
  try {
    picked = await pick();
  } catch (e) {
    if (context.mounted) _sayProblem(context, e);
    return null;
  }
  if (picked == null || !context.mounted) return null;
  if (picked['video'] == null) {
    final added = await pickAndKeepPicture(
      context,
      lyrics.pictures,
      () async => picked,
    );
    return added == null ? null : (picture: added, video: null);
  }
  final navigator = Navigator.of(context, rootNavigator: true);
  var shown = true;
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const AlertDialog(
        key: ValueKey('video-adding'),
        content: Row(
          children: [
            SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            SizedBox(width: 16),
            Expanded(
              child: Text(
                'Checking the video and keeping a copy of it on this device…',
              ),
            ),
          ],
        ),
      ),
    ).whenComplete(() => shown = false),
  );
  try {
    final added = await lyrics.videos.addPicked(picked);
    return (picture: null, video: added);
  } catch (e) {
    if (context.mounted) _sayProblem(context, e);
    return null;
  } finally {
    if (shown) navigator.pop();
  }
}

void _sayProblem(BuildContext context, Object e) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 8),
      content: Text(
        e is RuleError ? e.message : 'The file could not be used: $e',
      ),
    ),
  );
}
