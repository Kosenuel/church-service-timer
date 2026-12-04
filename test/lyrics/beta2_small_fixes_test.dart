import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/percent_slider.dart';
import 'package:church_service_timer/lyrics/plan_panel.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/pictures.dart';
import '../support/widget_setup.dart';
import 'library_page_test.dart' show openSheet;
import 'lyrics_page_test.dart';
import 'picture_page_test.dart' show letPickingFinish, picked;
import '../support/look_edit.dart';

// Four small fixes after 0.41.0-beta.2: the file chosen in the Panic box,
// a right-click on a row opens its menu, the Dim and Band opacity sliders,
// and the Picture button saying it takes a video.

ValueKey<String> k(String key) => ValueKey(key);

Future<void> openRow(WidgetTester t, String row) async {
  await t.ensureVisible(find.byKey(k('$row-header')));
  await t.tap(find.byKey(k('$row-header')));
  await settle(t);
}

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BibleLibrary.load();
  });

  group('the file Panic shows, chosen in the Panic box', () {
    Future<AppController> panicBox(
      WidgetTester t, {
      Size size = const Size(1366, 768),
      bool desktop = true,
    }) async {
      final c = await openLyrics(t, size: size, desktop: desktop);
      await c.lyrics.setLook(c.lyrics.look.copyWith(panic: 'picture'));
      if (desktop) {
        c.lyrics.setPaneSection('panic');
      } else {
        final g = await t.startGesture(
          t.getCenter(find.byKey(k('lyrics-panic'))),
        );
        await t.pump(const Duration(milliseconds: 700));
        await g.up();
      }
      await settle(t);
      return c;
    }

    for (final (size, name, desktop) in const [
      (Size(1366, 768), '1366', true),
      (Size(390, 844), 'phone', false),
    ]) {
      testWidgets('none chosen says what Panic shows; choosing keeps it '
          'at $name', (t) async {
        final c = await panicBox(t, size: size, desktop: desktop);
        expect(
          t.widget<Text>(find.byKey(k('lyrics-panic-note'))).data,
          'No picture or video chosen yet. Until you choose one, Panic shows Welcome.',
        );
        expect(find.byKey(k('lyrics-panic-picture-thumb')), findsNothing);
        expect(find.text('Choose a file…'), findsOneWidget);
        expect(
          find.text('The same file as Standby’s picture.'),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/panic-picture-none-$name.png'),
        );

        (c.port as FakePort).slidePicture = picked(
          posterPicture(),
          'Youth camp poster',
        );
        await t.tap(find.byKey(k('lyrics-panic-picture-choose')));
        await letPickingFinish(t);
        // The one file Standby uses, so Standby's picture has it too.
        expect(c.lyrics.look.standbyPicture, isNotNull);
        expect(c.lyrics.look.standbyPictureName, 'Youth camp poster');
        expect(c.lyrics.panicKind, 'picture');
        expect(
          c.lyrics.panicking,
          isFalse,
          reason: 'the screens are unchanged',
        );
        expect(find.byKey(k('lyrics-panic-picture-thumb')), findsOneWidget);
        expect(find.text('Youth camp poster'), findsOneWidget);
        expect(find.text('Change…'), findsOneWidget);
        expect(find.text('Choose a file…'), findsNothing);
        expect(
          t.widget<Text>(find.byKey(k('lyrics-panic-note'))).data,
          startsWith('Panic will show Picture or video'),
        );
        expect(t.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/panic-picture-chosen-$name.png'),
        );

        // Change… runs the same picker again.
        (c.port as FakePort).slidePicture = picked(churchPicture(), 'Front');
        await t.tap(find.byKey(k('lyrics-panic-picture-choose')));
        await letPickingFinish(t);
        expect(c.lyrics.look.standbyPictureName, 'Front');
      });
    }

    testWidgets('a long file name and large text still fit on a phone', (
      t,
    ) async {
      final c = await openLyrics(
        t,
        size: const Size(360, 780),
        desktop: false,
        textScale: 1.6,
      );
      await c.lyrics.setLook(c.lyrics.look.copyWith(panic: 'picture'));
      final g = await t.startGesture(
        t.getCenter(find.byKey(k('lyrics-panic'))),
      );
      await t.pump(const Duration(milliseconds: 700));
      await g.up();
      await settle(t);
      (c.port as FakePort).slidePicture = picked(
        posterPicture(),
        'Youth camp poster for the whole of the month of August at the hall',
      );
      await t.ensureVisible(find.byKey(k('lyrics-panic-picture-choose')));
      await t.tap(find.byKey(k('lyrics-panic-picture-choose')));
      await letPickingFinish(t);
      expect(find.byKey(k('lyrics-panic-picture-thumb')), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('another choice shows no file line', (t) async {
      final c = await panicBox(t);
      await t.tap(find.byKey(k('lyrics-panic-choice-clock')));
      await settle(t);
      expect(c.lyrics.look.panic, 'clock');
      expect(find.byKey(k('lyrics-panic-picture')), findsNothing);
    });

    testWidgets('with a sermon title typed, the note says what it really '
        'falls back to', (t) async {
      final c = await panicBox(t);
      c.lyrics.setSermonTitle('Walking in Faith');
      await settle(t);
      expect(
        t.widget<Text>(find.byKey(k('lyrics-panic-note'))).data,
        'No picture or video chosen yet. Until you choose one, Panic shows Sermon title.',
      );
    });
  });

  group('a right-click opens the three-dot menu', () {
    Future<void> rightClick(WidgetTester t, Offset at) async {
      final g = await t.startGesture(
        at,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await g.up();
      await settle(t);
    }

    testWidgets('on a Library row, the one the button opens', (t) async {
      await openLyrics(t, running: false);
      final row = find.byKey(k('lyrics-item-amazing'));
      expect(find.byType(PopupMenuItem<String>), findsNothing);
      await rightClick(t, t.getTopLeft(row) + const Offset(80, 20));
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Duplicate'), findsOneWidget);
      expect(find.text('Delete…'), findsOneWidget);
      // Choosing from it works as from the button.
      await t.tap(find.text('Archive'));
      await settle(t);
      expect(find.byType(PopupMenuItem<String>), findsNothing);
    });

    testWidgets('it opens where the mouse was, and stays on the screen', (
      t,
    ) async {
      await openLyrics(t, running: false);
      final row = find.byKey(k('lyrics-item-amazing'));
      final at = t.getTopLeft(row) + const Offset(120, 20);
      await rightClick(t, at);
      final menu = t.getRect(find.byType(PopupMenuItem<String>).first);
      expect((menu.left - at.dx).abs(), lessThan(24));
      expect((menu.top - at.dy).abs(), lessThan(24));
    });

    testWidgets('a left-click and a touch press do not open it', (t) async {
      final c = await openLyrics(t, running: false);
      final row = find.byKey(k('lyrics-item-amazing'));
      await t.tapAt(t.getTopLeft(row) + const Offset(80, 20));
      await settle(t);
      expect(find.byType(PopupMenuItem<String>), findsNothing);
      expect(c.lyrics.selectedId, 'amazing');
      await t.longPressAt(t.getTopLeft(row) + const Offset(80, 20));
      await settle(t);
      expect(find.byType(PopupMenuItem<String>), findsNothing);
    });

    testWidgets('on a row of today’s plan', (t) async {
      final c = await openLyrics(t, running: false);
      TodaysPlan.of(c)
        ..addLibrary(c.lyrics.library.byId('amazing')!)
        ..addLibrary(c.lyrics.library.byId('holy')!);
      await settle(t);
      final row = find.ancestor(
        of: find.byKey(k('plan-more-1')),
        matching: find.byType(PlanRow),
      );
      expect(row, findsOneWidget);
      await t.ensureVisible(row);
      await settle(t);
      expect(find.byKey(k('plan-remove-1')), findsNothing);
      await rightClick(t, t.getTopLeft(row) + const Offset(70, 16));
      expect(find.text('Remove from the plan'), findsOneWidget);
      expect(find.byKey(k('plan-remove-1')), findsOneWidget);
      await t.tap(find.byKey(k('plan-remove-1')));
      await settle(t);
      expect(TodaysPlan.of(c).items.length, 1);
    });
  });

  group('the Dim and Band opacity sliders', () {
    Future<AppController> look(WidgetTester t) async {
      final c = await openLyrics(
        t,
        size: const Size(1366, 1500),
        running: false,
      );
      await c.lyrics.setLook(c.lyrics.look.edited(place: 'band'));
      await openRow(t, 'lyrics-look');
      return c;
    }

    Slider slider(WidgetTester t, String key) =>
        t.widget<Slider>(find.byKey(k(key)));

    for (final (key, read) in <(String, int Function(LyricsLook))>[
      ('lyrics-dim', (l) => l.songs.dim),
      ('lyrics-band-opacity', (l) => l.songs.bandOpacity),
    ]) {
      testWidgets('$key slides in whole percents, saves once on release and '
          'stays where it was let go', (t) async {
        final c = await look(t);
        final before = read(c.lyrics.look);
        expect(slider(t, key).divisions, isNull, reason: 'no hops');
        // Every change of the saved look, from the first one on.
        final seen = <int>[];
        void watch() {
          final now = read(c.lyrics.look);
          if (now != (seen.isEmpty ? before : seen.last)) seen.add(now);
        }

        c.addListener(watch);
        addTearDown(() => c.removeListener(watch));
        final start = t.getCenter(find.byKey(k(key)));
        final g = await t.startGesture(start);
        for (var i = 0; i < 6; i++) {
          await g.moveBy(const Offset(-17, 0));
          await t.pump(const Duration(milliseconds: 16));
        }
        // Mid-drag the knob has moved, a value in whole percents, and
        // nothing is saved yet.
        final moved = slider(t, key).value;
        expect(moved, isNot(before.toDouble()));
        expect(moved, moved.roundToDouble());
        expect(read(c.lyrics.look), before);
        expect(seen, isEmpty, reason: 'nothing saved while dragging');
        await g.up();
        // One frame after release, before the save has come back: the knob
        // is where it was let go, not back at the old value.
        await t.pump();
        expect(slider(t, key).value, moved);
        await settle(t);
        expect(slider(t, key).value, moved);
        expect(read(c.lyrics.look).toDouble(), moved);
        expect(seen.length, 1, reason: 'saved once');
        expect(seen.single, moved.round());
        expect(find.text('${moved.round()}%'), findsWidgets);
      });

      testWidgets('$key moves by about 5% with an arrow key', (t) async {
        final c = await look(t);
        final before = read(c.lyrics.look);
        // Tab until the slider has the keyboard.
        for (var i = 0; i < 200; i++) {
          final at = FocusManager.instance.primaryFocus?.context;
          if (at?.findAncestorWidgetOfExactType<Slider>()?.key == k(key)) break;
          await t.sendKeyEvent(LogicalKeyboardKey.tab);
        }
        await settle(t);
        final start = read(c.lyrics.look);
        await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await settle(t);
        final step = start - read(c.lyrics.look);
        expect(
          step,
          inInclusiveRange(4, 5),
          reason: 'from $before, was $start, now ${read(c.lyrics.look)}',
        );
        expect(slider(t, key).value, read(c.lyrics.look).toDouble());
      });
    }

    for (final (size, scale, desktop) in const [
      (Size(1366, 1500), 1.0, true),
      (Size(1920, 1500), 1.0, true),
      (Size(1366, 1500), 1.6, true),
      (Size(390, 1600), 1.0, false),
      (Size(360, 1600), 1.6, false),
    ]) {
      testWidgets('the two tracks line up at $size, text $scale', (t) async {
        final c = await openLyrics(
          t,
          size: size,
          desktop: desktop,
          textScale: scale,
          running: false,
        );
        await c.lyrics.setLook(c.lyrics.look.edited(place: 'band'));
        await settle(t);
        await openRow(t, 'lyrics-look');
        final band = t.getRect(find.byKey(k('lyrics-band-opacity')));
        final dim = t.getRect(find.byKey(k('lyrics-dim')));
        expect(band.left, moreOrLessEquals(dim.left, epsilon: .5));
        expect(band.right, moreOrLessEquals(dim.right, epsilon: .5));
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('the Look section with the sliders, smooth', (t) async {
      await look(t);
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/look-sliders-smooth-1366.png'),
      );
    });
  });

  group('the Picture button says it takes a video', () {
    testWidgets('1366 x 768 keeps the short words and tells in its tooltip', (
      t,
    ) async {
      await openLyrics(t, running: false);
      final add = find.byKey(k('lyrics-add-row'));
      expect(
        find.descendant(of: add, matching: find.text('+ Picture')),
        findsOneWidget,
      );
      final tip = find.ancestor(
        of: find.byKey(k('lyrics-add-picture')),
        matching: find.byType(Tooltip),
      );
      expect(t.widget<Tooltip>(tip.first).message, 'Add a picture or a video');
      expect(
        t.getSemantics(find.byKey(k('lyrics-add-picture'))).label,
        contains('Add a picture or a video'),
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('a phone shortens only the Picture button, same tooltip', (
      t,
    ) async {
      await openLyrics(t, size: const Size(390, 844), desktop: false);
      await openSheet(t);
      // The Picture button gives up its words first: the others keep theirs.
      final add = find.byKey(k('lyrics-add-row'));
      for (final words in [
        '+ Song',
        '+ Announcement',
        '+ Sermon',
        '+ Picture',
      ]) {
        expect(
          find.descendant(of: add, matching: find.text(words)),
          findsOneWidget,
          reason: words,
        );
      }
      final tip = find.ancestor(
        of: find.byKey(k('lyrics-add-picture')),
        matching: find.byType(Tooltip),
      );
      expect(t.widget<Tooltip>(tip.first).message, 'Add a picture or a video');
    });

    testWidgets('a wide sheet has the full words', (t) async {
      // A tablet held sideways: the Library in a sheet with room for all
      // four buttons on one row.
      await openLyrics(t, size: const Size(1000, 700), desktop: false);
      await openSheet(t);
      final add = find.byKey(k('lyrics-add-row'));
      expect(
        find.descendant(of: add, matching: find.text('+ Picture or video')),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('the empty Pictures tab mentions video', (t) async {
      await openLyrics(t, running: false);
      await t.tap(find.byKey(k('lyrics-tab-picture')));
      await settle(t);
      expect(find.textContaining('No pictures or videos yet'), findsOneWidget);
    });
  });

  group('the slider knob and the saved value', () {
    // A page that holds the saved value as the Look does, and lets a test
    // change it from outside or answer a save with another value.
    Future<ValueNotifier<int>> harness(
      WidgetTester t, {
      required int Function(int let) saves,
      List<int>? saved,
    }) async {
      final value = ValueNotifier(40);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<int>(
              valueListenable: value,
              builder: (_, v, _) => PercentSlider(
                sliderKey: const ValueKey('s'),
                name: 'Dim',
                value: v,
                onSave: (let) async {
                  saved?.add(let);
                  value.value = saves(let);
                  return true;
                },
              ),
            ),
          ),
        ),
      );
      return value;
    }

    double knob(WidgetTester t) => t.widget<Slider>(find.byKey(k('s'))).value;

    testWidgets('a value changed from outside while idle moves the knob', (
      t,
    ) async {
      final value = await harness(t, saves: (v) => v);
      expect(knob(t), 40);
      value.value = 65;
      await t.pump();
      expect(knob(t), 65);
      expect(find.text('65%'), findsOneWidget);
    });

    testWidgets('a save that lands on another value shows that value', (
      t,
    ) async {
      final saved = <int>[];
      // The look keeps at most 90.
      await harness(t, saves: (v) => v > 90 ? 90 : v, saved: saved);
      final g = await t.startGesture(t.getCenter(find.byKey(k('s'))));
      await g.moveTo(t.getTopRight(find.byKey(k('s'))) + const Offset(40, 10));
      await g.up();
      await t.pump();
      await t.pump();
      expect(saved.length, 1);
      expect(saved.single, 100);
      expect(knob(t), 90);
      expect(find.text('90%'), findsOneWidget);
    });

    testWidgets('a save that leaves the value as it was puts the knob back', (
      t,
    ) async {
      final saved = <int>[];
      await harness(t, saves: (_) => 40, saved: saved);
      final g = await t.startGesture(t.getCenter(find.byKey(k('s'))));
      await g.moveBy(const Offset(60, 0));
      await g.up();
      await t.pump();
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(saved.length, 1);
      expect(knob(t), 40);
    });
  });
}
