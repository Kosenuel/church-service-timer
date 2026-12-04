import 'dart:async';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/plan_panel.dart'
    show planAddRowHeight;
import 'package:church_service_timer/lyrics/plan_templates_ui.dart'
    show showAddFromLibraryDialog;
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget_setup.dart';
import 'lyrics_page_test.dart' show settle;
import 'plan_templates_page_test.dart'
    show golden, open, sundayTemplate, welcome;
import 'todays_plan_test.dart' show planTitles, reveal;

// "Add from the Library" under Today's plan: the chooser, what it adds, and
// what a full plan does. See docs/LYRICS-DESIGN.md, "Adding from the
// Library".

ValueKey<String> k(String key) => ValueKey(key);

final shepherd = LyricItem(
  id: 'shepherd',
  kind: 'sermon',
  title: 'The Good Shepherd',
  by: 'Pastor Samuel',
  deck: const [
    DeckSlide(layout: 'title', heading: 'The Good Shepherd'),
    DeckSlide(layout: 'bullets', heading: 'He knows his sheep', points: ['A']),
  ],
);

final psalm = LyricItem(
  id: 'psalm',
  kind: 'scripture',
  title: 'Psalm 23:1-2',
  version: 'KJV',
  verses: const [
    LyricVerse(23, 1, 'The Lord is my shepherd; I shall not want.'),
    LyricVerse(23, 2, 'He maketh me to lie down in green pastures.'),
  ],
);

/// The Library with a song, an announcement, a sermon and a saved passage
/// beside the three songs the page starts with.
Future<AppController> openWithLibrary(
  WidgetTester t, {
  Size size = const Size(1366, 768),
  bool desktop = true,
  double textScale = 1,
  List<PlanTemplate> templates = const [],
}) async {
  final c = await open(
    t,
    size: size,
    desktop: desktop,
    textScale: textScale,
    templates: templates,
  );
  await t.runAsync(() async {
    await c.lyrics.save(shepherd);
    await c.lyrics.save(psalm);
  });
  await settle(t);
  return c;
}

/// Presses Tab until the keyboard is on the button with [key].
Future<void> tabTo(WidgetTester t, String key) async {
  for (var i = 0; i < 150; i++) {
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus?.findAncestorWidgetOfExactType<OutlinedButton>()?.key == k(key)) {
      return;
    }
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
  }
  fail('Tab never reached $key');
}

Future<void> openAdd(WidgetTester t) async {
  await t.tap(find.byKey(k('plan-add')));
  await settle(t);
}

void main() {
  setUpAll(loadAppFonts);

  group('the button', () {
    testWidgets('sits under the rows and opens the chooser', (t) async {
      final c = await openWithLibrary(t);
      final plan = TodaysPlan.of(c);
      plan.addLibrary(c.state.lyrics.byId('holy')!);
      await settle(t);
      final rows = find.byKey(k('plan-list'));
      expect(
        t.getTopLeft(find.byKey(k('plan-add'))).dy,
        greaterThan(t.getBottomLeft(rows).dy),
      );
      await openAdd(t);
      expect(find.byKey(k('plan-add-dialog')), findsOneWidget);
      expect(find.text('Add from the Library'), findsWidgets);
    });

    testWidgets('is in the empty plan’s start box too', (t) async {
      final c = await openWithLibrary(t, templates: const [sundayTemplate]);
      expect(TodaysPlan.of(c).isEmpty, isTrue);
      expect(find.byKey(k('plan-start-default')), findsOneWidget);
      expect(find.byKey(k('plan-add')), findsOneWidget);
      await openAdd(t);
      await t.tap(find.byKey(k('slot-choose-holy')));
      await settle(t);
      expect(planTitles(c), ['Holy, Holy, Holy']);
      // A plan with a row has it under the row, and only once.
      expect(find.byKey(k('plan-add')), findsOneWidget);
    });

    testWidgets('does not move the slides out of reach on a long plan', (
      t,
    ) async {
      final c = await openWithLibrary(t);
      final plan = TodaysPlan.of(c);
      for (final i in c.state.lyrics.items) {
        plan.addLibrary(i);
      }
      await settle(t);
      // The rows scroll in their own box, and the button under it is in view.
      final view = t.getRect(find.byKey(k('lyrics-column-slides')));
      final add = t.getRect(find.byKey(k('plan-add')));
      expect(add.bottom, lessThan(view.bottom));
      // The button and its gap come off the box's height, so the slides
      // under the plan stay where they were.
      expect(planAddRowHeight, 8 + add.height);
      expect(
        t.getRect(find.byKey(k('plan-list'))).height + planAddRowHeight,
        lessThanOrEqualTo(460),
      );
    });
  });

  group('adding', () {
    testWidgets('puts the item at the end, with Undo', (t) async {
      final c = await openWithLibrary(t);
      final plan = TodaysPlan.of(c);
      plan.addLibrary(c.state.lyrics.byId('holy')!);
      await settle(t);
      await openAdd(t);
      await t.tap(find.byKey(k('slot-choose-shepherd')));
      await settle(t);
      expect(find.byKey(k('plan-add-dialog')), findsNothing);
      expect(planTitles(c), ['Holy, Holy, Holy', 'The Good Shepherd']);
      expect(
        find.text('Added “The Good Shepherd” to today’s plan.'),
        findsOneWidget,
      );
      await t.tap(find.byKey(k('plan-undo')));
      await settle(t);
      expect(planTitles(c), ['Holy, Holy, Holy']);
    });

    testWidgets('lists every kind, last used first, and narrows by kind', (
      t,
    ) async {
      final c = await openWithLibrary(t);
      c.lyrics.show('well', 0);
      await settle(t);
      await openAdd(t);
      for (final id in ['amazing', 'holy', 'well', 'welcome', 'shepherd']) {
        expect(find.byKey(k('slot-choose-$id')), findsOneWidget, reason: id);
      }
      expect(find.byKey(k('slot-choose-psalm')), findsOneWidget);
      // The one used last is first.
      final tiles = [
        for (final w in t.widgetList<ListTile>(find.byType(ListTile)))
          (w.key as ValueKey<String>).value,
      ];
      expect(tiles.first, 'slot-choose-well');
      await t.tap(find.byKey(k('plan-add-kind-announcement')));
      await settle(t);
      expect(find.byKey(k('slot-choose-welcome')), findsOneWidget);
      expect(find.byKey(k('slot-choose-holy')), findsNothing);
      await t.tap(find.byKey(k('plan-add-kind-all')));
      await settle(t);
      expect(find.byKey(k('slot-choose-holy')), findsOneWidget);
    });

    testWidgets('only offers the kinds the Library has', (t) async {
      final c = await open(t);
      await settle(t);
      await openAdd(t);
      expect(find.byKey(k('plan-add-kind-song')), findsOneWidget);
      expect(find.byKey(k('plan-add-kind-announcement')), findsOneWidget);
      expect(find.byKey(k('plan-add-kind-sermon')), findsNothing);
      expect(find.byKey(k('plan-add-kind-picture')), findsNothing);
      expect(c.state.lyrics.items.any((i) => i.kind == 'sermon'), isFalse);
    });

    testWidgets('searches title, credit and words', (t) async {
      await openWithLibrary(t);
      await openAdd(t);
      await t.enterText(find.byKey(k('slot-choose-search')), 'heber');
      await settle(t);
      expect(find.byKey(k('slot-choose-holy')), findsOneWidget);
      expect(find.byKey(k('slot-choose-amazing')), findsNothing);
      await t.enterText(find.byKey(k('slot-choose-search')), 'zzz');
      await settle(t);
      expect(find.text('Nothing matches.'), findsOneWidget);
    });

    testWidgets('an item already in the plan is marked and cannot be added', (
      t,
    ) async {
      final c = await openWithLibrary(t);
      final plan = TodaysPlan.of(c);
      plan.addLibrary(c.state.lyrics.byId('holy')!);
      await settle(t);
      await openAdd(t);
      expect(find.text('In the plan'), findsOneWidget);
      expect(
        t.widget<ListTile>(find.byKey(k('slot-choose-holy'))).enabled,
        isFalse,
      );
      await t.tap(find.byKey(k('slot-choose-holy')));
      await settle(t);
      // Still open; nothing added.
      expect(find.byKey(k('plan-add-dialog')), findsOneWidget);
      expect(planTitles(c), ['Holy, Holy, Holy']);
      expect(find.text('Add'), findsWidgets);
    });

    testWidgets('an archived item is not offered', (t) async {
      final c = await openWithLibrary(t);
      await t.runAsync(
        () => c.lyrics.save(
          c.state.lyrics.byId('holy')!.copyWith(archived: true),
        ),
      );
      await settle(t);
      await openAdd(t);
      expect(find.byKey(k('slot-choose-holy')), findsNothing);
      expect(find.byKey(k('slot-choose-amazing')), findsOneWidget);
    });

    testWidgets('an empty Library says so', (t) async {
      final c = await open(t);
      await t.runAsync(() async {
        for (final i in [...c.state.lyrics.items]) {
          await c.lyrics.delete(i.id);
        }
      });
      await settle(t);
      await openAdd(t);
      expect(find.text('There is nothing in the Library yet.'), findsOneWidget);
    });

    testWidgets('Cancel adds nothing', (t) async {
      final c = await openWithLibrary(t);
      await openAdd(t);
      await t.tap(find.text('Cancel'));
      await settle(t);
      expect(find.byKey(k('plan-add-dialog')), findsNothing);
      expect(TodaysPlan.of(c).isEmpty, isTrue);
    });

    testWidgets('a slot’s chooser still offers its own kind only', (t) async {
      final c = await openWithLibrary(t, templates: const [sundayTemplate]);
      final plan = TodaysPlan.of(c)..startFrom(sundayTemplate);
      await settle(t);
      await t.tap(find.byKey(k('plan-choose-${plan.items.first.number}')));
      await settle(t);
      expect(find.byKey(k('slot-choose-dialog')), findsOneWidget);
      expect(find.byKey(k('plan-add-kind-all')), findsNothing);
      expect(find.byKey(k('slot-choose-shepherd')), findsNothing);
      expect(find.byKey(k('slot-choose-holy')), findsOneWidget);
    });
  });

  group('a full plan', () {
    /// 40 announcements in the plan, none of them shown yet, and a song
    /// that is not in it.
    Future<(AppController, TodaysPlan)> fullPlan(WidgetTester t) async {
      final c = await openWithLibrary(t);
      await t.runAsync(() async {
        for (var i = 1; i <= planLimit; i++) {
          await c.lyrics.save(
            LyricItem(
              id: 'n$i',
              kind: 'announcement',
              title: 'Notice $i',
              words: 'Words $i',
            ),
          );
        }
      });
      final plan = TodaysPlan.of(c);
      for (var i = 1; i <= planLimit; i++) {
        plan.addLibrary(c.state.lyrics.byId('n$i')!);
      }
      await settle(t);
      expect(plan.items, hasLength(planLimit));
      return (c, plan);
    }

    testWidgets('says what adding lets go of, and does it, with Undo', (
      t,
    ) async {
      final (c, plan) = await fullPlan(t);
      await openAdd(t);
      expect(
        find.text(
          'Today’s plan holds 40 things. Adding one lets go of “Notice 1”.',
        ),
        findsOneWidget,
      );
      await t.tap(find.byKey(k('slot-choose-holy')));
      await settle(t);
      expect(plan.items, hasLength(planLimit));
      expect(planTitles(c).first, 'Notice 2');
      expect(planTitles(c).last, 'Holy, Holy, Holy');
      expect(
        find.text(
          'Added “Holy, Holy, Holy” to today’s plan. It holds 40 things, so “Notice 1” was let go.',
        ),
        findsOneWidget,
      );
      // Undo puts everything back, in its place.
      await t.tap(find.byKey(k('plan-undo')));
      await settle(t);
      expect(plan.items, hasLength(planLimit));
      expect(planTitles(c).first, 'Notice 1');
      expect(planTitles(c).last, 'Notice 40');
    });

    testWidgets('lets go of the first one already shown, not the first', (
      t,
    ) async {
      final (c, plan) = await fullPlan(t);
      plan.markShown('n3');
      await settle(t);
      await openAdd(t);
      expect(find.textContaining('lets go of “Notice 3”'), findsOneWidget);
      await t.tap(find.byKey(k('slot-choose-holy')));
      await settle(t);
      expect(planTitles(c).first, 'Notice 1');
      expect(planTitles(c), isNot(contains('Notice 3')));
      await t.tap(find.byKey(k('plan-undo')));
      await settle(t);
      expect(planTitles(c)[2], 'Notice 3');
    });

    testWidgets('one short of full says nothing about it', (t) async {
      final (c, plan) = await fullPlan(t);
      plan.remove(plan.items.last.number);
      await settle(t);
      await openAdd(t);
      expect(find.byKey(k('plan-add-full')), findsNothing);
      await t.tap(find.byKey(k('slot-choose-holy')));
      await settle(t);
      expect(plan.items, hasLength(planLimit));
      expect(find.textContaining('was let go'), findsNothing);
      expect(planTitles(c).first, 'Notice 1');
    });
  });

  group('from the keyboard', () {
    testWidgets('Tab to the button, Enter, type, Enter adds the first', (
      t,
    ) async {
      final c = await openWithLibrary(t);
      TodaysPlan.of(c).addLibrary(c.state.lyrics.byId('holy')!);
      await settle(t);
      await tabTo(t, 'plan-add');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(t);
      expect(find.byKey(k('plan-add-dialog')), findsOneWidget);
      // The keyboard is in the search box already.
      await t.enterText(find.byKey(k('slot-choose-search')), 'sheph');
      await settle(t);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await settle(t);
      expect(find.byKey(k('plan-add-dialog')), findsNothing);
      expect(planTitles(c), ['Holy, Holy, Holy', 'The Good Shepherd']);
    });

    testWidgets('Enter in the search skips what is in the plan already', (
      t,
    ) async {
      final c = await openWithLibrary(t);
      TodaysPlan.of(c).addLibrary(c.state.lyrics.byId('holy')!);
      await settle(t);
      await openAdd(t);
      await t.enterText(find.byKey(k('slot-choose-search')), 'holy');
      await settle(t);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await settle(t);
      // Nothing to add: the box stays open.
      expect(find.byKey(k('plan-add-dialog')), findsOneWidget);
      expect(planTitles(c), ['Holy, Holy, Holy']);
    });

    testWidgets('Tab reaches the kinds and the rows, Enter chooses one', (
      t,
    ) async {
      final c = await openWithLibrary(t);
      await openAdd(t);
      for (var i = 0; i < 40; i++) {
        final focus = FocusManager.instance.primaryFocus?.context;
        if (focus?.findAncestorWidgetOfExactType<ListTile>()?.key ==
            k('slot-choose-amazing')) {
          break;
        }
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
      }
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(t);
      expect(planTitles(c), ['Amazing Grace']);
    });

    testWidgets('Escape closes it and adds nothing', (t) async {
      final c = await openWithLibrary(t);
      await openAdd(t);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      expect(find.byKey(k('plan-add-dialog')), findsNothing);
      expect(TodaysPlan.of(c).isEmpty, isTrue);
    });
  });

  group('on a phone', () {
    testWidgets('adds from the plan on the page, at text 1.6 too', (t) async {
      for (final scale in [1.0, 1.6]) {
        final c = await openWithLibrary(
          t,
          size: const Size(360, 780),
          desktop: false,
          textScale: scale,
        );
        TodaysPlan.of(c).addLibrary(c.state.lyrics.byId('holy')!);
        await settle(t);
        await reveal(t, find.byKey(k('plan-add')));
        await openAdd(t);
        expect(find.byKey(k('plan-add-dialog')), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.enterText(find.byKey(k('slot-choose-search')), 'sheph');
        await settle(t);
        await t.tap(find.byKey(k('slot-choose-shepherd')));
        await settle(t);
        expect(planTitles(c), ['Holy, Holy, Holy', 'The Good Shepherd']);
        await t.pumpWidget(const SizedBox());
        await t.pump();
      }
    });
  });

  group('with the keyboard up on a phone', () {
    for (final scale in [1.0, 1.6]) {
      testWidgets('the chooser has no overflow at text $scale', (t) async {
        final c = await openWithLibrary(
          t,
          size: const Size(360, 780),
          desktop: false,
          textScale: scale,
        );
        TodaysPlan.of(c).addLibrary(c.state.lyrics.byId('holy')!);
        await settle(t);
        await reveal(t, find.byKey(k('plan-add')));
        await openAdd(t);
        t.view.viewInsets = const FakeViewPadding(bottom: 330);
        addTearDown(t.view.resetViewInsets);
        await settle(t);
        expect(t.takeException(), isNull);
        // The search box is on screen, and at ordinary text size so is a row
        // (at 1.6 the words of the box fill the room that is left).
        final screen = t.view.physicalSize.height - 330;
        expect(
          t.getRect(find.byKey(k('slot-choose-search'))).bottom,
          lessThan(screen),
        );
        if (scale == 1.0) {
          expect(
            t.getRect(find.byKey(k('slot-choose-amazing'))).bottom,
            lessThan(screen),
          );
        }
      });
    }
  });

  group('on a phone sideways and a big screen', () {
    for (final (name, size, desktop) in const [
      ('sideways', Size(780, 360), false),
      ('1920', Size(1920, 1080), true),
    ]) {
      for (final scale in [1.0, 1.6]) {
        testWidgets('the chooser has no overflow, $name at text $scale', (
          t,
        ) async {
          final c = await openWithLibrary(
            t,
            size: size,
            desktop: desktop,
            textScale: scale,
          );
          TodaysPlan.of(c).addLibrary(c.state.lyrics.byId('holy')!);
          await settle(t);
          unawaited(
            showAddFromLibraryDialog(t.element(find.byType(Scaffold).first), c),
          );
          await settle(t);
          expect(t.takeException(), isNull);
          // The box fits the window, and its buttons can be reached.
          final box = t.getRect(find.byKey(k('plan-add-dialog')));
          expect(box.height, lessThanOrEqualTo(size.height));
          expect(find.text('Cancel'), findsOneWidget);
        });
      }
    }
  });

  group('screenshots', () {
    for (final (name, size, desktop) in const [
      ('1366', Size(1366, 768), true),
      ('phone', Size(360, 780), false),
    ]) {
      testWidgets('the button under the rows, $name', (t) async {
        final c = await openWithLibrary(t, size: size, desktop: desktop);
        final plan = TodaysPlan.of(c);
        plan.addLibrary(c.state.lyrics.byId('holy')!);
        plan.addLibrary(c.state.lyrics.byId('welcome')!);
        plan.addLibrary(c.state.lyrics.byId('shepherd')!);
        await settle(t);
        if (!desktop) await reveal(t, find.byKey(k('plan-add')));
        await golden(t, 'plan-add-button-$name');
      });

      testWidgets('the button in the empty plan, $name', (t) async {
        await openWithLibrary(
          t,
          size: size,
          desktop: desktop,
          templates: const [sundayTemplate],
        );
        if (!desktop) await reveal(t, find.byKey(k('plan-add')));
        await golden(t, 'plan-add-empty-$name');
      });

      testWidgets('the chooser, $name', (t) async {
        final c = await openWithLibrary(t, size: size, desktop: desktop);
        TodaysPlan.of(c).addLibrary(c.state.lyrics.byId('holy')!);
        await settle(t);
        if (!desktop) await reveal(t, find.byKey(k('plan-add')));
        await openAdd(t);
        await golden(t, 'plan-add-dialog-$name');
      });

      testWidgets('the chooser on a full plan, $name', (t) async {
        final c = await openWithLibrary(t, size: size, desktop: desktop);
        await t.runAsync(() async {
          for (var i = 1; i <= planLimit; i++) {
            await c.lyrics.save(
              LyricItem(
                id: 'n$i',
                kind: 'announcement',
                title: 'Notice $i',
                words: 'Words $i',
              ),
            );
          }
        });
        final plan = TodaysPlan.of(c);
        for (var i = 1; i <= planLimit; i++) {
          plan.addLibrary(c.state.lyrics.byId('n$i')!);
        }
        await settle(t);
        if (!desktop) await reveal(t, find.byKey(k('plan-add')));
        await openAdd(t);
        await golden(t, 'plan-add-full-$name');
      });
    }
  });
}
