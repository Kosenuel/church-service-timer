import 'dart:convert';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:flutter/painting.dart' show Size;
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';

/// The scrolling notice's saved data: the saved notices, the last choices,
/// the group switch "Shows notices", the backup, and what a snapshot says.
/// See docs/SCREENS-PANEL-DESIGN.md, Notices.
void main() {
  group('NoticeSettings', () {
    test('start with the three example notices, 3 times, Normal', () {
      final s = NoticeSettings();
      expect(s.saved, [
        'Lost child at the welcome desk. Parents, please come now.',
        'A car is blocking the gate: plate ___',
        'Second service starts in 15 minutes.',
      ]);
      expect(s.times, '3');
      expect(s.speed, 'normal');
      expect(s.isDefault, isTrue);
    });

    test('data from before notices reads as the defaults', () {
      for (final old in [null, <String, dynamic>{}, 5, 'x', <String>[]]) {
        expect(NoticeSettings.fromJson(old).isDefault, isTrue, reason: '$old');
      }
      // A missing list is the examples; an empty one is the church's choice.
      expect(NoticeSettings.fromJson({'times': '1'}).saved, hasLength(3));
      expect(NoticeSettings.fromJson({'saved': []}).saved, isEmpty);
      expect(
        NoticeSettings.fromJson({'times': 'often', 'speed': 'warp'}).times,
        '3',
      );
      expect(NoticeSettings.fromJson({'speed': 'warp'}).speed, 'normal');
    });

    test('round trips, and tidies what it reads', () {
      final s = NoticeSettings(saved: const ['Gate open'], times: 'until');
      final back = NoticeSettings.fromJson(
        jsonDecode(jsonEncode(s.toJson())) as Map,
      );
      expect(back.saved, ['Gate open']);
      expect(back.times, 'until');
      final messy = NoticeSettings.fromJson({
        'saved': ['  Two\n lines ', 'two lines', '', 7, 'x' * 300],
      });
      expect(messy.saved.first, 'Two lines');
      expect(messy.saved, hasLength(2), reason: 'a repeat and junk go');
      expect(messy.saved.last.length, noticeMaxLength);
    });

    test('saves, removes and puts back; no repeats, at most 12', () {
      var s = NoticeSettings(saved: const []);
      expect(s.withSaved('  '), isNull);
      s = s.withSaved('Gate open')!;
      expect(s.withSaved('GATE OPEN'), isNull);
      s = s.withSaved('Rain at the car park')!;
      final gone = s.withoutSaved(0);
      expect(gone.saved, ['Rain at the car park']);
      expect(gone.withSavedAt(0, 'Gate open').saved, s.saved);
      var full = NoticeSettings(saved: const []);
      for (var i = 0; i < noticeSavedLimit; i++) {
        full = full.withSaved('Notice $i')!;
      }
      expect(full.withSaved('One more'), isNull);
    });

    test('a typed notice is one line of at most 120 characters', () {
      expect(noticeTextValue(' a \n b\t c '), 'a b c');
      expect(noticeTextValue('y' * 200).length, 120);
      expect(noticeTextValue('   '), '');
    });
  });

  group('the pass and the pieces', () {
    test('a pass is the same screen widths on every screen', () {
      double seconds(Size s, double text) => noticePassSeconds(
        textWidth: text,
        screenWidth: s.width,
        bandHeight: noticeBandHeight(s.width, s.height),
        speed: 'normal',
      );
      // Text twice the track wide takes (1 + 2) / speed of a track's worth.
      const wide = Size(1920, 1080);
      final band = noticeBandHeight(wide.width, wide.height);
      expect(band, 108);
      final track = wide.width - noticeTabWidth(band);
      expect(
        seconds(wide, track * 2),
        closeTo(3 * track / (wide.width * .16), 1e-9),
      );
      // Faster is shorter.
      expect(
        noticePassSeconds(
          textWidth: 800,
          screenWidth: 1920,
          bandHeight: 108,
          speed: 'fast',
        ),
        lessThan(
          noticePassSeconds(
            textWidth: 800,
            screenWidth: 1920,
            bandHeight: 108,
            speed: 'slow',
          ),
        ),
      );
    });

    test('the band is a tenth of the shorter side', () {
      expect(noticeBandHeight(1920, 1080), 108);
      expect(noticeBandHeight(360, 780), 36);
      expect(noticeFontSize(100), 50);
    });

    test('reduced motion pieces keep whole words, up to 34 characters', () {
      final chunks = noticeChunks(
        'The owner of the car with plate UBA 123X, please come to the welcome desk.',
      );
      expect(chunks, [
        'The owner of the car with plate',
        'UBA 123X, please come to the',
        'welcome desk.',
      ]);
      for (final c in chunks) {
        expect(c.length, lessThanOrEqualTo(noticeChunkLength));
      }
      expect(noticeChunks('   '), isEmpty);
      expect(noticeChunks('Supercalifragilisticexpialidocious'), hasLength(1));
    });

    test('Black still shows a notice: a constant, not an accident', () {
      expect(noticeShowsOnBlack, isTrue);
    });
  });

  group('StageNotice in a snapshot', () {
    test('reads the field and only known values', () {
      final n = StageNotice.of({
        'notice': {'id': '4', 'text': ' Gate\nopen ', 'speed': 'fast'},
      })!;
      expect([n.id, n.text, n.speed], ['4', 'Gate open', 'fast']);
      expect(
        StageNotice.of({
          'notice': {'id': 2, 'text': 'x', 'speed': 'warp'},
        })!.speed,
        'normal',
      );
    });

    test('a snapshot without it, or with a broken one, shows none', () {
      expect(StageNotice.of({'displayText': '12:00'}), isNull);
      for (final bad in [
        'nope',
        {'id': '1'},
        {'text': 'x'},
        {'id': '1', 'text': '   '},
        {'id': '1', 'text': 4},
      ]) {
        expect(StageNotice.of({'notice': bad}), isNull, reason: '$bad');
      }
    });
  });

  group('Shows notices', () {
    test('on for every group to begin with, and for groups made later', () {
      final s = migrateScreens(
        self: (layout: 'timer', slides: true),
        web: (layout: 'timer', slides: true),
        paired: const [(id: 'a', layout: 'timer'), (id: 'b', layout: 'only')],
        pairedSlides: false,
      );
      expect([for (final g in s.groups) g.notices], everyElement(isTrue));
      expect(s.added('Choir', id: 'gchoir').byId('gchoir')!.notices, isTrue);
      expect(
        const ScreenGroup('x', 'X', 'timer').notices,
        isTrue,
        reason: 'the constructor default',
      );
    });

    test('groups saved before it read as on; off is kept', () {
      final old = ScreenGroup.tryRead({
        'id': 'room',
        'name': 'Room',
        'show': 'slides',
        'fallback': 'timer',
        'cues': false,
      })!;
      expect(old.notices, isTrue);
      final off = ScreenGroup.tryRead(old.withNotices(false).toJson())!;
      expect(off.notices, isFalse);
      // The other switches are untouched by it.
      expect(off.cues, old.cues);
      expect(off.withCues(true).notices, isFalse);
      expect(off.withShow('timer').notices, isFalse);
      expect(off.renamed('Hall').notices, isFalse);
    });

    test('a whole setup of old groups reads on', () {
      final s = ScreenSetup.tryRead({
        'groups': [
          {'id': 'room', 'name': 'A', 'show': 'slides', 'fallback': 'timer'},
          {'id': 'stage', 'name': 'B', 'show': 'timer', 'fallback': 'timer'},
        ],
        'default': 'stage',
      })!;
      expect(s.groups.every((g) => g.notices), isTrue);
    });

    test('the switch is saved with the app state and survives a copy', () {
      final s = AppState.fresh(start);
      s.screens = migrateScreens(
        self: (layout: 'timer', slides: true),
        web: (layout: 'timer', slides: true),
        paired: const [],
        pairedSlides: false,
      ).withNotices('web', false);
      final back = AppState.fromJson(
        jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
      );
      expect(back.screens!.byId('web')!.notices, isFalse);
      expect(back.screens!.byId('room')!.notices, isTrue);
      expect(s.copy().screens!.byId('web')!.notices, isFalse);
    });

    test('scenes leave it alone', () {
      var s = migrateScreens(
        self: (layout: 'timer', slides: true),
        web: (layout: 'timer', slides: true),
        paired: const [],
        pairedSlides: false,
      );
      s = s.sceneSaved('Worship', id: 's1').withNotices('room', false);
      final scene = s.sceneById('s1')!;
      expect(scene.toJson().toString(), isNot(contains('notices')));
      final applied = s.sceneApplied(scene);
      expect(applied.byId('room')!.notices, isFalse);
      expect(applied.byId('web')!.notices, isTrue);
    });
  });

  group('state and backups', () {
    Future<AppController> app() async {
      final c = AppController(FakePort());
      await c.initialize(startTicker: false);
      addTearDown(c.dispose);
      return c;
    }

    test('saved state from before notices opens with the defaults', () async {
      final c = await app();
      final json = c.state.toJson();
      expect(
        json,
        isNot(contains('notices')),
        reason: 'defaults are not written',
      );
      expect(json['version'], lessThan(24), reason: 'nothing is marked');
      expect(AppState.fromJson(json).notices.isDefault, isTrue);
    });

    test('notices in use mark saved state and backups as newer', () async {
      final c = await app();
      expect(c.state.usesNotices, isFalse);
      expect(
        (jsonDecode(exportBackup(c.state, c.now)) as Map)['schemaVersion'],
        lessThan(19),
      );
      // A saved choice that is not the starting one.
      await c.notice.setSpeed('fast');
      expect(c.state.usesNotices, isTrue);
      // The pictures' version reads saved state up to 23 and backups up to
      // 18: each refuses these and keeps what it has.
      expect(c.state.toJson()['version'], 24);
      expect(
        (jsonDecode(exportBackup(c.state, c.now)) as Map)['schemaVersion'],
        19,
      );
      final back = AppState.fromJson(
        jsonDecode(jsonEncode(c.state.toJson())) as Map<String, dynamic>,
      );
      expect(back.notices.speed, 'fast');
      // Back to the starting choice: nothing is marked any more.
      await c.notice.setSpeed('normal');
      expect(c.state.toJson()['version'], lessThan(24));
      // A group with Shows notices off marks them too.
      await c.screens.setNotices('web', false);
      expect(c.state.toJson()['version'], 24);
      expect(
        (jsonDecode(exportBackup(c.state, c.now)) as Map)['schemaVersion'],
        19,
      );
      final reread = AppState.fromJson(
        jsonDecode(jsonEncode(c.state.toJson())) as Map<String, dynamic>,
      );
      expect(reread.screens!.byId('web')!.notices, isFalse);
    });

    test('saved notices and choices are kept with the app state', () async {
      final c = await app();
      await c.notice.setTimes('until');
      await c.notice.setSpeed('fast');
      c.notice.setText('Rain: please use the side door');
      expect(await c.notice.saveCurrent(), isTrue);
      final back = AppState.fromJson(
        jsonDecode(jsonEncode(c.state.toJson())) as Map<String, dynamic>,
      );
      expect(back.notices.times, 'until');
      expect(back.notices.speed, 'fast');
      expect(back.notices.saved.last, 'Rain: please use the side door');
    });

    test(
      'a backup round trip carries them, a plain one stays at its version',
      () async {
        final c = await app();
        final plain = jsonDecode(exportBackup(c.state, c.now)) as Map;
        expect(plain['schemaVersion'], lessThan(19));
        expect(plain['data'], isNot(contains('notices')));
        // A plain backup restores with the starting notices.
        final restoredPlain = importBackup(jsonEncode(plain), c.now);
        expect(restoredPlain.notices.isDefault, isTrue);

        await c.notice.setSpeed('slow');
        c.notice.setText('Choir practice moved to 5pm');
        await c.notice.saveCurrent();
        await c.notice.removeSaved(0);
        final raw = exportBackup(c.state, c.now);
        // The pictures' version reads backups up to 18: it refuses this.
        expect((jsonDecode(raw) as Map)['schemaVersion'], 19);
        final restored = importBackup(raw, c.now);
        expect(restored.notices.speed, 'slow');
        expect(restored.notices.saved, c.state.notices.saved);
        expect(await c.restoreBackup(restored), isTrue);
        expect(c.notice.settings.speed, 'slow');
      },
    );

    test('a group with Shows notices off is carried by a backup', () async {
      final c = await app();
      await c.screens.setNotices('web', false);
      final raw = exportBackup(c.state, c.now);
      final restored = importBackup(raw, c.now);
      expect(restored.screens!.byId('web')!.notices, isFalse);
      expect(restored.screens!.byId('room')!.notices, isTrue);
      // With every switch on (and no scenes) nothing about groups is carried,
      // as before.
      await c.screens.setNotices('web', true);
      expect(
        (jsonDecode(exportBackup(c.state, c.now)) as Map)['data'],
        isNot(contains('screens')),
      );
    });
  });
}
