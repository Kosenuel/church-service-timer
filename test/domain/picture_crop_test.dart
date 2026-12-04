import 'dart:convert';
import 'dart:typed_data';

import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/picture_crop.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/versions.dart';

// Rotate and crop in the data: how a turn and a crop are saved and read,
// the part that shows and its shape, the copy paired and web screens are
// sent, the crop box's sums at the picture's edges, Fill's point on a
// cropped and turned picture, and what an older version of the app is
// told. See docs/LYRICS-DESIGN.md, "Rotate and crop (0.41)".

const epoch = Stamp(0, 1764460800000, 'boot');

final bytes = Uint8List.fromList(List.generate(300, (i) => i * 7 & 255));

/// The church front: 1200 × 800 (3:2).
final church = SlidePicture(
  id: slidePictureId(bytes),
  width: 1200,
  height: 800,
);

LyricItem item(SlidePicture p) =>
    LyricItem(id: 'front', kind: 'picture', title: 'Church front', picture: p);

final song = LyricItem(
  id: 'gif',
  kind: 'song',
  title: 'Great Is Thy Faithfulness',
  words: 'Great is Thy faithfulness',
);

void main() {
  group('a turn and a crop', () {
    test('are left out while there is none, and read back as saved', () {
      expect(church.cropped, isFalse);
      expect(church.toJson().keys, ['id', 'w', 'h']);
      expect(church.shownId, church.id);
      expect(church.shownJson(), church.toJson());
      final p = church.copyWith(
        turn: 1,
        crop: slidePictureCropWithin(
          (left: .1, top: .2, width: .5, height: .25),
          800,
          1200,
        ),
      );
      expect(p.cropped, isTrue);
      expect(p.toJson()['turn'], 1);
      expect(p.toJson()['crop'], [.1, .2, .5, .25]);
      expect(SlidePicture.tryRead(jsonDecode(jsonEncode(p.toJson()))), p);
      expect(() => p.validate(), returnsNormally);
    });

    test('an odd turn or crop reads as none: the picture still shows', () {
      for (final odd in [
        {'turn': 7},
        {'turn': '1'},
        {'crop': 'x'},
        {
          'crop': [0, 0, 1],
        },
        {
          'crop': [0, 0, 'a', 1],
        },
      ]) {
        final p = SlidePicture.tryRead({...church.toJson(), ...odd})!;
        expect(p.turn, 0, reason: '$odd');
        expect(p.crop, slidePictureWhole, reason: '$odd');
      }
      // A crop outside the picture or too small is not a picture at all,
      // as any value that cannot be is: the slide shows its words.
      for (final bad in [
        [.6, 0, .6, 1],
        [0, 0, .001, 1],
        [-.1, 0, .5, .5],
      ]) {
        expect(
          SlidePicture.tryRead({...church.toJson(), 'crop': bad}),
          isNull,
          reason: '$bad',
        );
      }
    });

    test('the part that shows: its size and shape, turned', () {
      final upright = church.copyWith(turn: 1);
      expect(upright.turnedWidth, 800);
      expect(upright.turnedHeight, 1200);
      expect(upright.aspect, closeTo(2 / 3, 1e-9));
      expect(upright.shape, 'upright (2:3)');
      final band = church.copyWith(
        crop: (left: 0, top: .25, width: 1, height: .5625),
      );
      expect(band.shownWidth, 1200);
      expect(band.shownHeight, 450);
      expect(band.aspect, closeTo(1200 / 450, 1e-9));
      expect(band.shape, 'wide');
      final screen = church.copyWith(
        crop: (left: 0, top: .0781, width: 1, height: .8438),
      );
      expect(screen.shape, 'wide (16:9)');
    });

    test('turning keeps the same part of the picture in view', () {
      // The top-left quarter of the picture...
      final p = church.copyWith(crop: (left: 0, top: 0, width: .5, height: .5));
      // ...turned right is the top-right quarter, turned left the
      // bottom-left, and four turns are where it began.
      expect(p.turned(1).crop, (left: .5, top: 0.0, width: .5, height: .5));
      expect(p.turned(-1).crop, (left: 0.0, top: .5, width: .5, height: .5));
      expect(p.turned(1).turned(1).turned(1).turned(1), p);
      expect(p.turned(-1).turn, 3);
      final off = church.copyWith(
        crop: (left: .1, top: .2, width: .3, height: .4),
      );
      // A strip down the left side turned right is a strip along the top.
      final r = off.turned(1).crop;
      expect(r.left, closeTo(.4, 1e-9));
      expect(r.top, closeTo(.1, 1e-9));
      expect(r.width, closeTo(.4, 1e-9));
      expect(r.height, closeTo(.3, 1e-9));
      expect(off.turned(1).turned(-1), off);
    });

    test('each crop and turn is its own copy for older screens', () {
      final a = church.copyWith(turn: 1);
      final b = church.copyWith(turn: 2);
      final c = church.copyWith(crop: (left: 0, top: 0, width: .5, height: 1));
      expect({a.shownId, b.shownId, c.shownId, church.id}, hasLength(4));
      expect(slidePictureIdValid(a.shownId), isTrue);
      // Fit, Fill and the point do not change the copy.
      expect(a.copyWith(fit: 'fill', fx: .2).shownId, a.shownId);
      // An older screen is sent the copy as a plain picture of its size.
      final j = a.copyWith(fit: 'fill', fx: .2).shownJson();
      expect(j, {
        'id': a.shownId,
        'w': 800,
        'h': 1200,
        'fit': 'fill',
        'fx': .2,
      });
      expect(SlidePicture.tryRead(j)!.cropped, isFalse);
    });

    test('a video\'s first frame is never turned or cropped', () {
      final video = SlideVideo(
        id: slideVideoId(10, Uint8List(1), Uint8List(1)),
        ms: 24000,
        width: 1200,
        height: 800,
      );
      final i = item(church.copyWith(turn: 1)).copyWith(video: video);
      expect(
        () => i.validate(),
        throwsA(
          isA<RuleError>().having(
            (e) => e.message,
            'message',
            'A video cannot be turned or cropped.',
          ),
        ),
      );
    });
  });

  group('the crop box', () {
    const w = 1200, h = 800;
    const whole = slidePictureWhole;
    const middle = (left: .25, top: .25, width: .5, height: .5);
    const all = (l: true, t: true, r: true, b: true);

    test('moved, it stops at the picture\'s edges', () {
      final far = pictureCropDragged(middle, all, 5000, -5000, w, h);
      expect(far, (left: .5, top: 0.0, width: .5, height: .5));
      final back = pictureCropDragged(middle, all, -5000, 5000, w, h);
      expect(back, (left: 0.0, top: .5, width: .5, height: .5));
      // The whole picture cannot move.
      expect(pictureCropDragged(whole, all, 40, 40, w, h), whole);
    });

    test('a corner or an edge stops at the edge, and never makes it '
        'smaller than a crop may be', () {
      const br = (l: false, t: false, r: true, b: true);
      final out = pictureCropDragged(middle, br, 9000, 9000, w, h);
      expect(out, (left: .25, top: .25, width: .75, height: .75));
      final tiny = pictureCropDragged(middle, br, -9000, -9000, w, h);
      expect(tiny.left, .25);
      expect(tiny.width, closeTo(.05, 1e-9));
      // 5% of 800 is 40 px: more than the 32 px least.
      expect(tiny.height, closeTo(.05, 1e-9));
      const left = (l: true, t: false, r: false, b: false);
      final wide = pictureCropDragged(middle, left, -9000, 0, w, h);
      expect(wide, (left: 0.0, top: .25, width: .75, height: .5));
      // A small picture: the least is 32 px.
      final small = pictureCropDragged(whole, br, -9000, -9000, 200, 100);
      expect(small.width, closeTo(32 / 200, 1e-4));
      expect(small.height, closeTo(32 / 100, 1e-4));
    });

    test('held to a shape, it keeps the shape to the edge', () {
      const br = (l: false, t: false, r: true, b: true);
      final screen = pictureCropOfShape(16 / 9, w, h, whole);
      expect(screen.width, 1);
      expect(screen.width * w / (screen.height * h), closeTo(16 / 9, .01));
      // Centred down the picture.
      expect(screen.top, closeTo((1 - screen.height) / 2, 1e-3));
      final grown = pictureCropDragged(
        (left: .5, top: .5, width: .2, height: .2 * 1.5),
        br,
        9000,
        0,
        w,
        h,
        ratio: 1,
      );
      // Square, and stopped by the bottom edge first.
      expect(grown.width * w, closeTo(grown.height * h, 2));
      expect(grown.top + grown.height, closeTo(1, 1e-3));
      // An edge held to a shape grows about its middle and stays inside.
      const right = (l: false, t: false, r: true, b: false);
      final edge = pictureCropDragged(
        (left: .1, top: .4, width: .2, height: .3),
        right,
        600,
        0,
        w,
        h,
        ratio: 4 / 3,
      );
      expect(edge.width * w / (edge.height * h), closeTo(4 / 3, .01));
      expect(edge.top, greaterThanOrEqualTo(0));
      expect(edge.top + edge.height, lessThanOrEqualTo(1 + 1e-6));
      expect(edge.left, .1);
    });

    test('a shape is recognised from the crop', () {
      expect(pictureCropShapeOf(church), 'free');
      final sq = church.copyWith(
        crop: pictureCropOfShape(1, w, h, slidePictureWhole),
      );
      expect(pictureCropShapeOf(sq), 'square');
      final s169 = church.copyWith(
        crop: pictureCropOfShape(16 / 9, w, h, slidePictureWhole),
      );
      expect(pictureCropShapeOf(s169), 'screen');
    });
  });

  group('Fit, Fill and the point, on the part that shows', () {
    test('Fill covers the screen with the cropped, turned picture, the '
        'point kept in view', () {
      // The church turned upright and cropped to a square: Fill on a 16:9
      // screen is full width and cut top and bottom, the point choosing
      // where.
      final p = church
          .turned(1)
          .copyWith(
            fit: 'fill',
            fy: 0,
            crop: (left: 0, top: 0, width: 1, height: 2 / 3),
          );
      expect(p.aspect, closeTo(1, 1e-3));
      final top = slidePicturePlace(p.aspect, 16 / 9, fill: true, fy: p.fy);
      expect(top.width, 1);
      expect(top.top, 0);
      expect(top.height, closeTo(16 / 9, 1e-2));
      // On an upright phone the sides are cut.
      final phone = slidePicturePlace(p.aspect, 9 / 16, fill: true, fx: 1);
      expect(phone.height, 1);
      expect(phone.left + phone.width, closeTo(1, 1e-9));
      // Fit shows the whole part, centred.
      final fit = slidePicturePlace(p.aspect, 16 / 9, fill: false);
      expect(fit.height, 1);
      expect(fit.left, closeTo((1 - fit.width) / 2, 1e-9));
    });
  });

  group('older versions of the app', () {
    test('without a turn or a crop, nothing changes', () {
      final a = AppState.fresh(epoch)
        ..lyrics = LyricsLibrary(items: [song, item(church)]);
      expect(a.lyrics.usesCrops, isFalse);
      expect(a.toJson()['version'], 23);
      expect((jsonDecode(exportBackup(a, epoch)) as Json)['schemaVersion'], 18);
      expect(
        (jsonDecode(exportLibraryFile([item(church)], 1))
            as Json)['schemaVersion'],
        4,
      );
    });

    final turned = church.copyWith(turn: 1);
    final uses = {
      'a turned picture of the Library': LyricsLibrary(
        items: [song, item(turned)],
      ),
      'a cropped Picture with caption slide': LyricsLibrary(
        items: [
          LyricItem(
            id: 's',
            kind: 'sermon',
            title: 'Hall',
            deck: [
              DeckSlide(
                layout: 'picture',
                picture: church.copyWith(
                  crop: (left: 0, top: 0, width: .5, height: .5),
                ),
              ),
            ],
          ),
        ],
      ),
      'a turned Standby picture': LyricsLibrary(
        items: [song],
        look: LyricsLook(standbyPicture: turned),
      ),
    };
    for (final e in uses.entries) {
      test('${e.key} makes the saved state 27 and a backup 22', () {
        final a = AppState.fresh(epoch)..lyrics = e.value;
        expect(a.toJson()['version'], 27);
        final raw = exportBackup(
          a,
          epoch,
          pictures: {church.id: base64Encode(bytes)},
        );
        expect((jsonDecode(raw) as Json)['schemaVersion'], 22);
        final back = AppState.fromJson(
          jsonDecode(jsonEncode(a.toJson())) as Json,
          now: epoch,
        );
        expect(back.lyrics.usesCrops, isTrue);
        // The backup carries the picture as it was added, the turn and the
        // crop beside it.
        final restored = importBackup(raw, epoch);
        expect(restored.lyrics.usesCrops, isTrue);
        expect(restored.lyrics.croppedPictures, isNotEmpty);
        expect(restored.restoredPictures.keys, [church.id]);
      });
    }

    test('the band\'s version refuses 27, and a newer one is refused here, '
        'changing nothing', () {
      final a = AppState.fresh(epoch)
        ..lyrics = LyricsLibrary(items: [item(turned)]);
      final json = a.toJson();
      expect(json['version'], 27);
      expect(
        () => AppState.fromJson({...json, 'version': newerState}),
        throwsA(isA<RuleError>()),
      );
      final raw = jsonDecode(exportBackup(a, epoch)) as Json;
      expect(
        () => importBackup(
          jsonEncode({...raw, 'schemaVersion': newerBackup}),
          epoch,
        ),
        throwsA(isA<RuleError>()),
      );
    });

    test('a turned picture makes a library file 6, which reads back; an '
        'older app refuses it', () {
      final file = exportLibraryFile(
        [item(turned)],
        1,
        pictures: {church.id: base64Encode(bytes)},
      );
      final j = jsonDecode(file) as Json;
      expect(j['schemaVersion'], 6);
      expect((j['pictures'] as Json).keys, [church.id]);
      expect(readLibraryFile(file).items.single.picture, turned);
      expect(
        () => readLibraryFile(
          jsonEncode({...j, 'schemaVersion': newerLibraryFile}),
        ),
        throwsA(isA<RuleError>()),
      );
    });

    test('the copies of the part that shows are kept with the pictures', () {
      final lib = LyricsLibrary(
        items: [item(turned)],
        look: LyricsLook(standbyPicture: church),
      );
      expect(lib.croppedPictures.map((p) => p.shownId), [turned.shownId]);
      final history = const LyricHistory().recorded(item(turned));
      expect(history.shownPictureIds, {turned.shownId});
    });
  });
}
