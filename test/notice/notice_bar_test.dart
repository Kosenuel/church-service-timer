import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/main.dart';
import 'package:church_service_timer/live/command_palette.dart';
import 'package:church_service_timer/screens/notice_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lyrics/lyrics_page_test.dart' show openLyrics, settle;
import '../support/widget_setup.dart';

/// The Notice bar: one row until opened; opened, the text box, saved
/// notices, how many times, how fast and which groups. In the "On the
/// screens now" pane on Slides and under the stage picture on Live.
ValueKey<String> k(String key) => ValueKey(key);

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BibleLibrary.load();
  });

  /// Scrolls the pane (on a phone it is a list that builds as it goes) until
  /// [target] is in view.
  Future<void> bring(WidgetTester t, Finder target) async {
    final narrow = find.byKey(k('lyrics-column-narrow'));
    final scroller = narrow.evaluate().isNotEmpty
        ? narrow
        : find.byKey(k('lyrics-column-screens'));
    for (var i = 0; i < 24 && target.evaluate().isEmpty; i++) {
      await t.drag(scroller, const Offset(0, -300));
      await t.pump();
    }
    if (target.evaluate().isNotEmpty) {
      await Scrollable.ensureVisible(t.element(target.first), alignment: .5);
    }
    await t.pump();
  }

  Future<void> tapIn(WidgetTester t, Finder target) async {
    await bring(t, target);
    await t.tap(target);
  }

  Future<void> openBar(WidgetTester t) async {
    await tapIn(t, find.byKey(k('notice-toggle')));
    await settle(t);
  }

  Future<AppController> page(
    WidgetTester t, {
    Size size = const Size(1366, 768),
    bool desktop = true,
    double scale = 1,
    bool open = false,
    bool show = true,
  }) async {
    final c = await openLyrics(
      t,
      size: size,
      desktop: desktop,
      textScale: scale,
    );
    c.lyrics.selectedId = 'amazing';
    if (show) c.lyrics.show('amazing', 1);
    await settle(t);
    if (open) await openBar(t);
    return c;
  }

  String typed(WidgetTester t) =>
      t.widget<TextField>(find.byKey(k('notice-text'))).controller!.text;

  TextSelection selection(WidgetTester t) =>
      t.widget<TextField>(find.byKey(k('notice-text'))).controller!.selection;

  Future<void> type(WidgetTester t, String text) async {
    await t.enterText(find.byKey(k('notice-text')), text);
    await t.pump();
  }

  bool enabled(WidgetTester t, String key) {
    final w = t.widget(find.byKey(k(key)));
    return w is ActionChip
        ? w.onPressed != null
        : (w as ButtonStyleButton).onPressed != null;
  }

  Finder showButton() => find.byKey(k('notice-show'));

  group('closed', () {
    testWidgets('one row: Notice, its state and a Show button', (t) async {
      await page(t);
      expect(find.byKey(k('notice-bar')), findsOneWidget);
      expect(find.text('NOTICE'), findsOneWidget);
      expect(find.text('Not showing'), findsOneWidget);
      expect(find.byKey(k('notice-text')), findsNothing);
      expect(find.byKey(k('notice-body')), findsNothing);
      // Nothing typed yet, so nothing to show.
      expect(enabled(t, 'notice-quick-show'), isFalse);
      final bar = t.getRect(find.byKey(k('notice-bar')));
      expect(bar.height, lessThan(64));
    });

    testWidgets('the pane still fits 1366 x 768 with no scrolling', (t) async {
      await page(t);
      final scroll = t.state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(k('lyrics-column-screens')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(scroll.position.maxScrollExtent, 0);
      expect(
        t.getRect(find.byKey(k('notice-bar'))).bottom,
        lessThanOrEqualTo(768),
      );
      expect(
        t.getRect(find.byKey(k('lyrics-standby-header'))).bottom,
        lessThanOrEqualTo(768),
      );
    });

    testWidgets('the quick button shows and stops it without opening the '
        'bar', (t) async {
      final c = await page(t);
      c.notice.setText('Gate open');
      await c.notice.setTimes('until');
      await t.pump();
      await tapIn(t, find.byKey(k('notice-quick-show')));
      await t.pump();
      expect(c.notice.running, isTrue);
      expect(
        find.text('Showing on 3 groups · until you stop it'),
        findsOneWidget,
      );
      expect(find.byKey(k('notice-body')), findsNothing);
      await tapIn(t, find.byKey(k('notice-quick-stop')));
      await t.pump();
      expect(c.notice.running, isFalse);
      expect(find.text('Not showing'), findsOneWidget);
    });
  });

  group('open', () {
    testWidgets('the text box, three saved notices and the choices', (t) async {
      final c = await page(t, open: true);
      expect(find.byKey(k('notice-text')), findsOneWidget);
      expect(find.text('0 / 120'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        expect(find.byKey(k('notice-saved-$i')), findsOneWidget);
      }
      expect(find.byKey(k('notice-save')), findsOneWidget);
      for (final v in noticeTimes.keys) {
        expect(find.byKey(k('notice-times-$v')), findsOneWidget);
      }
      for (final v in noticeSpeeds.keys) {
        expect(find.byKey(k('notice-speed-$v')), findsOneWidget);
      }
      for (final g in c.screens.setup.groups) {
        expect(find.byKey(k('notice-group-${g.id}')), findsOneWidget);
      }
      expect(find.text('Show'), findsOneWidget);
      expect(find.text('Stop now'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('the count and the 120 character limit', (t) async {
      await page(t, open: true);
      await type(t, 'Gate open');
      expect(find.text('9 / 120'), findsOneWidget);
      await type(t, 'x' * 200);
      expect(typed(t).length, 120);
      expect(find.text('120 / 120'), findsOneWidget);
    });

    testWidgets('a saved notice fills the box', (t) async {
      final c = await page(t, open: true);
      await tapIn(t, find.byKey(k('notice-saved-2')));
      await t.pump();
      expect(typed(t), 'Second service starts in 15 minutes.');
      expect(c.notice.text, 'Second service starts in 15 minutes.');
      expect(find.text('36 / 120'), findsOneWidget);
    });

    testWidgets('a saved notice with ___ selects the blank, so the operator '
        'types straight into it', (t) async {
      await page(t, open: true);
      await tapIn(t, find.byKey(k('notice-saved-1')));
      await t.pump();
      const text = 'A car is blocking the gate: plate ___';
      expect(typed(t), text);
      final at = text.indexOf('___');
      expect(selection(t).start, at);
      expect(selection(t).end, at + 3);
      // The box has the keyboard, so typing replaces just the blank.
      expect(
        t.widget<TextField>(find.byKey(k('notice-text'))).focusNode!.hasFocus,
        isTrue,
      );
    });

    testWidgets('Show is off with no text, and with no group ticked', (
      t,
    ) async {
      final c = await page(t, open: true);
      expect(enabled(t, 'notice-show'), isFalse);
      await type(t, '   ');
      expect(enabled(t, 'notice-show'), isFalse);
      await type(t, 'Gate open');
      expect(enabled(t, 'notice-show'), isTrue);
      for (final g in c.screens.setup.groups) {
        await tapIn(t, find.byKey(k('notice-group-${g.id}')));
        await t.pump();
      }
      expect(enabled(t, 'notice-show'), isFalse);
      await tapIn(t, find.byKey(k('notice-group-room')));
      await t.pump();
      expect(enabled(t, 'notice-show'), isTrue);
    });

    testWidgets('Show, the status line, Show again and Stop now', (t) async {
      final c = await page(t, open: true);
      await type(t, 'Gate open');
      expect(find.text('Not showing'), findsOneWidget);
      expect(enabled(t, 'notice-stop'), isFalse);
      await tapIn(t, showButton());
      await t.pump();
      expect(c.notice.running, isTrue);
      expect(find.text('Showing on 3 groups · 1 of 3'), findsOneWidget);
      expect(find.text('Show again'), findsOneWidget);
      expect(enabled(t, 'notice-stop'), isTrue);
      // Show again with new words starts over.
      await type(t, 'Rain: use the side door');
      await tapIn(t, showButton());
      await t.pump();
      expect(c.notice.run!.text, 'Rain: use the side door');
      await tapIn(t, find.byKey(k('notice-stop')));
      await t.pump();
      expect(c.notice.running, isFalse);
      expect(find.text('Not showing'), findsOneWidget);
      expect(find.text('Show'), findsOneWidget);
    });

    testWidgets('How many times and Speed are chosen and remembered', (
      t,
    ) async {
      final c = await page(t, open: true);
      await tapIn(t, find.byKey(k('notice-times-until')));
      await tapIn(t, find.byKey(k('notice-speed-fast')));
      await t.pump();
      expect(c.notice.settings.times, 'until');
      expect(c.notice.settings.speed, 'fast');
      await type(t, 'Gate open');
      await tapIn(t, showButton());
      await t.pump();
      expect(
        find.text('Showing on 3 groups · until you stop it'),
        findsOneWidget,
      );
      expect(c.notice.run!.passes, 0);
      expect(c.notice.run!.speed, 'fast');
      await tapIn(t, find.byKey(k('notice-stop')));
    });

    testWidgets('Show on: a chip for each group; ticks for this notice only '
        'and Follow the Screens page', (t) async {
      final c = await page(t, open: true);
      await type(t, 'Gate open');
      final web = find.byKey(k('notice-group-web'));
      expect(t.widget<FilterChip>(web).selected, isTrue);
      expect(find.byKey(k('notice-follow')), findsNothing);
      expect(find.byKey(k('notice-unticked')), findsNothing);
      await tapIn(t, web);
      await t.pump();
      expect(t.widget<FilterChip>(web).selected, isFalse);
      expect(find.byKey(k('notice-follow')), findsOneWidget);
      expect(find.byKey(k('notice-unticked')), findsOneWidget);
      expect(
        find.textContaining('Web Screens will not see this notice'),
        findsOneWidget,
      );
      // The Screens page's own switch is not changed by it.
      expect(c.screens.setup.byId('web')!.notices, isTrue);
      await tapIn(t, find.byKey(k('notice-follow')));
      await t.pump();
      expect(t.widget<FilterChip>(web).selected, isTrue);
      expect(find.byKey(k('notice-follow')), findsNothing);
      // A group switched off on the Screens page starts unticked.
      await c.screens.setNotices('web', false);
      await t.pump();
      expect(t.widget<FilterChip>(web).selected, isFalse);
      expect(find.byKey(k('notice-follow')), findsNothing);
      await tapIn(t, web);
      await t.pump();
      expect(t.widget<FilterChip>(web).selected, isTrue);
      expect(find.byKey(k('notice-follow')), findsOneWidget);
    });
  });

  group('keys', () {
    testWidgets('Esc clears the slide but does not stop a notice', (t) async {
      final c = await page(t);
      c.notice.setText('Gate open');
      await c.notice.setTimes('until');
      c.notice.show();
      await t.pump();
      expect(c.lyrics.showing, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      expect(c.lyrics.showing, isFalse, reason: 'Esc cleared the slide');
      expect(c.notice.running, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      expect(c.notice.running, isTrue);
      c.notice.stop();
      await t.pump();
    });
  });

  group('saved notices', () {
    testWidgets('+ Save this notice adds a chip, once', (t) async {
      final c = await page(t, open: true);
      expect(enabled(t, 'notice-save'), isFalse, reason: 'nothing typed');
      await type(t, 'Choir practice is at 5pm');
      expect(enabled(t, 'notice-save'), isTrue);
      await tapIn(t, find.byKey(k('notice-save')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(c.notice.settings.saved.last, 'Choir practice is at 5pm');
      expect(find.byKey(k('notice-saved-3')), findsOneWidget);
      expect(enabled(t, 'notice-save'), isFalse, reason: 'already saved');
      expect(t.takeException(), isNull);
    });

    testWidgets('remove with Undo', (t) async {
      final c = await page(t, open: true);
      final first = c.notice.settings.saved.first;
      await tapIn(
        t,
        find.descendant(
          of: find.byKey(k('notice-saved-0')),
          matching: find.byIcon(Icons.close),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(c.notice.settings.saved, hasLength(2));
      expect(c.notice.settings.saved, isNot(contains(first)));
      expect(find.textContaining('Removed'), findsOneWidget);
      await tapIn(t, find.text('Undo'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(c.notice.settings.saved, hasLength(3));
      expect(c.notice.settings.saved.first, first);
    });
  });

  group('Commands', () {
    testWidgets('Show a notice is in Commands, from any page', (t) async {
      await page(t);
      final h = t.state<HomeState>(find.byType(Home));
      final command = h.paletteCommands().firstWhere(
        (p) => p.id == 'show-notice',
      );
      expect(command.label, 'Show a notice');
      // From Live: goes to the bar there.
      await h.goToPage(0);
      await settle(t);
      await t.runAsync(() async {});
      await command.run();
      await settle(t);
      expect(find.byKey(k('notice-text')), findsOneWidget);
      expect(
        t.widget<TextField>(find.byKey(k('notice-text'))).focusNode!.hasFocus,
        isTrue,
      );
    });

    testWidgets('Show a notice from another page goes to Slides first', (
      t,
    ) async {
      await page(t);
      final h = t.state<HomeState>(find.byType(Home));
      await h.goToPage(3);
      await settle(t);
      await h.paletteCommands().firstWhere((p) => p.id == 'show-notice').run();
      await settle(t);
      expect(h.page, 4);
      expect(find.byKey(k('notice-text')), findsOneWidget);
      expect(
        t.widget<TextField>(find.byKey(k('notice-text'))).focusNode!.hasFocus,
        isTrue,
      );
    });

    testWidgets('Show a notice opens the bar and puts the keyboard in the '
        'box', (t) async {
      await page(t);
      expect(find.byKey(k('notice-text')), findsNothing);
      NoticeFocus.request();
      await settle(t);
      expect(find.byKey(k('notice-text')), findsOneWidget);
      final field = t.widget<TextField>(find.byKey(k('notice-text')));
      expect(field.focusNode!.hasFocus, isTrue);
    });
  });

  group('layout', () {
    for (final (name, size, desktop) in const [
      ('1366 x 768', Size(1366, 768), true),
      ('1920 x 1080', Size(1920, 1080), true),
      ('phone 360', Size(360, 780), false),
    ]) {
      for (final scale in const [1.0, 1.6]) {
        for (final opened in const [false, true]) {
          testWidgets('$name at text ${scale}x, ${opened ? 'open' : 'closed'}: '
              'nothing overflows', (t) async {
            final c = await page(t, size: size, desktop: desktop, scale: scale);
            c.notice.setText(
              'The owner of the car with plate UBA 123X, please come',
            );
            if (opened) await openBar(t);
            await bring(t, find.byKey(k('notice-bar')));
            await t.pump();
            expect(t.takeException(), isNull);
            final bar = t.getRect(find.byKey(k('notice-bar')));
            expect(bar.right, lessThanOrEqualTo(size.width + .5));
            expect(bar.left, greaterThanOrEqualTo(-.5));
            // Running adds no overflow either.
            await t.runAsync(() async {});
            c.notice.show();
            await t.pump();
            expect(t.takeException(), isNull);
            c.notice.stop();
            await t.pump();
          });
        }
      }
    }
  });
}
