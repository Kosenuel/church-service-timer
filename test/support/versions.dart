import 'dart:math' as math;

import 'package:church_service_timer/domain/domain.dart';

/// A saved-state version newer than any this version reads, worked out from
/// the versions it reads, so the test still means "newer" when a later
/// feature adds the next number.
int get newerState => readableStateVersions.reduce(math.max) + 1;

/// A backup schema version newer than any this version reads.
int get newerBackup => backupSchemaVersions.reduce(math.max) + 1;

/// A Library file version newer than any this version reads.
int get newerLibraryFile => libraryFileVersion + 1;
