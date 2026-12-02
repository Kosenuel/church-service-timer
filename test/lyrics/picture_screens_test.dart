import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/slide_pictures.dart';
import 'package:church_service_timer/pairing/pairing.dart';
import 'package:church_service_timer/web_stage/web_stage_server.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/pictures.dart';

// Pictures on every kind of screen: what this computer's second screen,
// paired phones and web screens are sent, how the picture files travel,
// the Standby picture and Panic, and what a screen of an older version
// gets. See docs/LYRICS-DESIGN.md, "Pictures as slides".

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
  await c.commit((draft, _) => draft.churchName = 'Grace Chapel Kampala');
  return c;
}

/// Keeps the church picture and saves a picture item of it.
Future<SlidePicture> addChurch(
  AppController c, {
  String fit = 'fit',
  Uint8List? bytes,
}) async {
  final p = (await c.lyrics.pictures.keep(
    bytes ?? churchPicture(),
  )).copyWith(fit: fit);
  await c.lyrics.save(
    LyricItem(id: 'front', kind: 'picture', title: 'Church front', picture: p),
  );
  return p;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(forgetTestPictures);

  group('a picture of the Library on the screens', () {
    test('every kind of screen is sent the picture and its name', () async {
      final c = await open();
      final p = await addChurch(c, fit: 'fill');
      c.lyrics.show('front', 0);
      for (final target in LyricTarget.values) {
        final f = c.lyrics.field(target)!;
        expect(f['pic'], containsPair('id', p.id), reason: '$target');
        expect(f['pic']['fit'], 'fill');
        // What a screen of an older version draws.
        expect(f['kind'], 'announcement');
        expect(f['title'], 'Church front');
      }
      expect(c.lyrics.statusLine, 'Church front · Picture');
      expect(c.lyrics.shownPicture, p);
      // Black hides it.
      c.lyrics.toggleBlack();
      expect(c.lyrics.field(LyricTarget.second)!.containsKey('pic'), isFalse);
      expect(c.lyrics.shownPicture, isNull);
    });

    test(
      'this computer\'s second screen is told where the files are',
      () async {
        final dir = Directory.systemTemp.createTempSync('pictures');
        addTearDown(() => dir.deleteSync(recursive: true));
        final c = await open(_FolderPort(dir));
        final p = await addChurch(c);
        c.lyrics.show('front', 0);
        final second = c.lyrics.field(LyricTarget.second)!['pic'] as Map;
        expect(
          second['path'],
          '${dir.path}${Platform.pathSeparator}${p.id}.img',
        );
        expect(File(second['path'] as String).existsSync(), isTrue);
        expect(File(second['softPath'] as String).existsSync(), isTrue);
        // Others are never told a path on this computer.
        for (final t in [LyricTarget.web, LyricTarget.stage]) {
          expect(c.lyrics.field(t)!['pic'].containsKey('path'), isFalse);
        }
      },
    );

    test(
      'Shape on the screens changes the item, and so every screen',
      () async {
        final c = await open();
        final p = await addChurch(c);
        c.lyrics.show('front', 0);
        await c.lyrics.setShownPicture(
          p.copyWith(fit: 'fill', fx: .62, fy: .25),
        );
        final saved = c.lyrics.library.byId('front')!.picture!;
        expect(saved.fit, 'fill');
        expect(saved.fx, .62);
        expect(c.lyrics.field(LyricTarget.web)!['pic']['fx'], .62);
        // The slide is still up.
        expect(c.lyrics.slide, isNotNull);
      },
    );

    test(
      'a Picture with caption slide of a sermon is changed in place',
      () async {
        final c = await open();
        final p = await c.lyrics.pictures.keep(churchPicture());
        await c.lyrics.save(
          LyricItem(
            id: 'hall',
            kind: 'sermon',
            title: 'Our hall',
            deck: [
              const DeckSlide(layout: 'title', heading: 'Our hall'),
              DeckSlide(
                layout: 'picture',
                heading: 'Opened in May',
                picture: p,
              ),
            ],
          ),
        );
        c.lyrics.show('hall', 1);
        expect(c.lyrics.shownPicture, p);
        await c.lyrics.setShownPicture(p.copyWith(sides: 'black'));
        expect(c.lyrics.library.byId('hall')!.deck[1].picture!.sides, 'black');
        expect(c.lyrics.library.byId('hall')!.deck[1].heading, 'Opened in May');
      },
    );
  });

  group('the Standby picture and Panic', () {
    test('Standby Picture goes as Welcome with the picture', () async {
      final c = await open();
      final p = await c.lyrics.pictures.keep(posterPicture());
      await c.lyrics.setLook(
        c.lyrics.look.copyWith(standby: 'picture', standbyPicture: p),
      );
      c.lyrics.showStandby();
      expect(c.lyrics.standbyKind, 'picture');
      for (final target in LyricTarget.values) {
        final s = c.lyrics.standbyField(target)!;
        // A screen of an older version shows Welcome, never nothing.
        expect(s['kind'], 'welcome');
        expect(s['church'], 'Grace Chapel Kampala');
        expect(s['pic']['id'], p.id);
      }
      // The web page gets it as a slide with the picture.
      final web = webStandby(c.webStageSnapshot());
      expect(web['lyrics']['pic']['id'], p.id);
      expect(webLyrics(web['lyrics'] as Map)['pic']['id'], p.id);
    });

    test(
      'with no picture chosen, Picture shows what Automatic would',
      () async {
        final c = await open();
        await c.lyrics.setLook(
          c.lyrics.look.copyWith(standby: 'picture', panic: 'picture'),
        );
        expect(c.lyrics.standbyShown('picture'), 'welcome');
        expect(c.lyrics.panicShown('picture'), 'welcome');
        expect(c.lyrics.panicAvailable('picture'), isFalse);
        c.lyrics.setSermonTitle('The Good Shepherd');
        expect(c.lyrics.panicShown('picture'), 'sermon');
        c.lyrics.panic();
        expect(c.lyrics.standbyField(LyricTarget.stage)!['kind'], 'sermon');
        expect(
          c.lyrics.standbyField(LyricTarget.stage)!.containsKey('pic'),
          isFalse,
        );
      },
    );

    test('Panic can show the Standby picture', () async {
      final c = await open();
      final p = await c.lyrics.pictures.keep(posterPicture());
      await c.lyrics.setLook(
        c.lyrics.look.copyWith(panic: 'picture', standbyPicture: p),
      );
      await addChurch(c);
      c.lyrics.show('front', 0);
      c.lyrics.panic();
      expect(c.lyrics.panicking, isTrue);
      final s = c.lyrics.standbyField(LyricTarget.second)!;
      expect(s['pic']['id'], p.id);
      expect(c.lyrics.field(LyricTarget.second), isNull);
    });
  });

  group('web screens', () {
    test('are sent the picture checked, and fetch only pictures the '
        'library shows', () async {
      final c = await open();
      final p = await addChurch(c, fit: 'fill');
      c.lyrics.show('front', 0);
      final l = webLyrics(c.lyrics.field(LyricTarget.web)!);
      expect(l['pic'], p.toJson());
      expect(l['title'], 'Church front');
      // Anything else in the field is left out.
      expect(
        webLyrics({
          'pic': {'id': '../x', 'w': 1, 'h': 1},
        }).containsKey('pic'),
        isFalse,
      );
      final image = c.web.server.lyricImage!;
      expect(await image('slide', p.id), isNotNull);
      expect(await image('slide', '${p.id}-soft'), isNotNull);
      expect(await image('slide', 'p0000000000000000'), isNull);
    });
  });

  group('paired phones and tablets', () {
    test('a phone that keeps pictures is sent each one once, before the '
        'picture of the screen; an older one never', () async {
      final c = await open();
      final p = await addChurch(c);
      c.lyrics.show('front', 0);
      final data = {'lyrics': c.lyrics.field(LyricTarget.stage)};
      expect(snapshotPictureIds(data), {p.id});
      final hub = c.pairing;
      final newer = _Wire(), older = _Wire();
      final phone = PairPeer('a', 'Pulpit phone', 'stage', newer)
        ..features = {picturesFeature};
      final old = PairPeer('b', 'Old phone', 'stage', older);
      await hub.sendPictures(phone, data);
      await hub.sendPictures(phone, data);
      await hub.sendPictures(old, data);
      expect(newer.got, hasLength(1));
      expect(newer.got.single['type'], 'picture');
      expect(newer.got.single['id'], p.id);
      expect(older.got, isEmpty);
      // One pairing message holds it.
      expect(
        utf8.encode(jsonEncode(newer.got.single)).length,
        lessThan(512000 - 2000),
      );
      // The phone keeps it and draws it.
      forgetTestPictures();
      hub.receivePicture(newer.got.single);
      expect(SlidePictureImages.received(p.id), isTrue);
      expect(SlidePictureImages.of(p.toJson()), isNotNull);
      expect(SlidePictureImages.of(p.toJson(), soft: true), isNotNull);
      // Something that is not a picture is ignored.
      hub.receivePicture({'type': 'picture', 'id': '../x', 'data': 'AA=='});
      expect(SlidePictureImages.received('../x'), isFalse);
    });

    test(
      'a picture too large for one message is sent as a smaller copy',
      () async {
        final c = await open();
        final big = plainPicture(1920, 1280);
        expect(base64Encode(big).length, greaterThan(slidePicturePairLimit));
        final p = await addChurch(c, bytes: big);
        final copy = (await c.lyrics.pictures.pairCopy(p.id))!;
        expect(
          (copy['data'] as String).length,
          lessThanOrEqualTo(slidePicturePairLimit),
        );
        expect(copy['soft'], isA<String>());
      },
    );

    test('a phone keeps the most recent pictures only', () {
      for (var i = 0; i < 15; i++) {
        SlidePictureImages.receive(
          'p${i.toRadixString(16).padLeft(16, '0')}',
          Uint8List(1),
          null,
        );
      }
      expect(SlidePictureImages.received('p0000000000000000'), isFalse);
      expect(SlidePictureImages.received('p000000000000000e'), isTrue);
    });
  });

  group('the files', () {
    test('the same picture added twice is one file; a heavy one is said to '
        'be', () async {
      final c = await open();
      final a = await c.lyrics.pictures.keep(churchPicture());
      final b = await c.lyrics.pictures.keep(churchPicture());
      expect(a.id, b.id);
      final files = await c.port.pictureFiles();
      expect(files.where((f) => f.startsWith(a.id)), hasLength(2));
      final heavy = await c.lyrics.pictures.addPicked({
        'data': base64Encode(plainPicture(900, 700, png: true, noise: true)),
        'name': 'Poster',
        'sourceWidth': 5600,
        'sourceHeight': 4000,
        'sourceBytes': 14000000,
      });
      expect(heavy.heavy, isTrue);
      expect(heavy.png, isTrue);
      expect(heavy.name, 'Poster');
      final light = await c.lyrics.pictures.lighter(heavy.picture);
      expect(light.bytes, lessThan(heavy.bytes));
      expect(light.picture.id, isNot(heavy.picture.id));
      expect(light.picture.width, heavy.picture.width);
    });

    test('a picture nothing shows any more is removed at the next start; '
        'earlier versions keep theirs', () async {
      final port = FakePort();
      final c = await open(port);
      final kept = await addChurch(c);
      final old = await c.lyrics.pictures.keep(pastorPicture());
      final gone = await c.lyrics.pictures.keep(posterPicture());
      await c.lyrics.save(
        LyricItem(id: 'p', kind: 'picture', title: 'Pastor', picture: old),
      );
      // Pastor is changed to the poster and back: both are in its earlier
      // versions; the church is in the library.
      await c.lyrics.save(c.lyrics.library.byId('p')!.copyWith(picture: gone));
      await c.lyrics.save(c.lyrics.library.byId('p')!.copyWith(picture: old));
      final unused = await c.lyrics.pictures.keep(plainPicture(40, 30));
      await c.lyrics.pictures.load(
        keep: {
          ...c.lyrics.library.pictureIds,
          ...c.state.lyricHistory.pictureIds,
        },
      );
      final files = (await port.pictureFiles()).join(' ');
      for (final p in [kept, old, gone]) {
        expect(files, contains(p.id));
      }
      expect(files, isNot(contains(unused.id)));
    });

    test(
      'a backup carries the pictures and a restore puts them back',
      () async {
        final c = await open();
        final p = await addChurch(c);
        final pictures = await c.lyrics.pictures.base64For(
          c.state.lyrics.pictureIds,
        );
        final raw = exportBackupWithPictures(
          c.state,
          c.now,
          pictures: pictures,
        );
        expect(raw.leftOut, 0);
        // Another device, with none of the files.
        forgetTestPictures();
        final other = await open();
        await other.act('end');
        final restored = importBackup(raw.backup, other.now);
        expect(await other.restoreBackup(restored), isTrue);
        expect(other.lyrics.library.byId('front')!.picture, p);
        expect(
          await other.port.loadPictureFile(slidePictureFile(p.id)),
          isNotNull,
        );
        expect(
          await other.port.loadPictureFile(slidePictureSoftFile(p.id)),
          isNotNull,
        );
      },
    );
  });
}
