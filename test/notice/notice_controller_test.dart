import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/pairing/notice_band.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/widget_setup.dart';

/// The host's side of the scrolling notice: which groups get it, counting
/// the passes by time, what stops it and what does not, and what each kind
/// of screen is sent. See docs/SCREENS-PANEL-DESIGN.md, Notices.
void main() {
  setUpAll(loadAppFonts);

  const text =
      'The owner of the car with plate UBA 123X, please come to the desk.';

  Future<AppController> ready({bool service = true}) async {
    final c = AppController(FakePort());
    await c.initialize(startTicker: false);
    addTearDown(c.dispose);
    if (service) {
      await c.act(
        'load',
        value: Timeline('Sunday', const [
          Segment('Worship', 20),
          Segment('Sermon', 30),
        ], DisplaySettings()),
      );
      await c.act('start');
    }
    for (final (id, words) in [
      ('well', 'Verse 1\nIt is well with my soul'),
      ('grace', 'Verse 1\nAmazing grace how sweet the sound'),
    ]) {
      await c.lyrics.save(
        LyricItem(id: id, kind: 'song', title: id, words: words),
      );
    }
    c.lyrics.show('well', 0);
    return c;
  }

  /// Runs [body] on a ready controller and, as a test must leave no timer
  /// behind, stops any notice still running at the end.
  Future<void> within(
    WidgetTester t,
    Future<void> Function(AppController c) body,
  ) async {
    final c = await ready();
    try {
      await body(c);
    } finally {
      c.notice.stop();
    }
  }

  Duration pass(String speed) => Duration(
    milliseconds: (noticeReferencePassSeconds(text, speed) * 1000).round(),
  );

  Future<void> show(
    AppController c, {
    String times = '3',
    String speed = 'normal',
  }) async {
    await c.notice.setTimes(times);
    await c.notice.setSpeed(speed);
    c.notice.setText(text);
    expect(c.notice.show(), isTrue);
  }

  group('counting the passes', () {
    testWidgets(
      'once: it runs one pass and stops everywhere',
      (t) => within(t, (c) async {
        await show(c, times: '1');
        expect(c.notice.running, isTrue);
        expect(c.notice.status, 'Showing on 3 groups · 1 of 1');
        expect(c.stageWindowSnapshot()['notice'], isNotNull);
        await t.pump(pass('normal') - const Duration(milliseconds: 5));
        expect(c.notice.running, isTrue);
        await t.pump(const Duration(milliseconds: 10));
        expect(c.notice.running, isFalse);
        expect(c.notice.status, 'Not showing');
        expect(c.stageWindowSnapshot().containsKey('notice'), isFalse);
      }),
    );

    testWidgets(
      '3 times: 1 of 3, 2 of 3, 3 of 3, then it stops',
      (t) => within(t, (c) async {
        await show(c, times: '3');
        final one = pass('normal');
        expect(c.notice.status, endsWith('1 of 3'));
        await t.pump(one + const Duration(milliseconds: 1));
        expect(c.notice.status, endsWith('2 of 3'));
        await t.pump(one);
        expect(c.notice.status, endsWith('3 of 3'));
        expect(c.notice.running, isTrue);
        await t.pump(one);
        expect(c.notice.running, isFalse);
      }),
    );

    testWidgets(
      'until I stop: it keeps going, and says so',
      (t) => within(t, (c) async {
        await show(c, times: 'until');
        expect(c.notice.status, 'Showing on 3 groups · until you stop it');
        for (var i = 0; i < 12; i++) {
          await t.pump(pass('normal'));
        }
        expect(c.notice.running, isTrue);
        c.notice.stop();
        expect(c.notice.running, isFalse);
      }),
    );

    testWidgets(
      'a pass is timed from the text on the reference screen, '
      'so a faster speed ends sooner',
      (t) => within(t, (c) async {
        await show(c, times: '1', speed: 'fast');
        expect(pass('fast'), lessThan(pass('slow')));
        await t.pump(pass('fast') + const Duration(milliseconds: 5));
        expect(c.notice.running, isFalse);
      }),
    );

    testWidgets(
      'Show again starts over with the text typed now; editing '
      'while it runs changes nothing',
      (t) => within(t, (c) async {
        await show(c, times: '3');
        final first = c.stageWindowSnapshot()['notice'] as Map;
        await t.pump(pass('normal') + const Duration(milliseconds: 1));
        expect(c.notice.status, endsWith('2 of 3'));
        c.notice.setText('Service moved to the hall');
        expect(
          (c.stageWindowSnapshot()['notice'] as Map)['text'],
          first['text'],
        );
        expect(c.notice.show(), isTrue);
        final second = c.stageWindowSnapshot()['notice'] as Map;
        expect(second['text'], 'Service moved to the hall');
        expect(second['id'], isNot(first['id']));
        expect(c.notice.status, endsWith('1 of 3'));
        // The old run's timer does not end the new one early.
        await t.pump(pass('normal') * 2 - const Duration(milliseconds: 500));
        expect(c.notice.running, isTrue);
      }),
    );
  });

  group('what stops it', () {
    testWidgets(
      'Stop now',
      (t) => within(t, (c) async {
        await show(c, times: 'until');
        c.notice.stop();
        expect(c.notice.running, isFalse);
        expect(c.stageWindowSnapshot().containsKey('notice'), isFalse);
      }),
    );

    testWidgets(
      'Panic',
      (t) => within(t, (c) async {
        await show(c, times: 'until');
        c.lyrics.panic();
        expect(c.notice.running, isFalse);
        expect(c.stageWindowSnapshot().containsKey('notice'), isFalse);
      }),
    );

    testWidgets(
      'the end of the service',
      (t) => within(t, (c) async {
        await show(c, times: 'until');
        expect(await c.act('end'), isTrue);
        expect(c.state.session.active, isFalse);
        expect(c.notice.running, isFalse);
      }),
    );

    testWidgets(
      'Clear, Black, Next and another item do not',
      (t) => within(t, (c) async {
        await show(c, times: 'until');
        void stillRunning(String why) {
          expect(c.notice.running, isTrue, reason: why);
          expect(c.stageWindowSnapshot()['notice'], isNotNull, reason: why);
        }

        c.lyrics.clear();
        stillRunning('Clear');
        c.lyrics.show('well', 0);
        stillRunning('a slide');
        c.lyrics.toggleBlack();
        stillRunning('Black on');
        c.lyrics.toggleBlack();
        stillRunning('Black off');
        c.lyrics.next(selected: 'well');
        stillRunning('Next');
        c.lyrics.show('grace', 0);
        stillRunning('another item');
        await c.act('next');
        stillRunning('Next on Live');
      }),
    );
  });

  group('which groups', () {
    testWidgets(
      'every group to begin with; the switch and the ticks decide',
      (t) => within(t, (c) async {
        final ids = [for (final g in c.screens.setup.groups) g.id];
        expect([for (final g in c.notice.targetGroups) g.id], ids);
        await c.screens.setNotices('web', false);
        expect(c.notice.targetGroups.map((g) => g.id), isNot(contains('web')));
        // Ticking one for this notice only.
        c.notice.tick('web', true);
        expect(c.notice.targetGroups.map((g) => g.id), contains('web'));
        expect(c.notice.customTicks, isTrue);
        c.notice.tick('room', false);
        expect(c.notice.targetGroups.map((g) => g.id), isNot(contains('room')));
        expect(
          c.screens.setup.byId('room')!.notices,
          isTrue,
          reason: 'unchanged',
        );
        // Follow the Screens page: back to the switches.
        c.notice.followScreens();
        expect(c.notice.customTicks, isFalse);
        expect(c.notice.targetGroups.map((g) => g.id), ['room', 'stage']);
      }),
    );

    testWidgets(
      'ticking a group back to its switch is not a custom choice',
      (t) => within(t, (c) async {
        c.notice.tick('room', false);
        expect(c.notice.customTicks, isTrue);
        c.notice.tick('room', true);
        expect(c.notice.customTicks, isFalse);
      }),
    );

    testWidgets(
      'Show needs text and a group',
      (t) => within(t, (c) async {
        expect(c.notice.canShow, isFalse, reason: 'nothing typed');
        expect(c.notice.show(), isFalse);
        c.notice.setText('   ');
        expect(c.notice.canShow, isFalse);
        c.notice.setText('Gate open');
        expect(c.notice.canShow, isTrue);
        for (final g in c.screens.setup.groups) {
          c.notice.tick(g.id, false);
        }
        expect(c.notice.canShow, isFalse, reason: 'no group ticked');
        expect(c.notice.show(), isFalse);
        expect(c.notice.running, isFalse);
      }),
    );

    testWidgets(
      'only the ticked groups are sent it',
      (t) => within(t, (c) async {
        c.notice.setText('Gate open');
        c.notice.tick('web', false);
        c.notice.tick('stage', false);
        expect(c.notice.show(), isTrue);
        expect(c.notice.status, 'Showing on 1 group · 1 of 3');
        expect(
          c.stageWindowSnapshot()['notice'],
          isNotNull,
          reason: 'This computer is in Church Auditorium',
        );
        Json peer(String key, {bool slides = true}) => c.screens.decorate(
          {'displayText': '10:00'},
          key,
          LyricTarget.stage,
          slides: slides,
        );
        await c.screens.move('pair:phone', 'stage');
        await c.screens.move('pair:tablet', 'room');
        expect(peer('pair:phone').containsKey('notice'), isFalse);
        expect(peer('pair:tablet')['notice'], isNotNull);
        // A phone following the rundown is not a stage screen.
        expect(
          peer('pair:tablet', slides: false).containsKey('notice'),
          isFalse,
        );
        // The group is fixed when Show is pressed.
        await c.screens.move('pair:phone', 'room');
        expect(peer('pair:phone')['notice'], isNotNull);
        await c.screens.setNotices('room', false);
        expect(
          peer('pair:phone')['notice'],
          isNotNull,
          reason: 'running notice',
        );
      }),
    );

    testWidgets(
      'the LED sign is never sent one',
      (t) => within(t, (c) async {
        await show(c, times: 'until');
        // The sign is fed by its own output (see hardware), not by a snapshot
        // that goes through the groups.
        expect(c.state.session.timeline, isNotNull);
        final led = c.pairedSnapshot(false);
        expect(led.containsKey('notice'), isFalse);
      }),
    );
  });

  group('what each kind of screen is sent', () {
    testWidgets(
      'the same field on this computer, the simulator, a paired '
      'screen and a web screen',
      (t) => within(t, (c) async {
        await show(c, times: 'until');
        final want = StageNotice.of(c.stageWindowSnapshot())!;
        expect(want.text, text);
        expect(StageNotice.of(c.stageSimulatorSnapshot())!.text, text);
        expect(
          StageNotice.of(
            c.screens.decorate({'a': 1}, 'pair:x', LyricTarget.stage),
          )!.id,
          want.id,
        );
        expect(
          StageNotice.of(
            c.screens.decorate({'a': 1}, 'web:tok', LyricTarget.web),
          )!.id,
          want.id,
        );
      }),
    );

    testWidgets(
      'a snapshot from before notices has no field and is left '
      'as it was',
      (t) => within(t, (c) async {
        final before = c.stageWindowSnapshot();
        expect(before.containsKey('notice'), isFalse);
        await show(c, times: 'until');
        c.notice.stop();
        expect(c.stageWindowSnapshot().keys.toSet(), before.keys.toSet());
      }),
    );

    testWidgets(
      'the field is purely additive: take it off and an older screen is '
      'sent exactly what it was sent before',
      (t) => within(t, (c) async {
        final before = c.stageWindowSnapshot();
        await show(c, times: 'until');
        final during = c.stageWindowSnapshot();
        expect(during['notice'], isNotNull);
        expect(Map.of(during)..remove('notice'), before);
        // The same for a paired screen and a web screen.
        for (final (key, kind) in [
          ('pair:x', LyricTarget.stage),
          ('web:t', LyricTarget.web),
        ]) {
          c.notice.stop();
          final plain = c.screens.decorate({'a': 1}, key, kind);
          await show(c, times: 'until');
          final noticed = c.screens.decorate({'a': 1}, key, kind);
          expect(Map.of(noticed)..remove('notice'), plain, reason: key);
        }
      }),
    );

    testWidgets(
      'Esc does not stop a notice',
      (t) => within(t, (c) async {
        await show(c, times: 'until');
        // Esc on the Slides page: clear the slide (or close a section).
        c.lyrics.clear();
        expect(c.notice.running, isTrue);
        c.lyrics.setPaneSection('look');
        c.lyrics.setPaneSection(null);
        expect(c.notice.running, isTrue);
      }),
    );
  });
}
