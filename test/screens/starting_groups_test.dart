import 'dart:convert';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';

/// Groups as 0.40 made them: Church Auditorium and Stage.
List<ScreenGroup> twoOld() => const [
  ScreenGroup('room', 'Church Auditorium', 'slides'),
  ScreenGroup('stage', 'Stage', 'timer', cues: true),
];

ScreenSetup oldSetup({
  List<ScreenGroup>? groups,
  Map<String, String> members = const {
    thisScreenKey: 'room',
    newWebScreensKey: 'room',
    'pair:tab': 'stage',
  },
  String defaultGroup = 'stage',
  List<ScreenScene> scenes = const [],
}) => ScreenSetup(
  groups: groups ?? twoOld(),
  defaultGroup: defaultGroup,
  members: members,
  scenes: scenes,
);

List<String> names(ScreenSetup s) => [for (final g in s.groups) g.name];
List<String> ids(ScreenSetup s) => [for (final g in s.groups) g.id];

void main() {
  group(
    'Installed groups become Church Auditorium, Stage Screens, Web Screens',
    () {
      test('the two old groups: rename, add, order, web screens moved', () {
        final s = withStartingGroups(oldSetup());
        expect(names(s), ['Church Auditorium', 'Stage Screens', 'Web Screens']);
        expect(ids(s), ['room', 'stage', 'web']);
        // Web Screens starts as Church Auditorium does, with cues off.
        final web = s.byId('web')!;
        expect(web.show, 'slides');
        expect(web.fallback, 'timer');
        expect(web.cues, isFalse);
        // The rest is as it was.
        expect(s.byId('room')!.cues, isFalse);
        expect(s.byId('stage')!.cues, isTrue);
        expect(s.defaultGroup, 'stage');
        expect(s.groupOf('pair:tab').name, 'Stage Screens');
        expect(s.groupOf(thisScreenKey).name, 'Church Auditorium');
        // New web screens join Web Screens; a link naming a group still wins.
        expect(s.groupForWeb(null).name, 'Web Screens');
        expect(s.groupForWeb('room').name, 'Church Auditorium');
      });

      test('Web Screens copies what Church Auditorium shows, cues off', () {
        final s = withStartingGroups(
          oldSetup(
            groups: const [
              ScreenGroup(
                'room',
                'Church Auditorium',
                'next',
                fallback: 'next',
                cues: true,
              ),
              ScreenGroup('stage', 'Stage', 'timer', cues: true),
            ],
          ),
        );
        expect(s.byId('web')!.show, 'next');
        expect(s.byId('web')!.fallback, 'next');
        expect(s.byId('web')!.cues, isFalse);
      });

      test('a church that renamed Stage keeps its name', () {
        final s = withStartingGroups(
          oldSetup(
            groups: const [
              ScreenGroup('room', 'Church Auditorium', 'slides'),
              ScreenGroup('stage', 'Pulpit', 'timer', cues: true),
            ],
          ),
        );
        expect(names(s), ['Church Auditorium', 'Pulpit', 'Web Screens']);
        expect(ids(s), ['room', 'stage', 'web']);
      });

      test(
        'a group the church added that is called Stage is not the built-in',
        () {
          final s = withStartingGroups(
            oldSetup(
              groups: const [
                ScreenGroup('room', 'Church Auditorium', 'slides'),
                ScreenGroup('gchoir12345', 'Stage', 'timer'),
              ],
              members: const {newWebScreensKey: 'room'},
              defaultGroup: 'room',
            ),
          );
          expect(names(s), ['Church Auditorium', 'Web Screens', 'Stage']);
          expect(ids(s), ['room', 'web', 'gchoir12345']);
        },
      );

      test('Stage is not renamed onto a name another group already has', () {
        final s = withStartingGroups(
          oldSetup(
            groups: const [
              ScreenGroup('room', 'Church Auditorium', 'slides'),
              ScreenGroup('stage', 'Stage', 'timer'),
              ScreenGroup('gx', 'stage screens', 'timer'),
            ],
          ),
        );
        expect(names(s), [
          'Church Auditorium',
          'Stage',
          'Web Screens',
          'stage screens',
        ]);
      });

      test('a deleted Stage is not made again', () {
        final s = withStartingGroups(
          oldSetup(
            groups: const [ScreenGroup('room', 'Church Auditorium', 'slides')],
            defaultGroup: 'room',
            members: const {newWebScreensKey: 'room'},
          ),
        );
        expect(names(s), ['Church Auditorium', 'Web Screens']);
        expect(s.groupForWeb(null).id, 'web');
      });

      test('a deleted Church Auditorium is not made again either', () {
        final s = withStartingGroups(
          oldSetup(
            groups: const [ScreenGroup('stage', 'Stage', 'timer', cues: true)],
            members: const {},
          ),
        );
        expect(names(s), ['Stage Screens', 'Web Screens']);
        expect(s.byId('web')!.show, 'timer');
      });

      test('web screens the church already moved stay where they are', () {
        final custom = withStartingGroups(
          oldSetup(
            groups: [
              ...twoOld(),
              const ScreenGroup('globby123', 'Lobby TVs', 'only'),
            ],
            members: const {
              thisScreenKey: 'room',
              newWebScreensKey: 'globby123',
            },
          ),
        );
        expect(custom.members[newWebScreensKey], 'globby123');
        expect(custom.groupForWeb(null).name, 'Lobby TVs');
        expect(custom.byId('web'), isNotNull, reason: 'still added');
        // Moved to Stage on purpose: also left alone.
        final onStage = withStartingGroups(
          oldSetup(
            members: const {thisScreenKey: 'room', newWebScreensKey: 'stage'},
          ),
        );
        expect(onStage.groupForWeb(null).id, 'stage');
      });

      test('the church\'s own groups follow the three, in their order', () {
        final s = withStartingGroups(
          oldSetup(
            groups: const [
              ScreenGroup('gchoir0001', 'Choir', 'next'),
              ScreenGroup('stage', 'Stage', 'timer', cues: true),
              ScreenGroup('gnursery01', 'Nursery', 'timer'),
              ScreenGroup('room', 'Church Auditorium', 'slides'),
              ScreenGroup('stage-2', 'Stage 2', 'only'),
            ],
          ),
        );
        expect(names(s), [
          'Church Auditorium',
          'Stage Screens',
          'Web Screens',
          'Choir',
          'Nursery',
          'Stage 2',
        ]);
        expect(s.byId('gchoir0001')!.show, 'next');
      });

      test(
        'an older Web screens group is renamed and nothing else changes',
        () {
          // Made by 0.40 when the second screen and web screens differed.
          final before = oldSetup(
            groups: const [
              ScreenGroup('room', 'Church Auditorium', 'slides'),
              ScreenGroup('web', 'Web screens', 'next', cues: false),
              ScreenGroup('stage', 'Stage', 'timer', cues: true),
            ],
            members: const {thisScreenKey: 'room', newWebScreensKey: 'web'},
          );
          final s = withStartingGroups(before);
          expect(names(s), [
            'Church Auditorium',
            'Stage Screens',
            'Web Screens',
          ]);
          expect(s.byId('web')!.show, 'next');
          expect(s.groupForWeb(null).id, 'web');
        },
      );

      test('a group already named Web Screens does not clash', () {
        final s = withStartingGroups(
          oldSetup(
            groups: [
              ...twoOld(),
              const ScreenGroup('gweb00001', 'web screens', 'timer'),
            ],
          ),
        );
        expect(
          names(s).where((n) => n.toLowerCase().startsWith('web screens')),
          ['Web Screens 2', 'web screens'],
        );
      });

      test(
        'with twelve groups there is no room: nothing is added or moved',
        () {
          final s = withStartingGroups(
            oldSetup(
              groups: [
                ...twoOld(),
                for (var i = 0; i < 10; i++)
                  ScreenGroup('g$i', 'Group $i', 'timer'),
              ],
            ),
          );
          expect(s.groups.length, 12);
          expect(s.byId('web'), isNull);
          expect(s.groupForWeb(null).id, 'room');
          expect(s.byId('stage')!.name, 'Stage Screens');
        },
      );

      test('running it twice changes nothing', () {
        for (final start in [
          oldSetup(),
          oldSetup(
            groups: [
              const ScreenGroup('gchoir0001', 'Choir', 'next'),
              ...twoOld(),
            ],
          ),
          oldSetup(groups: const [ScreenGroup('stage', 'Pulpit', 'timer')]),
        ]) {
          final once = withStartingGroups(start);
          final twice = withStartingGroups(once);
          expect(jsonEncode(twice.toJson()), jsonEncode(once.toJson()));
        }
      });

      test('scenes, defaults and screens still find their groups by id', () {
        final scene = ScreenScene('sworship', 'Worship', const {
          'room': 'monitor',
          'stage': 'next',
        });
        final s = withStartingGroups(oldSetup(scenes: [scene]));
        expect(s.scenes.single.shows, scene.shows);
        expect(s.sceneFor('sworship', '')!.name, 'Worship');
        // A scene saved before Web Screens existed leaves Web Screens as
        // it is, and is still lit while the groups it lists match.
        final applied = s
            .withShow('web', 'only')
            .sceneApplied(s.sceneById('sworship')!);
        expect(applied.byId('room')!.show, 'monitor');
        expect(applied.byId('stage')!.show, 'next');
        expect(applied.byId('web')!.show, 'only');
        expect(applied.sceneShowing(applied.sceneById('sworship')!), isTrue);
        // Saving a scene now lists Web Screens too.
        final saved = s.sceneSaved('Sermon', id: 'ssermon');
        expect(saved.sceneById('ssermon')!.shows.keys, [
          'room',
          'stage',
          'web',
        ]);
      });
    },
  );

  group('Saved state and backups', () {
    ScreenSetup saved0_40() => oldSetup(
      scenes: [
        ScreenScene('sworship', 'Worship', const {
          'room': 'slides',
          'stage': 'next',
        }),
      ],
    );

    Json state(int version) => AppState.fresh(start).toJson()
      ..['version'] = version
      ..['screens'] = saved0_40().toJson();

    test(
      'state saved by 0.40 is migrated once, and saved as the new version',
      () {
        for (final version in [17, 18]) {
          final a = AppState.fromJson(state(version), now: start);
          expect(names(a.screens!), [
            'Church Auditorium',
            'Stage Screens',
            'Web Screens',
          ]);
          expect(a.screens!.members[newWebScreensKey], 'web');
          final saved = a.toJson();
          expect(saved['version'], 19);
          // Read again at the new version, it is not changed a second time:
          // a church that deletes Web Screens keeps it deleted.
          final back = AppState.fromJson(
            jsonDecode(jsonEncode(saved)) as Json,
            now: start,
          );
          final trimmed = back.screens!.deleted('web');
          back.screens = trimmed;
          final again = AppState.fromJson(
            jsonDecode(jsonEncode(back.toJson())) as Json,
            now: start,
          );
          expect(names(again.screens!), ['Church Auditorium', 'Stage Screens']);
        }
      },
    );

    test('saved state with no groups is left for the start-up migration', () {
      final j = AppState.fresh(start).toJson()
        ..['version'] = 17
        ..remove('screens');
      expect(AppState.fromJson(j, now: start).screens, isNull);
    });

    test('an earlier app refuses what this one saves', () {
      // Version 19 is not one of 1 to 18, which 0.40 reads: it keeps the
      // saved state as it is and does not save it back.
      expect(AppState.fresh(start).toJson()['version'], 19);
    });

    test('an old backup restores into the new shape', () {
      final old = AppState.fresh(start)..screens = saved0_40();
      final raw = exportBackup(old, start);
      final j = jsonDecode(raw) as Map;
      expect(j['schemaVersion'], 13);
      final restored = importBackup(raw, start);
      expect(names(restored.screens!), [
        'Church Auditorium',
        'Stage Screens',
        'Web Screens',
      ]);
      expect(restored.screens!.scenes.single.name, 'Worship');
    });

    test('a backup made now keeps the same shape and the old schema', () {
      final a = AppState.fresh(start)
        ..screens = withStartingGroups(saved0_40());
      final raw = exportBackup(a, start);
      expect((jsonDecode(raw) as Map)['schemaVersion'], 13);
      final back = importBackup(raw, start);
      expect(
        jsonEncode(back.screens!.toBackupJson()),
        jsonEncode(a.screens!.toBackupJson()),
      );
    });
  });

  group('At start and on restore', () {
    Future<AppController> boot(String data) async {
      final port = FakePort()..data = data;
      final c = AppController(port);
      await c.initialize(startTicker: false);
      addTearDown(c.dispose);
      return c;
    }

    test(
      'an installed app starts with the three groups and its screens',
      () async {
        final data = jsonEncode(
          AppState.fresh(start).toJson()
            ..['version'] = 18
            ..['screens'] = oldSetup(
              groups: [
                ...twoOld(),
                const ScreenGroup('gchoir0001', 'Choir', 'next'),
              ],
            ).toJson(),
        );
        final c = await boot(data);
        expect(names(c.screens.setup), [
          'Church Auditorium',
          'Stage Screens',
          'Web Screens',
          'Choir',
        ]);
        expect(c.screens.groupOf('pair:tab').name, 'Stage Screens');
        expect(c.screens.groupOf('web:none').name, 'Web Screens');
        expect(c.screens.webDefault.name, 'Web Screens');
        expect(c.screens.setup.defaultOne.name, 'Stage Screens');
        // A web screen opened from Church Auditorium's own link goes there.
        expect(c.screens.setup.groupForWeb('room').name, 'Church Auditorium');
        // A segment naming a scene still finds it.
        expect(c.state.screens!.byId('stage')!.cues, isTrue);
      },
    );

    test('restoring an old backup on a new app gives the new shape', () async {
      final c = await boot(jsonEncode(AppState.fresh(start).toJson()));
      final old = AppState.fresh(start)
        ..screens = ScreenSetup(
          groups: twoOld(),
          defaultGroup: 'stage',
          scenes: [
            ScreenScene('sworship', 'Worship', const {'room': 'slides'}),
          ],
        );
      expect(
        await c.restoreBackup(importBackup(exportBackup(old, start), start)),
        isTrue,
      );
      expect(names(c.screens.setup), [
        'Church Auditorium',
        'Stage Screens',
        'Web Screens',
      ]);
      expect(c.screens.setup.groupForWeb(null).id, 'web');
      expect(c.screens.setup.scenes.single.name, 'Worship');
    });
  });
}
