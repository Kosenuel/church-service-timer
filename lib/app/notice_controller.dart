import 'dart:async';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/pairing/notice_band.dart';

/// The notice running now, as the host keeps it.
class NoticeRun {
  /// Changes with every Show, so a screen restarts the notice for Show
  /// again.
  final int id;
  final String text, speed;

  /// How many times it runs; 0 for until the operator stops it.
  final int passes;

  /// The groups it was sent to, fixed when Show was pressed.
  final Set<String> groups;

  /// How long one pass takes on the reference screen.
  final Duration pass;

  /// The pass it is on, from 1.
  int current = 1;
  NoticeRun({
    required this.id,
    required this.text,
    required this.speed,
    required this.passes,
    required this.groups,
    required this.pass,
  });
}

/// The scrolling notice along the bottom of the screens (see
/// docs/SCREENS-PANEL-DESIGN.md, Notices): what the operator is typing,
/// which groups it goes to, and the run itself. The host counts the passes
/// by time and puts the notice into (or takes it out of) the picture of
/// every screen in a chosen group, so they all start and stop together.
/// Owned by [AppController].
class NoticeController {
  final AppController app;
  NoticeController(this.app) {
    app.addListener(_watchService);
  }

  /// What is typed in the notice bar. Kept here, not in a widget, so the
  /// bar on the Slides page and the one on Live say the same.
  String text = '';

  /// Groups ticked or unticked for this notice; a group not in here
  /// follows its own Shows notices switch.
  final Map<String, bool> picks = {};

  NoticeRun? _run;
  Timer? _timer;
  int _count = 0;
  bool _wasActive = false;

  NoticeRun? get run => _run;
  bool get running => _run != null;

  NoticeSettings get settings => app.state.notices;

  // ---- Which groups --------------------------------------------------

  /// Whether the notice would go to [group] now: ticked for it, or else
  /// the group's Shows notices switch.
  bool targets(ScreenGroup group) => picks[group.id] ?? group.notices;

  /// The groups the notice would go to now.
  List<ScreenGroup> get targetGroups => [
    for (final g in app.screens.setup.groups)
      if (targets(g)) g,
  ];

  /// Whether the ticks differ from what the groups' switches say.
  bool get customTicks => app.screens.setup.groups.any(
    (g) => picks.containsKey(g.id) && picks[g.id] != g.notices,
  );

  void tick(String group, bool on) {
    picks[group] = on;
    app.notifyChanged();
  }

  /// "Follow the Screens page": the ticks go back to each group's Shows
  /// notices switch.
  void followScreens() {
    picks.clear();
    app.notifyChanged();
  }

  // ---- What is typed ---------------------------------------------------

  /// Remembers the typed text. It does not tell the app: the bar that is
  /// being typed in redraws itself, and the other bar reads it when built.
  void setText(String value) => text = value;

  /// Whether Show would do something: there is text and a group to show
  /// it on.
  bool get canShow =>
      noticeTextValue(text).isNotEmpty && targetGroups.isNotEmpty;

  // ---- Running ---------------------------------------------------------

  /// The words under the bar's heading: whether it is showing and where.
  String get status {
    final r = _run;
    if (r == null) return 'Not showing';
    final live = app.screens.setup.groups.where((g) => r.groups.contains(g.id));
    final n = live.length;
    final where = 'Showing on $n group${n == 1 ? '' : 's'}';
    return r.passes == 0
        ? '$where · until you stop it'
        : '$where · ${r.current} of ${r.passes}';
  }

  /// Shows the notice typed, on the groups ticked, as many times as chosen.
  /// Pressing it while one runs starts again with what is typed now.
  /// Editing the text while one runs does not change the running one.
  bool show() {
    if (!canShow) return false;
    final clean = noticeTextValue(text);
    final settings = this.settings;
    // The pass is timed on a 16:9 screen of the reference size, from the
    // text's measured width, so it does not depend on which screen this
    // computer has.
    final seconds = noticeReferencePassSeconds(clean, settings.speed);
    _timer?.cancel();
    _wasActive = app.state.session.active;
    final run = NoticeRun(
      id: ++_count,
      text: clean,
      speed: settings.speed,
      passes: settings.times == 'until' ? 0 : int.parse(settings.times),
      groups: {for (final g in targetGroups) g.id},
      pass: Duration(milliseconds: (seconds * 1000).round()),
    );
    _run = run;
    _schedule(run);
    _changed();
    return true;
  }

  void _schedule(NoticeRun run) {
    _timer = Timer(run.pass, () {
      if (_run != run) return;
      if (run.passes != 0 && run.current >= run.passes) {
        stop();
        return;
      }
      run.current++;
      _schedule(run);
      _changed();
    });
  }

  /// Stop now, Panic and the end of the service take the notice off every
  /// screen at once. Clear, Black, Next and sending another item do not.
  void stop() {
    _timer?.cancel();
    _timer = null;
    if (_run == null) return;
    _run = null;
    _changed();
  }

  /// What a screen in [group] is told to run, or null.
  Json? fieldFor(ScreenGroup group) {
    final r = _run;
    if (r == null || !r.groups.contains(group.id)) return null;
    return StageNotice('${r.id}', r.text, r.speed).toJson();
  }

  /// A service that has ended takes its notice with it.
  void _watchService() {
    final active = app.state.session.active;
    if (_wasActive && !active && _run != null) stop();
    _wasActive = active;
  }

  void _changed() {
    app.notifyChanged();
    unawaited(app.pairing.publish());
  }

  // ---- Saved notices ---------------------------------------------------

  /// Saves after any save already under way, so a tap mid-service is not
  /// dropped because the timer was saving.
  Future<bool> _saveSettings(NoticeSettings next) async {
    for (var i = 0; i < 50 && app.busy; i++) {
      await (app.pendingWrite ??
          Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    return app.commit((draft, _) => draft.notices = next);
  }

  /// The typed notice added to the saved ones.
  Future<bool> saveCurrent() async {
    final next = settings.withSaved(text);
    return next != null && await _saveSettings(next);
  }

  Future<bool> removeSaved(int index) async {
    if (index < 0 || index >= settings.saved.length) return false;
    return _saveSettings(settings.withoutSaved(index));
  }

  Future<bool> restoreSaved(int index, String text) =>
      _saveSettings(settings.withSavedAt(index, text));

  Future<bool> setTimes(String value) =>
      _saveSettings(settings.copyWith(times: noticeTimesValue(value)));

  Future<bool> setSpeed(String value) =>
      _saveSettings(settings.copyWith(speed: noticeSpeedValue(value)));

  void dispose() {
    _timer?.cancel();
    app.removeListener(_watchService);
  }
}
