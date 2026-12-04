import 'dart:convert';
import 'dart:typed_data';

import 'package:church_service_timer/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/versions.dart';

// Several features mark the saved state, backups and Library files as newer
// only while they are in use: crop and turn (state 27, backup 22, Library
// file 6), a look per kind (28, 23), the pre-service loop (29, 24), song
// import (30, 25, 8). With several
// in use at once the highest number is written, so an older version that
// knows only one of them refuses the data rather than lose the others, and
// this version reads every one of them back.

const epoch = Stamp(0, 1764460800000, 'boot');

final bytes = Uint8List.fromList(List.generate(300, (i) => i * 7 & 255));

/// A picture turned a quarter, which only crop and turn's version keeps.
final turned = SlidePicture(
  id: slidePictureId(bytes),
  width: 1200,
  height: 800,
).copyWith(turn: 1);

final front = LyricItem(
  id: 'front',
  kind: 'picture',
  title: 'Church front',
  picture: turned,
);

final amazing = LyricItem(
  id: 'amazing',
  kind: 'song',
  title: 'Amazing Grace',
  words: 'Amazing grace',
  ccli: '22025',
  copyright: 'Public Domain',
);

/// A Bible look that differs from the Songs look.
const split = LyricsLook(
  bible: KindLook(size: 'l', align: 'left'),
  perKind: true,
);

/// Before the service set to A loop, showing the church front.
const loop = PreServiceLoop(
  on: true,
  entries: [LoopEntry('front', seconds: 8)],
);

AppState stateWith({
  bool crop = false,
  bool perKind = false,
  bool preLoop = false,
  bool songImport = false,
}) {
  final a = AppState.fresh(epoch);
  a.lyrics = LyricsLibrary(
    items: [if (crop) front, if (songImport) amazing],
    look: perKind ? split : const LyricsLook(),
  ).withLoop(preLoop ? loop : const PreServiceLoop());
  if (songImport) a.ccliLicence = '1234567';
  return a;
}

int stateVersion(AppState a) => a.toJson()['version'] as int;
int backupVersion(AppState a) =>
    (jsonDecode(exportBackup(a, epoch)) as Map)['schemaVersion'] as int;

void main() {
  test('each feature alone writes its own number', () {
    expect(stateVersion(stateWith(crop: true)), 27);
    expect(backupVersion(stateWith(crop: true)), 22);
    expect(stateVersion(stateWith(perKind: true)), 28);
    expect(backupVersion(stateWith(perKind: true)), 23);
    expect(stateVersion(stateWith(preLoop: true)), 29);
    expect(backupVersion(stateWith(preLoop: true)), 24);
    expect(stateVersion(stateWith(songImport: true)), 30);
    expect(backupVersion(stateWith(songImport: true)), 25);
  });

  test('several at once write the highest number', () {
    expect(stateVersion(stateWith(crop: true, perKind: true)), 28);
    expect(backupVersion(stateWith(crop: true, perKind: true)), 23);
    expect(stateVersion(stateWith(crop: true, songImport: true)), 30);
    expect(backupVersion(stateWith(crop: true, songImport: true)), 25);
    expect(stateVersion(stateWith(perKind: true, songImport: true)), 30);
    expect(backupVersion(stateWith(perKind: true, songImport: true)), 25);
    expect(stateVersion(stateWith(crop: true, preLoop: true)), 29);
    expect(backupVersion(stateWith(crop: true, preLoop: true)), 24);
    expect(stateVersion(stateWith(perKind: true, preLoop: true)), 29);
    expect(backupVersion(stateWith(perKind: true, preLoop: true)), 24);
    expect(stateVersion(stateWith(preLoop: true, songImport: true)), 30);
    expect(backupVersion(stateWith(preLoop: true, songImport: true)), 25);
  });

  group('everything at once', () {
    final all = stateWith(
      crop: true,
      perKind: true,
      preLoop: true,
      songImport: true,
    );

    void expectAll(AppState back) {
      expect(back.lyrics.byId('front')!.picture, turned);
      expect(back.lyrics.look.perKind, isTrue);
      expect(back.lyrics.look.bible, split.bible);
      expect(back.lyrics.loop.on, isTrue);
      expect(back.lyrics.loop.entries.single.id, 'front');
      final song = back.lyrics.byId('amazing')!;
      expect(song.ccli, '22025');
      expect(song.copyright, 'Public Domain');
      expect(back.ccliLicence, '1234567');
    }

    test('is the highest saved-state version and round-trips', () {
      final json = all.toJson();
      expect(json['version'], 30);
      expectAll(AppState.fromJson(jsonDecode(jsonEncode(json)), now: epoch));
      expect(
        () => AppState.fromJson({...json, 'version': newerState}, now: epoch),
        throwsA(isA<RuleError>()),
      );
    });

    test('is the highest backup version and round-trips', () {
      final raw = exportBackup(all, epoch);
      expect((jsonDecode(raw) as Map)['schemaVersion'], 25);
      expectAll(importBackup(raw, epoch));
    });
  });

  test('every version a feature writes is one this version reads', () {
    for (final v in [27, 28, 29, 30]) {
      expect(readableStateVersions, contains(v));
    }
    for (final v in [22, 23, 24, 25]) {
      expect(backupSchemaVersions, contains(v));
    }
  });

  test('a Library file with a turned picture and a song with a CCLI number '
      'is 8, the highest, and reads both back', () {
    final file = exportLibraryFile(
      [front, amazing],
      1,
      pictures: {turned.id: base64Encode(bytes)},
    );
    final j = jsonDecode(file) as Map<String, dynamic>;
    expect(j['schemaVersion'], 8);
    final read = readLibraryFile(file);
    expect(read.items.first.picture, turned);
    expect(read.items.last.ccli, '22025');
    expect(read.items.last.copyright, 'Public Domain');
    // 6, 7 and 8 are all read; a newer one is refused.
    for (final v in [6, 7, 8]) {
      expect(
        readLibraryFile(jsonEncode({...j, 'schemaVersion': v})).items,
        hasLength(2),
      );
    }
    expect(
      () => readLibraryFile(
        jsonEncode({...j, 'schemaVersion': newerLibraryFile}),
      ),
      throwsA(isA<RuleError>()),
    );
  });
}
