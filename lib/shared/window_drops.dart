import 'package:flutter/foundation.dart';

/// A page that takes files dropped on the app's window while it is the
/// one in front: the Slides page takes pictures and videos, and an open
/// picture editor takes one to replace its own.
class WindowDropTaker {
  /// Whether it is in front now (its page shows, nothing is open over it).
  final bool Function() inFront;

  /// Takes the files [paths] dropped on the window.
  final void Function(List<String> paths) take;
  const WindowDropTaker({required this.inFront, required this.take});
}

/// Files dragged over, and dropped on, the app's window (a PC), and the
/// pages that take them. The page in front (the last added that says it
/// is) takes a drop; with none, the app's own handler does (a program file
/// to import). Android has no window to drop on: nothing is ever dragged.
class WindowDrops {
  WindowDrops._();

  /// The paths of the files over the window now, or null.
  static final ValueNotifier<List<String>?> over = ValueNotifier(null);

  static final List<WindowDropTaker> _takers = [];

  static void add(WindowDropTaker taker) => _takers.add(taker);
  static void remove(WindowDropTaker taker) => _takers.remove(taker);

  /// The page that would take a drop now, or null.
  static WindowDropTaker? get taker {
    for (final t in _takers.reversed) {
      if (t.inFront()) return t;
    }
    return null;
  }

  /// Files came over the window ([paths]) or left it (null).
  static void drag(List<String>? paths) => over.value = paths;

  /// Files were dropped: the page in front takes them. False when no page
  /// did.
  static bool drop(List<String> paths) {
    over.value = null;
    final t = taker;
    if (t == null) return false;
    t.take(paths);
    return true;
  }
}
