import 'dart:math' as math;

import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/lyric_stage.dart';
import 'package:church_service_timer/lyrics/slide_pictures.dart';
import 'package:flutter/material.dart';

/// The `pic` field of a slide or a standby, when it is one this screen
/// can draw: a picture, and the copy of it is here. Null otherwise, and
/// the screen draws the words in its place (a name, a caption, Welcome),
/// as an older screen does.
Json? stagePicture(Json data) {
  final pic = data['pic'];
  if (pic is! Map) return null;
  final j = Map<String, dynamic>.from(pic);
  if (SlidePicture.tryRead(j) == null) return null;
  return SlidePictureImages.of(j) == null ? null : j;
}

/// The sizes a picture is decoded at: the longer side, in pixels, the
/// smallest of these that is at least as large as it is drawn. A screen
/// decodes it about the size it shows it (a slide card a few hundred
/// pixels, never the full copy), and the few sizes keep a window being
/// resized from decoding it again at every step.
const slidePictureDecodeSizes = [256, 512, 1024, 2048];

/// The longer side to decode at for a picture drawn [drawn] pixels on its
/// longer side.
int slidePictureDecodeSize(double drawn) {
  for (final s in slidePictureDecodeSizes) {
    if (drawn <= s) return s;
  }
  return slidePictureDecodeSizes.last;
}

/// A picture as every screen draws it: with Fit the whole picture, the
/// empty sides filled with its soft copy (made once when it was added, and
/// only stretched here) or black; with Fill the screen covered and the
/// edges cut round the point chosen to stay in view. Never stretched out
/// of shape. Each copy is decoded at about the size it is drawn and drawn
/// as an image: no blur, layer or shadow is worked out per frame.
class SlidePictureView extends StatelessWidget {
  /// The `pic` field ([SlidePicture.toJson], with the second screen's
  /// paths).
  final Json pic;

  /// Drawn where this screen has not got the picture.
  final Widget? fallback;
  const SlidePictureView({super.key, required this.pic, this.fallback});

  @override
  Widget build(BuildContext context) {
    final p = SlidePicture.tryRead(pic);
    final image = p == null ? null : SlidePictureImages.of(pic);
    if (p == null || image == null) {
      return fallback ??
          const ColoredBox(color: Colors.black, child: SizedBox.expand());
    }
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    return LayoutBuilder(
      builder: (context, space) {
        final size = space.biggest;
        if (size.isEmpty || !size.isFinite) return const SizedBox.shrink();
        final place = slidePicturePlace(
          p.aspect,
          size.width / size.height,
          fill: p.fills,
          fx: p.fx,
          fy: p.fy,
        );
        final w = place.width * size.width, h = place.height * size.height;
        // Decoded at about the size the whole picture is drawn: a cropped
        // one is drawn larger than the part that shows.
        final most = slidePictureDecodeSize(
          math.max(w / p.crop.width, h / p.crop.height) * dpr,
        );
        final soft = !p.fills && p.sides == 'soft'
            ? SlidePictureImages.of(pic, soft: true)
            : null;
        // Only where the shapes differ is there a side to fill.
        final sides = (place.width < .995 || place.height < .995);
        return ClipRect(
          child: Stack(
            key: ValueKey('slide-picture-${p.id}'),
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Colors.black),
              if (soft != null && sides)
                Image(
                  key: const ValueKey('slide-picture-soft'),
                  image: soft,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.low,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              Positioned(
                left: place.left * size.width,
                top: place.top * size.height,
                width: w,
                height: h,
                child: SlidePictureCut(
                  key: const ValueKey('slide-picture-image'),
                  picture: p,
                  size: Size(w, h),
                  image: ResizeImage(
                    image,
                    width: most,
                    height: most,
                    policy: ResizeImagePolicy.fit,
                    allowUpscaling: false,
                  ),
                  quality: FilterQuality.medium,
                  fallback: fallback,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// [image] (a picture's kept copy) as [picture] shows it, filling a box of
/// [size]: turned by its quarter turns and cropped to the part that
/// shows. The whole picture is laid out at the size it would be, turned
/// as it is laid out ([RotatedBox]) and cut to the box by a plain clip:
/// a fixed transform and a clip, never a layer, so a cropped picture costs
/// a frame no more than a whole one.
class SlidePictureCut extends StatelessWidget {
  final ImageProvider image;
  final SlidePicture picture;
  final Size size;
  final FilterQuality quality;

  /// Drawn where the picture cannot be read.
  final Widget? fallback;
  const SlidePictureCut({
    super.key,
    required this.image,
    required this.picture,
    required this.size,
    this.quality = FilterQuality.medium,
    this.fallback,
  });

  @override
  Widget build(BuildContext context) {
    final drawn = Image(
      image: image,
      fit: BoxFit.fill,
      filterQuality: quality,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => fallback ?? const SizedBox.shrink(),
    );
    if (!picture.cropped) return drawn;
    final c = picture.crop;
    final w = size.width / c.width, h = size.height / c.height;
    return SizedBox.fromSize(
      size: size,
      child: ClipRect(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -c.left * w,
              top: -c.top * h,
              width: w,
              height: h,
              child: RotatedBox(quarterTurns: picture.turn, child: drawn),
            ),
          ],
        ),
      ),
    );
  }
}

/// The picture of a Picture with caption slide: a box of 16:9 in the
/// upper part of the slide, the picture in it as Fit or Fill draws it,
/// rounded a little, over the slide's background; the caption under it.
class DeckPictureBox extends StatelessWidget {
  final Json pic;
  final String caption;
  final Size size;
  final TextStyle Function(double size) style;

  /// Where the words sit across: `left`, `center` or `right`.
  final String across;
  const DeckPictureBox({
    super.key,
    required this.pic,
    required this.caption,
    required this.size,
    required this.style,
    this.across = 'center',
  });

  /// The box's width as a part of the stage's width at 16:9 (a screen of
  /// another shape takes the width it would have at 16:9 at most), with a
  /// caption and without.
  static const withCaption = .62, alone = .78;

  @override
  Widget build(BuildContext context) {
    final basis = math.min(size.width, size.height * 16 / 9);
    final w = basis * (caption.isEmpty ? alone : withCaption);
    final h = w * 9 / 16;
    final cross = switch (across) {
      'left' => CrossAxisAlignment.start,
      'right' => CrossAxisAlignment.end,
      _ => CrossAxisAlignment.center,
    };
    final room = lyricRoom(size).width;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: (size.width - room) / 2),
      child: Column(
        key: const ValueKey('deck-picture-box'),
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: cross,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(basis * .012),
            child: SizedBox(
              width: w,
              height: h,
              child: SlidePictureView(pic: pic),
            ),
          ),
          if (caption.isNotEmpty) ...[
            SizedBox(height: basis * .03),
            Text(
              caption,
              key: const ValueKey('deck-picture-caption'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: switch (across) {
                'left' => TextAlign.left,
                'right' => TextAlign.right,
                _ => TextAlign.center,
              },
              textScaler: TextScaler.noScaling,
              style: style(basis * .046),
            ),
          ],
        ],
      ),
    );
  }
}
