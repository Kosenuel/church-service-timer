import 'dart:convert';
import 'dart:typed_data';

import 'package:church_service_timer/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

// Pictures as slides and as the Standby screen in the data: how a picture
// is saved, the items and slides that show one, what an older screen is
// sent, and what an older version of the app is told. See
// docs/LYRICS-DESIGN.md, "Pictures as slides".

const epoch = Stamp(0, 1764460800000, 'boot');

final churchBytes = Uint8List.fromList(List.generate(300, (i) => i * 7 & 255));
final church = SlidePicture(
  id: slidePictureId(churchBytes),
  width: 1200,
  height: 800,
);
final front = LyricItem(
  id: 'front',
  kind: 'picture',
  title: 'Church front',
  picture: church,
);
final song = LyricItem(
  id: 'gif',
  kind: 'song',
  title: 'Great Is Thy Faithfulness',
  words: 'Great is Thy faithfulness',
);

void main() {
  group('a picture', () {
    test('its id is its file, the same picture twice is one file', () {
      expect(slidePictureIdValid(church.id), isTrue);
      expect(slidePictureId(churchBytes), church.id);
      expect(
        slidePictureId(Uint8List.fromList([...churchBytes, 1])),
        isNot(church.id),
      );
      expect(slidePictureIdValid('../etc/passwd'), isFalse);
      expect(slidePictureIdValid('P0123456789ABCDEF'), isFalse);
    });

    test('each choice is left out at its default', () {
      expect(church.toJson(), {'id': church.id, 'w': 1200, 'h': 800});
      final fill = church.copyWith(fit: 'fill', fx: .62, fy: .25);
      expect(fill.toJson(), {
        'id': church.id,
        'w': 1200,
        'h': 800,
        'fit': 'fill',
        'fx': .62,
        'fy': .25,
      });
      expect(SlidePicture.tryRead(fill.toJson()), fill);
      // The point matters with Fill only.
      expect(church.copyWith(fx: .1).toJson().containsKey('fx'), isFalse);
      expect(church.copyWith(sides: 'black').toJson()['sides'], 'black');
    });

    test('what is not a picture is not read as one', () {
      for (final bad in [
        null,
        'x',
        {'id': 'nope', 'w': 1, 'h': 1},
        {'id': church.id, 'w': 0, 'h': 10},
        {'id': church.id, 'w': '10', 'h': 10},
      ]) {
        expect(SlidePicture.tryRead(bad), isNull, reason: '$bad');
      }
      // An odd choice is the default.
      final odd = SlidePicture.tryRead({
        'id': church.id,
        'w': 10,
        'h': 10,
        'fit': 'stretch',
        'fx': 4,
      })!;
      expect(odd.fit, 'fit');
      expect(odd.fx, .5);
    });

    test('its shape in words, as the Library row says it', () {
      expect(slidePictureShape(1200, 800), 'wide (3:2)');
      expect(slidePictureShape(800, 1200), 'upright (2:3)');
      expect(slidePictureShape(1000, 1000), 'square');
      expect(slidePictureShape(1920, 1080), 'wide (16:9)');
      expect(slidePictureShape(1024, 768), 'wide (4:3)');
      expect(slidePictureShape(1000, 700), 'wide');
      expect(slidePictureShape(1080, 1920), 'upright (9:16)');
    });

    test('at most this size on its longer side, its shape kept', () {
      expect(slidePictureFitWithin(4000, 3000, 1920), (
        width: 1920,
        height: 1440,
      ));
      expect(slidePictureFitWithin(600, 400, 1920), (width: 600, height: 400));
      expect(slidePictureFitWithin(1000, 3000, 1280), (
        width: 427,
        height: 1280,
      ));
    });
  });

  group('a picture of the Library', () {
    test('one slide, its name for a screen that does not know pictures', () {
      final s = front.slides.single;
      expect(s.label, 'Picture');
      final sent = s.toJson();
      // What a 0.40 screen draws: an announcement with the name as its
      // title, never an empty slide.
      expect(sent['title'], 'Church front');
      expect(sent['pic'], church.toJson());
      expect(front.summary, 'Picture · wide (3:2)');
      expect(front.countFor('fill'), 1);
    });

    test('is saved and read back, and needs its picture', () {
      final back = LyricItem.fromJson(
        jsonDecode(jsonEncode(front.toJson())) as Json,
      );
      expect(back.sameAs(front), isTrue);
      expect(back.picture, church);
      expect(
        () => LyricItem(id: 'x', kind: 'picture', title: 'X').validate(),
        throwsA(isA<RuleError>()),
      );
      expect(
        () => song.copyWith(picture: church).validate(),
        throwsA(isA<RuleError>()),
      );
      expect(
        () => front.copyWith(title: '').validate(),
        throwsA(isA<RuleError>()),
      );
    });

    test('a search finds it by its name', () {
      expect(front.matches('church'), isTrue);
    });
  });

  group('a Picture with caption slide', () {
    LyricItem sermon(DeckSlide s) =>
        LyricItem(id: 's', kind: 'sermon', title: 'Our new hall', deck: [s]);

    test('the picture travels with the caption; an older screen reads the '
        'caption', () {
      final s = sermon(
        DeckSlide(layout: 'picture', heading: 'Opened in May', picture: church),
      ).slides.single;
      final sent = s.toJson();
      expect(sent['pic'], church.toJson());
      expect(sent['text'], 'Opened in May');
      expect(sent['deck']['caption'], 'Opened in May');
    });

    test('with no caption an older screen reads the sermon\'s title', () {
      final s = sermon(
        DeckSlide(layout: 'picture', picture: church),
      ).slides.single;
      expect(s.title, 'Our new hall');
      expect(s.pic, church);
    });

    test('with no picture chosen it is as before: the caption alone', () {
      final s = sermon(
        const DeckSlide(layout: 'picture', heading: 'Opened in May'),
      ).slides.single;
      expect(s.toJson().containsKey('pic'), isFalse);
      expect(s.title, '');
    });

    test('its picture is kept through a change of layout and saving', () {
      final d = DeckSlide(layout: 'picture', heading: 'Hall', picture: church);
      expect(d.withLayout('text').picture, church);
      expect(d.withLayout('text').withLayout('picture').picture, church);
      final back = DeckSlide.fromJson(
        jsonDecode(jsonEncode(d.toJson())) as Json,
      );
      expect(back, d);
      expect(d.blank, isFalse);
      expect(const DeckSlide(layout: 'picture').blank, isTrue);
    });
  });

  group('the Standby picture', () {
    test('is saved with the look, left out while there is none', () {
      const plain = LyricsLook();
      expect(plain.toJson().containsKey('standbyPicture'), isFalse);
      final look = plain.copyWith(
        standby: 'picture',
        panic: 'picture',
        standbyPicture: church,
        standbyPictureName: 'Church front',
      );
      final back = LyricsLook.fromJson(
        jsonDecode(jsonEncode(look.toJson())) as Json,
      );
      expect(back.standby, 'picture');
      expect(back.panic, 'picture');
      expect(back.standbyPicture, church);
      expect(back.standbyPictureName, 'Church front');
      expect(look.copyWith(clearStandbyPicture: true).standbyPicture, isNull);
    });

    test('a screen is sent it as Welcome with the picture', () {
      final slide = standbyAsSlide({
        'kind': 'welcome',
        'church': 'Grace Chapel',
        'pic': church.toJson(),
        'bg': 'mountain_dusk',
      });
      expect(slide['pic'], church.toJson());
      expect(slide['title'], 'Welcome to');
      expect(slide['text'], 'Grace Chapel');
    });
  });

  group('older versions of the app', () {
    test('without pictures, nothing changes', () {
      final a = AppState.fresh(epoch)..lyrics = LyricsLibrary(items: [song]);
      expect(a.lyrics.usesPictures, isFalse);
      expect(a.toJson()['version'], 19);
      final raw = jsonDecode(exportBackup(a, epoch)) as Json;
      expect(raw['schemaVersion'], 12);
      expect((raw['data'] as Json).containsKey('pictures'), isFalse);
      expect(
        (jsonDecode(exportLibraryFile([song], 1)) as Json)['schemaVersion'],
        1,
      );
    });

    final uses = {
      'a picture of the Library': LyricsLibrary(items: [song, front]),
      'a Picture with caption slide with its picture': LyricsLibrary(
        items: [
          LyricItem(
            id: 's',
            kind: 'sermon',
            title: 'Hall',
            deck: [DeckSlide(layout: 'picture', picture: church)],
          ),
        ],
      ),
      'the Standby picture': LyricsLibrary(
        items: [song],
        look: LyricsLook(standbyPicture: church),
      ),
      'Picture chosen for Standby': LyricsLibrary(
        items: [song],
        look: const LyricsLook(standby: 'picture'),
      ),
      'Picture chosen for Panic': LyricsLibrary(
        items: [song],
        look: const LyricsLook(panic: 'picture'),
      ),
    };
    for (final e in uses.entries) {
      test('${e.key} makes the saved state and a backup newer', () {
        final a = AppState.fresh(epoch)..lyrics = e.value;
        // The templates' version reads saved state up to 22 and backups up
        // to 17: each refuses these and keeps what it has.
        expect(a.toJson()['version'], 23);
        expect(
          (jsonDecode(exportBackup(a, epoch)) as Json)['schemaVersion'],
          18,
        );
        final back = AppState.fromJson(
          jsonDecode(jsonEncode(a.toJson())) as Json,
          now: epoch,
        );
        expect(back.lyrics.usesPictures, isTrue);
      });
    }

    test('a picture item makes a library file newer, and carries its file', () {
      final file = exportLibraryFile(
        [song, front],
        1,
        pictures: {
          church.id: base64Encode(churchBytes),
          // One no item shows is not carried.
          'p0000000000000000': base64Encode([1, 2, 3]),
        },
      );
      final j = jsonDecode(file) as Json;
      expect(j['schemaVersion'], 4);
      expect((j['pictures'] as Json).keys, [church.id]);
      final read = readLibraryFile(file);
      expect(read.items.last.picture, church);
      expect(read.pictures[church.id], churchBytes);
      // Ticked rows without pictures: as before.
      expect(
        (jsonDecode(exportLibraryFile([song], 1)) as Json)['schemaVersion'],
        1,
      );
    });

    test('a backup carries the pictures the library shows, and a restore '
        'hands them over', () {
      final a = AppState.fresh(epoch)
        ..lyrics = LyricsLibrary(
          items: [song, front],
          look: LyricsLook(standbyPicture: church),
        );
      expect(a.lyrics.pictureIds, {church.id});
      final raw = exportBackup(
        a,
        epoch,
        pictures: {
          church.id: base64Encode(churchBytes),
          'p0000000000000000': base64Encode([1, 2, 3]),
        },
      );
      final data = (jsonDecode(raw) as Json)['data'] as Json;
      expect((data['pictures'] as Json).keys, [church.id]);
      final restored = importBackup(raw, epoch);
      expect(restored.restoredPictures[church.id], churchBytes);
      expect(restored.lyrics.byId('front')!.picture, church);
      expect(restored.lyrics.look.standbyPicture, church);
      // Never saved: the pictures are files.
      expect(
        jsonEncode(restored.toJson()).contains(base64Encode(churchBytes)),
        isFalse,
      );
    });

    test('a backup leaves out the pictures that do not fit, smallest kept '
        'first', () {
      final a = AppState.fresh(epoch)..lyrics = LyricsLibrary(items: [front]);
      final big = 'A' * (backupLimitBytes - 1000);
      final made = exportBackupWithPictures(
        a,
        epoch,
        pictures: {church.id: big},
      );
      expect(made.leftOut, 1);
      expect(made.backup.length, lessThan(backupLimitBytes));
      final fit = slidePicturesWithin({'a': 'x' * 10, 'b': 'y' * 100}, 60);
      expect(fit.kept.keys, ['a']);
      expect(fit.leftOut, 1);
    });

    test('a picture of an odd id or that is not base64 is left out', () {
      final read = readSlidePictures({
        church.id: base64Encode(churchBytes),
        'nope': base64Encode([1]),
        'p1111111111111111': '%%%',
      });
      expect(read.keys, [church.id]);
    });

    test('earlier versions keep their pictures', () {
      final history = const LyricHistory().recorded(front);
      expect(history.pictureIds, {church.id});
    });
  });
}
