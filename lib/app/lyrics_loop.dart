part of 'lyrics_controller.dart';

/// The pre-service loop on the screens: when it runs, where in it the
/// screens are, and what each screen is sent. The Standby before the
/// service: it shows only while nothing is put up (no slide, Black or
/// Panic screen), so a slide sent takes over and Clear brings the loop
/// back where it was. Counted by the host on the one clock that moves an
/// announcement on by itself ([LyricsController.autoLeft]), so every
/// screen moves at once. Where in the round it is, is kept in memory only:
/// a restart before the service starts the round again. See
/// docs/LYRICS-DESIGN.md, "The pre-service loop".
class PreServiceLoopController {
  final LyricsController lyrics;
  PreServiceLoopController(this.lyrics);

  AppController get app => lyrics.app;

  /// The loop as it is set up.
  PreServiceLoop get config => app.state.lyrics.loop;
  Session get _session => app.state.session;

  /// Before the service: no service running, and none ended.
  bool get beforeService =>
      _session.phase == 'idle' || _session.phase == 'ready';

  /// The start time set on Live, while a service waits for it.
  int? get startsAt => _session.phase == 'ready' ? _session.startsAtWall : null;

  /// The time to the start time, or null with none set.
  int? get leftMs => switch (startsAt) {
    final at? => at - app.now.wall,
    null => null,
  };

  /// Past the start time and not started: the countdown says Starting
  /// soon. The app never starts the service by itself.
  bool get startingSoon => (leftMs ?? 1) <= 0;

  /// Whether the loop runs now: set to A loop, before the service, started
  /// (by itself or by hand), and with something in it to play.
  bool get running =>
      app.ready &&
      loopRuns(
        config,
        before: beforeService,
        startsAt: startsAt,
        now: app.now.wall,
        run: app.state.loopRun,
      ) &&
      steps.isNotEmpty;

  /// The last minutes (and past the start time): only the countdown.
  bool get countOnly =>
      running &&
      config.last &&
      leftMs != null &&
      leftMs! <= config.lastMinutes * 60000;

  /// Whether the screens showing Slides show the loop now: it runs and
  /// nothing is put up over it.
  bool get showing => running && lyrics.nothingUp;

  /// Whether Stop was pressed for this start time: it does not start by
  /// itself again until the start time changes.
  bool get stopped {
    final run = app.state.loopRun;
    return run != null &&
        !run.started &&
        run.startsAt == startsAt &&
        (app.now.wall - run.at).abs() < loopStartedMs;
  }

  /// Set to A loop and before the service, whether it runs or not: when
  /// the pane shows the loop's bar.
  bool get armed => config.on && beforeService;

  // ---- The order the screens play ------------------------------------------

  List<LoopStep>? _steps;
  Object? _stepsOf;

  /// One round, as the screens play it now: with countdown slides only
  /// while a start time is set (there is nothing to count down to
  /// otherwise).
  List<LoopStep> get steps {
    final library = app.state.lyrics;
    // The look is in the key for how each item is cut ([LyricsLook.cutModeFor]:
    // an announcement of slides is cut with the Bible look's mode).
    final key = (library, lyrics.look, startsAt != null, _videoFiles);
    if (_steps != null && _stepsOf == key) return _steps!;
    _stepsOf = key;
    return _steps = stepsWith(countdowns: startsAt != null);
  }

  /// How many videos' files are here, so a file chosen again plays at once.
  int get _videoFiles => config.videos ? SlideVideoFiles.kept.length : -1;

  /// One round with or without its countdown slides: the builder counts
  /// them in, as the screens will play them once a start time is set.
  List<LoopStep> stepsWith({required bool countdowns}) => loopSteps(
    config,
    find: app.state.lyrics.byId,
    slidesOf: lyrics.slidesOf,
    plays: plays,
    countdowns: countdowns,
  );

  /// Whether [item]'s video plays to its end in the loop: Play videos in
  /// the loop is on and its file is on this device. Otherwise its first
  /// frame shows for the item's seconds.
  bool plays(LyricItem item) =>
      config.videos &&
      item.video != null &&
      lyrics.videos.path(item.video!.id) != null;

  /// How long one round takes, countdown slides counted.
  int get roundSeconds =>
      stepsWith(countdowns: true).fold(0, (sum, s) => sum + s.seconds);

  /// The loop's entries whose item is no longer in the Library (or is no
  /// longer something the loop plays): they are passed over.
  List<LoopEntry> get missing => [
    for (final e in config.entries)
      if (!loopKinds.contains(app.state.lyrics.byId(e.id)?.kind)) e,
  ];

  // ---- Where the screens are -----------------------------------------------

  int _pos = 0;
  String? _at;

  /// Counts every change of step, so the same step coming round again (a
  /// loop of one) is counted afresh, and a video put up again starts again.
  int _moves = 0;

  /// The step on the screens while the loop shows (not in the last
  /// minutes). After a change to the loop the same step stays where the
  /// loop still has it; otherwise the screens go on from the same place.
  LoopStep? get current {
    final s = steps;
    if (s.isEmpty) return null;
    if (_pos < s.length && s[_pos].key == _at) return s[_pos];
    final same = _at == null ? -1 : s.indexWhere((x) => x.key == _at);
    if (same >= 0) {
      _pos = same;
    } else {
      _pos = _pos % s.length;
      if (_at != null) _moves++;
    }
    _at = s[_pos].key;
    return s[_pos];
  }

  /// Where in the round the screens are (0 is the first step).
  int get position {
    current;
    return _pos;
  }

  /// What comes after the step showing.
  LoopStep? get upNext {
    final s = steps;
    if (s.isEmpty || current == null) return null;
    return s[(_pos + 1) % s.length];
  }

  void _go(int to) {
    final s = steps;
    if (s.isEmpty) return;
    _pos = to % s.length;
    _at = s[_pos].key;
    _moves++;
  }

  /// Next and Previous while the loop shows: a step by hand, which counts
  /// from the start again. In the last minutes there is only the
  /// countdown.
  void step(int by) {
    if (!showing || countOnly || current == null) return;
    _go(_pos + by);
    lyrics._changed();
  }

  /// A mark under the preview tapped: that step, by hand.
  void goTo(int at) {
    if (!showing || countOnly || current == null) return;
    _go(at);
    lyrics._changed();
  }

  void _byItself() {
    if (current == null) return;
    _go(_pos + 1);
    lyrics._changed();
  }

  /// The seconds before the screens move on, while the loop counts.
  int? get left =>
      !lyrics._autoOn && showing && !countOnly ? lyrics._autoLeft : null;

  /// What the one clock counts while the loop shows: a step (each counted
  /// afresh), or in the last minutes only the time, once a second.
  String? get _countingKey => !showing
      ? null
      : countOnly
      ? 'loop:count'
      : current == null
      ? null
      : 'loop:$_moves';

  int get _countSeconds => countOnly ? 1 << 30 : current!.seconds;

  // ---- Starting and ending ---------------------------------------------------

  String? _seen;
  bool _wasRunning = false;

  /// When the loop ended because the service started, for the pane's note.
  /// Memory only; gone with the first slide put up.
  int? endedAt;

  /// Whether the pane says the loop ended when the service started: until
  /// a slide is put up.
  bool get ended => endedAt != null && !beforeService && lyrics.nothingUp;

  /// Follows the time and the service, a few times a second (from the
  /// host's tick) and after each save: the loop starts by itself, moves
  /// into its last minutes, says Starting soon, and ends the moment the
  /// service starts. Tells the screens only when one of these changes.
  void check() {
    if (!app.ready) return;
    final running = this.running;
    final seen = '$running|$showing|$countOnly|$startingSoon';
    if (seen == _seen) return;
    _seen = seen;
    if (running && !_wasRunning) {
      // Each start of the loop is the start of a round.
      _pos = 0;
      _at = null;
      _moves++;
      endedAt = null;
    }
    if (!running && _wasRunning) {
      // The screens go on to the Standby of the service: the one chosen
      // for during it.
      if (lyrics.nothingUp) lyrics._standby = true;
      if (!beforeService) endedAt = app.now.wall;
    }
    _wasRunning = running;
    lyrics._changed();
  }

  /// Start the loop: runs until the service starts or Stop, whatever the
  /// time, and is put on the screens (a slide up is cleared).
  Future<bool> start() async {
    final starts = startsAt;
    final saved = await lyrics._commit(
      (draft, at) =>
          draft.loopRun = LoopRun(started: true, at: at.wall, startsAt: starts),
    );
    if (!saved) return false;
    if (!lyrics.nothingUp) lyrics.showStandby();
    check();
    return true;
  }

  /// Stop: the screens go to the Standby of the service, and the loop does
  /// not start by itself again for this start time.
  Future<bool> stop() async {
    final starts = startsAt;
    final saved = await lyrics._commit(
      (draft, at) => draft.loopRun = LoopRun(
        started: false,
        at: at.wall,
        startsAt: starts,
      ),
    );
    if (saved) check();
    return saved;
  }

  /// Saves [next] as the loop. The screens follow at once, keeping the
  /// step showing where the loop still has it.
  Future<bool> setConfig(PreServiceLoop next) async {
    final saved = await lyrics._commit(
      (draft, _) => draft.lyrics = draft.lyrics.withLoop(next),
    );
    if (saved) {
      lyrics._changed();
      check();
    }
    return saved;
  }

  /// Adds [item] at the end of the loop, with the default seconds.
  Future<bool> add(LyricItem item) => setConfig(
    config.copyWith(
      entries: [
        ...config.entries,
        LoopEntry(item.id, title: lyricShownLine(item.title.trim())),
      ],
    ),
  );

  /// Takes the item [id] out of the loop.
  Future<bool> remove(String id) => setConfig(
    config.copyWith(
      entries: [
        for (final e in config.entries)
          if (e.id != id) e,
      ],
    ),
  );

  /// Moves the entry at [from] to [to] (drag, or Move up and Move down).
  Future<bool> move(int from, int to) async {
    final list = [...config.entries];
    if (from < 0 || from >= list.length) return false;
    final target = to.clamp(0, list.length - 1);
    if (target == from) return true;
    list.insert(target, list.removeAt(from));
    return setConfig(config.copyWith(entries: list));
  }

  /// Sets the seconds of the item [id] (3 to 120).
  Future<bool> setSeconds(String id, int seconds) => setConfig(
    config.copyWith(
      entries: [
        for (final e in config.entries)
          if (e.id == id) e.withSeconds(seconds) else e,
      ],
    ),
  );

  /// The Library's items the loop can play that are not in it yet, the
  /// most recently used first.
  List<LyricItem> get candidates {
    final inLoop = {for (final e in config.entries) e.id};
    return [
      for (final i in app.state.lyrics.ordered)
        if (loopKinds.contains(i.kind) && !i.archived && !inLoop.contains(i.id))
          i,
    ];
  }

  /// Takes the items deleted from the Library out of the loop's list.
  Future<bool> tidy() {
    final gone = {for (final e in missing) e.id};
    return setConfig(
      config.copyWith(
        entries: [
          for (final e in config.entries)
            if (!gone.contains(e.id)) e,
        ],
      ),
    );
  }

  // ---- What screens get ------------------------------------------------------

  /// The corner countdown: the time to the start, or Starting soon.
  ({String text, bool over})? get _chip => !config.corner || leftMs == null
      ? null
      : (
          text: startingSoon
              ? 'Starting soon'
              : 'Starts in ${loopClock(leftMs!)}',
          over: false,
        );

  /// The video of the step showing, played once with no sound, where Play
  /// videos in the loop is on.
  SlideVideo? get playingVideo {
    if (!showing || countOnly) return null;
    final c = current;
    if (c == null || !c.video) return null;
    return app.state.lyrics
        .byId(c.itemId)
        ?.video
        ?.copyWith(loop: false, sound: false);
  }

  /// The `lyrics` field for a screen of [group] (a group showing Slides),
  /// or null where the loop does not show there: the group is left out,
  /// or the loop is not showing.
  Json? fieldFor(ScreenGroup group, LyricTarget target) =>
      config.leftOut.contains(group.id) ? null : field(target);

  /// The `lyrics` field of the step showing for [target]: a slide of an
  /// item, drawn exactly as when it is put up, with the countdown in the
  /// corner, or the countdown slide. Null while the loop does not show.
  Json? field(LyricTarget target, {LoopStep? step, bool small = false}) {
    if (!showing) return null;
    final s = step ?? (countOnly ? null : current);
    if (s == null || s.countdown) return _countField(target, small: small);
    final shown = _slideOf(s);
    if (shown == null) return null;
    final (:item, :slide) = shown;
    final f = lyrics.slideField(
      target,
      // Drawn with the look the one resolver gives it, as when it is put
      // up: the loop's announcements, pictures and videos take the Songs
      // look (a slide's own background and across still win).
      kindLook: lyrics.look.forSlide(item, slide),
      key: 'loop:${s.itemId}:${s.slide}',
      kind: LyricsController.screenKind(item, slide),
      slide: slide,
      video: small || step != null ? null : playingVideo,
      mute: true,
      chip: small ? null : _chip,
    );
    if (small) f['motion'] = false;
    return f;
  }

  /// The item and slide of [s], a step of an item; null where the item is
  /// gone or has fewer slides now.
  ({LyricItem item, LyricSlide slide})? _slideOf(LoopStep s) {
    final item = app.state.lyrics.byId(s.itemId);
    if (item == null) return null;
    final slides = lyrics.slidesOf(item);
    if (s.slide >= slides.length) return null;
    return (item: item, slide: slides[s.slide]);
  }

  /// The item and slide on the screens while the loop shows, for the
  /// pane's look tag; null for the countdown slide (and while the loop
  /// does not show).
  ({LyricItem item, LyricSlide slide})? get shownSlide {
    if (!showing) return null;
    final s = countOnly ? null : current;
    return s == null || s.countdown ? null : _slideOf(s);
  }

  /// The countdown slide: "The service starts in" over the time to the
  /// start and the church's name, or Starting soon past the start time. A
  /// screen of a version from before the loop does not know `count` and
  /// draws the same words as an announcement: the line, the time, the
  /// name.
  Json _countField(LyricTarget target, {bool small = false}) {
    final left = leftMs;
    final soon = left == null || left <= 0;
    final church = app.state.churchName.trim();
    final time = soon ? '' : loopClock(left);
    final f = lyrics.slideField(
      target,
      // No item: the Songs look, as Standby is drawn.
      kindLook: lyrics.look.forSlide(null),
      key: 'loop:count',
      kind: 'announcement',
      slide: LyricSlide(
        label: 'Countdown',
        title: soon ? '' : loopCountHead,
        text: soon ? loopStartingSoon : time,
        detail: church,
      ),
    );
    f['count'] = {'v': 1, if (!soon) 'time': time, 'church': church};
    if (small) f['motion'] = false;
    return f;
  }

  // ---- The pane ----------------------------------------------------------------

  /// What a step is called on the pane: "Youth camp · slide 1 of 3",
  /// "Countdown", "Starting soon".
  String titleOf(LoopStep s) {
    if (s.countdown) return startingSoon ? loopStartingSoon : 'Countdown';
    final title = app.state.lyrics.byId(s.itemId)?.title.trim() ?? '';
    return s.parts > 1 ? '$title · slide ${s.part + 1} of ${s.parts}' : title;
  }

  /// The pane's status line while the loop shows.
  String get statusLine {
    final c = countOnly ? null : current;
    final what = c == null
        ? (startingSoon ? loopStartingSoon : 'Countdown')
        : titleOf(c);
    return 'Standby · Loop · $what';
  }

  /// Where in the round, for the right of the status line; nothing in the
  /// last minutes, where the Next box says the countdown stays.
  String get positionLine =>
      countOnly ? '' : '${position + 1} of ${steps.length}';
}
