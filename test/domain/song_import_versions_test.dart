import 'dart:convert';

import 'package:church_service_timer/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

import 'feature_cases.dart' show epoch;
import '../support/versions.dart';

// The version numbers of saved state (30), backups (25) and Library files
// (8): marked only while a song's CCLI number or copyright, the church's
// licence number or the copyright switch is in use, read back, and refused
// when newer. See docs/LYRICS-DESIGN.md, "Importing songs".

LyricItem song({String ccli = '', String copyright = ''}) => LyricItem(
  id: 's',
  kind: 'song',
  title: 'Amazing Grace',
  words: 'Amazing grace',
  ccli: ccli,
  copyright: copyright,
);

AppState stateWith({LyricItem? item, String licence = '', bool show = false}) {
  final a = AppState.fresh(epoch);
  if (item != null) a.lyrics = a.lyrics.saved(item);
  a.ccliLicence = licence;
  a.showCopyright = show;
  return a;
}

void main() {
  group('saved state', () {
    test('is 30 only while the new fields or the switch are in use', () {
      expect(stateWith().toJson()['version'], 19);
      expect(stateWith(item: song()).toJson()['version'], isNot(30));
      for (final a in [
        stateWith(item: song(ccli: '108389')),
        stateWith(item: song(copyright: 'Public Domain')),
        stateWith(licence: '1234567'),
        stateWith(show: true),
      ]) {
        expect(a.toJson()['version'], 30);
      }
      // Plain data is as it was, with no new key.
      final plain = stateWith(item: song()).toJson();
      expect(plain.containsKey('ccliLicence'), isFalse);
      expect(plain.containsKey('showCopyright'), isFalse);
    });

    test('reads back, and reads 27 to 30 as well as every older one', () {
      final json = stateWith(
        item: song(ccli: '108389', copyright: 'Public Domain'),
        licence: '1234567',
        show: true,
      ).toJson();
      final back = AppState.fromJson(json);
      expect(back.ccliLicence, '1234567');
      expect(back.showCopyright, isTrue);
      expect(back.lyrics.items.single.ccli, '108389');
      expect(back.lyrics.items.single.copyright, 'Public Domain');
      for (final v in [27, 28, 29, 30]) {
        expect(
          AppState.fromJson({...json, 'version': v}).showCopyright,
          isTrue,
        );
      }
      // The copy used for every save keeps them.
      expect(back.copy().ccliLicence, '1234567');
      expect(back.copy().showCopyright, isTrue);
    });

    test('a missing key is the default: off and no number', () {
      final json = stateWith().toJson();
      final back = AppState.fromJson(json);
      expect(back.showCopyright, isFalse);
      expect(back.ccliLicence, isEmpty);
      // An odd value reads as the default too.
      final odd = AppState.fromJson({
        ...json,
        'showCopyright': 'yes',
        'ccliLicence': 'abc',
      });
      expect(odd.showCopyright, isFalse);
      expect(odd.ccliLicence, isEmpty);
    });

    test('a newer version is refused', () {
      final json = stateWith(show: true).toJson();
      expect(
        () => AppState.fromJson({...json, 'version': newerState}),
        throwsA(isA<RuleError>()),
      );
    });
  });

  group('backups', () {
    test('are 25 only while the new fields or the switch are in use', () {
      int schema(AppState a) =>
          (jsonDecode(exportBackup(a, epoch)) as Map)['schemaVersion'] as int;
      expect(schema(stateWith()), isNot(25));
      expect(schema(stateWith(item: song())), isNot(25));
      for (final a in [
        stateWith(item: song(ccli: '1')),
        stateWith(item: song(copyright: 'x')),
        stateWith(licence: '1234567'),
        stateWith(show: true),
      ]) {
        expect(schema(a), 25);
      }
    });

    test(
      'carry the licence number, the switch and the songs, and read 22 to 25',
      () {
        final a = stateWith(
          item: song(ccli: '108389', copyright: 'Public Domain'),
          licence: '1234567',
          show: true,
        );
        final raw = exportBackup(a, epoch);
        final back = importBackup(raw, epoch);
        expect(back.ccliLicence, '1234567');
        expect(back.showCopyright, isTrue);
        expect(back.lyrics.items.single.ccli, '108389');
        // 22 to 24 are the versions built beside it: read like 21.
        final plain =
            jsonDecode(exportBackup(stateWith(item: song()), epoch))
                as Map<String, dynamic>;
        for (final v in [22, 23, 24]) {
          final read = importBackup(
            jsonEncode({...plain, 'schemaVersion': v}),
            epoch,
          );
          expect(read.lyrics.items.single.title, 'Amazing Grace');
        }
      },
    );

    test('with none of it have none of it', () {
      final data =
          (jsonDecode(exportBackup(stateWith(), epoch)) as Map)['data'] as Map;
      expect(data.containsKey('ccliLicence'), isFalse);
      expect(data.containsKey('showCopyright'), isFalse);
    });

    test('a newer version is refused', () {
      final j = jsonDecode(exportBackup(stateWith(show: true), epoch)) as Map;
      expect(
        () => importBackup(
          jsonEncode({...j, 'schemaVersion': newerBackup}),
          epoch,
        ),
        throwsA(isA<RuleError>()),
      );
    });

    test('an older backup cannot carry the new keys', () {
      final j =
          jsonDecode(exportBackup(stateWith(show: true), epoch))
              as Map<String, dynamic>;
      expect(
        () => importBackup(jsonEncode({...j, 'schemaVersion': 21}), epoch),
        throwsA(isA<RuleError>()),
      );
    });
  });

  group('Library files', () {
    test('are 8 only while a song has a CCLI number or a copyright', () {
      int schema(List<LyricItem> items) =>
          (jsonDecode(exportLibraryFile(items, 0)) as Map)['schemaVersion']
              as int;
      expect(schema([song()]), 1);
      expect(schema([song(ccli: '1')]), 8);
      expect(schema([song(copyright: 'x')]), 8);
    });

    test('keep the fields, and read 6, 7 and 8', () {
      final file =
          jsonDecode(
                exportLibraryFile([song(ccli: '108389', copyright: 'PD')], 0),
              )
              as Map<String, dynamic>;
      for (final v in [6, 7, 8]) {
        final read = readLibraryFile(jsonEncode({...file, 'schemaVersion': v}));
        expect(read.items.single.ccli, '108389');
        expect(read.items.single.copyright, 'PD');
      }
    });

    test('a newer version is refused', () {
      final file =
          jsonDecode(exportLibraryFile([song(ccli: '1')], 0))
              as Map<String, dynamic>;
      expect(
        () => readLibraryFile(
          jsonEncode({...file, 'schemaVersion': newerLibraryFile}),
        ),
        throwsA(isA<RuleError>()),
      );
    });
  });
}
