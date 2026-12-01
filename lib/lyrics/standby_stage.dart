import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/lyric_stage.dart';
import 'package:flutter/material.dart';

/// What a screen showing Slides draws after Clear or Panic: the church's
/// logo, a welcome with its name, or the sermon's title, on the same
/// background and dim as the slides. [data] is the picture's `standby`
/// field. The clock and the countdown are not drawn here: a screen draws
/// them with the clock and countdown it already has (see
/// [stageResolveStandby]).
class StandbyStage extends StatelessWidget {
  final Json data;
  final bool stale;
  const StandbyStage({super.key, required this.data, this.stale = false});

  // Decoded once per logo, so a screen redrawn each second does not
  // decode it again.
  static final _decoded = <String, Uint8List>{};
  static Uint8List? _bytes(String logo) {
    try {
      if (_decoded.length > 3) _decoded.clear();
      return _decoded.putIfAbsent(logo, () => base64Decode(logo));
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final logo = data['kind'] == 'logo' && data['logo'] is String
        ? _bytes(data['logo'] as String)
        : null;
    if (logo == null) {
      // Welcome, Sermon title, and a Logo with no picture to draw (the
      // church has none, or the screen was not sent it).
      return KeyedSubtree(
        key: ValueKey('standby-${data['kind']}'),
        child: LyricStage(data: standbyAsSlide(data), stale: stale),
      );
    }
    final church = '${standbyAsSlide(data)['text']}';
    final backdrop = {...standbyAsSlide(data), 'title': '', 'text': ''};
    return Stack(
      key: const ValueKey('standby-logo'),
      fit: StackFit.expand,
      children: [
        LyricStage(data: backdrop, stale: stale),
        LayoutBuilder(
          builder: (context, space) {
            final h = space.maxHeight, w = space.maxWidth;
            final side = (church.isEmpty ? h * .56 : h * .44).clamp(
              24.0,
              w * .6,
            );
            final ink = LyricInk.of(
              '${data['bg']}',
              w,
              shadow: data['shadow'] != false,
            );
            return Opacity(
              opacity: stale ? .4 : 1,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(side * .12),
                      child: Image.memory(
                        logo,
                        key: const ValueKey('standby-logo-image'),
                        width: side,
                        height: side,
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.medium,
                        gaplessPlayback: true,
                      ),
                    ),
                    if (church.isNotEmpty) ...[
                      SizedBox(height: h * .05),
                      SizedBox(
                        width: w * .8,
                        // Never cut: a long name on a narrow screen is set
                        // smaller to fit.
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: w * .8),
                            child: Text(
                              church,
                              key: const ValueKey('standby-name'),
                              textAlign: TextAlign.center,
                              maxLines: 3,
                              textScaler: TextScaler.noScaling,
                              style: lyricTextStyle(
                                math.min(h * .07, w * .08),
                                FontWeight.w500,
                                ink.text,
                                ink.shadows,
                                1.2,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
