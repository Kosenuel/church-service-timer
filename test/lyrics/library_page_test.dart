import 'dart:convert';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/library_list.dart';
import 'package:church_service_timer/lyrics/lyric_editors.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:church_service_timer/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/widget_setup.dart';
import 'lyrics_page_test.dart' show settle;
import '../support/look_edit.dart';

// Managing the Slides Library on the page: sort, tags, archived and expired
// items, ticking rows and changing them together with Undo, the keys, song
// sections and the order of play, the duplicate title question, dates on an
// announcement, verse sets, earlier versions, the library file, and the
// page fitting a laptop's window. See docs/LYRICS-DESIGN.md, "Managing the
// Library".

ValueKey<String> k(String key) => ValueKey(key);

/// A computer or a phone with a library file to import and a record of
/// what was exported.
class LibraryPort extends FakePort {
  final bool desktop;
  LibraryPort(this.desktop);
  @override
  bool get isDesktop => desktop;
  Map<String, dynamic>? file;
  final exported = <String, String>{};
  @override
  Future<Map<String, dynamic>?> pickFile() async => file;
  @override
  Future<void> exportFile(String filename, String content) async =>
      exported[filename] = content;
  @override
  Future<Json> notificationStatus() async => {
    'enabled': true,
    'exact': true,
    'sound': false,
  };
}

/// Monday 30 November 2026, mid-morning.
final today = DateTime(2026, 11, 30, 10);
int day(int month, int date) =>
    DateTime(2026, month, date, 11).millisecondsSinceEpoch;

late Bible kjv;

LyricItem faithfulness() => LyricItem(
  id: 'faith',
  kind: 'song',
  title: 'Great Is Thy Faithfulness',
  by: 'Thomas Chisholm',
  tags: const ['hymn', 'worship'],
  sections: const [
    LyricSection(
      'Verse 1',
      'Great is Thy faithfulness, O God my Father,\nThere is no shadow of turning with Thee',
    ),
    LyricSection(
      'Chorus',
      'Great is Thy faithfulness!\nGreat is Thy faithfulness!\nMorning by morning new mercies I see',
    ),
    LyricSection(
      'Verse 2',
      'Summer and winter, and springtime and harvest,\nSun, moon and stars in their courses above',
    ),
  ],
  order: const ['Verse 1', 'Chorus', 'Verse 2', 'Chorus'],
);

List<LyricItem> library() => [
  faithfulness(),
  LyricItem(
    id: 'well',
    kind: 'song',
    title: 'It Is Well with My Soul',
    by: 'Horatio Spafford',
    tags: const ['hymn'],
    words:
        'Verse 1\nWhen peace like a river attendeth my way,\nWhen sorrows like sea billows roll;\n\nChorus\nIt is well with my soul,\nIt is well, it is well with my soul.',
  ),
  LyricItem(
    id: 'way',
    kind: 'song',
    title: 'Way Maker',
    tags: const ['worship', 'new'],
    words:
        'Verse 1\nYou are here, moving in our midst\nI worship You, I worship You\n\nChorus\nWay maker, miracle worker,\nPromise keeper, light in the darkness',
  ),
  LyricItem(
    id: 'cross',
    kind: 'song',
    title: 'Old Rugged Cross',
    tags: const ['hymn'],
    archived: true,
    words: 'On a hill far away stood an old rugged cross',
  ),
  LyricItem(
    id: 'camp',
    kind: 'announcement',
    title: 'Youth camp registration',
    words: 'See the desk in the foyer after the service',
    tags: const ['youth'],
    from: '2026-11-10',
    until: '2026-12-06',
  ),
  LyricItem(
    id: 'harvest',
    kind: 'announcement',
    title: 'Harvest thanksgiving',
    words: 'Thank you for giving',
    tags: const ['event'],
    until: '2026-11-08',
  ),
  LyricItem(
    id: 'psalm',
    kind: 'scripture',
    title: 'Psalm 23',
    version: 'KJV',
    tags: const ['comfort'],
    verses: kjv.read('Psalm 23').verses,
  ),
  // A set saved before sermons: now a sermon of its passages.
  LyricItem(
    id: 'sermon',
    kind: 'sermon',
    title: '17 Nov sermon',
    tags: const ['sermon'],
    deck: [
      for (final (n, r) in [(0, 'John 3:16-18'), (1, 'Romans 8:28')])
        DeckSlide.verse(
          LyricItem(
            id: 'p$n',
            kind: 'scripture',
            title: kjv.read(r).reference,
            version: 'KJV',
            verses: kjv.read(r).verses,
          ),
        ),
    ],
  ),
];

const used = {'faith': 16, 'well': 2, 'way': 23, 'camp': 23, 'psalm': 9};

/// The app on the Slides page with the library above, on a computer or a
/// phone.
Future<AppController> openLibrary(
  WidgetTester t, {
  // Tall enough for every row of the library to be built.
  Size size = const Size(1366, 1000),
  bool desktop = true,
  double textScale = 1,
  bool running = false,
}) async {
  setScreen(t, size);
  final port = LibraryPort(desktop)
    ..at = Stamp(start.mono, today.millisecondsSinceEpoch, 'boot-1');
  final c = AppController(port);
  await c.initialize(startTicker: false);
  await c.lyrics.changeLibrary(
    (now) => now
        .savedAll([for (final i in library()) i.copyWith(updated: day(11, 1))])
        .withUsed({for (final e in used.entries) e.key: day(11, e.value)}),
  );
  await c.lyrics.setLook(c.lyrics.look.edited(dim: 40));
  if (running) {
    await c.act(
      'load',
      value: Timeline('Sunday Service', const [
        Segment('Welcome', 5),
        Segment('Sermon', 40),
      ], DisplaySettings()),
    );
    await c.act('start');
  }
  await t.pumpWidget(
    MediaQuery(
      data: MediaQueryData.fromView(
        t.view,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: TimerApp(controller: c),
    ),
  );
  await t.pump();
  t.takeException();
  await t.state<HomeState>(find.byType(Home)).goToPage(lyricsPage);
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  return c;
}

/// The titles of the whole Library list as it stands, built or not.
List<String> listed(AppController c, [String kind = 'all']) => [
  for (final i in LibraryBrowse.of(c).view(kind, '')) i.title,
];

/// The titles of the Library rows built, top to bottom.
List<String> rows(WidgetTester t) {
  final found = find.byType(LibraryRow).evaluate().toList()
    ..sort(
      (a, b) => t
          .getTopLeft(find.byWidget(a.widget))
          .dy
          .compareTo(t.getTopLeft(find.byWidget(b.widget)).dy),
    );
  return [for (final e in found) (e.widget as LibraryRow).item.title];
}

/// Brings [f] into view in the list or page that holds it, and only that
/// one: the window itself never scrolls on a computer.
Future<void> show(WidgetTester t, Finder f) async {
  final element = t.element(f);
  final box = element.renderObject! as RenderBox;
  final rect = box.localToGlobal(Offset.zero) & box.size;
  final scroll = Scrollable.maybeOf(element);
  if (scroll == null) return;
  final view = scroll.context.findRenderObject()! as RenderBox;
  final room = view.localToGlobal(Offset.zero) & view.size;
  final inside = scroll.position.axis == Axis.vertical
      ? rect.top >= room.top && rect.bottom <= room.bottom
      : rect.left >= room.left && rect.right <= room.right;
  if (inside) return;
  await scroll.position.ensureVisible(box, alignment: .5);
  await t.pump();
}

Future<void> tap(WidgetTester t, String key) async {
  // The tools over the list go up with it: back to the top for them.
  if (find.byKey(k(key)).evaluate().isEmpty &&
      find.byKey(k(key), skipOffstage: false).evaluate().isNotEmpty) {
    Scrollable.of(
      t.element(find.byKey(k(key), skipOffstage: false)),
    ).position.jumpTo(0);
    await t.pump();
  }
  // A Library row far down is built only once the list is scrolled to it.
  if (find.byKey(k(key)).evaluate().isEmpty && key.startsWith('lyrics-item')) {
    final list = t.state<ScrollableState>(
      find
          .descendant(
            of: find.byKey(k('lyrics-column-stored')).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    for (var i = 0; i < 40 && find.byKey(k(key)).evaluate().isEmpty; i++) {
      list.position.jumpTo(
        (list.position.pixels + 60).clamp(0, list.position.maxScrollExtent),
      );
      await t.pump();
    }
  }
  await show(t, find.byKey(k(key)));
  await t.tap(find.byKey(k(key)));
  await settle(t);
}

/// Taps a tag (or the archived switch) in the row of them, which scrolls
/// sideways and builds only what it shows.
Future<void> tapTag(WidgetTester t, String key) async {
  // Dragged by hand: dragUntilVisible would end by scrolling the window.
  final row = t.state<ScrollableState>(
    find
        .descendant(
          of: find.byKey(k('lyrics-tags')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  for (var i = 0; i < 20 && find.byKey(k(key)).evaluate().isEmpty; i++) {
    row.position.jumpTo(
      (row.position.pixels + 80).clamp(0, row.position.maxScrollExtent),
    );
    await t.pump();
  }
  await show(t, find.byKey(k(key)));
  await t.tap(find.byKey(k(key)));
  await settle(t);
}

/// Opens the phone's Library sheet.
Future<void> openSheet(WidgetTester t) async {
  final picker = find.byKey(k('lyrics-picker'));
  await t.scrollUntilVisible(
    picker,
    200,
    scrollable: find
        .descendant(
          of: find.byKey(k('lyrics-column-narrow')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  // Clear of the bar along the bottom. Where the page has stopped scrolling
  // depends on how long the pane is, so move the picker about until it can
  // be tapped.
  for (final alignment in const [.1, .3, .5, .7, 0.0]) {
    if (picker.hitTestable().evaluate().isNotEmpty) break;
    await Scrollable.ensureVisible(t.element(picker), alignment: alignment);
    await t.pump();
  }
  await t.tap(picker);
  await settle(t);
  expect(find.byKey(k('lyrics-tabs')), findsOneWidget);
}

Future<void> chord(
  WidgetTester t,
  LogicalKeyboardKey mod,
  LogicalKeyboardKey key,
) async {
  await t.sendKeyDownEvent(mod);
  await t.sendKeyEvent(key);
  await t.sendKeyUpEvent(mod);
  await settle(t);
}

Future<void> press(WidgetTester t, LogicalKeyboardKey key) async {
  await t.sendKeyEvent(key);
  await settle(t);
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
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    kjv = await BibleLibrary.load();
  });

  group('the list', () {
    testWidgets('last used first; archived and expired left out until asked', (
      t,
    ) async {
      final c = await openLibrary(t, size: const Size(1366, 1000));
      expect(listed(c), [
        'Way Maker',
        'Youth camp registration',
        'Great Is Thy Faithfulness',
        'Psalm 23',
        'It Is Well with My Soul',
        '17 Nov sermon',
      ]);
      // The row says when it was last on the screens.
      expect(find.textContaining('used 16 Nov'), findsOneWidget);
      expect(find.text('Archived and expired · 2'), findsOneWidget);
      await tap(t, 'lyrics-show-hidden');
      expect(
        listed(c),
        containsAll(['Old Rugged Cross', 'Harvest thanksgiving']),
      );
      // Sort by name.
      await tap(t, 'lyrics-sort');
      await t.tap(find.byKey(k('lyrics-sort-name')).last);
      await settle(t);
      expect(listed(c).take(4), [
        '17 Nov sermon',
        'Great Is Thy Faithfulness',
        'Harvest thanksgiving',
        'It Is Well with My Soul',
      ]);
      expect(c.state.slidesSort, 'name');
      // Shown, they say why they are usually out of the list.
      expect(find.text('Expired 8 Nov'), findsOneWidget);
      await tap(t, 'lyrics-item-cross');
      expect(find.text('Archived'), findsOneWidget);
      // A tag narrows the list; two tags must both be there.
      await tapTag(t, 'lyrics-tag-hymn');
      expect(rows(t), [
        'Great Is Thy Faithfulness',
        'It Is Well with My Soul',
        'Old Rugged Cross',
      ]);
      await golden(t, 'library-1366');
      await tapTag(t, 'lyrics-tag-worship');
      expect(rows(t), ['Great Is Thy Faithfulness']);
      // An expired announcement can still be sent.
      await tapTag(t, 'lyrics-tag-hymn');
      await tapTag(t, 'lyrics-tag-worship');
      await tap(t, 'lyrics-item-harvest');
      c.lyrics.next(selected: c.lyrics.selectedId);
      await settle(t);
      expect(c.lyrics.item?.id, 'harvest');
      expect(c.lyrics.showing, isTrue);
    });

    testWidgets('on a phone: the sheet has the same tools', (t) async {
      final c = await openLibrary(
        t,
        size: const Size(360, 780),
        desktop: false,
      );
      await openSheet(t);
      await tap(t, 'lyrics-show-hidden');
      await tapTag(t, 'lyrics-tag-hymn');
      expect(LibraryBrowse.of(c).showHidden, isTrue);
      expect(LibraryBrowse.of(c).tags, {'hymn'});
      expect(rows(t), contains('Old Rugged Cross'));
      await golden(t, 'library-phone');
    });
  });

  group('changing several at once', () {
    testWidgets('tick rows, then archive, delete, duplicate or tag with Undo', (
      t,
    ) async {
      final c = await openLibrary(t);
      await tap(t, 'lyrics-select');
      expect(find.byKey(k('lyrics-bulk')), findsOneWidget);
      await tap(t, 'lyrics-item-way');
      await tap(t, 'lyrics-item-well');
      expect(find.text('2 selected'), findsOneWidget);
      await golden(t, 'library-bulk-1366');
      // Archive, and Undo from the message.
      await tap(t, 'lyrics-bulk-archive');
      expect(c.state.lyrics.byId('way')!.archived, isTrue);
      expect(rows(t), isNot(contains('Way Maker')));
      await t.tap(find.byKey(k('plan-undo')));
      await settle(t);
      expect(c.state.lyrics.byId('way')!.archived, isFalse);
      // Delete asks, then Ctrl+Z puts them back, last used and all.
      await tap(t, 'lyrics-bulk-delete');
      expect(find.text('Delete 2 items?'), findsOneWidget);
      await t.tap(find.byKey(k('confirm-action')));
      await settle(t);
      expect(c.state.lyrics.byId('way'), isNull);
      expect(find.byKey(k('lyrics-bulk')), findsNothing);
      await chord(t, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyZ);
      expect(c.state.lyrics.byId('way'), isNotNull);
      expect(c.state.lyrics.lastUsed['way'], day(11, 23));
      // Duplicate makes copies of their own.
      await tap(t, 'lyrics-select');
      await tap(t, 'lyrics-item-way');
      await tap(t, 'lyrics-bulk-duplicate');
      final copy = c.state.lyrics.items.where(
        (i) => i.title == 'Way Maker (copy)',
      );
      expect(copy, hasLength(1));
      expect(copy.single.id, isNot('way'));
      // A tag for several.
      await tap(t, 'lyrics-select');
      await tap(t, 'lyrics-item-way');
      await tap(t, 'lyrics-item-faith');
      await tap(t, 'lyrics-bulk-tag');
      await t.enterText(find.byKey(k('library-tag-field')), 'Easter');
      await tap(t, 'library-tag-save');
      expect(c.state.lyrics.byId('way')!.tags, contains('Easter'));
      expect(c.state.lyrics.byId('faith')!.tags, contains('Easter'));
      expect(find.byKey(k('lyrics-tag-Easter')), findsOneWidget);
      await chord(t, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyZ);
      expect(c.state.lyrics.byId('way')!.tags, isNot(contains('Easter')));
      // Add to plan, in the order of the list; a sermon goes whole.
      await tap(t, 'lyrics-item-sermon');
      await tap(t, 'lyrics-bulk-plan');
      final plan = TodaysPlan.of(c);
      expect(
        [for (final e in plan.items) plan.titleOf(e)],
        ['Way Maker', 'Great Is Thy Faithfulness', '17 Nov sermon'],
      );
    });

    testWidgets('Shift+click ticks a range; Ctrl+A every row shown', (t) async {
      final c = await openLibrary(t);
      await tap(t, 'lyrics-item-way');
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.tap(find.byKey(k('lyrics-item-psalm')));
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await settle(t);
      // Way Maker was chosen with a plain click: the range starts at the
      // row Shift+click found first, which it ticks.
      final browse = LibraryBrowse.of(c);
      expect(browse.selecting, isTrue);
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.tap(find.byKey(k('lyrics-item-way')));
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await settle(t);
      expect(browse.ticked, {'way', 'camp', 'faith', 'psalm'});
      await chord(t, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyA);
      expect(browse.ticked, hasLength(6));
      await t.tap(find.byKey(k('lyrics-select')));
      await settle(t);
      expect(browse.selecting, isFalse);
      expect(browse.ticked, isEmpty);
    });

    testWidgets('on a phone a long press starts ticking', (t) async {
      final c = await openLibrary(
        t,
        size: const Size(360, 780),
        desktop: false,
      );
      await openSheet(t);
      await t.longPress(find.byKey(k('lyrics-item-faith')));
      await settle(t);
      await t.tap(find.byKey(k('lyrics-item-camp')));
      await settle(t);
      expect(LibraryBrowse.of(c).ticked, {'faith', 'camp'});
      await golden(t, 'library-bulk-phone');
    });
  });

  group('the keys', () {
    testWidgets('arrows move the ring, Enter chooses, F2 edits, Delete asks', (
      t,
    ) async {
      final c = await openLibrary(t);
      await press(t, LogicalKeyboardKey.arrowDown);
      final browse = LibraryBrowse.of(c);
      expect(browse.cursor, 'way');
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.arrowDown);
      expect(browse.cursor, 'faith');
      // The ring shows on the row.
      final row = t.widget<LibraryRow>(
        find.ancestor(
          of: find.byKey(k('lyrics-item-faith')),
          matching: find.byType(LibraryRow),
        ),
      );
      expect(row.ring, isTrue);
      await press(t, LogicalKeyboardKey.enter);
      expect(c.lyrics.selectedId, 'faith');
      // The slide keys work as before: Next starts the chosen song.
      await press(t, LogicalKeyboardKey.arrowRight);
      expect(c.lyrics.item?.id, 'faith');
      await press(t, LogicalKeyboardKey.end);
      expect(browse.cursor, 'sermon');
      // Next put the song on the screens, so it is the last used now and
      // first in the list.
      await press(t, LogicalKeyboardKey.home);
      expect(browse.cursor, 'faith');
      // F2 opens the editor of the row with the ring.
      await press(t, LogicalKeyboardKey.f2);
      expect(find.byType(LyricEditorPage), findsOneWidget);
      expect(find.text('Edit song'), findsOneWidget);
      expect(
        t
            .widget<TextField>(find.byKey(k('lyrics-editor-title')))
            .controller!
            .text,
        'Great Is Thy Faithfulness',
      );
      await t.tap(find.byType(BackButton));
      await settle(t);
      // Delete asks, then deletes, with Undo.
      await press(t, LogicalKeyboardKey.delete);
      expect(find.text('Delete “Great Is Thy Faithfulness”?'), findsOneWidget);
      await t.tap(find.byKey(k('confirm-action')));
      await settle(t);
      expect(c.state.lyrics.byId('faith'), isNull);
      // Going, it left the screens.
      expect(c.lyrics.showing, isFalse);
      await chord(t, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyZ);
      expect(c.state.lyrics.byId('faith'), isNotNull);
    });

    testWidgets('no key does anything while typing in the box', (t) async {
      final c = await openLibrary(t);
      await t.tap(find.byKey(k('lyrics-search')));
      await t.enterText(find.byKey(k('lyrics-search')), '');
      await settle(t);
      await press(t, LogicalKeyboardKey.delete);
      await press(t, LogicalKeyboardKey.f2);
      await chord(t, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyA);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(LyricEditorPage), findsNothing);
      expect(LibraryBrowse.of(c).ticked, isEmpty);
      expect(c.state.lyrics.items, hasLength(8));
    });

    testWidgets('Tab reaches the list, whose arrows move the ring', (t) async {
      final c = await openLibrary(t);
      final browse = LibraryBrowse.of(c);
      for (var i = 0; i < 40; i++) {
        final focus = FocusManager.instance.primaryFocus;
        if (focus?.debugLabel == 'Library list') break;
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
      }
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Library list');
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.arrowDown);
      expect(browse.cursor, 'camp');
      await press(t, LogicalKeyboardKey.enter);
      expect(c.lyrics.selectedId, 'camp');
    });
  });

  group('songs', () {
    testWidgets('pasted words become sections; the order of play repeats one', (
      t,
    ) async {
      final c = await openLibrary(t, size: const Size(1366, 900));
      await tap(t, 'lyrics-add-song');
      await t.enterText(
        find.byKey(k('lyrics-editor-title')),
        'Blessed Assurance',
      );
      await t.enterText(
        find.byKey(k('lyrics-editor-words')),
        'Verse 1\nBlessed assurance, Jesus is mine!\nO what a foretaste of glory divine!\n\n[Chorus]\nThis is my story, this is my song,\nPraising my Saviour all the day long\n\nVerse 2\nPerfect submission, perfect delight,\nVisions of rapture now burst on my sight\n\nChorus',
      );
      await settle(t);
      expect(find.byKey(k('lyrics-editor-section-2')), findsOneWidget);
      expect(find.text('4. Chorus'), findsOneWidget);
      expect(find.text('4 slides'), findsOneWidget);
      // Play the first verse again at the end.
      await tap(t, 'lyrics-editor-play-add-0');
      expect(find.text('5. Verse 1'), findsOneWidget);
      // And take it out again.
      await t.tap(
        find.descendant(
          of: find.byKey(k('lyrics-editor-play-4')),
          matching: find.byTooltip('Take out of the order'),
        ),
      );
      await settle(t);
      expect(find.text('5. Verse 1'), findsNothing);
      // The sections and, under them, the order of play.
      await show(t, find.byKey(k('lyrics-editor-play-add-0')));
      await settle(t);
      await golden(t, 'library-song-sections-1366');
      await tap(t, 'lyrics-editor-save');
      final song = c.state.lyrics.items.firstWhere(
        (i) => i.title == 'Blessed Assurance',
      );
      expect(
        [for (final s in song.sections) s.name],
        ['Verse 1', 'Chorus', 'Verse 2'],
      );
      expect(song.order, ['Verse 1', 'Chorus', 'Verse 2', 'Chorus']);
      expect(
        [for (final s in song.slides) s.label],
        ['Verse 1', 'Chorus', 'Verse 2', 'Chorus'],
      );
    });

    testWidgets('on a phone the sections fit', (t) async {
      await openLibrary(t, size: const Size(360, 780), desktop: false);
      await openSheet(t);
      await t.tap(find.byKey(k('lyrics-item-menu-faith')));
      await settle(t);
      await t.tap(find.text('Edit').last);
      await settle(t);
      await show(t, find.byKey(k('lyrics-editor-section-1')));
      await settle(t);
      await golden(t, 'library-song-sections-phone');
    });

    testWidgets('a title already there asks: open that one, or save anyway', (
      t,
    ) async {
      final c = await openLibrary(t);
      await tap(t, 'lyrics-add-song');
      await t.enterText(
        find.byKey(k('lyrics-editor-title')),
        'it is well with my soul',
      );
      await t.enterText(find.byKey(k('lyrics-editor-words')), 'My own words');
      await settle(t);
      await tap(t, 'lyrics-editor-save');
      expect(find.byKey(k('lyrics-duplicate')), findsOneWidget);
      await golden(t, 'library-duplicate-1366');
      await t.tap(find.byKey(k('lyrics-duplicate-open')));
      await settle(t);
      // The one there is open to edit instead; nothing was saved.
      expect(find.text('Edit song'), findsOneWidget);
      expect(
        t
            .widget<TextField>(find.byKey(k('lyrics-editor-title')))
            .controller!
            .text,
        'It Is Well with My Soul',
      );
      expect(c.state.lyrics.items, hasLength(8));
      await t.tap(find.byType(BackButton));
      await settle(t);
      // Save anyway keeps both.
      await tap(t, 'lyrics-add-song');
      await t.enterText(find.byKey(k('lyrics-editor-title')), 'Way Maker');
      await t.enterText(find.byKey(k('lyrics-editor-words')), 'Other words');
      await settle(t);
      await tap(t, 'lyrics-editor-save');
      await t.tap(find.byKey(k('lyrics-duplicate-save')));
      await settle(t);
      expect(
        c.state.lyrics.items.where((i) => i.title == 'Way Maker'),
        hasLength(2),
      );
      // Saving an item again under its own title does not ask.
      await t.tap(find.byKey(k('lyrics-item-menu-faith')));
      await settle(t);
      await t.tap(find.text('Edit').last);
      await settle(t);
      await tap(t, 'lyrics-editor-save');
      expect(find.byKey(k('lyrics-duplicate')), findsNothing);
    });

    testWidgets('the duplicate question on a phone', (t) async {
      await openLibrary(t, size: const Size(360, 780), desktop: false);
      await openSheet(t);
      await tap(t, 'lyrics-add-song');
      await t.enterText(find.byKey(k('lyrics-editor-title')), 'Way maker');
      await t.enterText(find.byKey(k('lyrics-editor-words')), 'Words');
      await settle(t);
      await t.tap(find.byKey(k('lyrics-editor-save')));
      await settle(t);
      await golden(t, 'library-duplicate-phone');
    });

    testWidgets(
      'an edit changes the screens only when saved, in the same place',
      (t) async {
        final c = await openLibrary(t, running: true);
        await tap(t, 'lyrics-item-faith');
        // The second Chorus, after Verse 2.
        c.lyrics.show('faith', 3);
        await settle(t);
        expect(c.lyrics.slide!.label, 'Chorus');
        await tap(t, 'lyrics-edit-selected');
        await t.enterText(
          find.byKey(k('lyrics-editor-words-1')),
          'Great is Thy faithfulness!\nLord, unto me',
        );
        await settle(t);
        // Typing changes nothing on the screens.
        expect(c.lyrics.slide!.text, contains('Morning by morning'));
        // A verse added before it moves nothing: the screens keep the second
        // Chorus.
        await tap(t, 'lyrics-editor-add-section');
        await tap(t, 'lyrics-editor-save');
        expect(c.lyrics.item!.id, 'faith');
        expect(c.lyrics.slide!.label, 'Chorus');
        expect(c.lyrics.index, 3);
        expect(
          c.lyrics.slide!.text,
          'Great is Thy faithfulness!\nLord, unto me',
        );
        // Screens get a slide as they always did: a song's sections are
        // worked out on this computer, so an older screen sees nothing new.
        final field = c.lyrics.field(LyricTarget.second)!;
        expect(field['kind'], 'song');
        expect(field['label'], 'Chorus');
        expect(
          field.keys.toSet().difference({
            'v',
            'key',
            'kind',
            'label',
            'text',
            'bg',
            'dim',
            'size',
            'align',
            'motion',
            'shadow',
            'chip',
            'chipOver',
          }),
          isEmpty,
        );
      },
    );

    testWidgets('earlier versions: the last saves, a tap from the editor', (
      t,
    ) async {
      final c = await openLibrary(t, size: const Size(1366, 900));
      for (final (n, by) in [(1, 'T. Chisholm'), (2, 'Thomas O. Chisholm')]) {
        (c.port as LibraryPort).at = Stamp(
          start.mono + n * 1000,
          DateTime(2026, 11, 20 + n, 9, 15).millisecondsSinceEpoch,
          'boot-1',
        );
        await c.lyrics.save(c.state.lyrics.byId('faith')!.copyWith(by: by));
      }
      await settle(t);
      await tap(t, 'lyrics-item-faith');
      await tap(t, 'lyrics-edit-selected');
      await show(t, find.byKey(k('lyrics-editor-version-1')));
      await settle(t);
      expect(find.text('Saved 21 Nov, 09:15'), findsOneWidget);
      await golden(t, 'library-versions-1366');
      await tap(t, 'lyrics-editor-restore-1');
      expect(
        t.widget<TextField>(find.byKey(k('lyrics-editor-by'))).controller!.text,
        'Thomas Chisholm',
      );
      expect(find.byKey(k('lyrics-editor-restored')), findsOneWidget);
      // Nothing changed until it is saved.
      expect(c.state.lyrics.byId('faith')!.by, 'Thomas O. Chisholm');
      await tap(t, 'lyrics-editor-save');
      expect(c.state.lyrics.byId('faith')!.by, 'Thomas Chisholm');
      // The one it replaced is kept in turn.
      expect(c.state.lyricHistory.of('faith').first.by, 'Thomas O. Chisholm');
    });

    testWidgets('earlier versions on a phone', (t) async {
      final c = await openLibrary(
        t,
        size: const Size(360, 780),
        desktop: false,
      );
      await c.lyrics.save(
        c.state.lyrics.byId('well')!.copyWith(by: 'H. G. Spafford'),
      );
      await openSheet(t);
      await t.tap(find.byKey(k('lyrics-item-menu-well')));
      await settle(t);
      await t.tap(find.text('Edit').last);
      await settle(t);
      await show(t, find.byKey(k('lyrics-editor-version-0')));
      await settle(t);
      await golden(t, 'library-versions-phone');
    });
  });

  group('announcements', () {
    testWidgets('dates: out of the list outside them, and said in the row', (
      t,
    ) async {
      final c = await openLibrary(t);
      await tap(t, 'lyrics-tab-announcement');
      expect(rows(t), ['Youth camp registration']);
      expect(find.textContaining('10 Nov to 6 Dec'), findsOneWidget);
      await tap(t, 'lyrics-show-hidden');
      expect(rows(t), ['Youth camp registration', 'Harvest thanksgiving']);
      expect(find.text('Expired 8 Nov'), findsOneWidget);
      await golden(t, 'library-announcements-1366');
      // The editor sets the days.
      await t.tap(find.byKey(k('lyrics-item-menu-camp')));
      await settle(t);
      await t.tap(find.text('Edit').last);
      await settle(t);
      expect(find.text('Show from: 10 Nov'), findsOneWidget);
      expect(find.text('Until: 6 Dec'), findsOneWidget);
      await tap(t, 'lyrics-editor-until-clear');
      expect(find.text('Until: any day'), findsOneWidget);
      await tap(t, 'slide-editor-save');
      expect(c.state.lyrics.byId('camp')!.until, '');
      // Saved as it was before the slide editor: one plain slide.
      expect(c.state.lyrics.byId('camp')!.deck, isEmpty);
    });

    testWidgets(
      'the announcement editor with dates, on a computer and a phone',
      (t) async {
        for (final (size, desktop, name) in [
          (const Size(1366, 900), true, 'library-announcement-dates-1366'),
          (const Size(360, 780), false, 'library-announcement-dates-phone'),
        ]) {
          await openLibrary(t, size: size, desktop: desktop);
          if (!desktop) await openSheet(t);
          await t.tap(find.byKey(k('lyrics-item-menu-camp')));
          await settle(t);
          await t.tap(find.text('Edit').last);
          await settle(t);
          expect(find.text('Show from: 10 Nov'), findsOneWidget);
          await golden(t, name);
          await t.pumpWidget(const SizedBox());
        }
      },
    );

    testWidgets('on a phone an expired one is labelled', (t) async {
      await openLibrary(t, size: const Size(360, 780), desktop: false);
      await openSheet(t);
      await tap(t, 'lyrics-tab-announcement');
      await tap(t, 'lyrics-show-hidden');
      expect(find.text('Expired 8 Nov'), findsOneWidget);
      await golden(t, 'library-announcements-phone');
    });
  });

  group('sets, now sermons', () {
    testWidgets(
      'Save as a sermon from today’s plan; adding it adds the sermon',
      (t) async {
        final c = await openLibrary(t);
        final plan = TodaysPlan.of(c);
        plan.addReady(kjv.read('Zechariah 1:9-12'));
        plan.addLibrary(c.state.lyrics.byId('way')!);
        plan.addLibrary(c.state.lyrics.byId('psalm')!);
        await settle(t);
        await tap(t, 'plan-menu');
        expect(find.text('Save as a set'), findsNothing);
        await tap(t, 'plan-save-sermon');
        expect(find.text('Save as a sermon'), findsWidgets);
        await t.enterText(
          find.byKey(k('library-name-field')),
          'Advent readings',
        );
        await tap(t, 'library-name-save');
        final sermon = c.state.lyrics.items.firstWhere(
          (i) => i.title == 'Advent readings',
        );
        expect(sermon.kind, 'sermon');
        // Each passage a Bible passage slide, in order; no title slide.
        expect(
          [for (final d in sermon.deck) (d.layout, d.passage!.title)],
          [('verse', 'Zechariah 1:9-12'), ('verse', 'Psalm 23')],
        );
        expect(
          find.textContaining('Saved the sermon “Advent readings”'),
          findsOneWidget,
        );
        // On the Sermons tab, with an old set beside it.
        await tap(t, 'lyrics-tab-sermon');
        expect(rows(t), containsAll(['Advent readings', '17 Nov sermon']));
        await tap(t, 'lyrics-item-sermon');
        expect(find.text('3 slides'), findsWidgets);
        await golden(t, 'library-sermons-1366');
        // Its plus button adds the sermon whole, like a song.
        plan.clear();
        await tap(t, 'lyrics-item-plan-sermon');
        expect(
          [for (final e in plan.items) plan.titleOf(e)],
          ['17 Nov sermon'],
        );
        // An old set's slides still go to the screens as Bible slides.
        c.lyrics.show('sermon', 2);
        await settle(t);
        expect(c.lyrics.field(LyricTarget.second)!['kind'], 'scripture');
        expect(
          c.lyrics.field(LyricTarget.second)!['passage'],
          contains('Romans 8:28'),
        );
        // Saving changed nothing of the old set: it is still a set.
        expect(c.state.lyrics.byId('sermon')!.toJson()['kind'], 'set');
      },
    );

    testWidgets('the Sermons tab on a phone', (t) async {
      final c = await openLibrary(
        t,
        size: const Size(360, 780),
        desktop: false,
      );
      c.lyrics.selectedId = 'sermon';
      await openSheet(t);
      await tap(t, 'lyrics-tab-sermon');
      await golden(t, 'library-sermons-phone');
    });
  });

  group('the library file', () {
    testWidgets('exports the library or the rows ticked', (t) async {
      final c = await openLibrary(t);
      final port = c.port as LibraryPort;
      await tap(t, 'lyrics-library-menu');
      await t.tap(find.byKey(k('lyrics-library-export')));
      await settle(t);
      expect(port.exported.keys.single, 'slides-library-2026-11-30.json');
      expect(readLibraryFile(port.exported.values.single).items, hasLength(8));
      port.exported.clear();
      await tap(t, 'lyrics-select');
      await tap(t, 'lyrics-item-faith');
      await tap(t, 'lyrics-bulk-export');
      final one = readLibraryFile(port.exported.values.single).items.single;
      expect(one.title, 'Great Is Thy Faithfulness');
      expect(one.order, faithfulness().order);
    });

    testWidgets('imports, asking about titles here already', (t) async {
      final c = await openLibrary(t);
      final port = c.port as LibraryPort;
      final incoming = [
        LyricItem(
          id: 'other1',
          kind: 'song',
          title: 'Way Maker',
          words: 'Their words',
          tags: const ['worship'],
        ),
        LyricItem(
          id: 'other2',
          kind: 'song',
          title: 'Blessed Assurance',
          words: 'Blessed assurance',
        ),
      ];
      port.file = {
        'name': 'library.json',
        'content': exportLibraryFile(incoming, today.millisecondsSinceEpoch),
      };
      await tap(t, 'lyrics-library-menu');
      await t.tap(find.byKey(k('lyrics-library-import')));
      await settle(t);
      expect(find.byKey(k('library-clash')), findsOneWidget);
      expect(find.textContaining('“Way Maker”'), findsOneWidget);
      await golden(t, 'library-import-clash-1366');
      // Replace: the one here takes the file's words, keeps its id and is
      // kept as an earlier version; the new song is added.
      await t.tap(find.byKey(k('library-clash-replace')));
      await settle(t);
      expect(c.state.lyrics.byId('way')!.words, 'Their words');
      expect(c.state.lyricHistory.of('way').first.words, contains('Way maker'));
      expect(
        c.state.lyrics.items.where((i) => i.title == 'Blessed Assurance'),
        hasLength(1),
      );
      expect(
        find.textContaining('Imported: added 1 item, replaced 1'),
        findsOneWidget,
      );
      // Undo takes the whole import back.
      await chord(t, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyZ);
      expect(c.state.lyrics.byId('way')!.words, isNot('Their words'));
      expect(c.state.lyrics.items, hasLength(8));
      // Skip leaves the clash out; Keep both keeps the two.
      await tap(t, 'lyrics-library-menu');
      await t.tap(find.byKey(k('lyrics-library-import')));
      await settle(t);
      await t.tap(find.byKey(k('library-clash-skip')));
      await settle(t);
      expect(c.state.lyrics.items, hasLength(9));
      await tap(t, 'lyrics-library-menu');
      await t.tap(find.byKey(k('lyrics-library-import')));
      await settle(t);
      await t.tap(find.byKey(k('library-clash-both')));
      await settle(t);
      expect(
        c.state.lyrics.items.where((i) => i.title == 'Way Maker'),
        hasLength(2),
      );
      // A file that is not a library says so and changes nothing.
      port.file = {
        'name': 'x.json',
        'content': jsonEncode({'type': 'other'}),
      };
      await tap(t, 'lyrics-library-menu');
      await t.tap(find.byKey(k('lyrics-library-import')));
      await settle(t);
      expect(find.textContaining('not a Slides library file'), findsOneWidget);
    });

    testWidgets('the import question on a phone', (t) async {
      final c = await openLibrary(
        t,
        size: const Size(360, 780),
        desktop: false,
      );
      (c.port as LibraryPort).file = {
        'name': 'library.json',
        'content': exportLibraryFile([
          LyricItem(id: 'o', kind: 'song', title: 'Way Maker', words: 'x'),
          LyricItem(
            id: 'p',
            kind: 'song',
            title: 'Old Rugged Cross',
            words: 'y',
          ),
        ], today.millisecondsSinceEpoch),
      };
      await openSheet(t);
      await tap(t, 'lyrics-library-menu');
      await t.tap(find.byKey(k('lyrics-library-import')));
      await settle(t);
      await golden(t, 'library-import-clash-phone');
    });
  });

  group('the page at 1366 x 768', () {
    for (final running in [false, true]) {
      testWidgets(
        'nothing scrolls: the three columns fit the window, a service ${running ? '' : 'not '}running',
        (t) async {
          final c = await openLibrary(
            t,
            size: const Size(1366, 768),
            running: running,
          );
          c.lyrics.selectedId = 'faith';
          c.lyrics.show('faith', 1);
          await settle(t);
          for (final column in ['screens', 'slides']) {
            final scroll = t.state<ScrollableState>(
              find
                  .descendant(
                    of: find.byKey(k('lyrics-column-$column')),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            );
            expect(scroll.position.maxScrollExtent, 0, reason: column);
          }
          // Everything in the output pane is in the window.
          for (final key in [
            'lyrics-preview',
            'lyrics-next',
            'lyrics-safety',
            'lyrics-standby-header',
          ]) {
            expect(
              t.getRect(find.byKey(k(key))).bottom,
              lessThanOrEqualTo(768),
              reason: key,
            );
          }
          if (running) await golden(t, 'slides-page-1366x768');
        },
      );
    }

    for (final scale in [1.0, 1.6]) {
      testWidgets('a phone has no overflow, text at $scale', (t) async {
        await openLibrary(
          t,
          size: const Size(360, 780),
          desktop: false,
          textScale: scale,
        );
        expect(t.takeException(), isNull, reason: 'page');
        await openSheet(t);
        await tap(t, 'lyrics-select');
        await tap(t, 'lyrics-item-faith');
        expect(t.takeException(), isNull, reason: 'sheet');
      });
    }

    for (final (size, desktop) in const [
      (Size(1920, 1080), true),
      (Size(780, 360), false),
      (Size(1366, 768), true),
    ]) {
      for (final scale in [1.0, 1.6]) {
        testWidgets(
          'the tools, a ticked row and the song editor fit $size at $scale',
          (t) async {
            await openLibrary(
              t,
              size: size,
              desktop: desktop,
              textScale: scale,
            );
            expect(t.takeException(), isNull, reason: 'page');
            if (!desktop) await openSheet(t);
            await tap(t, 'lyrics-select');
            await tap(t, 'lyrics-item-faith');
            expect(t.takeException(), isNull, reason: 'select mode');
            await tap(t, 'lyrics-select');
            await tap(t, 'lyrics-item-menu-faith');
            await t.tap(find.text('Edit').last);
            await settle(t);
            expect(t.takeException(), isNull, reason: 'editor');
            await show(t, find.byKey(k('lyrics-editor-order')));
            await show(t, find.byKey(k('lyrics-editor-lines')));
            expect(t.takeException(), isNull, reason: 'order of play');
          },
        );
      }
    }
  });
}
