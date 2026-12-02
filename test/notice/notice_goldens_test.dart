import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lyrics/lyrics_page_test.dart' show openLyrics, settle;
import '../support/widget_setup.dart';

/// Pictures of the Notice bar: in the "On the screens now" pane closed and
/// open at 1366 x 768, under the stage picture on Live, and on a phone.
ValueKey<String> k(String key) => ValueKey(key);

void main() {
  setUpAll(loadAppFonts);
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BibleLibrary.load();
  });

  Future<AppController> page(
    WidgetTester t, {
    Size size = const Size(1366, 768),
    bool desktop = true,
    int goTo = 4,
  }) async {
    final c = await openLyrics(t, size: size, desktop: desktop);
    c.lyrics.selectedId = 'amazing';
    c.lyrics.show('amazing', 1);
    if (goTo != 4) {
      await t.state<HomeState>(find.byType(Home)).goToPage(goTo);
      await t.pump(const Duration(milliseconds: 400));
    }
    await settle(t);
    return c;
  }

  Future<void> golden(WidgetTester t, String name) async {
    expect(t.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../goldens/$name.png'),
    );
  }

  Future<void> bring(WidgetTester t, Finder target) async {
    final narrow = find.byKey(k('lyrics-column-narrow'));
    for (var i = 0; i < 24 && target.evaluate().isEmpty; i++) {
      await t.drag(narrow, const Offset(0, -300));
      await t.pump();
    }
    await Scrollable.ensureVisible(t.element(target.first), alignment: .5);
    await t.pump();
  }

  Future<void> press(WidgetTester t, Finder target) async {
    await Scrollable.ensureVisible(t.element(target.first), alignment: .5);
    await t.pump();
    await t.tap(target);
    await t.pump();
  }

  testWidgets('the pane with the bar closed, 1366 x 768', (t) async {
    await page(t);
    await golden(t, 'notice-pane-closed-1366');
  });

  testWidgets('the pane with the bar closed and a notice showing', (t) async {
    final c = await page(t);
    c.notice.setText('The owner of the car with plate UBA 123X, please come');
    await c.notice.setTimes('until');
    c.notice.show();
    await t.pump();
    await settle(t);
    await golden(t, 'notice-pane-closed-showing-1366');
    c.notice.stop();
    await t.pump();
  });

  /// Scrolls [list] so the top of [target] is [from] pixels from the top of
  /// the window.
  Future<void> scrollTo(
    WidgetTester t,
    Finder list,
    Finder target,
    double from,
  ) async {
    await t.drag(list, Offset(0, from - t.getTopLeft(target).dy));
    await settle(t);
  }

  testWidgets('the pane with the bar open, 1366 x 768', (t) async {
    await page(t);
    await t.tap(find.byKey(k('notice-toggle')));
    await settle(t);
    await t.enterText(
      find.byKey(k('notice-text')),
      'The owner of the car with plate UBA 123X, please come',
    );
    await t.pump();
    await scrollTo(
      t,
      find.byKey(k('lyrics-column-screens')),
      find.byKey(k('notice-bar')),
      160,
    );
    await golden(t, 'notice-pane-open-1366');
  });

  testWidgets('the bar on Live, closed with a notice showing', (t) async {
    final c = await page(t, goTo: 0);
    await press(t, find.byKey(k('notice-toggle')));
    await settle(t);
    await Scrollable.ensureVisible(
      t.element(find.byKey(k('notice-text'))),
      alignment: .5,
    );
    await t.enterText(
      find.byKey(k('notice-text')),
      'The owner of the car with plate UBA 123X, please come',
    );
    await t.pump();
    await press(t, find.byKey(k('notice-times-until')));
    await press(t, find.byKey(k('notice-show')));
    await press(t, find.byKey(k('notice-toggle')));
    await settle(t);
    expect(c.notice.running, isTrue);
    expect(find.byKey(k('notice-quick-stop')), findsOneWidget);
    await golden(t, 'notice-live-1366');
    c.notice.stop();
    await t.pump();
  });

  testWidgets('the bar on Live, open', (t) async {
    await page(t, goTo: 0);
    await t.tap(find.byKey(k('notice-toggle')));
    await settle(t);
    expect(find.byKey(k('notice-bar')), findsOneWidget);
    await golden(t, 'notice-live-open-1366');
  });

  testWidgets('the bar on a phone, open and showing', (t) async {
    final c = await page(t, size: const Size(360, 780), desktop: false);
    final column = find.byKey(k('lyrics-column-narrow'));
    await bring(t, find.byKey(k('notice-toggle')));
    await t.tap(find.byKey(k('notice-toggle')));
    await settle(t);
    await t.enterText(
      find.byKey(k('notice-text')),
      'Lost child at the welcome desk. Parents, please come now.',
    );
    await t.pump();
    await bring(t, find.byKey(k('notice-show')));
    await t.tap(find.byKey(k('notice-show')));
    await t.pump();
    expect(c.notice.running, isTrue);
    await scrollTo(t, column, find.byKey(k('notice-bar')), 160);
    await golden(t, 'notice-phone');
    await bring(t, find.byKey(k('notice-show')));
    await settle(t);
    await golden(t, 'notice-phone-buttons');
    c.notice.stop();
    await t.pump();
  });
}
