import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:flutter/foundation.dart';

/// What the Slides page remembers of the passages used, for the session
/// only (a restart starts empty, like the Ready tray): the last one sent or
/// readied, which a number typed alone is read against (see
/// [followOnReference]), and the last ten sent, newest first, as one-tap
/// chips under the search box (each can be taken away, or all of them with
/// the last passage).
class ScriptureMemory extends ChangeNotifier {
  static final _memories = Expando<ScriptureMemory>('ScriptureMemory');

  /// The memory of [app], made on first use.
  static ScriptureMemory of(AppController app) =>
      _memories[app] ??= ScriptureMemory();

  /// The most passages kept as chips.
  static const limit = 10;

  BibleReading? _last;
  final _recents = <BibleReading>[];

  /// The last passage sent or readied.
  BibleReading? get last => _last;

  /// The passages sent, newest first, each once.
  List<BibleReading> get recents => List.unmodifiable(_recents);

  /// [reading] was put in Ready: a number typed next means this book.
  void readied(BibleReading reading) {
    _last = reading;
    notifyListeners();
  }

  /// [reading] went to the screens: it is also the newest chip; the same
  /// passage sent before moves to the front instead of being added twice.
  void sent(BibleReading reading) {
    _last = reading;
    _recents
      ..removeWhere(
        (r) => r.reference == reading.reference && r.version == reading.version,
      )
      ..insert(0, reading);
    while (_recents.length > limit) {
      _recents.removeLast();
    }
    notifyListeners();
  }

  /// Forgets every chip and the last passage (so a number typed alone has
  /// nothing to be read against, and the hint saying so goes). Returns what
  /// was held, for [restore].
  ({BibleReading? last, List<BibleReading> recents}) clear() {
    final before = (last: _last, recents: List.of(_recents));
    _last = null;
    _recents.clear();
    notifyListeners();
    return before;
  }

  /// Puts back what [clear] returned.
  void restore(({BibleReading? last, List<BibleReading> recents}) before) {
    _last = before.last;
    _recents
      ..clear()
      ..addAll(before.recents);
    notifyListeners();
  }

  /// Takes one chip away. The last passage stays: a number typed alone is
  /// still read against it.
  void forget(BibleReading reading) {
    _recents.removeWhere(
      (r) => r.reference == reading.reference && r.version == reading.version,
    );
    notifyListeners();
  }
}
