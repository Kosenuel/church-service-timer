import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/lyric_editors.dart';
import 'package:church_service_timer/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/widget_setup.dart';
import 'lyrics_page_test.dart' show settle;

// The two new boxes of the song editor and the switch and licence number in
// Church profile. See docs/LYRICS-DESIGN.md, "Importing songs".

Finder field(String key) => find.byKey(ValueKey(key));

LyricItem fount() => LyricItem(
  id: 'fount',
  kind: 'song',
  title: 'Come Thou Fount of Every Blessing',
  by: 'Robert Robinson',
  ccli: '108389',
  copyright: 'Public Domain',
  sections: const [
    LyricSection(
      'Verse 1',
      'Come, Thou Fount of every blessing,\nTune my heart to sing Thy grace;',
    ),
  ],
);

Future<AppController> open(
  WidgetTester t,
  Size size,
  Widget Function(AppController) page,
) async {
  setScreen(t, size);
  final c = AppController(FakePort());
  await c.initialize(startTicker: false);
  await c.lyrics.save(fount());
  await t.pumpWidget(TimerApp(controller: c));
  await t.pumpAndSettle();
  final nav = t.state<NavigatorState>(find.byType(Navigator).first);
  nav.push(MaterialPageRoute<void>(builder: (_) => page(c)));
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

void main() {
  setUpAll(loadAppFonts);

  group('the song editor', () {
    for (final (name, size) in [
      ('1366', const Size(1366, 768)),
      ('phone', const Size(360, 780)),
    ]) {
      testWidgets('has CCLI song number and Copyright on $name', (t) async {
        final c = await open(
          t,
          size,
          (c) => LyricEditorPage(controller: c, item: fount()),
        );
        expect(
          t.widget<TextField>(field('lyrics-editor-ccli')).controller!.text,
          '108389',
        );
        expect(
          t
              .widget<TextField>(field('lyrics-editor-copyright'))
              .controller!
              .text,
          'Public Domain',
        );
        expect(find.text('CCLI song number (optional)'), findsOneWidget);
        expect(find.text('Copyright (optional)'), findsOneWidget);
        expect(find.text('Written by (optional)'), findsOneWidget);
        expect(
          find.textContaining('Settings › Church profile'),
          findsOneWidget,
        );
        // Written by and the number share a row only where there is room.
        final by = t.getRect(field('lyrics-editor-by'));
        final num = t.getRect(field('lyrics-editor-ccli'));
        if (size.width > 600) {
          expect(by.top, num.top);
          expect(by.right, lessThan(num.left));
        } else {
          expect(num.top, greaterThan(by.bottom));
        }
        expect(c.state.lyrics.byId('fount')!.ccli, '108389');
        await golden(t, 'song-editor-ccli-$name');
      });
    }

    testWidgets('the number takes digits only; both are saved, or cleared', (
      t,
    ) async {
      final c = await open(
        t,
        const Size(1366, 768),
        (c) => LyricEditorPage(controller: c, item: fount()),
      );
      await t.enterText(field('lyrics-editor-ccli'), '22a0b2');
      await t.pump();
      expect(
        t.widget<TextField>(field('lyrics-editor-ccli')).controller!.text,
        '2202',
      );
      await t.enterText(
        field('lyrics-editor-copyright'),
        '© 1779 Public Domain',
      );
      await t.pump();
      await t.tap(field('lyrics-editor-save'));
      await settle(t);
      final saved = c.state.lyrics.byId('fount')!;
      expect(saved.ccli, '2202');
      expect(saved.copyright, '© 1779 Public Domain');
    });

    testWidgets('a song with neither is saved as it always was', (t) async {
      final c = await open(
        t,
        const Size(1366, 768),
        (c) => LyricEditorPage(controller: c),
      );
      await t.enterText(field('lyrics-editor-title'), 'Plain');
      await t.pump();
      await t.enterText(
        field('lyrics-editor-words'),
        'A line of the first verse',
      );
      await t.pump();
      await t.tap(field('lyrics-editor-save'));
      await settle(t);
      final plain = c.state.lyrics.items.firstWhere((i) => i.title == 'Plain');
      expect(plain.toJson().containsKey('ccli'), isFalse);
      expect(plain.toJson().containsKey('copyright'), isFalse);
      expect(plain.usesSongDetails, isFalse);
    });
  });

  group('Church profile', () {
    for (final (name, size) in [
      ('1366', const Size(1366, 768)),
      ('phone', const Size(360, 780)),
    ]) {
      testWidgets('the licence number and the switch on $name', (t) async {
        final c = await open(t, size, (c) => ChurchProfilePage(controller: c));
        expect(find.text('Songs and copyright'), findsOneWidget);
        final off = t.widget<SwitchListTile>(field('show-copyright-switch'));
        expect(off.value, isFalse);
        expect(
          find.text('Show the copyright line on the screens'),
          findsOneWidget,
        );
        await t.ensureVisible(field('ccli-licence-field'));
        await t.enterText(field('ccli-licence-field'), '12 34-567x');
        await settle(t);
        await t.ensureVisible(field('show-copyright-switch'));
        await t.tap(field('show-copyright-switch'));
        await settle(t);
        // The section at the top of the window, with the licence number
        // and the switch both in view.
        await Scrollable.ensureVisible(
          t.element(find.text('Songs and copyright')),
          alignment: .05,
        );
        await settle(t);
        expect(
          t.widget<SwitchListTile>(field('show-copyright-switch')).value,
          isTrue,
        );
        await golden(t, 'church-profile-copyright-$name');
        await t.ensureVisible(field('save-church-profile'));
        await t.tap(field('save-church-profile'));
        await settle(t);
        expect(c.state.ccliLicence, '1234567');
        expect(c.state.showCopyright, isTrue);
        expect(c.state.toJson()['version'], 30);
      });
    }

    testWidgets('turned off again, the state is as it was', (t) async {
      final c = await open(
        t,
        const Size(1366, 768),
        (c) => ChurchProfilePage(controller: c),
      );
      await t.ensureVisible(field('show-copyright-switch'));
      await t.tap(field('show-copyright-switch'));
      await t.pump();
      await t.tap(field('show-copyright-switch'));
      await t.pump();
      await t.tap(field('save-church-profile'));
      await settle(t);
      expect(c.state.showCopyright, isFalse);
      expect(c.state.toJson().containsKey('showCopyright'), isFalse);
    });
  });
}
