import 'dart:async';

import 'package:church_service_timer/domain/finish.dart';

/// Runs before every test file. A new install starts on Cashmere, but the
/// app's tests and pictures are of an install on Flat, as they were before
/// Cashmere was the default; a test of a new install sets
/// [newInstallFinish] back to [defaultFinish] itself.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  newInstallFinish = 'flat';
  await testMain();
}
