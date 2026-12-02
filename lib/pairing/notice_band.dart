import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/pairing/stage_surface.dart';
import 'package:church_service_timer/shared/app_theme.dart';

/// The screen a notice's passes are timed on: 16:9 at 1920 x 1080. A pass
/// is the same number of screen widths on every screen, so the host times
/// it once, here, whatever screen this computer has.
const noticeReferenceSize = Size(1920, 1080);

const _noticeGold = Color(0xfff3c56b),
    _noticeInk = Color(0xff1b2408),
    _noticeGlass = Color(0xe60a0d0a),
    _noticeText = Color(0xffffffff);

TextStyle _noticeStyle(double size) => TextStyle(
  fontFamily: stageFontFamily,
  fontSize: size,
  fontWeight: FontWeight.w500,
  color: _noticeText,
  height: 1.0,
);

/// The width of [text] on one line at [fontSize], as the band draws it.
double measureNoticeText(String text, double fontSize) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: _noticeStyle(fontSize)),
    textDirection: TextDirection.ltr,
    textScaler: TextScaler.noScaling,
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// How long one pass of [text] takes on the reference screen.
double noticeReferencePassSeconds(String text, String speed) {
  final band = noticeBandHeight(
    noticeReferenceSize.width,
    noticeReferenceSize.height,
  );
  return noticePassSeconds(
    textWidth: measureNoticeText(text, noticeFontSize(band)),
    screenWidth: noticeReferenceSize.width,
    bandHeight: band,
    speed: speed,
  );
}

/// The length of the last pass a band was timed for, so a test can see that
/// a pass is the same share of the screen on every shape of screen.
@visibleForTesting
Duration? debugNoticeLastPass;

/// The notice's band for a screen of one size, and the room it takes: the
/// picture above makes way for [height] at the bottom, and a cue band
/// keeps the very bottom with the notice just above it.
class NoticeSlot {
  final double height;
  final Widget band;
  const NoticeSlot(this.height, this.band);
}

/// The band across the bottom of a stage screen: a gold edge along the
/// top, a small NOTICE tab at the left, and the text running from right to
/// left at the same number of screen widths a second on every screen. It
/// lies over whatever the screen shows; the picture is laid out to leave
/// its room (see [NoticeSlot]).
///
/// Cheap on an old PC: the text is laid out once and only moved, inside
/// its own repaint boundary, so a frame of the scroll draws the band's
/// words and nothing under it. With reduced motion it does not move: it
/// shows a few words at a time, still, then the next few.
class NoticeBand extends StatefulWidget {
  final StageNotice notice;
  const NoticeBand({super.key, required this.notice});

  @override
  State<NoticeBand> createState() => _NoticeBandState();
}

class _NoticeBandState extends State<NoticeBand>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scroll = AnimationController(vsync: this);
  TextPainter? _painter;
  String _laidOut = '';
  String _running = '';
  int _periodMs = 0;
  Timer? _steps;
  int _step = 0;
  List<String> _chunks = const [];

  @override
  void dispose() {
    _steps?.cancel();
    _scroll.dispose();
    _painter?.dispose();
    super.dispose();
  }

  /// Lays the text out when it or the size changes (never while it runs)
  /// and starts, or retimes, the movement.
  void _prepare(double width, double height, bool calm) {
    final n = widget.notice;
    final font = noticeFontSize(height);
    final key = '${n.text}|${font.toStringAsFixed(2)}';
    if (key != _laidOut) {
      _laidOut = key;
      _painter?.dispose();
      _painter = TextPainter(
        text: TextSpan(text: n.text, style: _noticeStyle(font)),
        textDirection: TextDirection.ltr,
        textScaler: TextScaler.noScaling,
        maxLines: 1,
      )..layout();
    }
    final seconds = noticePassSeconds(
      textWidth: _painter!.width,
      screenWidth: width,
      bandHeight: height,
      speed: n.speed,
    );
    final period = (seconds * 1000).round().clamp(1, 1 << 30);
    final run = '${n.id}|${n.speed}|$calm';
    final restart = run != _running;
    if (!restart && (calm || period == _periodMs)) return;
    _running = run;
    _periodMs = period;
    debugNoticeLastPass = Duration(milliseconds: period);
    // After the frame: starting a ticker is not for the middle of a build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (calm) {
        _scroll.stop();
        if (restart) _startSteps(n);
      } else {
        _steps?.cancel();
        if (restart) _scroll.value = 0;
        _scroll.repeat(period: Duration(milliseconds: _periodMs));
      }
    });
  }

  void _startSteps(StageNotice n) {
    _steps?.cancel();
    _chunks = noticeChunks(n.text);
    setState(() => _step = 0);
    if (_chunks.length < 2) return;
    final every = Duration(
      milliseconds: (noticeChunkSeconds[n.speed]! * 1000).round(),
    );
    _steps = Timer.periodic(every, (_) {
      if (mounted) setState(() => _step = (_step + 1) % _chunks.length);
    });
  }

  @override
  Widget build(BuildContext context) {
    final calm = reduceAppMotion(context);
    return LayoutBuilder(
      builder: (context, space) {
        final height = space.maxHeight, width = space.maxWidth;
        if (!height.isFinite || !width.isFinite || height <= 0) {
          return const SizedBox.shrink();
        }
        _prepare(width, height, calm);
        final tab = noticeTabWidth(height);
        final font = noticeFontSize(height);
        final edge = math.max(1.5, height * .04);
        final painter = _painter!;
        final track = math.max(1.0, width - tab);
        return Semantics(
          liveRegion: true,
          label: 'Notice: ${widget.notice.text}',
          child: ExcludeSemantics(
            // Its own layer: what runs under the band is not drawn again.
            child: RepaintBoundary(
              key: const ValueKey('notice-band'),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: _noticeGlass,
                  border: Border(
                    top: BorderSide(color: _noticeGold, width: edge),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: tab,
                      alignment: Alignment.center,
                      color: _noticeGold,
                      padding: EdgeInsets.symmetric(horizontal: height * .1),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'NOTICE',
                          style: TextStyle(
                            fontFamily: stageFontFamily,
                            fontSize: height * .32,
                            fontWeight: FontWeight.w700,
                            letterSpacing: height * .32 * .12,
                            color: _noticeInk,
                          ),
                          textScaler: TextScaler.noScaling,
                        ),
                      ),
                    ),
                    Expanded(
                      child: ClipRect(
                        child: calm
                            ? Center(
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: height * .3,
                                  ),
                                  child: Text(
                                    _chunks.isEmpty
                                        ? widget.notice.text
                                        : _chunks[_step % _chunks.length],
                                    key: const ValueKey('notice-still'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    textScaler: TextScaler.noScaling,
                                    style: _noticeStyle(font),
                                  ),
                                ),
                              )
                            // The moving text has a layer of its own: only
                            // it is drawn again as it moves.
                            : RepaintBoundary(
                                child: CustomPaint(
                                  key: const ValueKey('notice-moving'),
                                  painter: _Marquee(
                                    painter,
                                    _scroll,
                                    track,
                                    (height - edge - painter.height) / 2 + edge,
                                  ),
                                  size: Size.infinite,
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Draws the text, laid out once, moved along by the animation.
class _Marquee extends CustomPainter {
  final TextPainter text;
  final Animation<double> progress;
  final double track, top;
  _Marquee(this.text, this.progress, this.track, this.top)
    : super(repaint: progress);

  @override
  void paint(Canvas canvas, Size size) {
    final x = track - progress.value * (track + text.width);
    text.paint(canvas, Offset(x, top));
  }

  @override
  bool shouldRepaint(_Marquee old) =>
      old.text != text || old.track != track || old.top != top;
}
