import 'dart:convert';
import 'dart:io';

import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/plan_pdf.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/versions.dart';

// Service templates, stage notes and who leads on Today's plan, printing
// and sharing it, and what an older version of the app is told. See
// docs/LYRICS-DESIGN.md, "Service templates, stage notes and printing".

const epoch = Stamp(0, 1764460800000, 'boot');

final song = LyricItem(
  id: 'gif',
  kind: 'song',
  title: 'Great Is Thy Faithfulness',
  by: 'Thomas Chisholm',
  words:
      'Verse 1\nGreat is Thy faithfulness, O God my Father\nThere is no shadow of turning with Thee\n\nChorus\nGreat is Thy faithfulness!\nMorning by morning new mercies I see',
);
final welcome = LyricItem(
  id: 'wel',
  kind: 'announcement',
  title: 'Welcome',
  words: 'Welcome to Grace Chapel\nPlease greet someone near you',
);
final library = LyricsLibrary(items: [song, welcome]);

const sunday = PlanTemplate(
  id: 't1',
  name: 'Sunday morning',
  isDefault: true,
  slots: [
    TemplateSlot(kind: 'song', label: 'Opening song', segment: 'Opening'),
    TemplateSlot(kind: 'announcement', itemId: 'wel', segment: 'Welcome'),
    TemplateSlot(kind: 'song', label: 'Worship song 1', segment: 'Worship'),
    TemplateSlot(kind: 'sermon', label: 'Sermon', segment: 'Sermon'),
  ],
);

void main() {
  group('plan rows', () {
    test('a row that uses none of it is saved exactly as before', () {
      const plain = PlanEntry(number: 3, itemId: 'gif', shown: true);
      expect(plain.toJson(), {'n': 3, 'id': 'gif', 'shown': true});
      expect(plain.usesNew, isFalse);
      const data = TodaysPlanData(
        day: '2026-12-06',
        counter: 3,
        entries: [plain],
      );
      expect(data.toJson().containsKey('from'), isFalse);
      expect(data.usesNew, isFalse);
    });

    test('slots, notes, who leads and segments are kept', () {
      const slot = PlanEntry.slot(
        number: 1,
        kind: 'song',
        label: 'Opening song',
        segment: 'Opening',
        lead: 'Grace Singers',
      );
      final filled = slot
          .filled('gif')
          .copyWith(note: 'Key of G', slideNotes: {1: 'Slow down'});
      final data = TodaysPlanData(
        day: '2026-12-06',
        counter: 2,
        from: 'Sunday morning',
        entries: [
          filled,
          const PlanEntry.slot(number: 2, kind: 'sermon', label: 'Sermon'),
        ],
      );
      final back = TodaysPlanData.tryRead(
        jsonDecode(jsonEncode(data.toJson())),
      )!;
      expect(back.from, 'Sunday morning');
      final a = back.entries.first, b = back.entries.last;
      expect(a.itemId, 'gif');
      expect(a.slot, 'Opening song');
      expect(a.slotKind, 'song');
      expect(a.note, 'Key of G');
      expect(a.slideNote(1), 'Slow down');
      expect(a.lead, 'Grace Singers');
      expect(a.segment, 'Opening');
      expect(b.isEmptySlot, isTrue);
      expect(b.isPassage, isFalse);
      expect(b.slotLabel, 'Sermon');
      // Emptied again, the slot keeps its label, note and who leads, and
      // loses the slide notes, which belonged to the song.
      final again = a.emptied();
      expect(again.isEmptySlot, isTrue);
      expect(again.slot, 'Opening song');
      expect(again.note, 'Key of G');
      expect(again.slideNotes, isEmpty);
    });

    test('a bad note or label is left out and the row kept', () {
      final e = PlanEntry.tryRead({
        'n': 1,
        'id': 'gif',
        'note': 'x' * 500,
        'notes': {'a': 'no', '2': 5, '3': 'Fine'},
        'k': 'nothing',
        'lead': 7,
      })!;
      expect(e.itemId, 'gif');
      expect(e.note, '');
      expect(e.slideNotes, {3: 'Fine'});
      expect(e.slotKind, '');
      expect(e.lead, '');
    });
  });

  group('templates', () {
    test('a plan started from a template has its fixed items and slots', () {
      final rows = planFromTemplate(sunday, library, first: 5);
      expect(rows.map((r) => r.number), [5, 6, 7, 8]);
      expect(rows[0].isEmptySlot, isTrue);
      expect(rows[0].slotLabel, 'Opening song');
      expect(rows[1].itemId, 'wel');
      expect(rows[1].segment, 'Welcome');
      expect(rows[3].slotKind, 'sermon');
    });

    test('a fixed item deleted from the Library becomes a slot', () {
      final rows = planFromTemplate(sunday, LyricsLibrary(items: [song]));
      expect(rows[1].isEmptySlot, isTrue);
      expect(rows[1].slotKind, 'announcement');
      expect(rows[1].slotLabel, 'Announcement');
    });

    test('saving a plan as a template: announcements stay, the rest are '
        'chosen each week', () {
      final rows = [
        const PlanEntry(number: 1, itemId: 'gif'),
        const PlanEntry(number: 2, itemId: 'wel', segment: 'Welcome'),
        const PlanEntry(
          number: 3,
          reference: 'John 3:16',
          version: 'KJV',
          book: 'John',
        ),
        const PlanEntry.slot(number: 4, kind: 'sermon', label: 'Teaching'),
      ];
      final suggested = [for (final r in rows) templateSuggestion(r, library)];
      expect(suggested.map((s) => s.fixed), [false, true, false, false]);
      expect(suggested.map((s) => s.label), [
        'Song',
        'Announcement',
        'Bible reading',
        'Teaching',
      ]);
      // Asking for a passage found by search to be the same every week
      // cannot be done: it is not in the Library, so it is a slot.
      final slots = templateSlotsFrom(rows, [
        const TemplateChoice(fixed: true),
        const TemplateChoice(fixed: true),
        const TemplateChoice(fixed: true, label: 'Reading'),
        const TemplateChoice(fixed: false, label: 'Teaching'),
      ], library);
      expect(slots.map((s) => s.fixed), [true, true, false, false]);
      expect(slots[1].segment, 'Welcome');
      expect(slots[2].kind, 'scripture');
      expect(slots[2].label, 'Reading');
    });

    test('a library keeps at most one default and reads what it can', () {
      final lib = LyricsLibrary.fromJson({
        'items': [song.toJson()],
        'templates': [
          sunday.toJson(),
          sunday.copyWith(id: 't2', name: 'Midweek').toJson(),
          {'id': 't3', 'name': '', 'slots': []},
          'nonsense',
        ],
      });
      expect(lib.templates.map((t) => t.name), ['Sunday morning', 'Midweek']);
      expect(lib.defaultTemplate?.id, 't1');
      expect(lib.templates.last.isDefault, isFalse);
      expect(
        () => lib.withTemplates([
          sunday.copyWith(slots: List.filled(41, sunday.slots.first)),
        ]),
        throwsA(isA<RuleError>()),
      );
    });

    test('the program segment times come from the program loaded', () {
      final session = Session(
        id: 's',
        anchor: epoch,
        timeline: Timeline('Sunday', [
          const Segment('Opening', 5),
          const Segment('Worship', 20),
          const Segment('Worship', 5),
          const Segment('Sermon', 30),
        ], DisplaySettings()),
        startsAtWall: DateTime(2026, 12, 6, 10).millisecondsSinceEpoch,
      );
      expect(segmentStartTimes(session, '24h'), {
        'Opening': '10:00',
        'Worship': '10:05',
        'Sermon': '10:30',
      });
      expect(programSegmentNames(session), ['Opening', 'Worship', 'Sermon']);
      // No time known: no times, the names only.
      session.startsAtWall = null;
      expect(segmentStartTimes(session, '24h'), isEmpty);
    });
  });

  group('older versions of the app', () {
    test('without templates or anything new, nothing changes', () {
      final a = AppState.fresh(epoch)
        ..lyrics = library
        ..todaysPlan = const TodaysPlanData(
          day: '2026-12-06',
          counter: 1,
          entries: [PlanEntry(number: 1, itemId: 'gif')],
        );
      expect(a.toJson()['version'], 19);
      expect((jsonDecode(exportBackup(a, epoch)) as Json)['schemaVersion'], 12);
      expect(
        (jsonDecode(exportLibraryFile(library.items, 1))
            as Json)['schemaVersion'],
        1,
      );
    });

    test('templates make the saved state, a backup and a library file '
        'newer', () {
      final a = AppState.fresh(epoch)..lyrics = library.withTemplates([sunday]);
      final state = a.toJson();
      // The slide editor's version reads saved state up to 21, backups up
      // to 16 and library files up to 2: each refuses these and keeps what
      // it has.
      expect(state['version'], 22);
      final back = AppState.fromJson(
        jsonDecode(jsonEncode(state)) as Json,
        now: epoch,
      );
      expect(back.lyrics.templates.single.toJson(), sunday.toJson());
      final raw = exportBackup(a, epoch);
      expect((jsonDecode(raw) as Json)['schemaVersion'], 17);
      expect(
        importBackup(raw, epoch).lyrics.templates.single.toJson(),
        sunday.toJson(),
      );
      final file = exportLibraryFile(
        library.items,
        1,
        templates: a.lyrics.templates,
      );
      expect((jsonDecode(file) as Json)['schemaVersion'], 3);
      final read = readLibraryFile(file);
      // A template from a file is never the default here.
      expect(read.templates.single.isDefault, isFalse);
      expect(read.templates.single.slots[1].itemId, 'wel');
    });

    test('a plan with a slot, a note or who leads makes the saved state '
        'newer; a backup does not carry the plan', () {
      for (final e in [
        const PlanEntry.slot(number: 1, kind: 'song'),
        const PlanEntry(number: 1, itemId: 'gif', note: 'Key of G'),
        const PlanEntry(number: 1, itemId: 'gif', lead: 'Deacon Ruth'),
        const PlanEntry(number: 1, itemId: 'gif', segment: 'Worship'),
      ]) {
        final a = AppState.fresh(epoch)
          ..lyrics = library
          ..todaysPlan = TodaysPlanData(
            day: '2026-12-06',
            counter: 1,
            entries: [e],
          );
        expect(a.toJson()['version'], 22);
        expect(
          (jsonDecode(exportBackup(a, epoch)) as Json)['schemaVersion'],
          12,
        );
      }
    });

    test('a newer library file, backup or saved state is still refused', () {
      final file = jsonEncode({
        'type': libraryFileType,
        'schemaVersion': newerLibraryFile,
        'items': const [],
      });
      expect(() => readLibraryFile(file), throwsA(isA<RuleError>()));
      final a = AppState.fresh(epoch);
      final raw = jsonDecode(exportBackup(a, epoch)) as Json;
      raw['schemaVersion'] = newerBackup;
      expect(
        () => importBackup(jsonEncode(raw), epoch),
        throwsA(isA<RuleError>()),
      );
      final state = a.toJson()..['version'] = newerState;
      expect(
        () => AppState.fromJson(state, now: epoch),
        throwsA(isA<RuleError>()),
      );
    });

    test('an imported template follows its items to their ids here', () {
      final here = LyricsLibrary(
        items: [welcome.copyWith(id: 'mine')],
        templates: const [
          PlanTemplate(
            id: 'x',
            name: 'Sunday morning',
            slots: [TemplateSlot(kind: 'song')],
          ),
        ],
      );
      final merged = mergeLibrary(
        here,
        [welcome],
        LibraryClash.skip,
        newId: () => 'new',
        wall: 1,
      );
      final midweek = sunday.copyWith(id: 't9', name: 'Midweek');
      final added = importedTemplates(
        merged.library,
        [sunday, midweek],
        merged.ids,
        newId: () => 'fresh',
      );
      // A name already here is left out.
      expect(added.map((t) => t.name), ['Midweek']);
      // Welcome was skipped as a clash, so the template points to the one
      // here; nothing is the default.
      expect(added.single.slots[1].itemId, 'mine');
      expect(added.single.isDefault, isFalse);
    });
  });

  group('print and share', () {
    final rows = [
      const PlanEntry(
        number: 1,
        itemId: 'gif',
        segment: 'Worship',
        lead: 'Grace Singers',
        note: 'Drums out for verse 1',
        slideNotes: {1: 'Slow down'},
      ),
      const PlanEntry(number: 2, itemId: 'wel', segment: 'Worship'),
      const PlanEntry.slot(number: 3, kind: 'sermon', label: 'Sermon'),
    ];
    PlanSheet sheet(PlanPrintOptions o) => planSheet(
      rows: rows,
      itemOf: (e) => library.byId(e.itemId),
      slidesOf: (i) => i.slidesFor('fill'),
      options: o,
      church: 'Grace Chapel',
      date: 'Sunday, 6 December 2026',
      times: const {'Worship': '10:10'},
    );

    test('stage notes are off unless ticked; who leads is on', () {
      final s = sheet(const PlanPrintOptions());
      expect(s.rows.first.notes, isEmpty);
      expect(s.rows.first.lead, 'Grace Singers');
      expect(s.rows.first.line, 'Great is Thy faithfulness, O God my Father');
      expect(s.rows.last.empty, isTrue);
      expect(s.rows.last.title, 'Not chosen yet');
      expect(s.rows.last.line, 'Sermon');
      final text = planShareText(s, const PlanPrintOptions());
      expect(text, isNot(contains('Drums')));
      expect(text, contains('*Grace Chapel*'));
      expect(text, contains('1. Great Is Thy Faithfulness (song)'));
      expect(text, contains('   Leads: Grace Singers'));
      expect(text, contains('3. (not chosen yet) (sermon)'));
      final ticked = sheet(const PlanPrintOptions(notes: true, lead: false));
      expect(ticked.rows.first.notes, ['Drums out for verse 1', 'Slow down']);
      expect(ticked.rows.first.lead, '');
      expect(
        planShareText(ticked, const PlanPrintOptions(notes: true)),
        contains('   Note: Slow down'),
      );
    });

    test('a planned time goes on the first row of its segment only', () {
      final s = sheet(const PlanPrintOptions(times: true));
      expect(s.rows.map((r) => r.time), ['10:10', '', '']);
      expect(sheet(const PlanPrintOptions()).rows.map((r) => r.time), [
        '',
        '',
        '',
      ]);
    });

    test('with the full words, every slide is on the page', () {
      final s = sheet(const PlanPrintOptions(layout: 'words'));
      expect(s.rows.first.slides.map((x) => x.$1), ['Verse 1', 'Chorus']);
      final text = planShareText(s, const PlanPrintOptions(layout: 'words'));
      expect(
        text,
        contains(
          '   Chorus: Great is Thy faithfulness! / Morning by morning new mercies I see',
        ),
      );
    });

    test('the PDF is one page; large print and the full words of a long '
        'plan take more', () async {
      final regular = ByteData.sublistView(
        File('assets/fonts/Roboto-Regular.ttf').readAsBytesSync(),
      );
      final bold = ByteData.sublistView(
        File('assets/fonts/Roboto-Bold.ttf').readAsBytesSync(),
      );
      Future<int> pages(PlanPrintOptions o, {int times = 1}) async {
        final s = sheet(o);
        final many = PlanSheet(
          church: s.church,
          heading: s.heading,
          date: s.date,
          rows: [for (var i = 0; i < times; i++) ...s.rows],
        );
        final pdf = await createPlanPdf(
          many,
          o,
          regularFont: regular,
          boldFont: bold,
        );
        expect(utf8.decode(pdf.bytes.sublist(0, 5)), '%PDF-');
        return pdf.pages;
      }

      expect(await pages(const PlanPrintOptions()), 1);
      expect(
        await pages(const PlanPrintOptions(paper: 'letter', notes: true)),
        1,
      );
      expect(
        await pages(
          const PlanPrintOptions(layout: 'words', large: true),
          times: 10,
        ),
        greaterThan(1),
      );
    });
  });

  group('empty slots in words', () {
    test('up to three slots by name, then how many more', () {
      expect(emptySlotsList(['A']), '“A”');
      expect(emptySlotsList(['A', 'B']), '“A” and “B”');
      expect(emptySlotsList(['A', 'B', 'C']), '“A”, “B” and “C”');
      expect(emptySlotsList(['A', 'B', 'C', 'D']), '“A”, “B”, “C” and 1 more');
      expect(
        emptySlotsList(['A', 'B', 'C', 'D', 'E', 'F']),
        '“A”, “B”, “C” and 3 more',
      );
    });
  });
}
