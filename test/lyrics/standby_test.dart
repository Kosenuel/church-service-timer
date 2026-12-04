import 'dart:convert';
import 'dart:io';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/lyrics_page.dart';
import 'package:church_service_timer/lyrics/standby_stage.dart';
import 'package:church_service_timer/pairing/flip_clock.dart';
import 'package:church_service_timer/pairing/paired_screen.dart'
    show StageMessage;
import 'package:church_service_timer/pairing/pairing.dart';
import 'package:church_service_timer/pairing/stage_colors.dart';
import 'package:church_service_timer/pairing/stage_surface.dart';
import 'package:church_service_timer/web_stage/web_stage_server.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../support/fake_port.dart';
import '../support/widget_setup.dart';
import '../support/look_edit.dart';

// Standby screens (what the screens showing Slides show after Clear), the
// panic key, Go back and the preview of what Next shows. See
// docs/LYRICS-DESIGN.md, "Standby screens".

class _Wire implements PairWire {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

late Bible kjv;

/// A 256 x 256 logo as the Church profile keeps it: a PNG, in base64.
String logoPng() {
  final im = img.Image(width: 256, height: 256);
  img.fill(im, color: img.ColorRgb8(31, 78, 61));
  img.fillCircle(
    im,
    x: 128,
    y: 128,
    radius: 104,
    color: img.ColorRgb8(245, 216, 140),
  );
  img.fillRect(
    im,
    x1: 114,
    y1: 56,
    x2: 142,
    y2: 200,
    color: img.ColorRgb8(31, 78, 61),
  );
  img.fillRect(
    im,
    x1: 72,
    y1: 98,
    x2: 184,
    y2: 126,
    color: img.ColorRgb8(31, 78, 61),
  );
  return base64Encode(img.encodePng(im));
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

Future<AppController> open({
  bool logo = false,
  String church = 'Grace Chapel Kampala',
}) async {
  final c = AppController(FakePort());
  await c.initialize(startTicker: false);
  addTearDown(c.dispose);
  BibleLibrary.adopt(kjv);
  await c.lyrics.save(
    LyricItem(
      id: 'amazing',
      kind: 'song',
      title: 'Amazing Grace',
      words:
          'Verse 1\nAmazing grace\nHow sweet the sound\n\nVerse 2\nTwas grace that taught\n\nVerse 3\nThrough many dangers',
    ),
  );
  await c.commit((draft, _) {
    draft.churchName = church;
    if (logo) draft.churchLogo = logoPng();
  });
  await c.act(
    'load',
    value: Timeline('Sunday Service', const [
      Segment('Worship', 20),
      Segment('Sermon', 30),
    ], DisplaySettings()),
  );
  await c.act('start');
  return c;
}

/// Waits for the save a slide put up started (it notes the song as used).
Future<void> settled(AppController c) async {
  for (var i = 0; i < 50 && c.busy; i++) {
    await (c.pendingWrite ??
        Future<void>.delayed(const Duration(milliseconds: 20)));
  }
}

Future<void> choose(AppController c, String standby) =>
    c.lyrics.setLook(c.lyrics.look.copyWith(standby: standby));

Json withoutStandby(Json j) => {...j}..remove('standby');

/// What the second screen gets, with a background that does not move so a
/// golden is steady.
Json steady(AppController c) {
  final s = c.stageWindowSnapshot();
  if (s['standby'] is Map) {
    s['standby'] = {...s['standby'] as Map, 'bg': 'ocean', 'motion': false};
  }
  return s;
}

Future<void> show(WidgetTester t, Json data, Size size) async {
  setScreen(t, size);
  await t.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: Colors.black,
        body: StageSurface(data: data, stale: false),
      ),
    ),
  );
  // The logo is decoded outside the test clock.
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 200)),
  );
  await t.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() {
    kjv = Bible.parse(
      utf8.decode(
        gzip.decode(File('assets/bible/kjv.txt.gz').readAsBytesSync()),
      ),
    );
  });

  group('the choice', () {
    test('is one setting: Countdown to begin with, as the screens always '
        'were; saved only when changed', () async {
      final c = await open();
      expect(c.lyrics.look.standby, 'countdown');
      expect(c.lyrics.look.toJson().containsKey('standby'), isFalse);
      await choose(c, 'welcome');
      expect(c.lyrics.look.toJson()['standby'], 'welcome');
      final again = AppState.fromJson(c.state.toJson());
      expect(again.lyrics.look.standby, 'welcome');
    });

    test('an old saved look, or an odd value, reads as Countdown', () {
      expect(LyricsLook.fromJson({'dim': 50}).standby, 'countdown');
      expect(
        LyricsLook.fromJson({'standby': 'fireworks'}).standby,
        'countdown',
      );
      expect(LyricsLook.fromJson({'standby': 7}).standby, 'countdown');
      expect(LyricsLook.fromJson(null).standby, 'countdown');
    });

    test('goes with the look into a backup and comes back', () async {
      final c = await open();
      await choose(c, 'clock');
      final backup = exportBackup(c.state, c.now);
      final restored = importBackup(backup, c.now);
      expect(restored.lyrics.look.standby, 'clock');
    });
  });

  group('after Clear', () {
    test(
      'Countdown sends nothing new: every screen is as it always was',
      () async {
        final c = await open();
        final before = c.stageWindowSnapshot();
        c.lyrics.show('amazing', 0);
        c.lyrics.clear();
        expect(c.lyrics.standingBy, isTrue);
        expect(c.stageWindowSnapshot(), before);
        expect(c.stageWindowSnapshot().containsKey('standby'), isFalse);
      },
    );

    test('Welcome, Sermon title, Clock and Logo reach the screens showing '
        'Slides, with the slide look', () async {
      final c = await open(logo: true);
      await c.lyrics.setLook(
        c.lyrics.look.edited(background: 'ocean', dim: 55),
      );
      c.lyrics.setSermonTitle('Walking to and fro: Zechariah 1');
      for (final (choice, kind) in const [
        ('welcome', 'welcome'),
        ('sermon', 'sermon'),
        ('clock', 'clock'),
        ('logo', 'logo'),
      ]) {
        await choose(c, choice);
        c.lyrics.show('amazing', 0);
        c.lyrics.clear();
        final s = c.stageWindowSnapshot()['standby'] as Map;
        expect(s['kind'], kind, reason: choice);
        expect(s['bg'], 'ocean');
        expect(s['dim'], 55);
        expect(s['church'], 'Grace Chapel Kampala');
        expect(s.containsKey('sermon'), kind == 'sermon');
        expect(s.containsKey('clock'), kind == 'clock');
        expect(s.containsKey('logo'), kind == 'logo');
        expect(c.stageWindowSnapshot().containsKey('lyrics'), isFalse);
      }
    });

    test('a slide takes over, and Clear brings the standby back', () async {
      final c = await open();
      await choose(c, 'welcome');
      c.lyrics.show('amazing', 0);
      expect(c.stageWindowSnapshot().containsKey('standby'), isFalse);
      c.lyrics.clear();
      expect(c.stageWindowSnapshot()['standby'], isA<Map>());
      c.lyrics.show('amazing', 1);
      expect(c.stageWindowSnapshot().containsKey('standby'), isFalse);
      expect(c.stageWindowSnapshot()['lyrics'], isA<Map>());
    });

    test('Black stays black, and gives the standby back', () async {
      final c = await open();
      await choose(c, 'welcome');
      c.lyrics.show('amazing', 0);
      c.lyrics.clear();
      c.lyrics.toggleBlack();
      expect(c.stageWindowSnapshot().containsKey('standby'), isFalse);
      expect(c.stageWindowSnapshot()['lyrics']['black'], isTrue);
      c.lyrics.toggleBlack();
      expect(c.stageWindowSnapshot()['standby']['kind'], 'welcome');
    });

    test('only groups showing Slides get it; Slides and timer keep the timer; '
        'the LED sign is not touched', () async {
      final c = await open();
      await choose(c, 'welcome');
      final sign = c.state.session.intended(c.now)?.text;
      c.lyrics.show('amazing', 0);
      c.lyrics.clear();
      expect(c.stageWindowSnapshot()['standby'], isA<Map>());
      expect(c.webStageSnapshot()['standby'], isA<Map>());
      await c.screens.setShow('room', 'monitor');
      expect(c.stageWindowSnapshot().containsKey('standby'), isFalse);
      await c.screens.setShow('room', 'timer');
      expect(c.stageWindowSnapshot().containsKey('standby'), isFalse);
      expect(c.state.session.intended(c.now)?.text, sign);
    });

    test(
      'a Logo with no logo set shows the sermon title, or Welcome',
      () async {
        final c = await open();
        await choose(c, 'logo');
        c.lyrics.show('amazing', 0);
        c.lyrics.clear();
        expect(c.stageWindowSnapshot()['standby']['kind'], 'welcome');
        c.lyrics.setSermonTitle('Walking to and fro');
        expect(c.stageWindowSnapshot()['standby']['kind'], 'sermon');
        expect(c.lyrics.standbyAvailable('logo'), isFalse);
        expect(c.lyrics.standbyAvailable('welcome'), isTrue);
      },
    );

    test('a Sermon title with nothing typed shows Welcome, and follows the '
        'typing', () async {
      final c = await open();
      await choose(c, 'sermon');
      c.lyrics.clear();
      c.lyrics.showStandby();
      expect(c.stageWindowSnapshot()['standby']['kind'], 'welcome');
      c.lyrics.setSermonTitle('  The good shepherd ');
      final s = c.stageWindowSnapshot()['standby'] as Map;
      expect(s['kind'], 'sermon');
      expect(s['sermon'], 'The good shepherd');
    });

    test(
      'the logo goes to a paired screen only when it is small enough',
      () async {
        final c = await open(logo: true);
        await choose(c, 'logo');
        c.lyrics.showStandby();
        await c.screens.move('pair:phone', 'stage');
        await c.screens.setShow('stage', 'slides');
        final peer = PairPeer('phone', 'Pulpit phone', 'stage', _Wire());
        final got = c.decoratePairedSnapshot(peer, c.pairedSnapshot(false));
        expect(got['standby']['logo'], c.state.churchLogo);
        expect(c.lyrics.standbyField(LyricTarget.stage)!['logo'], isNotEmpty);
      },
    );
  });

  group('older screens', () {
    test('the standby is one new optional field; everything else is as it '
        'was, so a screen that does not know it shows its countdown', () async {
      final c = await open(logo: true);
      await c.screens.move('pair:phone', 'stage');
      await c.screens.setShow('stage', 'slides');
      await choose(c, 'logo');
      final peer = PairPeer('phone', 'Pulpit phone', 'stage', _Wire());
      final before = c.decoratePairedSnapshot(peer, c.pairedSnapshot(false));
      c.lyrics.show('amazing', 0);
      c.lyrics.clear();
      final after = c.decoratePairedSnapshot(peer, c.pairedSnapshot(false));
      expect(after['standby'], isA<Map>());
      expect(withoutStandby(after), before);
      expect(after['displayIsTimer'], isTrue);
      expect(after.containsKey('lyrics'), isFalse);
    });

    testWidgets('a snapshot without the field shows the countdown, as it '
        'did', (t) async {
      final c = await t.runAsync(open);
      c!.lyrics.showStandby();
      final data = {...c.stageWindowSnapshot()}..remove('standby');
      await show(t, {...data, 'stageSharing': true}, const Size(960, 540));
      expect(find.byType(StandbyStage), findsNothing);
      expect(find.byType(StageMessage), findsOneWidget);
    });

    testWidgets('a quick message to the stage, or a slide, covers a standby', (
      t,
    ) async {
      final c = await t.runAsync(() => open());
      await t.runAsync(() => choose(c!, 'welcome'));
      c!.lyrics.show('amazing', 0);
      c.lyrics.clear();
      final data = {...c.stageWindowSnapshot(), 'stageSharing': true};
      await show(t, data, const Size(960, 540));
      expect(find.byType(StandbyStage), findsOneWidget);
      final withMessage = {
        ...data,
        'quickMessage': {
          'headline': 'Wrap up',
          'body': '',
          'palette': 'white',
          'align': 'center',
          'scale': 1.0,
          'id': 'm1',
          'duration': 0,
        },
      };
      expect(stageStandby(withMessage), isNull);
      expect(stageResolveStandby(withMessage).containsKey('standby'), isFalse);
    });

    test('web screens are sent a slide of the same look, the logo by '
        'address, and the clock as their own clock', () async {
      final c = await open(logo: true);
      const settings = WebStageSettings(orderCode: '4821', localName: 'grace');
      await choose(c, 'logo');
      c.lyrics.showStandby();
      var view = viewFor(WebRole.stage, c.webStageSnapshot(), settings);
      expect(view['lyrics']['title'], '');
      expect(view['lyrics']['text'], 'Grace Chapel Kampala');
      expect(view['lyrics']['logo'], isTrue);
      expect(view['lyrics']['logoKey'], matches(RegExp(r'^[a-z0-9]+$')));
      expect(
        jsonEncode(view).contains(c.state.churchLogo),
        isFalse,
        reason: 'the logo is fetched, not carried in each poll',
      );
      await choose(c, 'welcome');
      view = viewFor(WebRole.stage, c.webStageSnapshot(), settings);
      expect(view['lyrics']['title'], 'Welcome to');
      expect(view['lyrics'].containsKey('logo'), isFalse);
      await choose(c, 'clock');
      view = viewFor(WebRole.stage, c.webStageSnapshot(), settings);
      expect(view.containsKey('lyrics'), isFalse);
      expect(view['clock'], isNotNull);
      await choose(c, 'countdown');
      view = viewFor(WebRole.stage, c.webStageSnapshot(), settings);
      expect(view.containsKey('lyrics'), isFalse);
      expect(view['countdown'], isNotNull);
    });
  });

  group('panic', () {
    test('shows the logo, else the sermon title, else Welcome', () async {
      final c = await open(logo: true);
      c.lyrics.setSermonTitle('The good shepherd');
      c.lyrics.show('amazing', 1);
      c.lyrics.panic();
      expect(c.lyrics.standbyKind, 'logo');
      expect(c.lyrics.panicking, isTrue);
      expect(c.lyrics.showing, isFalse);
      expect(c.stageWindowSnapshot()['standby']['kind'], 'logo');

      await settled(c);
      await c.commit((draft, _) => draft.churchLogo = '');
      c.lyrics.show('amazing', 1);
      c.lyrics.panic();
      expect(c.stageWindowSnapshot()['standby']['kind'], 'sermon');

      c.lyrics.setSermonTitle('');
      c.lyrics.show('amazing', 1);
      c.lyrics.panic();
      expect(c.stageWindowSnapshot()['standby']['kind'], 'welcome');
    });

    test('works whatever the Standby choice is, over Black and over a '
        'standby, and Clear then shows the choice', () async {
      final c = await open();
      await choose(c, 'countdown');
      c.lyrics.show('amazing', 0);
      c.lyrics.toggleBlack();
      c.lyrics.panic();
      expect(c.lyrics.black, isFalse);
      expect(c.stageWindowSnapshot()['standby']['kind'], 'welcome');
      c.lyrics.clear();
      expect(c.lyrics.panicking, isFalse);
      expect(c.stageWindowSnapshot().containsKey('standby'), isFalse);
    });

    test('a slide put up afterwards takes over from it', () async {
      final c = await open();
      c.lyrics.panic();
      c.lyrics.show('amazing', 0);
      expect(c.lyrics.panicking, isFalse);
      expect(c.stageWindowSnapshot()['lyrics'], isA<Map>());
      expect(c.stageWindowSnapshot().containsKey('standby'), isFalse);
    });

    test('the keys are P and Backspace, and not with Ctrl', () {
      expect(
        lyricsKeyFor(LogicalKeyboardKey.keyP, control: false),
        LyricsKey.panic,
      );
      expect(
        lyricsKeyFor(LogicalKeyboardKey.backspace, control: false),
        LyricsKey.back,
      );
      expect(lyricsKeyFor(LogicalKeyboardKey.keyP, control: true), isNull);
      expect(lyricsKeyFor(LogicalKeyboardKey.backspace, control: true), isNull);
    });
  });

  group('Go back', () {
    test('returns to what was on the screens before the last change', () async {
      final c = await open();
      expect(c.lyrics.canGoBack, isFalse);
      c.lyrics.show('amazing', 0);
      c.lyrics.next();
      expect(c.lyrics.index, 1);
      c.lyrics.clear();
      expect(c.lyrics.showing, isFalse);
      c.lyrics.goBack();
      expect(c.lyrics.index, 1, reason: 'before Clear');
      c.lyrics.goBack();
      expect(c.lyrics.index, 0, reason: 'before Next');
      c.lyrics.goBack();
      expect(c.lyrics.showing, isFalse, reason: 'before the first slide');
      expect(c.lyrics.standingBy, isFalse);
      expect(c.lyrics.canGoBack, isFalse);
    });

    test('goes back over Black and over panic', () async {
      final c = await open();
      c.lyrics.show('amazing', 2);
      c.lyrics.toggleBlack();
      c.lyrics.panic();
      expect(c.lyrics.panicking, isTrue);
      c.lyrics.goBack();
      expect(c.lyrics.black, isTrue);
      c.lyrics.goBack();
      expect(c.lyrics.black, isFalse);
      expect(c.lyrics.index, 2);
      expect(c.stageWindowSnapshot()['lyrics']['label'], 'Verse 3');
    });

    test('records nothing for a step that changed nothing', () async {
      final c = await open();
      c.lyrics.show('amazing', 2);
      c.lyrics.next();
      c.lyrics.next();
      c.lyrics.show('amazing', 2);
      c.lyrics.clear();
      c.lyrics.clear();
      c.lyrics.panic();
      c.lyrics.panic();
      // Show, Clear, Panic: three real changes, then back to where we began.
      c.lyrics.goBack();
      c.lyrics.goBack();
      expect(c.lyrics.index, 2);
      c.lyrics.goBack();
      expect(c.lyrics.showing, isFalse);
      expect(c.lyrics.canGoBack, isFalse);
    });

    test('keeps the last 30 changes, and skips a song deleted since', () async {
      final c = await open();
      for (var i = 0; i < 40; i++) {
        c.lyrics.show('amazing', i.isEven ? 0 : 1);
      }
      var n = 0;
      while (c.lyrics.canGoBack) {
        c.lyrics.goBack();
        n++;
      }
      expect(n, 30);

      c.lyrics.show('amazing', 0);
      c.lyrics.panic();
      await c.lyrics.delete('amazing');
      c.lyrics.goBack();
      expect(
        c.lyrics.showing,
        isFalse,
        reason: 'the song is gone, so Go back passes it over',
      );
    });

    test(
      'a passage from Ready, widened or walked past its end, goes back too',
      () async {
        final c = await open();
        c.lyrics.showTransient(passage('Zechariah 1:9-10'));
        final first = c.lyrics.slide!.text;
        c.lyrics.next();
        c.lyrics.next();
        c.lyrics.next();
        expect(c.lyrics.beyond, isTrue);
        c.lyrics.goBack();
        c.lyrics.goBack();
        c.lyrics.goBack();
        expect(c.lyrics.slide!.text, first);
        c.lyrics.goBack();
        expect(c.lyrics.showing, isFalse);
        expect(
          c.lyrics.canGoBack,
          isFalse,
          reason: 'the passage was one change',
        );
      },
    );
  });

  group('what Next will show', () {
    test(
      'is the next slide, or with nothing up the first of the one chosen',
      () async {
        final c = await open();
        expect(c.lyrics.upNext(null), isNull);
        final start = c.lyrics.upNext('amazing')!;
        expect(start.starts, isTrue);
        expect(start.slide.label, 'Verse 1');
        c.lyrics.show('amazing', 0);
        final next = c.lyrics.upNext('amazing')!;
        expect(next.starts, isFalse);
        expect(next.slide.label, 'Verse 2');
        c.lyrics.next();
        c.lyrics.next();
        expect(c.lyrics.upNext('amazing'), isNull, reason: 'the last slide');
        expect(c.lyrics.nextField('amazing'), isNull);
      },
    );

    test(
      'includes the next verse beyond a Bible passage, as Next walks',
      () async {
        final c = await open();
        c.lyrics.showTransient(passage('Zechariah 1:9-10'));
        // One verse to a slide here: 9, then 10, then on past the passage.
        expect(c.lyrics.upNext(null)!.slide.beyond, isFalse);
        c.lyrics.next();
        final next = c.lyrics.upNext(null)!;
        final field = c.lyrics.nextField(null)!;
        expect(next.slide.beyond, isTrue);
        expect(field['text'], next.slide.text);
        c.lyrics.next();
        expect(
          c.lyrics.slide!.text,
          next.slide.text,
          reason: 'what Next showed is what the box said it would',
        );
      },
    );
  });

  group('the standby screens, drawn', () {
    Future<Json> snapshot(
      WidgetTester t,
      String choice, {
      bool logo = false,
      String church = 'Grace Chapel Kampala',
    }) async {
      final c = await t.runAsync(() => open(logo: logo, church: church));
      await t.runAsync(() => choose(c!, choice));
      c!.lyrics.setSermonTitle('Walking to and fro: Zechariah 1');
      c.lyrics.show('amazing', 0);
      c.lyrics.clear();
      return {...steady(c), 'stageSharing': true};
    }

    for (final (name, choice, logo) in const [
      ('logo', 'logo', true),
      ('welcome', 'welcome', false),
      ('sermon', 'sermon', false),
    ]) {
      testWidgets('$name on a 16:9 stage', (t) async {
        await show(
          t,
          await snapshot(t, choice, logo: logo),
          const Size(960, 540),
        );
        expect(find.byType(StandbyStage), findsOneWidget);
        expect(t.takeException(), isNull);
        if (choice == 'logo') {
          expect(
            find.byKey(const ValueKey('standby-logo-image')),
            findsOneWidget,
          );
          expect(find.text('Grace Chapel Kampala'), findsOneWidget);
        } else if (choice == 'welcome') {
          expect(find.text('Welcome to'), findsOneWidget);
          expect(find.text('Grace Chapel Kampala'), findsOneWidget);
        } else {
          expect(find.text('Walking to and fro: Zechariah 1'), findsOneWidget);
        }
        await expectLater(
          find.byType(StageSurface),
          matchesGoldenFile('../goldens/standby-$name-stage.png'),
        );
      });
    }

    testWidgets('welcome with no church name', (t) async {
      final data = await snapshot(t, 'welcome', church: '');
      await show(t, data, const Size(960, 540));
      expect(find.text('Welcome'), findsOneWidget);
      expect(find.text('We are glad you are here.'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('clock on a 16:9 stage is the flip clock every screen has', (
      t,
    ) async {
      final data = await snapshot(t, 'clock');
      await show(t, data, const Size(960, 540));
      expect(find.byType(FlipClock), findsOneWidget);
      expect(find.byType(StandbyStage), findsNothing);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(StageSurface),
        matchesGoldenFile('../goldens/standby-clock-stage.png'),
      );
    });

    testWidgets('countdown on a 16:9 stage is the group\'s own countdown', (
      t,
    ) async {
      final c = await t.runAsync(open);
      await t.runAsync(() => choose(c!, 'countdown'));
      c!.lyrics.show('amazing', 0);
      c.lyrics.clear();
      await show(t, {
        ...c.stageWindowSnapshot(),
        'stageSharing': true,
      }, const Size(960, 540));
      expect(find.byType(StandbyStage), findsNothing);
      expect(find.byType(StageMessage), findsOneWidget);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(StageSurface),
        matchesGoldenFile('../goldens/standby-countdown-stage.png'),
      );
    });

    testWidgets('on an upright phone stage screen and a Linen background', (
      t,
    ) async {
      final data = await snapshot(t, 'logo', logo: true);
      final linen = {
        ...data,
        'standby': {...data['standby'] as Map, 'bg': 'linen'},
      };
      await show(t, linen, const Size(360, 780));
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(StageSurface),
        matchesGoldenFile('../goldens/standby-logo-linen-phone.png'),
      );
    });

    testWidgets('a Logo whose picture was not sent shows the church name', (
      t,
    ) async {
      final data = await snapshot(t, 'logo', logo: true);
      final noPicture = {
        ...data,
        'standby': {...data['standby'] as Map}..remove('logo'),
      };
      await show(t, noPicture, const Size(960, 540));
      expect(find.byKey(const ValueKey('standby-logo-image')), findsNothing);
      expect(find.text('Grace Chapel Kampala'), findsOneWidget);
      expect(stageFillsScreen(noPicture), isTrue);
    });
  });
}
