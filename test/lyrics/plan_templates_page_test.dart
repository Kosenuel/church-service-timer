import 'dart:async';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/plan_print_page.dart';
import 'package:church_service_timer/lyrics/plan_templates_ui.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget_setup.dart';
import 'lyrics_page_test.dart' show openLyrics, settle;
import 'todays_plan_test.dart' show planMenu, planTitles, reveal, rowMenu;

// Service templates, filling their slots, stage notes and the live note in
// the operator's pane, and printing or sharing the plan, on the Slides
// page. See docs/LYRICS-DESIGN.md, "Service templates, stage notes and
// printing".

ValueKey<String> k(String key) => ValueKey(key);

final welcome = LyricItem(
  id: 'welcome',
  kind: 'announcement',
  title: 'Welcome',
  words: 'Welcome to Grace Chapel\nPlease greet someone near you',
);

const sundayTemplate = PlanTemplate(
  id: 't1',
  name: 'Sunday morning',
  isDefault: true,
  slots: [
    TemplateSlot(kind: 'song', label: 'Opening song', segment: 'Welcome'),
    TemplateSlot(kind: 'announcement', itemId: 'welcome', segment: 'Welcome'),
    TemplateSlot(
      kind: 'song',
      label: 'Worship song 1',
      segment: 'Praise & Worship',
    ),
    TemplateSlot(
      kind: 'song',
      label: 'Worship song 2',
      segment: 'Praise & Worship',
    ),
    TemplateSlot(kind: 'sermon', label: 'Sermon', segment: 'Sermon'),
  ],
);

const midweek = PlanTemplate(
  id: 't2',
  name: 'Midweek Bible study',
  slots: [
    TemplateSlot(kind: 'song', label: 'Opening song'),
    TemplateSlot(kind: 'scripture', label: 'Bible reading'),
    TemplateSlot(kind: 'sermon', label: 'Teaching'),
  ],
);

Future<AppController> open(
  WidgetTester t, {
  Size size = const Size(1366, 768),
  bool desktop = true,
  double textScale = 1,
  List<PlanTemplate> templates = const [],
}) async {
  final c = await openLyrics(
    t,
    size: size,
    desktop: desktop,
    textScale: textScale,
  );
  await t.runAsync(() async {
    await c.lyrics.save(welcome);
    await c.commit((d, _) => d.churchName = 'Grace Chapel');
    if (templates.isNotEmpty) {
      await c.lyrics.changeLibrary((now) => now.withTemplates(templates));
    }
  });
  await settle(t);
  return c;
}

Future<void> golden(WidgetTester t, String name, {Finder? of}) async {
  expect(t.takeException(), isNull);
  await expectLater(
    of ?? find.byType(MaterialApp),
    matchesGoldenFile('../goldens/$name.png'),
  );
}

/// The plan from the default template, two slots filled and a note on the
/// song on the screens.
Future<TodaysPlan> fullPlan(AppController c) async {
  final plan = TodaysPlan.of(c);
  plan.startFrom(sundayTemplate);
  final rows = plan.items;
  plan.fill(rows[0].number, 'holy');
  plan.fill(rows[2].number, 'amazing');
  plan.setNotes(rows[2].number, 'Band: key of G, repeat verse 1', {
    1: 'Slow down into verse 2',
  });
  plan.setLead(rows[0].number, 'Grace Singers');
  plan.setLead(rows[1].number, 'Deacon Ruth');
  return plan;
}

void main() {
  setUpAll(loadAppFonts);
  tearDown(() => PlanPrintPage.remembered = const PlanPrintOptions());

  group('templates', () {
    testWidgets('save the plan as a template, then start from it', (t) async {
      final c = await open(t);
      final plan = TodaysPlan.of(c);
      plan.addLibrary(c.state.lyrics.byId('welcome')!);
      plan.addLibrary(c.state.lyrics.byId('amazing')!);
      await settle(t);
      // No templates yet: the empty plan's words are as before.
      await planMenu(t, 'save-template');
      expect(find.byKey(k('template-save-dialog')), findsOneWidget);
      // The announcement is the same every week; the song a slot.
      expect(
        find.text('1 to choose each week, 1 the same every week.'),
        findsOneWidget,
      );
      await t.enterText(find.byKey(k('template-label-1')), 'Opening song');
      await t.enterText(find.byKey(k('template-name')), 'Sunday morning');
      await t.tap(find.byKey(k('template-save')));
      await settle(t);
      final saved = c.state.lyrics.templates.single;
      expect(saved.name, 'Sunday morning');
      // The first template is the default.
      expect(saved.isDefault, isTrue);
      expect(saved.slots.map((s) => (s.itemId, s.label)), [
        ('welcome', ''),
        (null, 'Opening song'),
      ]);
      expect(c.state.toJson()['version'], 22);

      await planMenu(t, 'clear');
      expect(plan.isEmpty, isTrue);
      // Offered, never applied by itself.
      expect(find.byKey(k('plan-start-default')), findsOneWidget);
      expect(find.text('Start from Sunday morning'), findsOneWidget);
      await t.tap(find.byKey(k('plan-start-default')));
      await settle(t);
      expect(planTitles(c), ['Welcome', 'Opening song']);
      expect(plan.from, 'Sunday morning');
      expect(find.text('Choose a song'), findsOneWidget);
      expect(
        find.textContaining('1 slot is still empty', findRichText: true),
        findsOneWidget,
      );
      // Next in plan skips the empty slot.
      expect(plan.nextUp()?.itemId, 'welcome');
    });

    testWidgets('fill a slot from the Library, change it, empty it, Undo', (
      t,
    ) async {
      final c = await open(t, templates: const [sundayTemplate]);
      final plan = TodaysPlan.of(c);
      plan.startFrom(sundayTemplate);
      await settle(t);
      final first = plan.items.first;
      expect(first.isEmptySlot, isTrue);
      await t.tap(find.byKey(k('plan-choose-${first.number}')));
      await settle(t);
      expect(find.byKey(k('slot-choose-dialog')), findsOneWidget);
      // Songs only: the announcement is not offered.
      expect(find.byKey(k('slot-choose-welcome')), findsNothing);
      await t.enterText(find.byKey(k('slot-choose-search')), 'holy');
      await settle(t);
      expect(find.byKey(k('slot-choose-amazing')), findsNothing);
      await t.tap(find.byKey(k('slot-choose-holy')));
      await settle(t);
      expect(plan.byNumber(first.number)?.itemId, 'holy');
      expect(plan.byNumber(first.number)?.slot, 'Opening song');
      expect(
        find.text('Holy, Holy, Holy goes in “Opening song”.'),
        findsOneWidget,
      );
      // One already in the plan cannot fill another slot.
      final third = plan.items[2];
      await t.tap(find.byKey(k('plan-choose-${third.number}')));
      await settle(t);
      final holy = t.widget<ListTile>(find.byKey(k('slot-choose-holy')));
      expect(holy.enabled, isFalse);
      await t.tap(find.byKey(k('slot-choose-amazing')));
      await settle(t);
      // Empty it again, with Undo.
      await rowMenu(t, third.number, 'unfill');
      expect(plan.byNumber(third.number)?.isEmptySlot, isTrue);
      await t.tap(find.byKey(k('plan-undo')));
      await settle(t);
      expect(plan.byNumber(third.number)?.itemId, 'amazing');
      // A song deleted from the Library leaves its slot empty, not gone.
      await t.runAsync(
        () => c.lyrics.changeLibrary((now) => now.without('amazing')),
      );
      await settle(t);
      expect(plan.byNumber(third.number)?.isEmptySlot, isTrue);
      expect(plan.items.length, 5);
    });

    testWidgets('start from another template replaces the plan, with Undo', (
      t,
    ) async {
      final c = await open(t, templates: const [sundayTemplate, midweek]);
      final plan = TodaysPlan.of(c);
      plan.addLibrary(c.state.lyrics.byId('amazing')!);
      await settle(t);
      await planMenu(t, 'start-template');
      expect(find.byKey(k('template-start-replaces')), findsOneWidget);
      await t.tap(find.byKey(k('template-start-t2')));
      await settle(t);
      expect(planTitles(c), ['Opening song', 'Bible reading', 'Teaching']);
      await t.tap(find.byKey(k('plan-undo')));
      await settle(t);
      expect(planTitles(c), ['Amazing Grace']);
    });

    testWidgets('the templates page: default, duplicate, delete with Undo', (
      t,
    ) async {
      final c = await open(t, templates: const [sundayTemplate, midweek]);
      await t.tap(find.byKey(k('plan-start-template')));
      await settle(t);
      await t.tap(find.byKey(k('template-start-manage')));
      await settle(t);
      expect(find.byType(ServiceTemplatesPage), findsOneWidget);
      Future<void> act(String id, String what) async {
        await t.tap(find.byKey(k('template-menu-$id')));
        await settle(t);
        await t.tap(find.byKey(k('template-$what-$id')));
        await settle(t);
      }

      await act('t2', 'default');
      expect(c.state.lyrics.defaultTemplate?.id, 't2');
      expect(c.state.lyrics.templates.where((x) => x.isDefault).length, 1);
      await act('t1', 'copy');
      expect(c.state.lyrics.templates.map((x) => x.name), [
        'Sunday morning',
        'Sunday morning (copy)',
        'Midweek Bible study',
      ]);
      await act('t1', 'delete');
      expect(c.state.lyrics.templates.length, 2);
      await t.tap(find.byKey(k('plan-undo')));
      await settle(t);
      expect(c.state.lyrics.templates.length, 3);
    });
  });

  group('stage notes and the live note in the pane', () {
    testWidgets('a note typed on a row shows in the pane while it is up', (
      t,
    ) async {
      final c = await open(t);
      final plan = TodaysPlan.of(c);
      final e = plan.addLibrary(c.state.lyrics.byId('amazing')!)!;
      await settle(t);
      await rowMenu(t, e.number, 'notes');
      expect(find.byKey(k('stage-notes-dialog')), findsOneWidget);
      // One box for each slide as the cards count them.
      expect(find.byKey(k('stage-note-slide-3')), findsOneWidget);
      await t.enterText(find.byKey(k('stage-note-item')), 'Key of G');
      await t.enterText(find.byKey(k('stage-note-slide-1')), 'Softly');
      await t.tap(find.byKey(k('stage-notes-save')));
      await settle(t);
      expect(plan.byNumber(e.number)?.note, 'Key of G');
      expect(find.text('✎ Note · ', findRichText: true), findsNothing);
      expect(find.textContaining('✎ Note', findRichText: true), findsOneWidget);
      // Not on the screens yet: nothing in the pane.
      expect(find.byKey(k('pane-stage-notes')), findsNothing);
      await t.tap(find.byKey(k('plan-send-${e.number}')));
      await settle(t);
      expect(find.byKey(k('pane-stage-notes')), findsOneWidget);
      expect(find.textContaining('Softly', findRichText: true), findsNothing);
      c.lyrics.show('amazing', 1);
      await settle(t);
      expect(find.textContaining('Softly', findRichText: true), findsOneWidget);
    });

    testWidgets('a live note is sent with Send or Enter and stays until '
        'cleared', (t) async {
      final c = await open(t);
      await t.enterText(find.byKey(k('live-note-field')), '5 more minutes');
      await t.testTextInput.receiveAction(TextInputAction.send);
      await settle(t);
      expect(c.lyrics.liveNote, '5 more minutes');
      expect(find.byKey(k('live-note-now')), findsOneWidget);
      c.lyrics.show('amazing', 0);
      c.lyrics.clear();
      await settle(t);
      expect(c.lyrics.liveNote, '5 more minutes');
      await t.tap(find.byKey(k('live-note-clear')));
      await settle(t);
      expect(c.lyrics.liveNote, '');
      expect(find.byKey(k('live-note-now')), findsNothing);
    });
  });

  group('print or share', () {
    testWidgets('notes stay off the paper unless ticked; the text copies', (
      t,
    ) async {
      final c = await open(t, templates: const [sundayTemplate]);
      await fullPlan(c);
      await settle(t);
      await planMenu(t, 'print');
      expect(find.byType(PlanPrintPage), findsOneWidget);
      await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await settle(t);
      expect(find.text('A4 · 1 page'), findsOneWidget);
      expect(find.text('Note: Band: key of G, repeat verse 1'), findsNothing);
      Finder onPaper(String text) => find.descendant(
        of: find.byKey(k('print-paper')),
        matching: find.text(text),
      );
      expect(onPaper('Grace Singers'), findsOneWidget);
      await t.tap(find.byKey(k('print-notes')));
      await settle(t);
      expect(find.text('Note: Band: key of G, repeat verse 1'), findsOneWidget);
      await t.tap(find.byKey(k('print-lead')));
      await settle(t);
      expect(onPaper('Grace Singers'), findsNothing);
      // A name typed here is kept on the plan.
      await t.enterText(find.byKey(k('print-lead-5')), 'Pastor Samuel');
      await settle(t);
      expect(TodaysPlan.of(c).byNumber(5)?.lead, 'Pastor Samuel');
      String? copied;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      await t.ensureVisible(find.byKey(k('print-share-text')));
      await settle(t);
      await t.tap(find.byKey(k('print-share-text')));
      await settle(t);
      await t.tap(find.byKey(k('print-copy')));
      await settle(t);
      expect(copied, contains('*Grace Chapel*'));
      expect(copied, contains('1. Holy, Holy, Holy (song)'));
      expect(copied, contains('   Note: Band: key of G, repeat verse 1'));
      expect(find.text('Copied. Paste it into WhatsApp.'), findsOneWidget);
    });
  });

  group('screenshots', () {
    for (final (name, size, desktop) in const [
      ('1366', Size(1366, 768), true),
      ('phone', Size(360, 780), false),
    ]) {
      testWidgets('the empty plan offers the default template, $name', (
        t,
      ) async {
        await open(
          t,
          size: size,
          desktop: desktop,
          templates: const [sundayTemplate, midweek],
        );
        if (!desktop) await reveal(t, find.byKey(k('plan-start-default')));
        await golden(t, 'plan-template-offer-$name');
      });

      testWidgets('a plan from a template, slots and notes, $name', (t) async {
        final c = await open(
          t,
          size: size,
          desktop: desktop,
          templates: const [sundayTemplate],
        );
        final plan = await fullPlan(c);
        plan.send(plan.items[2].number);
        c.lyrics.show('amazing', 1);
        c.lyrics.setLiveNote('5 more minutes');
        await settle(t);
        if (!desktop) await reveal(t, find.byKey(k('plan-from')));
        await golden(t, 'plan-template-rows-$name');
      });

      testWidgets('save as a template, $name', (t) async {
        final c = await open(t, size: size, desktop: desktop);
        final plan = TodaysPlan.of(c);
        for (final id in ['holy', 'welcome', 'amazing']) {
          plan.addLibrary(c.state.lyrics.byId(id)!);
        }
        await settle(t);
        if (!desktop) await reveal(t, find.byKey(k('plan-menu')));
        await planMenu(t, 'save-template');
        await golden(t, 'template-save-$name');
      });

      testWidgets('the templates page, $name', (t) async {
        final c = await open(
          t,
          size: size,
          desktop: desktop,
          templates: const [sundayTemplate, midweek],
        );
        unawaited(
          Navigator.of(t.element(find.byType(Scaffold).first)).push(
            MaterialPageRoute<void>(
              builder: (_) => ServiceTemplatesPage(app: c),
            ),
          ),
        );
        await settle(t);
        await golden(t, 'templates-page-$name');
      });

      testWidgets('choosing a song for a slot, $name', (t) async {
        final c = await open(
          t,
          size: size,
          desktop: desktop,
          templates: const [sundayTemplate],
        );
        final plan = TodaysPlan.of(c)..startFrom(sundayTemplate);
        await settle(t);
        final slot = plan.items.first.number;
        if (!desktop) await reveal(t, find.byKey(k('plan-choose-$slot')));
        await t.tap(find.byKey(k('plan-choose-$slot')));
        await settle(t);
        await golden(t, 'template-choose-$name');
      });

      testWidgets('stage notes for a row, $name', (t) async {
        final c = await open(t, size: size, desktop: desktop);
        final e = TodaysPlan.of(c).addLibrary(c.state.lyrics.byId('amazing')!)!;
        await settle(t);
        if (!desktop) await reveal(t, find.byKey(k('plan-more-${e.number}')));
        await rowMenu(t, e.number, 'notes');
        await t.enterText(
          find.byKey(k('stage-note-item')),
          'Band: key of G, repeat verse 1',
        );
        await t.enterText(
          find.byKey(k('stage-note-slide-1')),
          'Slow down into verse 2',
        );
        await settle(t);
        await golden(t, 'stage-notes-dialog-$name');
      });

      testWidgets('print or share the plan, $name', (t) async {
        final c = await open(
          t,
          size: size,
          desktop: desktop,
          templates: const [sundayTemplate],
        );
        await fullPlan(c);
        await settle(t);
        if (!desktop) await reveal(t, find.byKey(k('plan-menu')));
        await planMenu(t, 'print');
        await t.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 1)),
        );
        await settle(t);
        await golden(t, 'plan-print-$name');
      });
    }

    testWidgets('print: the full words and the text box, 1366', (t) async {
      final c = await open(t, templates: const [sundayTemplate]);
      await fullPlan(c);
      await settle(t);
      await planMenu(t, 'print');
      await t.tap(find.byKey(k('print-words')));
      await t.ensureVisible(find.byKey(k('print-share-text')));
      await settle(t);
      await t.tap(find.byKey(k('print-share-text')));
      await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await settle(t);
      await golden(t, 'plan-print-words-1366');
    });
  });
}
