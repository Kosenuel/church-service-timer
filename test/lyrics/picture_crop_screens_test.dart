import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/slide_pictures.dart';
import 'package:church_service_timer/pairing/pairing.dart';
import 'package:church_service_timer/pairing/stage_surface.dart';
import 'package:church_service_timer/web_stage/web_stage_server.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../support/fake_port.dart';
import '../support/pictures.dart';
import '../support/widget_setup.dart';
import 'picture_stage_test.dart' show field, screen, show, drawn, item;

// A turned or cropped picture on every kind of screen: the copy of the
// part that shows made once (with its soft copy) and never per frame, what
// this computer's screens, paired phones of any version and web screens
// are sent, the stage at 16:9, 4:3 and on an upright phone, and a restore
// on another device. See docs/LYRICS-DESIGN.md, "Rotate and crop (0.41)".

/// A pairing link that keeps what it is sent.
class _Wire implements PairWire {
  final got = <Json>[];
  @override
  bool closed = false;
  @override
  Future<void> send(Json body) async => got.add(body);
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// A port whose pictures are files in a folder, as on a computer.
class _FolderPort extends FakePort {
  final Directory dir;
  _FolderPort(this.dir);
  @override
  Future<String?> pictureFolder() async => dir.path;
  @override
  Future<void> savePictureFile(String name, Uint8List bytes) async =>
      File('${dir.path}/$name').writeAsBytesSync(bytes);
  @override
  Future<Uint8List?> loadPictureFile(String name) async {
    final f = File('${dir.path}/$name');
    return f.existsSync() ? f.readAsBytesSync() : null;
  }

  @override
  Future<void> deletePictureFile(String name) async {
    final f = File('${dir.path}/$name');
    if (f.existsSync()) f.deleteSync();
  }

  @override
  Future<List<String>> pictureFiles() async => [
    for (final f in dir.listSync()) f.uri.pathSegments.last,
  ];
}

Future<AppController> open([FakePort? port]) async {
  final c = AppController(port ?? FakePort());
  await c.initialize(startTicker: false);
  addTearDown(c.dispose);
  return c;
}

/// The church picture, turned right and cropped to the hall's middle.
SlidePicture cropOf(SlidePicture p) => p
    .turned(1)
    .copyWith(
      crop: slidePictureCropWithin(
        (left: .1, top: .15, width: .7, height: .6),
        p.height,
        p.width,
      ),
    );

/// A picture whose four corners are four colours, to tell which way it
/// was turned.
Uint8List corners(int w, int h) {
  final im = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final right = x >= w / 2, low = y >= h / 2;
      im.setPixelRgb(
        x,
        y,
        right ? 255 : 0,
        low ? 255 : 0,
        !right && !low ? 255 : 0,
      );
    }
  }
  return img.encodePng(im);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);
  tearDown(forgetTestPictures);

  group('the copy of the part that shows', () {
    test('is made once, the right way round, at its own size, with a soft '
        'copy', () async {
      final port = FakePort();
      final store = SlidePictureStore(port);
      // Top-left blue, top-right red, bottom-left green, bottom-right
      // yellow.
      final p = await store.keep(corners(200, 100));
      final turned = p.turned(1);
      expect(await store.makeShown(turned), isTrue);
      final copy = img.decodeImage(
        (await port.loadPictureFile(slidePictureFile(turned.shownId)))!,
      )!;
      expect(copy.width, 100);
      expect(copy.height, 200);
      // Turned right: what was bottom-left (green) is now top-left, and
      // what was top-left (blue) is top-right.
      final tl = copy.getPixel(5, 5), tr = copy.getPixel(94, 5);
      expect([tl.r, tl.g, tl.b], [0, 255, 0]);
      expect([tr.r, tr.g, tr.b], [0, 0, 255]);
      // PNG stays PNG.
      expect(
        (await port.loadPictureFile(slidePictureFile(turned.shownId)))![0],
        0x89,
      );
      expect(
        await port.loadPictureFile(slidePictureSoftFile(turned.shownId)),
        isNotNull,
      );
      // Cropped to its right half after the turn: the top of the picture
      // as it was added.
      final half = turned.copyWith(
        crop: (left: .5, top: 0, width: .5, height: 1),
      );
      await store.makeShown(half);
      final h = img.decodeImage(
        (await port.loadPictureFile(slidePictureFile(half.shownId)))!,
      )!;
      expect([h.width, h.height], [50, 200]);
      final px = h.getPixel(25, 5);
      expect([px.r, px.g, px.b], [0, 0, 255]);
      // Made once: asking again writes nothing.
      final files = (await port.pictureFiles()).length;
      await store.makeShown(half);
      expect((await port.pictureFiles()).length, files);
      // Nothing to make for a picture neither turned nor cropped, and
      // nothing can be made without its picture.
      expect(await store.makeShown(p), isTrue);
      final lost = SlidePicture(
        id: 'p0123456789abcdef',
        width: 10,
        height: 10,
        turn: 1,
      );
      expect(await store.makeShown(lost), isFalse);
    });

    test('the soft copy shown while a crop is chosen is held in memory '
        'only, and the screens find it', () async {
      final port = FakePort();
      final store = SlidePictureStore(port);
      final p = cropOf(await store.keep(churchPicture()));
      await store.softPreview(p);
      expect(
        SlidePictureImages.memory.containsKey(slidePictureSoftFile(p.shownId)),
        isTrue,
      );
      expect(
        await port.loadPictureFile(slidePictureSoftFile(p.shownId)),
        isNull,
      );
      final soft = SlidePictureImages.of(p.toJson(), soft: true)!;
      expect(
        (soft as MemoryImage).bytes,
        SlidePictureImages.memory[slidePictureSoftFile(p.shownId)],
      );
    });
  });

  group('what each kind of screen is sent', () {
    test('this computer\'s screens turn and crop the picture themselves; '
        'phones and web screens of any version get the copy', () async {
      final dir = Directory.systemTemp.createTempSync('crops');
      addTearDown(() => dir.deleteSync(recursive: true));
      final c = await open(_FolderPort(dir));
      final kept = await c.lyrics.pictures.keep(churchPicture());
      final p = cropOf(kept).copyWith(fit: 'fill', fx: .3);
      await c.lyrics.pictures.makeShown(p);
      await c.lyrics.save(
        LyricItem(id: 'f', kind: 'picture', title: 'Front', picture: p),
      );
      c.lyrics.show('f', 0);
      final second = c.lyrics.field(LyricTarget.second)!['pic'] as Map;
      expect(second['id'], kept.id);
      expect(second['turn'], 1);
      expect(second['crop'], p.toJson()['crop']);
      final sep = Platform.pathSeparator;
      expect(second['path'], '${dir.path}$sep${kept.id}.img');
      expect(second['softPath'], '${dir.path}$sep${p.shownId}-soft.img');
      expect(File(second['softPath'] as String).existsSync(), isTrue);
      for (final target in [LyricTarget.stage, LyricTarget.web]) {
        final pic = c.lyrics.field(target)!['pic'] as Map;
        expect(pic, p.shownJson(), reason: '$target');
        expect(pic['id'], p.shownId);
        expect(pic['fit'], 'fill');
        expect(pic.containsKey('crop'), isFalse);
      }
      // A web screen fetches the copy and its soft copy; the page draws it
      // as any picture.
      final image = c.web.server.lyricImage!;
      expect(await image('slide', p.shownId), isNotNull);
      expect(await image('slide', '${p.shownId}-soft'), isNotNull);
      expect(webLyrics(c.lyrics.field(LyricTarget.web)!)['pic'], p.shownJson());
    });

    test('a paired phone, of this version or an older one, is sent the copy '
        '(made then if it is not here yet)', () async {
      final c = await open();
      final kept = await c.lyrics.pictures.keep(churchPicture());
      final p = cropOf(kept);
      // Saved without the copy, as a restored library is before it is
      // made.
      await c.lyrics.save(
        LyricItem(id: 'f', kind: 'picture', title: 'Front', picture: p),
      );
      c.lyrics.show('f', 0);
      final data = {'lyrics': c.lyrics.field(LyricTarget.stage)};
      expect(snapshotPictureIds(data), {p.shownId});
      final wire = _Wire();
      final phone = PairPeer('a', 'Pulpit phone', 'stage', wire)
        ..features = {picturesFeature};
      await c.pairing.sendPictures(phone, data);
      expect(wire.got.single['id'], p.shownId);
      final sent = img.decodeImage(base64Decode(wire.got.single['data']))!;
      expect(sent.width / sent.height, closeTo(p.aspect, .02));
      // The phone keeps it and draws it as any picture.
      forgetTestPictures();
      c.pairing.receivePicture(wire.got.single);
      expect(SlidePictureImages.of(p.shownJson()), isNotNull);
      expect(SlidePictureImages.of(p.shownJson(), soft: true), isNotNull);
    });

    test('the copies are kept at the next start; one restored without its '
        'copy has it made', () async {
      final port = FakePort();
      final c = await open(port);
      final kept = await c.lyrics.pictures.keep(churchPicture());
      final p = cropOf(kept);
      await c.lyrics.save(
        LyricItem(id: 'f', kind: 'picture', title: 'Front', picture: p),
      );
      // Not made yet: the start makes it.
      await c.lyrics.loadPicture();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      for (var i = 0; i < 50; i++) {
        if (await port.loadPictureFile(slidePictureSoftFile(p.shownId)) !=
            null) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      final files = await port.pictureFiles();
      expect(files, contains(slidePictureFile(p.shownId)));
      expect(files, contains(slidePictureSoftFile(p.shownId)));
      // An older crop no item shows is removed; the one shown is kept.
      final old = kept.turned(2);
      await c.lyrics.pictures.makeShown(old);
      await c.lyrics.loadPicture();
      final now = await port.pictureFiles();
      expect(now, contains(slidePictureFile(p.shownId)));
      expect(now, isNot(contains(slidePictureFile(old.shownId))));
      expect(now, contains(slidePictureFile(kept.id)));
    });

    test('a backup carries the picture as it was added; a restore makes '
        'the copy before the screens need it', () async {
      final c = await open();
      final kept = await c.lyrics.pictures.keep(churchPicture());
      final p = cropOf(kept);
      await c.lyrics.save(
        LyricItem(id: 'f', kind: 'picture', title: 'Front', picture: p),
      );
      final raw = exportBackupWithPictures(
        c.state,
        c.now,
        pictures: await c.lyrics.pictures.base64For(c.state.lyrics.pictureIds),
      );
      expect((jsonDecode(raw.backup) as Map)['schemaVersion'], 22);
      expect(
        ((jsonDecode(raw.backup) as Map)['data'] as Map)['pictures'].keys,
        [kept.id],
      );
      forgetTestPictures();
      final other = await open();
      await other.act('end');
      expect(
        await other.restoreBackup(importBackup(raw.backup, other.now)),
        isTrue,
      );
      expect(other.lyrics.library.byId('f')!.picture, p);
      expect(
        await other.port.loadPictureFile(slidePictureSoftFile(p.shownId)),
        isNotNull,
      );
    });
  });

  group('on the stage', () {
    testWidgets('a turned, cropped picture with Fit and its soft sides, at '
        '16:9, 4:3 and on an upright phone', (t) async {
      final port = FakePort();
      final p = (await t.runAsync(() async {
        final store = SlidePictureStore(port);
        final p = cropOf(await store.keep(churchPicture()));
        await store.makeShown(p);
        return p;
      }))!;
      final front = item('front', 'Church front', p);
      for (final (size, name) in const [
        (Size(960, 540), '16x9'),
        (Size(720, 540), '4x3'),
        (Size(270, 480), 'upright-phone'),
      ]) {
        await show(t, screen(field(front)), size: size);
        expect(t.takeException(), isNull);
        // The part that shows, its own shape, in the middle.
        final r = drawn(t);
        final place = slidePicturePlace(
          p.aspect,
          size.width / size.height,
          fill: false,
        );
        expect(r.width, closeTo(place.width, .01));
        expect(r.height, closeTo(place.height, .01));
        expect(r.left, closeTo(place.left, .01));
        expect(r.top, closeTo(place.top, .01));
        // The soft sides are the part that shows, made once.
        final soft = t.widget<Image>(
          find.byKey(const ValueKey('slide-picture-soft')),
        );
        expect(
          (soft.image as MemoryImage).bytes,
          await port.loadPictureFile(slidePictureSoftFile(p.shownId)),
        );
        // A turn and a clip: no layer of its own.
        expect(find.byType(RotatedBox), findsOneWidget);
        final picture = find.byKey(const ValueKey('slide-picture-image'));
        for (final layer in [
          Opacity,
          BackdropFilter,
          ShaderMask,
          ColorFiltered,
        ]) {
          expect(
            find.descendant(of: picture, matching: find.byType(layer)),
            findsNothing,
          );
        }
        await expectLater(
          find.byType(StageSurface),
          matchesGoldenFile('../goldens/picture-crop-fit-$name.png'),
        );
      }
    });

    testWidgets('Fill covers the screen with the part that shows, the point '
        'kept in view', (t) async {
      final p = (await t.runAsync(() async {
        final store = SlidePictureStore(FakePort());
        return cropOf(
          await store.keep(churchPicture()),
        ).copyWith(fit: 'fill', fx: .2, fy: .8);
      }))!;
      final front = item('front', 'Church front', p);
      for (final size in const [Size(960, 540), Size(270, 480)]) {
        await show(t, screen(field(front)), size: size);
        final r = drawn(t);
        final place = slidePicturePlace(
          p.aspect,
          size.width / size.height,
          fill: true,
          fx: .2,
          fy: .8,
        );
        expect(r.left, closeTo(place.left, .01));
        expect(r.top, closeTo(place.top, .01));
        expect(r.width, closeTo(place.width, .01));
        expect(r.height, closeTo(place.height, .01));
        expect(find.byKey(const ValueKey('slide-picture-soft')), findsNothing);
      }
      await expectLater(
        find.byType(StageSurface),
        matchesGoldenFile('../goldens/picture-crop-fill-upright-phone.png'),
      );
    });
  });
}
