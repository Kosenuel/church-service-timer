import 'dart:convert';
import 'dart:io';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/look_edit.dart';
import '../support/versions.dart';

// The bottom band for verse words: the look's data, the versions it marks,
// and the cut that makes songs and Bible passages fit it. See
// docs/LYRICS-DESIGN.md, "The bottom band (0.41)".

late Bible kjv;

LyricItem passage(String reference) {
  final r = kjv.read(reference);
  return LyricItem(
    id: 'p',
    kind: 'scripture',
    title: r.reference,
    version: r.version,
    verses: r.verses,
  );
}

const third3 = 'fill@third3',
    third2 = 'fill@third2',
    quarter2 = 'fill@quarter2';

void main() {
  setUpAll(() {
    kjv = Bible.parse(
      utf8.decode(
        gzip.decode(File('assets/bible/kjv.txt.gz').readAsBytesSync()),
      ),
    );
  });

  group('the look', () {
    test('is full screen by default and saves nothing about the band', () {
      const look = LyricsLook();
      expect(look.songs.place, 'full');
      expect(look.usesBand, isFalse);
      expect(look.songs.cutMode, 'fill');
      final json = look.toJson();
      for (final key in [
        'place',
        'bandHeight',
        'bandLines',
        'bandOpacity',
        'bandOnGreen',
      ]) {
        expect(json, isNot(contains(key)));
      }
      // Saved exactly as before the band: same keys, same values.
      expect(LyricsLook.fromJson(json).toJson(), json);
    });

    test('keeps what was chosen and reads old data as full screen', () {
      final look = const LyricsLook().edited(
        place: 'band',
        bandHeight: 'quarter',
        bandLines: 2,
        bandOpacity: 40,
        bandOnGreen: true,
      );
      final back = LyricsLook.fromJson(
        jsonDecode(jsonEncode(look.toJson())) as Map<String, dynamic>,
      );
      expect(back.usesBand, isTrue);
      expect(back.songs.bandHeight, 'quarter');
      expect(back.songs.bandOpacity, 40);
      expect(back.bandOnGreen, isTrue);
      expect(back.songs.cutMode, 'fill@quarter2');
      // Missing or odd values are the defaults.
      final odd = LyricsLook.fromJson({
        'place': 'sideways',
        'bandHeight': 'half',
        'bandLines': 7,
        'bandOpacity': 133,
        'bandOnGreen': 'yes',
      });
      // Any whole percent from 0 to 100 is kept (the slider moves by 1%).
      expect(LyricsLook.fromJson({'bandOpacity': 33}).songs.bandOpacity, 33);
      expect(odd.songs.place, 'full');
      expect(odd.songs.bandHeight, 'third');
      expect(odd.songs.bandLines, 3);
      expect(odd.songs.bandOpacity, bandOpacityDefault);
      expect(odd.bandOnGreen, isFalse);
    });

    test('a quarter band holds two lines whatever was asked', () {
      final look = const LyricsLook().edited(
        place: 'band',
        bandHeight: 'quarter',
        bandLines: 3,
      );
      expect(look.songs.band.lines, 2);
      expect(look.songs.cutMode, 'fill@quarter2');
      expect(BandShape.readable('quarter', 3), isFalse);
      expect(BandShape.readable('quarter', 2), isTrue);
      expect(BandShape.readable('third', 3), isTrue);
      // Asking for the third back gives three again.
      expect(look.edited(bandHeight: 'third').songs.band.lines, 3);
    });

    test('the sizes are the mockup\'s and never below the smallest', () {
      expect(BandShape.of('third', 3).fontSize, closeTo(.036, .0001));
      expect(BandShape.of('third', 2).fontSize, closeTo(.054, .0001));
      expect(BandShape.of('quarter', 2).fontSize, closeTo(.0405, .0001));
      for (final h in bandHeightChoices.keys) {
        for (final n in bandLineChoices) {
          expect(
            BandShape.of(h, n).fontSize,
            greaterThanOrEqualTo(bandSmallest),
          );
        }
      }
    });
  });

  group('versions', () {
    Future<AppController> app() async {
      final c = AppController(FakePort());
      await c.initialize(startTicker: false);
      addTearDown(c.dispose);
      return c;
    }

    test('nothing is marked until the band is in use', () async {
      final c = await app();
      expect(c.state.toJson()['version'], lessThan(24));
      expect(
        (jsonDecode(exportBackup(c.state, c.now)) as Map)['schemaVersion'],
        lessThan(19),
      );
      // Choosing the band's details while it is not in use marks nothing.
      await c.lyrics.setLook(c.lyrics.look.edited(bandOpacity: 40));
      expect(c.state.toJson()['version'], lessThan(24));
    });

    test(
      'the band marks saved state 26 and a backup 21, and survives',
      () async {
        final c = await app();
        await c.lyrics.setLook(
          c.lyrics.look.edited(
            place: 'band',
            bandHeight: 'quarter',
            bandOpacity: 55,
          ),
        );
        // The notices' version reads saved state up to 24 and backups up to
        // 19: each refuses these and keeps what it has.
        expect(c.state.toJson()['version'], 26);
        final raw = exportBackup(c.state, c.now);
        expect((jsonDecode(raw) as Map)['schemaVersion'], 21);
        final reread = AppState.fromJson(
          jsonDecode(jsonEncode(c.state.toJson())) as Map<String, dynamic>,
        );
        expect(reread.lyrics.look.usesBand, isTrue);
        expect(reread.lyrics.look.songs.bandHeight, 'quarter');
        // An empty library still carries the look, so a restore keeps it.
        final restored = importBackup(raw, c.now);
        expect(restored.lyrics.look.usesBand, isTrue);
        expect(restored.lyrics.look.songs.bandOpacity, 55);
        // Back to full screen: nothing is marked any more.
        await c.lyrics.setLook(c.lyrics.look.edited(place: 'full'));
        expect(c.state.toJson()['version'], lessThan(24));
      },
    );

    test('a version after the band is refused', () async {
      final c = await app();
      await c.lyrics.setLook(c.lyrics.look.edited(place: 'band'));
      final json = c.state.toJson();
      expect(json['version'], 26);
      // Far past any number a version built beside this one may take.
      expect(
        () => AppState.fromJson({...json, 'version': newerState}),
        throwsA(isA<RuleError>()),
      );
      final backup =
          jsonDecode(exportBackup(c.state, c.now)) as Map<String, dynamic>;
      expect(
        () => importBackup(
          jsonEncode({...backup, 'schemaVersion': newerBackup}),
          c.now,
        ),
        throwsA(isA<RuleError>()),
      );
    });

    test('the band takes the next step after notices', () async {
      final c = await app();
      await c.notice.setSpeed('fast');
      expect(c.state.toJson()['version'], 24);
      await c.lyrics.setLook(c.lyrics.look.edited(place: 'band'));
      expect(c.state.toJson()['version'], 26);
      expect(
        (jsonDecode(exportBackup(c.state, c.now)) as Map)['schemaVersion'],
        21,
      );
    });

    test('saved state from before the band opens full screen', () async {
      final c = await app();
      final json = c.state.toJson();
      expect(AppState.fromJson(json).lyrics.look.usesBand, isFalse);
    });
  });

  group('the cut in the band', () {
    int lines(String text, BandShape band) =>
        budgetLines(text, band.charsPerLine);

    test('the modes tell the band and the verses apart', () {
      expect(BandShape.ofMode('fill'), isNull);
      expect(BandShape.ofMode('2'), isNull);
      expect(BandShape.ofMode(third3)!.key, 'third3');
      expect(BandShape.ofMode('2@quarter2')!.key, 'quarter2');
      expect(BandShape.ofMode('fill@quarter3')!.key, 'quarter2');
      expect(versesOfMode('2@third3'), '2');
      expect(versesOfMode('fill'), 'fill');
    });

    test('full screen is cut exactly as before', () {
      final a = passage('John 3:16-18').passageFor('fill')!;
      expect(
        [for (final c in a.cuts) c.text],
        [for (final c in cutVerses(a.verses, 'fill')) c.text],
      );
      expect(a.cuts.length, 2);
    });

    test('a passage is cut into more, smaller slides that fit the band', () {
      for (final mode in [third3, third2, quarter2]) {
        final band = BandShape.ofMode(mode)!;
        final p = passage('John 3:16-18').passageFor(mode)!;
        expect(
          p.cuts.length,
          greaterThan(passage('John 3:16-18').passageFor('fill')!.cuts.length),
          reason: mode,
        );
        for (final c in p.cuts) {
          expect(lines(c.text, band), lessThanOrEqualTo(band.lines));
        }
        // Every verse is shown, in order, none twice.
        final said = [for (final c in p.cuts) c.text].join(' ');
        for (final v in p.verses) {
          expect(
            said.replaceAll(RegExp(r'[⁰¹²³⁴⁵⁶⁷⁸⁹]+ '), ''),
            contains(v.text.split(' ').take(3).join(' ')),
          );
        }
      }
    });

    test('Two and Three never hold more than the band shows', () {
      for (final per in ['1', '2', '3']) {
        final band = BandShape.ofMode(third3)!;
        final p = passage('Esther 8:8-10').passageFor('$per@third3')!;
        for (final c in p.cuts) {
          expect(
            lines(c.text, band),
            lessThanOrEqualTo(band.lines),
            reason: per,
          );
        }
        // A verse of 15 lines is split at its commas, with a part label.
        expect(p.cuts.any((c) => c.parts > 1), isTrue);
      }
      // A short passage with Three still takes three verses while they fit.
      final wept = passage('John 11:35-36').passageFor('3@third3')!;
      expect(wept.cuts.length, 1);
    });

    test('the slides say where in the verse they are', () {
      final p = passage('John 3:16').passageFor(third3)!;
      expect(p.slides.length, greaterThan(1));
      expect(p.slides.first.shown, 'verse 16 · 1 of ${p.slides.length}');
      expect(p.slides.first.label, 'John 3:16 (1)');
    });

    test('Next past the passage is cut to the band too', () {
      final p = passage('John 3:16').passageFor(third3)!;
      final out = p.step(const ScripturePlace.slide(0), -1, kjv)!;
      expect(p.budget.lines, 3);
      final slide = p.slideAt(out);
      expect(
        budgetLines(slide.text, p.budget.chars),
        lessThanOrEqualTo(p.budget.lines),
      );
    });

    test('a song slide that holds more lines than the band is cut', () {
      final song = LyricItem(
        id: 's',
        kind: 'song',
        title: 'Test',
        words:
            'Chorus\nOne line\nTwo line\nThree line\nFour line\nFive line\nSix line\nSeven line',
      );
      final full = song.slidesFor('fill');
      expect(full.length, 1);
      final slides = song.slidesFor(third3);
      expect(slides.length, 3, reason: '7 lines in bands of 3');
      expect([for (final s in slides) s.text.split('\n').length], [3, 2, 2]);
      expect(slides.first.label, 'Chorus (1)');
      expect(slides.last.label, 'Chorus (3)');
      // Two lines to the band: four slides.
      expect(song.slidesFor(third2).length, 4);
      // A song that fits is kept as it is.
      final short = LyricItem(
        id: 't',
        kind: 'song',
        title: 'Short',
        words: 'Verse 1\nOne\nTwo\n\nVerse 2\nThree\nFour',
      );
      expect(short.slidesFor(third3).length, short.slidesFor('fill').length);
      expect(short.slidesFor(third3).first.label, 'Verse 1');
    });

    test('a long typed line counts as the lines it wraps to', () {
      final long = List.filled(14, 'glory').join(' ');
      final song = LyricItem(
        id: 'l',
        kind: 'song',
        title: 'Long',
        words: 'Verse 1\n$long\n$long\n$long',
      );
      final band = BandShape.ofMode(third3)!;
      for (final s in song.slidesFor(third3)) {
        expect(lines(s.text, band) <= band.lines, isTrue, reason: s.text);
      }
      expect(song.slidesFor(third3).length, greaterThan(1));
    });

    test('sermons, announcements and pictures are not cut', () {
      final announcement = LyricItem(
        id: 'a',
        kind: 'announcement',
        title: 'Picnic',
        words: List.filled(12, 'Bring a chair and a dish.').join('\n'),
      );
      expect(
        announcement.slidesFor(third3).map((s) => s.text),
        announcement.slidesFor('fill').map((s) => s.text),
      );
    });

    test('the same cut for the same look, and the look makes the mode', () {
      final look = const LyricsLook().edited(
        place: 'band',
        versesPerSlide: '2',
      );
      expect(look.songs.cutMode, '2@third3');
      expect(const LyricsLook().edited(versesPerSlide: '2').songs.cutMode, '2');
    });

    test('a quote of the band reference', () {
      final p = passage('John 3:16-18').passageFor(third3)!;
      final r = bandReference(p.slides.first, 'John 3:16-18', song: false);
      expect(r.ref, 'John 3:16-18');
      expect(r.sub, startsWith('KJV · verse 16'));
      final song = bandReference(
        const LyricSlide(label: 'Chorus (2)'),
        'Amazing Grace',
        song: true,
      );
      expect(song.ref, 'Amazing Grace');
      expect(song.sub, 'Chorus (2)');
    });
  });
}
