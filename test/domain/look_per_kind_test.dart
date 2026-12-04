import 'dart:convert';
import 'dart:io';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/web_stage/web_stage_server.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/versions.dart';

/// A look for songs and another for Bible passages: which look each thing
/// is drawn and cut with, what turning the switch on and off does, what
/// every kind of screen is sent, and saved state and backups. See
/// docs/LYRICS-DESIGN.md, "A look for songs and another for Bible
/// passages".
late Bible kjv;

class PhotoPort extends FakePort {
  String? photo;
  @override
  Future<String?> pickChurchPhoto() async => photo;
}

LyricItem passage(String reference, {String id = 'p'}) {
  final r = kjv.read(reference);
  return LyricItem(
    id: id,
    kind: 'scripture',
    title: r.reference,
    version: r.version,
    verses: r.verses,
  );
}

final song = LyricItem(
  id: 'grace',
  kind: 'song',
  title: 'Amazing Grace',
  words:
      'Verse 1\n’Twas grace that taught my heart to fear,\nAnd grace my fears relieved;\nHow precious did that grace appear\nThe hour I first believed.\n\nVerse 2\nThrough many dangers, toils and snares,\nI have already come;\n’Tis grace hath brought me safe thus far,\nAnd grace will lead me home.',
);

final announcement = LyricItem(
  id: 'camp',
  kind: 'announcement',
  title: 'Youth camp',
  words: 'Sign up at the welcome desk.',
);

/// A sermon of a title slide, a Bible passage slide and a text slide that
/// chose its own background.
LyricItem sermon() => LyricItem(
  id: 'sermon',
  kind: 'sermon',
  title: 'The Good Shepherd',
  by: 'Pastor Samuel',
  deck: [
    const DeckSlide(layout: 'title', heading: 'The Good Shepherd'),
    DeckSlide.verse(passage('John 10:11-14')),
    const DeckSlide(
      layout: 'text',
      heading: 'Sign up',
      text: 'At the desk.',
      look: DeckLook(background: 'sunrise'),
    ),
  ],
);

/// Songs on a photo, full screen; Bible passages on Midnight, smaller,
/// left, less dim, no shadow, in a bottom band, two verses a slide.
const songsLook = KindLook(background: 'photo:candle', dim: 40);
const bibleLook = KindLook(
  background: 'midnight',
  dim: 20,
  size: 's',
  align: 'left',
  shadow: false,
  place: 'band',
  bandOpacity: 60,
  versesPerSlide: '2',
);
const split = LyricsLook(songs: songsLook, bible: bibleLook, perKind: true);

Future<AppController> app({LyricsLook look = split}) async {
  final c = AppController(FakePort());
  await c.initialize(startTicker: false);
  addTearDown(c.dispose);
  BibleLibrary.adopt(kjv);
  await c.act(
    'load',
    value: Timeline('Sunday', const [
      Segment('Worship', 20),
    ], DisplaySettings()),
  );
  await c.act('start');
  for (final i in [song, announcement, sermon(), passage('John 3:16-21')]) {
    await c.lyrics.save(i);
  }
  await c.lyrics.setLook(look);
  return c;
}

void main() {
  setUpAll(() {
    kjv = Bible.parse(
      utf8.decode(
        gzip.decode(File('assets/bible/kjv.txt.gz').readAsBytesSync()),
      ),
    );
  });

  group('which look', () {
    test('with the switch off everything has the one look', () {
      const look = LyricsLook(songs: songsLook, bible: bibleLook);
      final s = sermon();
      for (final (item, slide) in [
        (song, null),
        (passage('John 3:16'), null),
        (announcement, null),
        (s, s.slidesFor('fill')[1]),
        (null, null),
      ]) {
        expect(look.forSlide(item, slide), songsLook);
      }
      expect(look.cutModeFor(passage('John 3:16')), 'fill');
    });

    test('with it on: songs the Songs look, passages the Bible look', () {
      expect(split.forSlide(song), songsLook);
      expect(split.forSlide(passage('John 3:16')), bibleLook);
      // Pasted text is a Bible passage too.
      final pasted = LyricItem(
        id: 'nlt',
        kind: 'scripture',
        title: 'John 3:16',
        version: 'NLT',
        words: 'For this is how God loved the world.',
      );
      expect(split.forSlide(pasted, pasted.slides.first), bibleLook);
    });

    test('announcements, sermon slides, Standby and Panic use the Songs '
        'look; a Bible slide of a sermon the Bible look', () {
      final s = sermon(), slides = s.slidesFor(split.cutModeFor(s));
      expect(
        split.forSlide(announcement, announcement.slides.first),
        songsLook,
      );
      expect(split.forSlide(s, slides.first), songsLook);
      final bible = slides.firstWhere((x) => x.kind == 'scripture');
      expect(split.forSlide(s, bible), bibleLook);
      expect(LyricsLook.kindOf(s, slides.last), LookKind.songs);
      // No item: a standby screen, Panic, Black with nothing under it.
      expect(split.forSlide(null), songsLook);
    });

    test('the switch first turned on copies the look; off keeps the Bible '
        'look, unused', () {
      const one = LyricsLook(songs: songsLook);
      final on = one.withPerKind(true);
      expect(on.bible, songsLook);
      expect(on.forSlide(passage('John 3:16')), songsLook);
      final changed = on.withKind(LookKind.bible, bibleLook);
      final off = changed.withPerKind(false);
      expect(off.bible, bibleLook, reason: 'kept for next time');
      expect(off.forSlide(passage('John 3:16')), songsLook, reason: 'unused');
      // On again: the kept look, not a new copy.
      expect(off.withPerKind(true).forSlide(passage('John 3:16')), bibleLook);
      // With the switch off a change goes to the one look, whichever kind.
      expect(
        off.withKind(LookKind.bible, songsLook.copyWith(dim: 5)).songs.dim,
        5,
      );
    });

    test('slides are cut by their own kind\'s look', () {
      final p = passage('John 3:16-21'), s = sermon();
      expect(split.cutModeFor(song), 'fill');
      expect(split.cutModeFor(p), '2@third3');
      // A sermon is cut with the Bible look: only its Bible slides are cut.
      expect(split.cutModeFor(s), '2@third3');
      expect(split.cutModeFor(announcement), 'fill');
      // A change to the Bible look does not cut a song again.
      final bandless = split.withKind(
        LookKind.bible,
        bibleLook.copyWith(place: 'full', versesPerSlide: '1'),
      );
      expect(bandless.cutModeFor(song), split.cutModeFor(song));
      expect(bandless.cutModeFor(p), '1');
      // And the Songs look in the band does not cut a passage again.
      final songsBand = split.withKind(
        LookKind.songs,
        songsLook.copyWith(place: 'band'),
      );
      expect(songsBand.cutModeFor(p), split.cutModeFor(p));
      expect(songsBand.cutModeFor(song), 'fill@third3');
    });
  });

  group('saved', () {
    test('a look that never used the switch is written exactly as before', () {
      const look = LyricsLook(
        songs: KindLook(dim: 40, versesPerSlide: '2', shadow: false),
      );
      expect(
        jsonEncode(look.toJson()),
        jsonEncode({
          'background': 'mountain_dusk',
          'dim': 40,
          'size': 'm',
          'align': 'center',
          'chip': true,
          'motion': 'gentle',
          'versesPerSlide': '2',
          'shadow': false,
          'second': true,
          'web': true,
          'stage': false,
        }),
      );
    });

    test('both looks are read back; the Bible look is kept with the switch '
        'off', () {
      final back = LyricsLook.fromJson(split.toJson());
      expect(back.perKind, isTrue);
      expect(back.songs, songsLook);
      expect(back.bible, bibleLook);
      final off = LyricsLook.fromJson(split.withPerKind(false).toJson());
      expect(off.perKind, isFalse);
      expect(off.bible, bibleLook);
      expect(split.withPerKind(false).toJson(), isNot(contains('perKind')));
    });

    test('an old look reads as one look; an odd Bible look as the default', () {
      final old = LyricsLook.fromJson({'background': 'ocean', 'dim': 30});
      expect(old.perKind, isFalse);
      expect(old.bible, isNull);
      expect(old.songs.background, 'ocean');
      final odd = LyricsLook.fromJson({
        'perKind': true,
        'bible': {'dim': 'dark', 'size': 'huge', 'place': 'top'},
      });
      expect(odd.perKind, isTrue);
      expect(odd.bible, const KindLook());
      // On with no Bible look saved: a copy of the one look.
      final bare = LyricsLook.fromJson({'perKind': true, 'dim': 15});
      expect(bare.of(LookKind.bible).dim, 15);
      expect(LyricsLook.fromJson({'perKind': 'yes'}).perKind, isFalse);
    });

    test(
      'saved state is 28 and a backup 23 only while the switch is on',
      () async {
        final c = await app();
        expect(c.state.toJson()['version'], 28);
        final backup = jsonDecode(exportBackup(c.state, c.now)) as Json;
        expect(backup['schemaVersion'], 23);
        final restored = importBackup(jsonEncode(backup), c.now);
        expect(restored.lyrics.look.perKind, isTrue);
        expect(restored.lyrics.look.bible, bibleLook);
        final reread = AppState.fromJson(c.state.toJson());
        expect(reread.lyrics.look.bible, bibleLook);

        await c.lyrics.setLook(c.lyrics.look.withPerKind(false));
        expect(c.state.toJson()['version'], lessThan(27));
        expect(
          (jsonDecode(exportBackup(c.state, c.now)) as Json)['schemaVersion'],
          lessThan(22),
        );
        // Kept, though unused.
        expect(
          AppState.fromJson(c.state.toJson()).lyrics.look.bible,
          bibleLook,
        );
      },
    );

    test('the look goes in a backup of an empty library while the switch '
        'is on', () {
      final a = AppState.fresh(const Stamp(0, 0, 'boot'))
        ..lyrics = const LyricsLibrary(look: split);
      final backup =
          jsonDecode(exportBackup(a, const Stamp(0, 0, 'boot'))) as Json;
      expect((backup['data'] as Json)['lyrics'], isNotNull);
      expect(backup['schemaVersion'], 23);
    });

    test('Your picture stays on this device, in either look', () {
      const look = LyricsLook(
        songs: KindLook(background: 'custom:a1'),
        bible: KindLook(background: 'custom:a1', dim: 10),
        perKind: true,
      );
      final j = const LyricsLibrary(look: look).toBackupJson();
      final back = LyricsLook.fromJson(j['look'] as Json);
      expect(back.songs.background, lyricPictureStandIn);
      expect(back.bible!.background, lyricPictureStandIn);
      expect(back.bible!.dim, 10);
    });

    test('this version reads 27 and 22, another feature\'s, and its own; a '
        'newer one is refused', () async {
      expect(readableStateVersions, containsAll([26, 27, 28]));
      expect(backupSchemaVersions, containsAll([21, 22, 23]));
      final c = await app();
      final json = c.state.toJson();
      expect(
        AppState.fromJson({...json, 'version': 27}).lyrics.look.perKind,
        isTrue,
      );
      expect(
        () => AppState.fromJson({...json, 'version': newerState}),
        throwsA(isA<RuleError>()),
      );
      final backup = jsonDecode(exportBackup(c.state, c.now)) as Json;
      expect(
        importBackup(
          jsonEncode({...backup, 'schemaVersion': 22}),
          c.now,
        ).lyrics.look.perKind,
        isTrue,
      );
      expect(
        () => importBackup(
          jsonEncode({...backup, 'schemaVersion': newerBackup}),
          c.now,
        ),
        throwsA(isA<RuleError>()),
      );
    });

    test('saved state from before the switch loads with one look', () async {
      final c = await app(look: const LyricsLook(songs: songsLook));
      final json = c.state.toJson();
      expect(json['version'], lessThan(27));
      final look = AppState.fromJson({...json, 'version': 26}).lyrics.look;
      expect(look.perKind, isFalse);
      expect(look.forSlide(passage('John 3:16')), songsLook);
    });
  });

  group('what the screens are sent', () {
    test('a song and a passage each carry their own look, on every kind of '
        'screen', () async {
      final c = await app();
      c.lyrics.show('grace', 0);
      for (final target in LyricTarget.values) {
        final f = c.lyrics.field(target)!;
        expect(f['bg'], 'photo:candle');
        expect(f['dim'], 40);
        expect(f['size'], 'm');
        expect(f['align'], 'center');
        expect(f['shadow'], isTrue);
        expect(f['band'], isNull, reason: 'songs are full screen');
      }
      c.lyrics.show('p', 0);
      for (final target in LyricTarget.values) {
        final f = c.lyrics.field(target)!;
        expect(f['bg'], 'midnight');
        expect(f['dim'], 20);
        expect(f['size'], 's');
        expect(f['align'], 'left');
        expect(f['shadow'], isFalse);
        expect((f['band'] as Map)['op'], 60);
        // Cut by the Bible look: two verses at most, to the band.
        final p = c.lyrics.library.byId('p')!;
        expect(f['text'], p.slidesFor('2@third3').first.text);
      }
      // Web screens are given the same, checked.
      final web = webLyrics(c.lyrics.field(LyricTarget.web)!);
      expect(web['bg'], 'midnight');
      expect(web['align'], 'left');
      expect(web['shadow'], isFalse);
      expect(web['band'], isNotNull);
    });

    test('an older screen is sent only fields it already knows: it draws '
        'each slide with its own look', () async {
      final c = await app();
      c.lyrics.show('p', 0);
      final f = c.lyrics.field(LyricTarget.stage)!;
      expect(f.keys, isNot(contains('perKind')));
      expect(f.keys, isNot(contains('look')));
      expect(jsonEncode(f), isNot(contains('bible')));
    });

    test('a sermon: its Bible slide in the Bible look, its other slides in '
        'the Songs look, a slide\'s own background still wins', () async {
      final c = await app();
      final s = c.lyrics.library.byId('sermon')!;
      final slides = c.lyrics.slidesOf(s);
      c.lyrics.show('sermon', 0);
      expect(c.lyrics.field(LyricTarget.second)!['bg'], 'photo:candle');
      final verse = slides.indexWhere((x) => x.kind == 'scripture');
      c.lyrics.show('sermon', verse);
      final v = c.lyrics.field(LyricTarget.second)!;
      expect(v['bg'], 'midnight');
      expect(v['dim'], 20);
      expect(v['band'], isNotNull);
      c.lyrics.show('sermon', slides.length - 1);
      final own = c.lyrics.field(LyricTarget.second)!;
      expect(own['bg'], 'sunrise');
      expect(own['dim'], 40);
      // An announcement takes the Songs look.
      c.lyrics.show('camp', 0);
      expect(c.lyrics.field(LyricTarget.second)!['bg'], 'photo:candle');
    });

    test('Standby and Panic take the Songs look', () async {
      final c = await app();
      await c.lyrics.setLook(c.lyrics.look.copyWith(standby: 'welcome'));
      c.lyrics.show('p', 0);
      c.lyrics.clear();
      final standby = c.lyrics.standbyField(LyricTarget.second)!;
      expect(standby['bg'], 'photo:candle');
      expect(standby['dim'], 40);
      expect(standby['align'], 'center');
      c.lyrics.show('p', 0);
      c.lyrics.panic();
      final panic = c.lyrics.standbyField(LyricTarget.web)!;
      expect(panic['bg'], 'photo:candle');
      expect(c.lyrics.lookOnScreens, LookKind.songs);
    });

    test('Black hides a passage with the band over green as green', () async {
      final c = await app(look: split.copyWith(bandOnGreen: true));
      c.lyrics.show('grace', 0);
      c.lyrics.toggleBlack();
      expect(
        c.lyrics.field(LyricTarget.second)!['blackGreen'],
        isNull,
        reason: 'songs are full screen',
      );
      c.lyrics.toggleBlack();
      c.lyrics.show('p', 0);
      c.lyrics.toggleBlack();
      expect(c.lyrics.field(LyricTarget.second)!['blackGreen'], isTrue);
      expect(c.lyrics.lookOnScreens, isNull);
    });

    test('the Next box draws what comes next in its own look', () async {
      final c = await app();
      expect(c.lyrics.nextField('p')!['bg'], 'midnight');
      expect(c.lyrics.nextField('grace')!['bg'], 'photo:candle');
      c.lyrics.show('grace', 0);
      expect(c.lyrics.nextField(null)!['dim'], 40);
    });

    test('a change to the Bible look leaves a song where it is; a passage '
        'keeps its verse', () async {
      final c = await app(
        look: split.withKind(LookKind.songs, songsLook.copyWith(place: 'band')),
      );
      // A verse of four lines is two slides in a band of three.
      final slides = c.lyrics.slidesOf(song);
      c.lyrics.show('grace', 3);
      final shown = c.lyrics.slide!.text;
      expect(slides.length, 4);
      await c.lyrics.setLook(
        c.lyrics.look.withKind(
          LookKind.bible,
          bibleLook.copyWith(place: 'full', versesPerSlide: '1'),
        ),
      );
      expect(c.lyrics.index, 3);
      expect(c.lyrics.slide!.text, shown);
      expect(
        identical(c.lyrics.slidesOf(song), slides),
        isTrue,
        reason: 'not cut again',
      );
      // A passage on verse 18 keeps it whatever the cut.
      c.lyrics.show('p', 2);
      expect(c.lyrics.anchor!.verse, 18);
      await c.lyrics.setLook(
        c.lyrics.look.withKind(
          LookKind.bible,
          bibleLook.copyWith(versesPerSlide: '3'),
        ),
      );
      expect(c.lyrics.anchor!.verse, 18);
      expect(c.lyrics.slide!.text, contains('believeth on him'));
    });

    test('the look on the screens, for the pane', () async {
      final c = await app();
      expect(c.lyrics.lookOnScreens, isNull, reason: 'nothing up');
      c.lyrics.show('grace', 0);
      expect(c.lyrics.lookOnScreens, LookKind.songs);
      c.lyrics.show('p', 0);
      expect(c.lyrics.lookOnScreens, LookKind.bible);
      c.lyrics.show('camp', 0);
      expect(c.lyrics.lookOnScreens, LookKind.songs);
      expect(c.lyrics.noLookOnScreens, isFalse);
      // A picture is shown as it is: no look.
      await c.lyrics.save(
        LyricItem(
          id: 'front',
          kind: 'picture',
          title: 'Church front',
          picture: const SlidePicture(
            id: 'p0123456789abcdef',
            width: 1920,
            height: 1080,
          ),
        ),
      );
      c.lyrics.show('front', 0);
      expect(c.lyrics.lookOnScreens, isNull);
      expect(c.lyrics.noLookOnScreens, isTrue);
    });

    test('Your picture picked for one look: the other look that shows it '
        'is given the new name too', () async {
      final port = PhotoPort();
      final c = AppController(port);
      await c.initialize(startTicker: false);
      addTearDown(c.dispose);
      await c.lyrics.setLook(
        const LyricsLook(
          songs: KindLook(background: 'custom:old'),
          bible: KindLook(background: 'ocean'),
          perKind: true,
        ),
      );
      port.photo = base64Encode(List.filled(300, 7));
      await c.lyrics.pickPicture(LookKind.bible);
      final look = c.lyrics.look;
      expect(look.bible!.background, startsWith('custom:'));
      expect(look.bible!.background, isNot('custom:old'));
      expect(look.songs.background, look.bible!.background);
    });
  });
}
