import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:church_service_timer/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/widget_setup.dart';

// Starting the service while Today's plan still has empty template slots
// asks first. See docs/LYRICS-DESIGN.md, "Starting with empty slots".

class DesktopReadyPort extends FakePort {
  @override
  bool get isDesktop => true;
  @override
  Future<Map<String, dynamic>> notificationStatus() async => {
    'enabled': true,
    'exact': true,
    'sound': true,
  };
}

class PhoneReadyPort extends FakePort {
  @override
  Future<Map<String, dynamic>> notificationStatus() async => {
    'enabled': true,
    'exact': true,
    'sound': true,
  };
}

ValueKey<String> k(String key) => ValueKey(key);

/// A template of [empty] slots, then one announcement that is the same
/// every week (so a plan from it is never all slots).
PlanTemplate templateWith(int empty) => PlanTemplate(
  id: 't1',
  name: 'Sunday morning',
  slots: [
    for (var i = 0; i < empty; i++)
      TemplateSlot(
        kind: 'song',
        label: [
          'Opening song',
          'Worship song 1',
          'Worship song 2',
          'Closing',
        ][i],
      ),
    const TemplateSlot(kind: 'announcement', itemId: 'welcome'),
  ],
);

final welcome = LyricItem(
  id: 'welcome',
  kind: 'announcement',
  title: 'Welcome',
  words: 'Welcome to Grace Chapel',
);

final holy = LyricItem(
  id: 'holy',
  kind: 'song',
  title: 'Holy, Holy, Holy',
  words: 'Verse 1\nHoly, holy, holy! Lord God Almighty!',
);

/// A loaded service on Live. [empty] is how many template slots Today's
/// plan has (null for no plan at all).
Future<AppController> ready(
  WidgetTester t, {
  int? empty,
  bool desktop = true,
  Size size = const Size(1366, 768),
  int? scheduleIn,
  double textScale = 1,
}) async {
  setScreen(t, size);
  final c = AppController(desktop ? DesktopReadyPort() : PhoneReadyPort());
  await c.initialize(startTicker: false);
  await c.lyrics.save(welcome);
  await c.lyrics.save(holy);
  await c.act('load', value: c.state.templates.last);
  if (scheduleIn != null) {
    await c.act('schedule', value: c.now.wall + scheduleIn * 60000);
  }
  if (empty != null) TodaysPlan.of(c).startFrom(templateWith(empty));
  await t.pumpWidget(
    MediaQuery(
      data: MediaQueryData.fromView(
        t.view,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: TimerApp(controller: c),
    ),
  );
  await t.pumpAndSettle();
  return c;
}

Future<void> pressStart(WidgetTester t) async {
  await t.ensureVisible(find.text('Start first segment'));
  await t.pumpAndSettle();
  await t.tap(find.text('Start first segment'));
  await t.pumpAndSettle();
}

final dialog = find.byKey(k('empty-slots'));

void main() {
  setUpAll(loadAppFonts);

  group('starting from Live', () {
    testWidgets('no plan: starts at once, nothing asked', (t) async {
      final c = await ready(t);
      await pressStart(t);
      expect(dialog, findsNothing);
      expect(c.state.session.active, isTrue);
    });

    testWidgets('a plan with every slot filled starts at once', (t) async {
      final c = await ready(t, empty: 1);
      final plan = TodaysPlan.of(c);
      plan.fill(plan.emptySlots.single.number, 'holy');
      await t.pumpAndSettle();
      await pressStart(t);
      expect(dialog, findsNothing);
      expect(c.state.session.active, isTrue);
    });

    testWidgets('a plan of fixed items only starts at once', (t) async {
      final c = await ready(t, empty: 0);
      expect(TodaysPlan.of(c).items, hasLength(1));
      await pressStart(t);
      expect(dialog, findsNothing);
      expect(c.state.session.active, isTrue);
    });

    testWidgets('one empty slot: named, and Start anyway starts', (t) async {
      final c = await ready(t, empty: 1);
      await pressStart(t);
      expect(dialog, findsOneWidget);
      expect(find.text('1 slot is still empty'), findsOneWidget);
      expect(
        find.text(
          '“Opening song” has nothing chosen yet. Empty slots are skipped on the screens.',
        ),
        findsOneWidget,
      );
      // Nothing has started while it is asked.
      expect(c.state.session.phase, 'ready');
      await t.tap(find.byKey(k('empty-slots-start')));
      await t.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(c.state.session.active, isTrue);
      expect(find.byKey(k('undo-start')), findsOneWidget);
    });

    testWidgets('four empty slots: three named, then "and 1 more"', (t) async {
      final c = await ready(t, empty: 4);
      await pressStart(t);
      expect(find.text('4 slots are still empty'), findsOneWidget);
      expect(
        find.text(
          '“Opening song”, “Worship song 1”, “Worship song 2” and 1 more have nothing chosen yet. Empty slots are skipped on the screens.',
        ),
        findsOneWidget,
      );
      expect(c.state.session.phase, 'ready');
    });

    testWidgets('filled slots are not counted', (t) async {
      final c = await ready(t, empty: 2);
      final plan = TodaysPlan.of(c);
      plan.fill(plan.emptySlots.first.number, 'holy');
      await t.pumpAndSettle();
      await pressStart(t);
      expect(find.text('1 slot is still empty'), findsOneWidget);
      expect(find.textContaining('“Worship song 1” has'), findsOneWidget);
    });

    testWidgets('Fill them first goes to the plan and starts nothing', (
      t,
    ) async {
      final c = await ready(t, empty: 2);
      await pressStart(t);
      await t.tap(find.byKey(k('empty-slots-fill')));
      await t.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(c.state.session.phase, 'ready');
      // On the Slides page, with the plan in view and the keyboard on the
      // first empty slot's Choose button.
      expect(find.byKey(k('todays-plan')), findsOneWidget);
      final first = TodaysPlan.of(c).emptySlots.first.number;
      final choose = find.byKey(k('plan-choose-$first'));
      expect(choose, findsOneWidget);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'first empty slot',
      );
      // Enter opens the chooser for that slot.
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.byKey(k('slot-choose-dialog')), findsOneWidget);
    });

    testWidgets('Fill them first on a phone scrolls the plan into view', (
      t,
    ) async {
      final c = await ready(
        t,
        empty: 3,
        desktop: false,
        size: const Size(360, 780),
      );
      await pressStart(t);
      await t.tap(find.byKey(k('empty-slots-fill')));
      await t.pumpAndSettle();
      expect(c.state.session.phase, 'ready');
      final first = TodaysPlan.of(c).emptySlots.first.number;
      final choose = find.byKey(k('plan-choose-$first'));
      final view = t.getRect(find.byKey(k('lyrics-column-narrow')));
      expect(t.getRect(choose).top, greaterThanOrEqualTo(view.top));
      expect(t.getRect(choose).bottom, lessThanOrEqualTo(view.bottom));
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'first empty slot',
      );
    });

    testWidgets('closing it with Escape neither starts nor remembers', (
      t,
    ) async {
      final c = await ready(t, empty: 1);
      await pressStart(t);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(c.state.session.phase, 'ready');
      expect(find.byKey(k('todays-plan')), findsNothing);
      await pressStart(t);
      expect(dialog, findsOneWidget);
    });

    testWidgets('Enter on the dialog is Fill them first, never Start anyway', (
      t,
    ) async {
      final c = await ready(t, empty: 1);
      await pressStart(t);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(c.state.session.phase, 'ready');
      expect(find.byKey(k('todays-plan')), findsOneWidget);
    });

    testWidgets('Start anyway is remembered for the same service', (t) async {
      final c = await ready(t, empty: 2);
      await pressStart(t);
      await t.tap(find.byKey(k('empty-slots-start')));
      await t.pumpAndSettle();
      expect(c.state.session.active, isTrue);
      await t.tap(find.text('Undo start'));
      await t.pumpAndSettle();
      expect(c.state.session.phase, 'ready');
      // The same service starts again without the question.
      await pressStart(t);
      expect(dialog, findsNothing);
      expect(c.state.session.active, isTrue);
    });

    testWidgets('a different service asks again', (t) async {
      final c = await ready(t, empty: 2);
      await pressStart(t);
      await t.tap(find.byKey(k('empty-slots-start')));
      await t.pumpAndSettle();
      await t.tap(find.text('Undo start'));
      await t.pumpAndSettle();
      // Setting up another service, with its empty slots still there.
      await c.act('cancelReady');
      await c.act('load', value: c.state.templates.last);
      await t.pumpAndSettle();
      await pressStart(t);
      expect(dialog, findsOneWidget);
    });

    testWidgets('slots filled later are not asked about', (t) async {
      final c = await ready(t, empty: 1);
      await pressStart(t);
      await t.tap(find.byKey(k('empty-slots-fill')));
      await t.pumpAndSettle();
      final plan = TodaysPlan.of(c);
      plan.fill(plan.emptySlots.single.number, 'holy');
      await t.pumpAndSettle();
      expect(c.state.session.phase, 'ready');
    });

    testWidgets('the command palette asks the same question', (t) async {
      final c = await ready(t, empty: 1);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyK);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      await t.tap(find.byKey(k('command-start-first')));
      await t.pumpAndSettle();
      expect(dialog, findsOneWidget);
      expect(c.state.session.phase, 'ready');
      await t.tap(find.byKey(k('empty-slots-start')));
      await t.pumpAndSettle();
      expect(c.state.session.active, isTrue);
    });

    testWidgets('a start time in the future: early start first, then slots', (
      t,
    ) async {
      final c = await ready(t, empty: 1, scheduleIn: 20);
      await pressStart(t);
      expect(find.byKey(k('early-start')), findsOneWidget);
      expect(dialog, findsNothing);
      await t.tap(find.text('Start now'));
      await t.pumpAndSettle();
      expect(dialog, findsOneWidget);
      await t.tap(find.byKey(k('empty-slots-start')));
      await t.pumpAndSettle();
      expect(c.state.session.active, isTrue);
    });

    testWidgets('a start time that arrives starts nothing and asks nothing', (
      t,
    ) async {
      final c = await ready(t, empty: 2, scheduleIn: 1);
      final port = c.port as FakePort;
      port.at = after(5 * 60);
      await c.tick();
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      // The countdown ran out; the operator still starts it by hand.
      expect(c.state.session.phase, 'ready');
      expect(dialog, findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('every window', () {
    for (final (name, size, desktop) in const [
      ('phone', Size(360, 780), false),
      ('phone sideways', Size(780, 360), false),
      ('1366', Size(1366, 768), true),
      ('1920', Size(1920, 1080), true),
    ]) {
      for (final scale in [1.0, 1.6]) {
        testWidgets('the warning fits a $name at text $scale', (t) async {
          await ready(
            t,
            empty: 4,
            desktop: desktop,
            size: size,
            textScale: scale,
          );
          await pressStart(t);
          expect(dialog, findsOneWidget);
          expect(t.takeException(), isNull);
          // Both answers are on screen.
          final view = Offset.zero & size;
          for (final key in ['empty-slots-fill', 'empty-slots-start']) {
            final r = t.getRect(find.byKey(k(key)));
            expect(view.contains(r.topLeft), isTrue, reason: key);
            expect(view.contains(r.bottomRight), isTrue, reason: key);
          }
        });
      }
    }
  });

  group('screenshots', () {
    for (final (name, size, desktop) in const [
      ('1366', Size(1366, 768), true),
      ('phone', Size(360, 780), false),
    ]) {
      testWidgets('the warning, $name', (t) async {
        await ready(t, empty: 4, desktop: desktop, size: size);
        await pressStart(t);
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/plan-empty-slots-start-$name.png'),
        );
      });
    }

    testWidgets('the warning for one slot, phone', (t) async {
      await ready(t, empty: 1, desktop: false, size: const Size(360, 780));
      await pressStart(t);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/plan-empty-slots-start-one-phone.png'),
      );
    });
  });
}
