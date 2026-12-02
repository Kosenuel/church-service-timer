import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/main.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/lyrics/lyric_stage.dart';
import 'package:church_service_timer/lyrics/standby_stage.dart';
import 'package:church_service_timer/pairing/confidence_monitor.dart';
import 'package:church_service_timer/pairing/countdown_face.dart';
import 'package:church_service_timer/pairing/flip_clock.dart';
import 'package:church_service_timer/pairing/notice_band.dart';
import 'package:church_service_timer/pairing/stage_colors.dart';

/// The face every stage screen is drawn in: Roboto, which the app carries,
/// so a screen looks the same on Windows (whose own font is Segoe UI),
/// Android and in the previews.
const stageFontFamily = 'Roboto';

class StageSurface extends StatefulWidget {
  final Json data;
  final bool stale;
  const StageSurface({super.key, required this.data, required this.stale});
  @override
  State<StageSurface> createState() => _StageSurfaceState();
}

class _StageSurfaceState extends State<StageSurface> {
  Json get data => widget.data;
  bool get stale => widget.stale;

  /// Keeps the notice's band running when a cue comes or goes, or the live
  /// note, and the band moves to another place in the picture.
  final _noticeKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    // The live note goes across the top of whatever the screen shows, which
    // gives up that much height. The notice is sized by the whole screen, so
    // it keeps its size when a live note comes or goes.
    final note = data['stageSharing'] == false ? null : stageLiveNote(data);
    return DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: stageFontFamily),
      child: LayoutBuilder(
        builder: (context, space) {
          final notice = _noticeFor(space.biggest);
          final picture = Builder(
            builder: (context) => this.picture(context, notice),
          );
          return note == null
              ? picture
              : LiveNoteFrame(note: note, stale: stale, child: picture);
        },
      ),
    );
  }

  /// The scrolling notice this screen is told to run, with the room it
  /// takes, or null: none sent (or an older host), the screen is not being
  /// kept up to date, or there is no size to lay it out in. It shows over
  /// Black too ([noticeShowsOnBlack]).
  NoticeSlot? _noticeFor(Size space) {
    final notice = stale ? null : StageNotice.of(data);
    if (notice == null ||
        !space.width.isFinite ||
        !space.height.isFinite ||
        space.isEmpty) {
      return null;
    }
    return NoticeSlot(
      noticeBandHeight(space.width, space.height),
      NoticeBand(key: _noticeKey, notice: notice),
    );
  }

  /// [stage] with the notice at the bottom and the stage above it: for a
  /// picture that has no cue band of its own to sit above.
  Widget _plain(Widget stage, NoticeSlot? notice) => notice == null
      ? stage
      : Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: EdgeInsets.only(bottom: notice.height),
              child: stage,
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: notice.height,
              child: notice.band,
            ),
          ],
        );

  /// [stage], a slide or a standby screen, with a cue over it where the
  /// group shows cues: a banner across one edge, whose words make room for
  /// it, so both can be read. The notice, when one runs, is just above a
  /// cue at the bottom, and the words make room for both.
  ///
  /// A slide in the bottom band is not padded: [lifted] draws it with the
  /// band raised by the room the cue and the notice take at the bottom, so
  /// the background still fills the screen and the band is never covered.
  Widget _overSlide(
    Json sent,
    Widget stage,
    NoticeSlot? notice, {
    Widget Function(double lift)? lifted,
  }) {
    final cue = stageCueOverSlide(sent);
    if (!cue && notice == null) return stage;
    final top = cue && stageSlideCueEdge(sent) == 'top';
    return StageBannerFrame(
      key: const ValueKey('slide-cue'),
      banner: cue ? stageSlideCueText(sent) : null,
      top: top,
      stale: stale,
      notice: notice,
      builder: (context, band, top) => lifted != null
          ? lifted(top ? 0 : band)
          : Padding(
              padding: EdgeInsets.only(
                top: top ? band : 0,
                bottom: top ? 0 : band,
              ),
              child: stage,
            ),
    );
  }

  Widget picture(BuildContext context, NoticeSlot? notice) {
    var sent = this.data;
    if (sent['stageSharing'] == false)
      return const ColoredBox(
        color: Colors.black,
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'The host is not sending to stage screens.\nOn the host, tap Show on stage screens on Live, or Change display and choose Phone, tablet or web screens.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70),
            ),
          ),
        ),
      );
    // Lyrics from the Lyrics page, where this screen is ticked for them.
    if (stageLyrics(sent) case final lyrics?) {
      return _overSlide(
        sent,
        LyricStage(data: lyrics, stale: stale),
        notice,
        lifted: StageBand.of(lyrics) == null
            ? null
            : (lift) => LyricStage(data: lyrics, stale: stale, bandLift: lift),
      );
    }
    // After Clear or Panic on the Slides page: the standby screen. Clock
    // and Countdown are worked out here into the snapshot the screen
    // would show anyway; Logo, Welcome and Sermon title are drawn on the
    // slide's background. A host from before Standby sends no field.
    sent = stageResolveStandby(sent);
    if (stageStandby(sent) case final standby?) {
      return _overSlide(
        sent,
        StandbyStage(data: standby, stale: stale),
        notice,
      );
    }
    // Slides and timer: the slide's words beside the countdown.
    if (stageConfidence(sent) != null)
      return _plain(ConfidenceMonitor(data: sent, stale: stale), notice);
    if (sent['blank'] == true) {
      return _plain(const ColoredBox(color: Colors.black), notice);
    }
    if (sent['quickMessage'] is Map)
      return _plain(
        RichStageMessage(
          message: QuickMessage.fromJson(
            Map<String, dynamic>.from(sent['quickMessage']),
          ),
        ),
        notice,
      );
    final layout = stageLayoutValue(sent['stageLayout']);
    // On the last segment, in a Quick timer or with no program, 'Up next
    // only' shows what the program ends on: its end screen, or the clock.
    final data = stageForLayout(sent, layout);
    // A banner cue leaves the countdown or clock in view, so the screen is
    // laid out for that and the cue is drawn in a band over it.
    final position = stageBannerPosition(data);
    final under = position == null ? data : stageUnderBanner(data);
    // The countdown is drawn whole by [StageCountdown]: its time, the
    // band for the segment or what is next, the progress line and the
    // colours of the moment.
    if (under['displayIsTimer'] == true) {
      return StageBannerFrame(
        banner: position == null ? null : stageBannerText(data),
        top: position == 'top',
        stale: stale,
        notice: notice,
        builder: (context, band, top) => StageCountdown(
          data: under,
          layout: layout,
          stale: stale,
          inset: EdgeInsets.only(top: top ? band : 0, bottom: top ? 0 : band),
        ),
      );
    }
    // A full-screen cue in a colour: its words in that colour (warm white
    // for amber) on charcoal, with a rule in its colour along the bottom
    // edge (see [stageColouredCard]).
    final card = stageColouredCard(data);
    // Whenever the screen is filled with the time of day, it is a flip
    // clock in the host's theme (see [stageShowsClock]).
    final clock = under['displayIsTimer'] == true
        ? null
        : stageClockFace(under);
    final colors = StageColors.of(data);
    final timer = clock != null
        ? FlipClock(
            face: clock,
            colors: colors,
            animate: !stale && !reduceAppMotion(context),
          )
        : StageMessage(
            data: under,
            stale: stale,
            fullscreen: true,
            ink: card
                ? Color(0xff000000 | stageCardInkFor(stageCueRgb(data)!))
                : null,
          );
    Widget surface(double rule) => StageBannerFrame(
      banner: position == null ? null : stageBannerText(data),
      top: position == 'top',
      stale: stale,
      notice: notice,
      builder: (context, band, top) => Padding(
        // Clear of the rule, above and below alike, so the cue stays
        // centred.
        padding: EdgeInsets.fromLTRB(12, 12 + rule, 12, 12 + rule),
        child: LayoutBuilder(
          builder: (context, space) {
            if (!space.maxHeight.isFinite) return timer;
            // The time keeps the box it has without a banner and gives up
            // the same space above and below, so it stays centred.
            final clear = StageBannerFrame.clearance(
              space.maxHeight,
              above: top && band > 0 ? band - 12 : 0,
              below: !top && band > 0 ? band - 12 : 0,
            );
            return Padding(
              // The flip clock fills its box, so it gives up the whole
              // band, not only the empty part of a line.
              padding: clock != null
                  ? EdgeInsets.only(top: top ? band : 0, bottom: top ? 0 : band)
                  : EdgeInsets.symmetric(vertical: clear),
              child: timer,
            );
          },
        ),
      ),
    );
    // A full-screen cue's screen flash lights the whole screen; a banner's
    // lights only its band (see [StageBanner]).
    return LayoutBuilder(
      builder: (context, screen) {
        final rule = card && screen.maxHeight.isFinite
            ? stageCardRule(screen.maxHeight)
            : 0.0;
        return StageScreenFlash(
          data: position == null ? data : null,
          base: card
              ? const Color(0xff000000 | stageCardBackground)
              : clock != null
              ? colors.background
              : Colors.transparent,
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              surface(rule),
              if (rule > 0)
                Positioned(
                  left: 0,
                  right: 0,
                  // The cue fills the screen above the notice, so its rule
                  // is along the top of the notice, not under it.
                  bottom: notice?.height ?? 0,
                  height: rule,
                  child: ColoredBox(
                    key: const ValueKey('stage-card-rule'),
                    color: stageCueColor(data),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// A cue's whole-screen flash: when a cue with the 'screenFlash' effect
/// appears, [child]'s background glows with a deep tint of the cue's
/// colour (red for a white cue) for [duration], with the cue still drawn
/// in its own colour, and then it is [base] again. With reduced motion there is no flash: the
/// edge stays in the cue's colour while the cue shows instead.
class StageScreenFlash extends StatefulWidget {
  /// The cue's snapshot, or null where nothing here flashes.
  final Json? data;
  final Color base;
  final Widget child;

  /// The decoration's border while there is one, e.g. a banner's rule.
  final Border? border;
  const StageScreenFlash({
    super.key,
    required this.data,
    required this.base,
    required this.child,
    this.border,
  });
  static const duration = Duration(milliseconds: 600);

  /// The colour a cue in [data] flashes the screen: its own, or red when
  /// it is white, as white would only glare.
  static Color colorOf(Json data) {
    final color = stageCueColor(data);
    return color == Colors.white ? const Color(0xffff4d4d) : color;
  }

  @override
  State<StageScreenFlash> createState() => _StageScreenFlashState();
}

class _StageScreenFlashState extends State<StageScreenFlash>
    with SingleTickerProviderStateMixin {
  late final flash = AnimationController(
    vsync: this,
    duration: StageScreenFlash.duration,
  );
  bool get on =>
      widget.data != null && stageScreenEffect(widget.data!) == 'screenFlash';
  String key(Json? data) => data == null || stageScreenEffect(data) == null
      ? ''
      : '${data['displayText']}|${stageScreenEffect(data)}';

  @override
  void initState() {
    super.initState();
    if (on) flash.forward();
  }

  @override
  void didUpdateWidget(StageScreenFlash old) {
    super.didUpdateWidget(old);
    if (key(old.data) != key(widget.data)) {
      if (on) {
        flash.forward(from: 0);
      } else {
        flash.reset();
      }
    }
  }

  @override
  void dispose() {
    flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) => AnimatedBuilder(
      animation: flash,
      builder: (context, child) {
        final calm = reduceAppMotion(context);
        final lit = on && !calm && flash.isAnimating;
        final color = on ? StageScreenFlash.colorOf(widget.data!) : null;
        final edge = (space.biggest.shortestSide * .025)
            .clamp(4.0, 24.0)
            .toDouble();
        return DecoratedBox(
          key: const ValueKey('stage-screen-flash'),
          decoration: BoxDecoration(
            color: lit ? Color.lerp(Colors.black, color, .32) : widget.base,
            border: on && calm
                ? Border.all(color: color!, width: edge)
                : widget.border,
          ),
          child: StageFlashScope(lit: lit, child: child!),
        );
      },
      child: widget.child,
    ),
  );
}

/// The stage with room for a banner cue: a band across the top or bottom
/// edge in the cue's colour, with the countdown still in view.
///
/// The band is laid over the stage. [builder] is told how tall the band is
/// just now (it slides in and out) and which edge it is on, and keeps the
/// countdown centred where it was and clear of it (see [clearance]), so
/// the time never jumps aside as a banner comes or goes.
class StageBannerFrame extends StatefulWidget {
  /// The snapshot of the banner's text, or null when no banner shows.
  final Json? banner;
  final bool top, stale;

  /// The scrolling notice, when one runs: along the bottom edge, just above
  /// a cue band that is there, and [builder] is told to make room for
  /// both.
  final NoticeSlot? notice;
  final Widget Function(BuildContext context, double band, bool top) builder;
  const StageBannerFrame({
    super.key,
    required this.banner,
    required this.top,
    required this.stale,
    required this.builder,
    this.notice,
  });

  /// The band's height on a screen [height] tall: a fifth of it.
  static double bandHeight(double height) =>
      (height * .2).clamp(0.0, 260.0).toDouble();

  /// The space the time gives up at both the top and the bottom of a box
  /// [box] tall, so that its digits stay clear of things reaching [above]
  /// and [below] into that box.
  ///
  /// The time's line is taller than its digits: at least 13% of it is
  /// empty above them and 19% below (Roboto has no digit below the line).
  /// That empty part may sit behind the band, so the time gives up less
  /// than the band's height and stays as large as it can.
  static double clearance(double box, {double above = 0, double below = 0}) {
    double need(double reach, double slack) =>
        reach <= 0 ? 0 : (reach * 1.18 - slack * box) / (1 - 2 * slack);
    final most = math.max(need(above, .13), need(below, .19));
    return most.clamp(0.0, math.max(0.0, box / 2 - 1)).toDouble();
  }

  @override
  State<StageBannerFrame> createState() => _StageBannerFrameState();
}

class _StageBannerFrameState extends State<StageBannerFrame> {
  // The last banner, kept so it can slide away after the cue has gone.
  Json? _shown;
  bool _top = false;
  @override
  Widget build(BuildContext context) {
    if (widget.banner != null) {
      _shown = widget.banner;
      _top = widget.top;
    }
    return LayoutBuilder(
      builder: (context, space) {
        final full = space.maxHeight.isFinite
            ? StageBannerFrame.bandHeight(space.maxHeight)
            : 0.0;
        return TweenAnimationBuilder<double>(
          tween: Tween(end: widget.banner == null ? 0 : 1),
          duration: reduceAppMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          builder: (context, shown, _) {
            final band = _shown;
            final height = shown == 0 || band == null ? 0.0 : full * shown;
            // The notice keeps the bottom edge unless a cue is there: a cue
            // band at the bottom stays on the very edge, and the notice
            // runs just above it. A cue at the top leaves the bottom to the
            // notice.
            final notice = widget.notice;
            final room = notice?.height ?? 0.0;
            final cueBelow = !_top && height > 0 ? height : 0.0;
            // The same wrapper whichever edge the cue is on, so the picture
            // keeps its place in the tree as a cue comes and goes.
            final Widget picture = Padding(
              padding: EdgeInsets.only(bottom: _top ? room : 0),
              child: widget.builder(
                context,
                _top ? height : height + room,
                _top,
              ),
            );
            return Stack(
              fit: StackFit.passthrough,
              children: [
                picture,
                if (notice != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: cueBelow,
                    height: room,
                    child: notice.band,
                  ),
                if (height > 0)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: _top ? 0 : null,
                    bottom: _top ? null : 0,
                    height: height,
                    child: ClipRect(
                      child: OverflowBox(
                        alignment: _top
                            ? Alignment.bottomCenter
                            : Alignment.topCenter,
                        minHeight: full,
                        maxHeight: full,
                        child: StageBanner(
                          data: band!,
                          top: _top,
                          stale: widget.stale,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

/// A banner cue's band: the cue in its colour on a dark tint of the same
/// colour, with a rule along the edge that faces the countdown.
class StageBanner extends StatelessWidget {
  final Json data;
  final bool top, stale;
  const StageBanner({
    super.key,
    required this.data,
    required this.top,
    required this.stale,
  });
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) {
      final color = stageCueColor(data);
      final rule = BorderSide(
        color: color,
        width: (space.maxHeight * .035).clamp(2.0, 8.0),
      );
      return StageScreenFlash(
        key: const ValueKey('stage-banner'),
        data: data,
        base: Color.alphaBlend(color.withValues(alpha: .16), Colors.black),
        border: top ? Border(bottom: rule) : Border(top: rule),
        child: Padding(
          padding: EdgeInsets.symmetric(
            // Scrolling text runs from edge to edge of the screen.
            horizontal: data['effect'] == 'scroll' && !stageWrapsText(data)
                ? 0
                : space.maxHeight * .3,
            vertical: space.maxHeight * .1,
          ),
          child: StageMessage(
            data: data,
            stale: stale,
            fullscreen: true,
            wrapLines: stageBannerWrapLines,
            fromTop: top,
            // The band is a fifth of the screen.
            screenHeight: space.maxHeight / .2,
          ),
        ),
      );
    },
  );
}

class RichStageMessage extends StatelessWidget {
  final QuickMessage message;
  const RichStageMessage({super.key, required this.message});
  @override
  Widget build(BuildContext context) {
    final colors = switch (message.palette) {
      'amber' => (const Color(0xffffdc8b), const Color(0xff261b09)),
      'sky' => (const Color(0xffc4e6ff), const Color(0xff071b2c)),
      'mint' => (const Color(0xffbcf4da), const Color(0xff08271c)),
      _ => (Colors.white, const Color(0xff10151c)),
    };
    final align = switch (message.align) {
      'left' => TextAlign.left,
      'right' => TextAlign.right,
      _ => TextAlign.center,
    };
    // One fixed-aspect canvas is shared by the composer, operator preview and stage.
    // Fit the canvas uniformly; never distort individual text or auto-scroll it.
    TextStyle headlineStyle(double fit) => TextStyle(
      fontFamily: stageFontFamily,
      color: colors.$1,
      fontSize: 42 * message.scale * fit,
      fontWeight: FontWeight.w700,
      height: 1.15,
    );
    TextStyle bodyStyle(double fit) => TextStyle(
      fontFamily: stageFontFamily,
      color: colors.$1,
      fontSize: (message.length > 100 ? 38 : 48) * message.scale * fit,
      height: 1.2,
      fontWeight: message.bold ? FontWeight.w700 : FontWeight.w400,
      fontStyle: message.italic ? FontStyle.italic : FontStyle.normal,
    );
    double measure(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textAlign: align,
        textDirection: Directionality.of(context),
        textScaler: TextScaler.noScaling,
      )..layout(maxWidth: 864);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    var fit = 1.0;
    while (fit > .4 &&
        (measure(message.body, bodyStyle(fit)) +
                (message.headline.isEmpty
                    ? 0
                    : measure(message.headline, headlineStyle(fit)) + 24)) >
            476) {
      fit -= .025;
    }
    return ColoredBox(
      color: colors.$2,
      child: Center(
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: 960,
              height: 540,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 48,
                  vertical: 32,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (message.headline.isNotEmpty) ...[
                      Text(
                        message.headline,
                        textAlign: align,
                        textScaler: TextScaler.noScaling,
                        style: headlineStyle(fit),
                      ),
                      const SizedBox(height: 24),
                    ],
                    Flexible(
                      child: Text(
                        message.body,
                        textAlign: align,
                        textScaler: TextScaler.noScaling,
                        style: bodyStyle(fit),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The live note across the top of a stage screen: a gold band with "FROM
/// THE OPERATOR" over the note, at most two lines, sized to the screen (as
/// a 16:9 screen of its size would have it). [child] has the rest of the
/// height. Drawn once per picture, nothing animates.
class LiveNoteFrame extends StatelessWidget {
  final String note;
  final bool stale;
  final Widget child;
  const LiveNoteFrame({
    super.key,
    required this.note,
    required this.child,
    this.stale = false,
  });

  static const gold = Color(0xfff3c56b), ink = Color(0xff2a1e00);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth.isFinite ? box.maxWidth : 1280.0;
      final h = box.maxHeight.isFinite ? box.maxHeight : w * 9 / 16;
      // Upright (a phone on a stand) the words are as wide as the screen
      // allows, larger for its width than on a wide screen.
      final size = (h > w * 1.1 ? w * .07 : math.min(w, h * 16 / 9) * .042)
          .clamp(14.0, 72.0)
          .toDouble();
      final band = Container(
        key: const ValueKey('live-note'),
        width: double.infinity,
        color: stale ? gold.withValues(alpha: .7) : gold,
        padding: EdgeInsets.fromLTRB(
          size * .7,
          size * .35,
          size * .7,
          size * .4,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'FROM THE OPERATOR',
              textScaler: TextScaler.noScaling,
              maxLines: 1,
              style: TextStyle(
                fontFamily: stageFontFamily,
                color: ink.withValues(alpha: .75),
                fontSize: size * .45,
                fontWeight: FontWeight.w700,
                letterSpacing: size * .05,
                height: 1.2,
              ),
            ),
            Text(
              note,
              key: const ValueKey('live-note-text'),
              textScaler: TextScaler.noScaling,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: stageFontFamily,
                color: ink,
                fontSize: size,
                fontWeight: FontWeight.w700,
                height: 1.15,
              ),
            ),
          ],
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          band,
          Expanded(child: child),
        ],
      );
    },
  );
}
