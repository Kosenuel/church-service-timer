import 'package:church_service_timer/domain/domain.dart';

/// The look with the one look (the Songs look, which is the look of
/// everything while it is not different for songs and Bible passages)
/// changed, and any shared setting with it: what the Look and Background
/// sections change with the switch off.
extension LookEdit on LyricsLook {
  LyricsLook edited({
    String? background,
    String? place,
    String? bandHeight,
    int? bandLines,
    int? bandOpacity,
    int? dim,
    String? size,
    String? align,
    String? versesPerSlide,
    bool? shadow,
    bool? bandOnGreen,
    bool? chip,
    String? motion,
    String? standby,
    String? panic,
    bool? toSecond,
    bool? toWeb,
    bool? toStage,
  }) => copyWith(
    songs: songs.copyWith(
      background: background,
      place: place,
      bandHeight: bandHeight,
      bandLines: bandLines,
      bandOpacity: bandOpacity,
      dim: dim,
      size: size,
      align: align,
      versesPerSlide: versesPerSlide,
      shadow: shadow,
    ),
    bandOnGreen: bandOnGreen,
    chip: chip,
    motion: motion,
    standby: standby,
    panic: panic,
    toSecond: toSecond,
    toWeb: toWeb,
    toStage: toStage,
  );
}
