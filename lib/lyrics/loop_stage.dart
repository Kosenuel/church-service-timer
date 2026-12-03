import 'dart:math' as math;

import 'package:church_service_timer/display/clock_text.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/lyric_stage.dart';
import 'package:flutter/material.dart';

/// The countdown slide of the pre-service loop, as every screen of this
/// version draws it over the slide's background and Dim: "The service
/// starts in" over the time to the start, large, and the church's name; or
/// Starting soon past the start time. [count] is the `count` field of the
/// slide's picture (`time`, absent for Starting soon, and `church`). The
/// digits stand in places of one width ([ClockText]), so the time never
/// moves as it counts. A screen of an older version draws the slide's
/// words as an announcement instead.
class LoopCountWords extends StatelessWidget {
  final Map count;
  final Size size;
  final LyricInk ink;
  const LoopCountWords({
    super.key,
    required this.count,
    required this.size,
    required this.ink,
  });

  @override
  Widget build(BuildContext context) {
    // Sized on the width a 16:9 screen of this height would have, as the
    // words of a slide are, so an upright phone is not overfilled.
    final u = math.min(size.width, size.height * 16 / 9);
    final time = count['time'] is String ? count['time'] as String : '';
    final church = count['church'] is String
        ? lyricShownLine((count['church'] as String).trim())
        : '';
    TextStyle style(double share, FontWeight weight, Color color) => TextStyle(
      inherit: false,
      fontFamily: lyricFontFamily,
      fontSize: u * share,
      fontWeight: weight,
      color: color,
      height: 1.15,
      letterSpacing: 0,
      shadows: ink.shadows,
    );
    final line = style(.034, FontWeight.w500, ink.detail);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: size.width * .07,
        vertical: math.min(size.width * .06, size.height * .1),
      ),
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            key: const ValueKey('loop-count'),
            mainAxisSize: MainAxisSize.min,
            children: [
              if (time.isNotEmpty) ...[
                Text(
                  loopCountHead.toUpperCase(),
                  textScaler: TextScaler.noScaling,
                  style: style(
                    .036,
                    FontWeight.w500,
                    ink.text,
                  ).copyWith(letterSpacing: u * .036 * .14),
                ),
                SizedBox(height: u * .012),
                ClockText(
                  key: const ValueKey('loop-count-time'),
                  text: time,
                  blink: false,
                  style: style(
                    .17,
                    FontWeight.w700,
                    ink.text,
                  ).copyWith(height: 1),
                ),
              ] else
                Text(
                  loopStartingSoon,
                  key: const ValueKey('loop-count-soon'),
                  textScaler: TextScaler.noScaling,
                  style: style(.10, FontWeight.w700, ink.text),
                ),
              if (church.isNotEmpty) ...[
                SizedBox(height: u * .02),
                Text(church, textScaler: TextScaler.noScaling, style: line),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
