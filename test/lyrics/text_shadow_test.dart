import 'dart:convert';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/lyric_stage.dart';
import 'package:church_service_timer/lyrics/slides_parts.dart';
import 'package:church_service_timer/pairing/stage_surface.dart';
import 'package:church_service_timer/web_stage/web_page.dart';
import 'package:church_service_timer/web_stage/web_stage_server.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/widget_setup.dart';
import 'lyrics_page_test.dart' show openLyrics, settle;
import 'lyric_stage_test.dart' show picture, show, slide;
import 'slides_page_test.dart' show k, openRow;
import '../support/look_edit.dart';

// The Drop shadow setting in the Look: a soft wide shadow and a tight one
// under every word of a slide, on unless turned off. See
// docs/LYRICS-DESIGN.md, "Drop shadow".

/// Every shadow on every run of words drawn inside [root].
List<List<Shadow>> shadowsIn(WidgetTester t, Finder root) {
  final found = <List<Shadow>>[];
  void walk(InlineSpan span, List<Shadow>? inherited) {
    if (span is! TextSpan) return;
    final own = span.style?.shadows ?? inherited;
    if (span.text != null && span.text!.trim().isNotEmpty) {
      found.add(own ?? const []);
    }
    for (final c in span.children ?? const <InlineSpan>[]) {
      walk(c, own);
    }
  }

  for (final e
      in find
          .descendant(of: root, matching: find.byType(RichText))
          .evaluate()) {
    walk((e.widget as RichText).text, null);
  }
  return found;
}

/// Bible words with raised verse numbers, a footer in two parts.
Json bible({Map<String, Object?> more = const {}}) => slide(
  'royal_velvet',
  text:
      '¹⁶ For God so loved the world, that he gave his only begotten Son, that whosoever believeth in him should not perish, but have everlasting life. ¹⁷ For God sent not his Son into the world to condemn the world.',
  more: {
    'kind': 'scripture',
    'reference': 'John 3:16-17 · KJV',
    'passage': 'John 3:16-17 · KJV',
    'shown': 'verses 16-17',
    ...more,
  },
);

void main() {
  setUpAll(loadAppFonts);

  group('the setting', () {
    test('is on by default and left out of the saved look while on', () {
      const look = LyricsLook();
      expect(look.songs.shadow, isTrue);
      expect(look.toJson().containsKey('shadow'), isFalse);
      expect(LyricsLook.fromJson(look.toJson()).songs.shadow, isTrue);
      expect(LyricsLook.fromJson(const {}).songs.shadow, isTrue);
      expect(LyricsLook.fromJson(null).songs.shadow, isTrue);
      // Anything odd reads as on.
      expect(LyricsLook.fromJson({'shadow': 'no'}).songs.shadow, isTrue);
      expect(LyricsLook.fromJson({'shadow': 0}).songs.shadow, isTrue);
    });

    test('off is saved, read back, and survives a copy', () {
      final off = const LyricsLook().edited(shadow: false);
      expect(off.toJson()['shadow'], isFalse);
      expect(LyricsLook.fromJson(off.toJson()).songs.shadow, isFalse);
      expect(off.edited(dim: 20).songs.shadow, isFalse);
      expect(off.edited(shadow: true).songs.shadow, isTrue);
    });

    test('is saved with the app state, and saved state from before reads '
        'as on', () async {
      final c = AppController(FakePort());
      await c.initialize(startTicker: false);
      addTearDown(c.dispose);
      await c.lyrics.setLook(c.lyrics.look.edited(shadow: false));
      final saved = c.state.toJson();
      expect(AppState.fromJson(saved).lyrics.look.songs.shadow, isFalse);
      // A state saved by an earlier version has no such key.
      final old = jsonDecode(jsonEncode(saved)) as Map<String, dynamic>;
      final look = (old['lyrics'] as Map)['look'] as Map;
      expect(look['shadow'], isFalse);
      look.remove('shadow');
      expect(AppState.fromJson(old).lyrics.look.songs.shadow, isTrue);
    });

    test('travels in a backup, and an old backup reads as on', () async {
      final c = AppController(FakePort());
      await c.initialize(startTicker: false);
      addTearDown(c.dispose);
      await c.lyrics.save(
        LyricItem(id: 's', kind: 'song', title: 'S', words: 'Words'),
      );
      await c.lyrics.setLook(c.lyrics.look.edited(shadow: false));
      final backup = exportBackup(c.state, c.now);
      expect(backup, contains('"shadow": false'));
      await c.lyrics.setLook(c.lyrics.look.edited(shadow: true));
      expect(await c.restoreBackup(importBackup(backup, c.now)), isTrue);
      expect(c.lyrics.look.songs.shadow, isFalse);
      // A backup made before the setting, with the shadow turned off now.
      final old = backup.replaceAll('"shadow": false,', '');
      expect(old, isNot(contains('"shadow"')));
      expect(await c.restoreBackup(importBackup(old, c.now)), isTrue);
      expect(c.lyrics.look.songs.shadow, isTrue);
    });

    test('the closed Look row says so only when it is off', () {
      expect(
        lyricLookSummary(const LyricsLook()),
        'Dim 70% · Medium · Centre · Gentle · Countdown',
      );
      expect(
        lyricLookSummary(const LyricsLook().edited(shadow: false)),
        'Dim 70% · Medium · Centre · Gentle · No shadow · Countdown',
      );
    });
  });

  group('the shadow', () {
    test('is two layers scaled with the width, none on Linen or when off', () {
      final small = LyricInk.of('aurora', 360).shadows;
      final big = LyricInk.of('aurora', 1920).shadows;
      expect(small, hasLength(2));
      expect(big, hasLength(2));
      // A wide soft one under a tight, darker one.
      expect(big[0].blurRadius, greaterThan(big[1].blurRadius * 3));
      expect(big[1].color.a, greaterThan(big[0].color.a));
      expect(big[1].offset.dy, greaterThan(0));
      // The same look at every size: everything is a fraction of the width.
      for (var i = 0; i < 2; i++) {
        expect(
          big[i].blurRadius / 1920,
          closeTo(small[i].blurRadius / 360, 1e-9),
        );
        expect(
          big[i].offset.dy / 1920,
          closeTo(small[i].offset.dy / 360, 1e-9),
        );
      }
      expect(LyricInk.of('aurora', 1920, shadow: false).shadows, isEmpty);
      expect(LyricInk.of('linen', 1920).shadows, isEmpty);
      expect(LyricInk.of('linen', 1920, shadow: false).shadows, isEmpty);
    });

    testWidgets('every word of a Bible slide has it, then none when off', (
      t,
    ) async {
      await show(t, picture(bible()));
      final stage = find.byKey(const ValueKey('lyric-stage'));
      final on = shadowsIn(t, stage);
      // The verses (with their raised numbers) and the two footer parts.
      expect(on.length, greaterThanOrEqualTo(4));
      expect(on.every((s) => s.length == 2), isTrue, reason: '$on');
      await show(t, picture(bible(more: {'shadow': false})));
      final off = shadowsIn(t, stage);
      expect(off, isNotEmpty);
      expect(off.every((s) => s.isEmpty), isTrue, reason: '$off');
    });

    testWidgets('a slide from an older host, with no field, has it', (t) async {
      final data = slide('aurora');
      expect(data.containsKey('shadow'), isFalse);
      await show(t, picture(data));
      final on = shadowsIn(t, find.byKey(const ValueKey('lyric-stage')));
      expect(on, isNotEmpty);
      expect(on.every((s) => s.length == 2), isTrue);
    });

    testWidgets('an announcement and its detail line have it', (t) async {
      final data = slide(
        'midnight',
        text: 'Tea and cake in the hall.',
        more: {
          'kind': 'announcement',
          'title': 'Harvest lunch',
          'detail': 'Sunday · 12:30',
        },
      );
      await show(t, picture(data));
      final stage = find.byKey(const ValueKey('lyric-stage'));
      expect(shadowsIn(t, stage), hasLength(3));
      expect(shadowsIn(t, stage).every((s) => s.length == 2), isTrue);
      await show(t, picture({...data, 'shadow': false}));
      expect(shadowsIn(t, stage).every((s) => s.isEmpty), isTrue);
    });

    testWidgets('the standby words and the name under the logo have it', (
      t,
    ) async {
      final c = await t.runAsync(() async {
        final c = AppController(FakePort());
        await c.initialize(startTicker: false);
        await c.lyrics.setLook(c.lyrics.look.copyWith(standby: 'welcome'));
        return c;
      });
      addTearDown(c!.dispose);
      c.lyrics.showStandby();
      final standby = c.lyrics.standbyField(LyricTarget.second)!;
      expect(standby['shadow'], isTrue);
      Json data(bool shadow) => {
        'stageSharing': true,
        'standby': {...standby, 'shadow': shadow},
      };
      await show(t, data(true));
      final stage = find.byKey(const ValueKey('lyric-stage'));
      expect(shadowsIn(t, stage), isNotEmpty);
      expect(shadowsIn(t, stage).every((s) => s.length == 2), isTrue);
      await show(t, data(false));
      expect(shadowsIn(t, stage).every((s) => s.isEmpty), isTrue);
    });
  });

  group('screens', () {
    test(
      'the snapshot carries it, with every field older screens need',
      () async {
        final c = AppController(FakePort());
        await c.initialize(startTicker: false);
        addTearDown(c.dispose);
        await c.lyrics.save(
          LyricItem(
            id: 'a',
            kind: 'song',
            title: 'A',
            words: 'Amazing grace\n\nHow sweet',
          ),
        );
        c.lyrics.show('a', 0);
        for (final target in [
          LyricTarget.second,
          LyricTarget.web,
          LyricTarget.stage,
        ]) {
          expect(c.lyrics.field(target)!['shadow'], isTrue, reason: '$target');
        }
        final before = Map<String, dynamic>.of(
          c.lyrics.field(LyricTarget.stage)!,
        );
        await c.lyrics.setLook(c.lyrics.look.edited(shadow: false));
        final after = c.lyrics.field(LyricTarget.stage)!;
        expect(after['shadow'], isFalse);
        // One new optional key, and every other field exactly as it was.
        expect(Map.of(after)..remove('shadow'), before..remove('shadow'));
        expect(c.lyrics.previewField()!['shadow'], isFalse);
        expect(c.lyrics.nextField('a')!['shadow'], isFalse);
        // The picture a web screen is sent, and the standby slide it is sent.
        expect(webLyrics(after)['shadow'], isFalse);
        expect(webLyrics(before)['shadow'], isTrue);
        expect(webLyrics({...before}..remove('shadow'))['shadow'], isTrue);
      },
    );

    test('the standby field and its slide carry it', () async {
      final c = AppController(FakePort());
      await c.initialize(startTicker: false);
      addTearDown(c.dispose);
      await c.lyrics.setLook(
        c.lyrics.look.edited(standby: 'welcome', shadow: false),
      );
      c.lyrics.showStandby();
      final field = c.lyrics.standbyField(LyricTarget.stage)!;
      expect(field['shadow'], isFalse);
      expect(standbyAsSlide(field)['shadow'], isFalse);
      // From an older host there is no field, and none is made up.
      expect(
        standbyAsSlide({...field}..remove('shadow')).containsKey('shadow'),
        isFalse,
      );
      expect(webStandby({'standby': field})['lyrics']['shadow'], isFalse);
    });

    test('the web page draws two layers, none when off, and redraws', () {
      const page = webStagePage;
      expect(page, contains('text-shadow:0 .35cqw 2.1cqw rgba(0,0,0,.7)'));
      expect(page, contains('0 .17cqw .46cqw rgba(0,0,0,.93)'));
      expect(page, contains('#lyr.noshadow .words { text-shadow:none; }'));
      expect(page, contains("toggle('noshadow', l.shadow === false)"));
      expect(page, contains('l.motion, l.shadow, l.logo'));
      // Dark words on Linen still have none, whatever the setting.
      expect(
        page,
        contains('#lyr.dark .words { color:#1b2420; text-shadow:none; }'),
      );
    });
  });

  group('the Look section', () {
    testWidgets('has the switch, on, with its note, and it flips the stage', (
      t,
    ) async {
      final c = await openLyrics(
        t,
        size: const Size(1366, 1500),
        running: false,
      );
      await openRow(t, 'lyrics-look');
      final toggle = find.byKey(k('lyrics-shadow-toggle'));
      await t.ensureVisible(toggle);
      expect(t.widget<Switch>(toggle).value, isTrue);
      expect(find.text('Drop shadow'), findsOneWidget);
      expect(
        find.text(
          'A soft shadow behind the words, so they stay readable on bright pictures.',
        ),
        findsOneWidget,
      );
      c.lyrics.show('amazing', 0);
      await settle(t);
      final preview = find.byKey(const ValueKey('lyric-stage'));
      expect(shadowsIn(t, preview), isNotEmpty);
      expect(shadowsIn(t, preview).every((s) => s.length == 2), isTrue);
      await t.tap(toggle);
      await settle(t);
      expect(c.lyrics.look.songs.shadow, isFalse);
      expect(t.widget<Switch>(toggle).value, isFalse);
      expect(shadowsIn(t, preview), isNotEmpty);
      expect(shadowsIn(t, preview).every((s) => s.isEmpty), isTrue);
      expect(find.textContaining('No shadow'), findsWidgets);
      await t.tap(toggle);
      await settle(t);
      expect(c.lyrics.look.songs.shadow, isTrue);
    });
  });

  // The pictures: on and off, on a bright photo with a light dim and on a
  // plain dark design, at stage size.
  group('goldens', () {
    const bright = 'photo:misty-lake-sunrise';
    for (final (name, bg, dim) in [
      ('bright', bright, 15),
      ('dark', 'midnight', 70),
    ]) {
      for (final on in [true, false]) {
        testWidgets('${on ? 'on' : 'off'} on $name', (t) async {
          await show(
            t,
            picture(bible(more: {'bg': bg, 'dim': dim, 'shadow': on})),
          );
          expect(t.takeException(), isNull);
          await expectLater(
            find.byType(StageSurface),
            matchesGoldenFile(
              '../goldens/lyrics-shadow-${on ? 'on' : 'off'}-$name.png',
            ),
          );
        });
      }
    }

    for (final size in ['s', 'l']) {
      testWidgets('a song at size $size on the bright photo', (t) async {
        await show(t, picture(slide(bright, more: {'dim': 15, 'size': size})));
        await expectLater(
          find.byType(StageSurface),
          matchesGoldenFile('../goldens/lyrics-shadow-song-$size.png'),
        );
      });
    }

    testWidgets('Linen keeps dark words with no shadow', (t) async {
      await show(t, picture(bible(more: {'bg': 'linen'})));
      await expectLater(
        find.byType(StageSurface),
        matchesGoldenFile('../goldens/lyrics-shadow-linen.png'),
      );
    });

    testWidgets('the Look section with the switch', (t) async {
      await openLyrics(t, running: false);
      await openRow(t, 'lyrics-look');
      await t.ensureVisible(find.byKey(k('lyrics-shadow-toggle')));
      await settle(t);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/lyrics-look-shadow-1366.png'),
      );
    });
  });
}
