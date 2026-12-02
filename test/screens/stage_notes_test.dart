import 'dart:convert';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:church_service_timer/main.dart';
import 'package:church_service_timer/pairing/confidence_monitor.dart';
import 'package:church_service_timer/pairing/stage_colors.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/web_stage/web_stage_server.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget_setup.dart';
import 'screens_controller_test.dart'
    show OldPort, boot, pairingMemory, peer, songUp, sunday;

// Stage notes and the live note: they reach the screens facing the people
// on stage (Slides and timer, and groups that show cues) and never a screen
// facing the congregation; an older screen ignores them. See
// docs/LYRICS-DESIGN.md, "Stage notes and the live note".

void main() {
  group('who gets them', () {
    late AppController c;
    setUp(() async {
      c = await boot(OldPort(pairing: pairingMemory({'tab': 'timer'})));
      await c.act('load', value: sunday());
      await c.act('start');
      c.webStage.devices['tok'] = WebDevice(
        'tok',
        WebRole.stage,
        'TV · Chrome',
        '10.0.0.9',
      );
      await c.screens.move('pair:tab', 'room');
      await c.screens.move('web:tok', 'room');
      await songUp(c);
      final plan = TodaysPlan.of(c);
      final e = plan.addLibrary(c.state.lyrics.byId('well')!)!;
      plan.setNotes(e.number, 'Band: key of G', {1: 'Slow down into verse 2'});
      c.lyrics.show('well', 1);
    });

    Map<String, Json> snapshots() => {
      'second screen': c.stageWindowSnapshot(),
      'simulator': c.stageSimulatorSnapshot(),
      'paired': c.decoratePairedSnapshot(peer('tab'), c.pairedSnapshot(false)),
      'web': c.webStageSnapshot(token: 'tok'),
    };

    test('Slides and timer gets the notes of the item and the slide', () async {
      await c.screens.setShow('room', 'monitor');
      for (final e in snapshots().entries) {
        final m = e.value['confidence'] as Map;
        expect(m['notes'], {
          'item': 'Band: key of G',
          'slide': 'Slow down into verse 2',
        }, reason: e.key);
      }
      // On the first slide only the item's note.
      c.lyrics.show('well', 0);
      expect((c.stageWindowSnapshot()['confidence'] as Map)['notes'], {
        'item': 'Band: key of G',
      });
      final view = viewFor(
        WebRole.stage,
        c.webStageSnapshot(token: 'tok'),
        c.webStageSettings,
      );
      expect((view['confidence'] as Map)['notes'], {'item': 'Band: key of G'});
      // What the operator's pane shows.
      expect(c.lyrics.stageNotes, (item: 'Band: key of G', slide: ''));
    });

    test('a screen facing the congregation never sees a note', () async {
      await c.screens.setShow('room', 'slides');
      // Even where the group shows cues.
      await c.screens.setCues('room', true);
      c.lyrics.setLiveNote('5 more minutes');
      for (final e in snapshots().entries) {
        final raw = jsonEncode(e.value);
        expect(raw, isNot(contains('key of G')), reason: e.key);
        expect(raw, isNot(contains('Slow down')), reason: e.key);
        expect(raw, isNot(contains('5 more minutes')), reason: e.key);
        expect(e.value.containsKey('lyrics'), isTrue, reason: e.key);
      }
    });

    test('the live note goes to Slides and timer and to groups that show '
        'cues, and stays until cleared', () async {
      c.lyrics.setLiveNote('  5 more   minutes ');
      await c.screens.setShow('room', 'monitor');
      for (final e in snapshots().entries) {
        expect(e.value['liveNote'], {
          'v': 1,
          'text': '5 more minutes',
        }, reason: e.key);
      }
      expect(
        viewFor(
          WebRole.stage,
          c.webStageSnapshot(token: 'tok'),
          c.webStageSettings,
        )['liveNote'],
        '5 more minutes',
      );
      // A countdown group gets it only while it shows cues.
      await c.screens.setShow('room', 'timer');
      await c.screens.setCues('room', false);
      expect(c.stageWindowSnapshot().containsKey('liveNote'), isFalse);
      await c.screens.setCues('room', true);
      expect(c.stageWindowSnapshot()['liveNote'], isNotNull);
      // Nothing on the screens, a new slide, Clear: it stays.
      c.lyrics.clear();
      expect(c.stageWindowSnapshot()['liveNote'], isNotNull);
      c.lyrics.clearLiveNote();
      expect(c.stageWindowSnapshot().containsKey('liveNote'), isFalse);
      expect(
        viewFor(
          WebRole.stage,
          c.webStageSnapshot(token: 'tok'),
          c.webStageSettings,
        ).containsKey('liveNote'),
        isFalse,
      );
    });

    test('an older screen is sent everything it was sent before', () async {
      await c.screens.setShow('room', 'monitor');
      final withNotes = Map.of(c.stageWindowSnapshot()['confidence'] as Map);
      TodaysPlan.of(c).clear();
      final without = Map.of(c.stageWindowSnapshot()['confidence'] as Map);
      expect(without.containsKey('notes'), isFalse);
      expect(withNotes..remove('notes'), without);
    });
  });

  group('how a stage screen draws them', () {
    setUpAll(loadAppFonts);
    const wide = Size(1920, 1080), phone = Size(390, 800);

    Json monitor({Json? notes, String? live, bool slide = true}) => {
      'stageSharing': true,
      'stageLayout': 'timer',
      'stageShow': 'monitor',
      'displayText': '08:30',
      'remaining': '08:30',
      'effect': 'static',
      'displayIsTimer': true,
      'outputMode': 'Countdown',
      'phase': 'active',
      'segment': 'Worship',
      'progress': .4,
      'overtimeAlert': 'strong',
      'stageTheme': StageColors.fieldsOf(paletteFor('midnight_lime')),
      if (slide)
        'confidence': {
          'v': 1,
          'key': 'friend:1',
          'kind': 'song',
          'label': 'Verse 1, second half',
          'text': 'What a privilege to carry\nEverything to God in prayer!',
          'clock': '10:42',
          'next': {
            'label': 'Verse 2',
            'line': 'Have we trials and temptations?',
          },
          'notes': ?notes,
        },
      if (live != null) 'liveNote': {'v': 1, 'text': live},
    };

    Future<void> pump(WidgetTester t, Json data, Size size) async {
      setScreen(t, size);
      await t.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            backgroundColor: stageBackdropOf(data),
            body: StageSurface(data: data, stale: false),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 400));
    }

    Future<void> golden(WidgetTester t, String name) async {
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/$name.png'),
      );
    }

    const notes = {
      'item': 'Band: key of G, repeat verse 1',
      'slide': 'Slow down into verse 2',
    };

    for (final (name, size) in [('wide', wide), ('phone', phone)]) {
      testWidgets('golden: Slides and timer with notes and a live note, '
          '$name', (t) async {
        await pump(t, monitor(notes: notes, live: '5 more minutes'), size);
        expect(find.byKey(const ValueKey('live-note')), findsOneWidget);
        expect(find.byKey(const ValueKey('confidence-notes')), findsOneWidget);
        expect(find.text('FROM THE OPERATOR'), findsOneWidget);
        await golden(t, 'confidence-notes-live-$name');
      });
    }

    testWidgets('golden: the countdown with a live note', (t) async {
      await pump(
        t,
        monitor(slide: false, live: 'Pastor, one minute left'),
        wide,
      );
      expect(find.byKey(const ValueKey('live-note')), findsOneWidget);
      await golden(t, 'stage-live-note-countdown-wide');
    });

    testWidgets('the words give the notes room; no notes, no box', (t) async {
      await pump(t, monitor(), wide);
      expect(find.byKey(const ValueKey('confidence-notes')), findsNothing);
      expect(find.byKey(const ValueKey('live-note')), findsNothing);
      final plain = t.getRect(find.byKey(const ValueKey('confidence-block-0')));
      await pump(t, monitor(notes: notes), wide);
      final noted = t.getRect(find.byKey(const ValueKey('confidence-block-0')));
      final box = t.getRect(find.byKey(const ValueKey('confidence-notes')));
      expect(noted.bottom, lessThanOrEqualTo(box.top));
      expect(noted.height, lessThanOrEqualTo(plain.height));
      expect(confidenceNotes({'notes': 5}), isEmpty);
      expect(
        stageLiveNote({
          'liveNote': {'text': '  '},
        }),
        isNull,
      );
    });
  });
}
