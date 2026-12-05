import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/lyric_backgrounds.dart';
import 'package:church_service_timer/lyrics/lyric_photos.dart';
import 'package:church_service_timer/lyrics/scripture_memory.dart';
import 'package:church_service_timer/lyrics/slide_pictures.dart';
import 'package:church_service_timer/lyrics/slide_videos.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';

part 'lyrics_loop.dart';

/// The kinds of screen a slide is drawn for, which differ in how they get
/// Your picture. Which screens show slides is up to their group (see
/// [ScreensController]).
enum LyricTarget {
  /// This computer's second screen, with its copy on Live, host full
  /// screen and the stage simulator (on a phone: full screen and the
  /// simulator).
  second,

  /// Web Stage displays.
  web,

  /// Paired phones and tablets showing the stage.
  stage;

  /// Whether the bottom band can be sent over plain green, for a video
  /// mixer: only to this computer's second screen, the one a cable takes
  /// to the mixer. Phones and web screens keep the background.
  bool get keysBand => this == second;
}

/// What was on the screens at one moment, for Go back.
typedef _Shot = ({
  String? item,
  int? index,
  ({int chapter, int verse, int part})? anchor,
  OutVerse? out,
  bool black,
  bool standby,
  String? panic,
  LyricItem? transient,
});

/// A change to the Library that Undo can take back: what it was, in a few
/// words, and how to put the library back.
class LibraryUndo {
  final String what;
  final LyricsLibrary Function(LyricsLibrary now) revert;

  /// Anything else to put back with it (Today's plan, for Add to plan).
  final void Function()? also;
  LibraryUndo(this.what, this.revert, {this.also}) : libraryUnchanged = false;

  /// An Undo that only runs [also]: the library was not changed.
  LibraryUndo.only(this.what, void Function() this.also)
    : revert = _same,
      libraryUnchanged = true;
  final bool libraryUnchanged;
  static LyricsLibrary _same(LyricsLibrary now) => now;
}

/// What is on the screens from the Lyrics page: the item, the slide and
/// Black. Kept in memory only, so a restart starts with no lyrics showing.
/// Owned by [AppController], which adds [field] to each screen's picture.
class LyricsController {
  final AppController app;
  LyricsController(this.app);

  /// The item chosen on the Lyrics page, whose slides it shows; Next
  /// with nothing on the screens starts it. Kept here so it survives
  /// leaving the page.
  String? selectedId;

  String? _itemId;
  int? _index;
  bool _black = false;

  /// For a looked-up Bible passage, where in it the screens are: the verse
  /// the slide on the screens starts with (not an index, because the same
  /// verses are cut into different slides as Verses per slide changes, and
  /// the slide holding this verse stays on the screens), or [_out], a verse
  /// after or before the passage that Next or Previous walked on to.
  ({int chapter, int verse, int part})? _anchor;
  OutVerse? _out;

  /// A prepared passage on the screens that is not in the library: what
  /// Today's plan sends. Kept in memory with the rest of what is showing.
  LyricItem? _transient;

  /// Whether the screens showing Slides are on a standby screen: after
  /// Clear, Panic, or a slide that left because it was deleted. Anything
  /// put up takes over again.
  bool _standby = false;

  /// The standby screen Panic chose, or null when the screens show the one
  /// picked in the Standby row. Gone with the next thing put up, and with
  /// Clear.
  String? _panic;

  /// The sermon title the operator typed on the Slides page, for the
  /// Sermon title standby. Kept in memory only: it belongs to this
  /// Sunday, and a restart starts without one. A sermon in Today's plan
  /// gives the line instead (see [sermonLine]).
  String sermonTitle = '';

  /// The sermon in Today's plan the Sermon title standby takes its line
  /// from: the one on the screens, else the first in the plan.
  LyricItem? get planSermon {
    if (item case final i? when i.kind == 'sermon') return i;
    final plan = TodaysPlan.of(app);
    for (final e in plan.items) {
      final i = plan.libraryItem(e);
      if (i != null && i.kind == 'sermon') return i;
    }
    return null;
  }

  /// The Sermon title standby's line: "The Good Shepherd · Pastor Samuel"
  /// from the sermon in Today's plan, else what was typed.
  String get sermonLine {
    final s = planSermon;
    if (s == null) return sermonTitle.trim();
    final line = [
      lyricShownLine(s.title.trim()),
      if (s.by.trim().isNotEmpty) lyricShownLine(s.by.trim()),
    ].join(' · ');
    return line.length > standbyTitleLimit
        ? line.substring(0, standbyTitleLimit)
        : line;
  }

  // ---- Stage notes and the live note ------------------------------------------

  /// The longest live note.
  static const liveNoteLimit = 80;

  String _liveNote = '';

  /// The live note: one line typed during the service for the people on
  /// stage, shown across the top of the screens that face them (Slides and
  /// timer, and groups that show cues) until it is cleared; never on the
  /// screens the congregation sees. Kept in memory only.
  String get liveNote => _liveNote;

  /// Shows [text] as the live note at once ('' clears it).
  void setLiveNote(String text) {
    var t = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.length > liveNoteLimit) t = t.substring(0, liveNoteLimit).trim();
    if (t == _liveNote) return;
    _liveNote = t;
    _changed();
  }

  void clearLiveNote() => setLiveNote('');

  /// The `liveNote` field of a stage picture, or null with none.
  Json? liveNoteField() =>
      _liveNote.isEmpty ? null : {'v': 1, 'text': _liveNote};

  /// The stage notes for what is on the screens, from its row of Today's
  /// plan: the note for the whole item and the one for the slide showing
  /// (by the slide as the operator's cards count it). Empty when nothing
  /// from the plan is up, or past the end of a passage.
  ({String item, String slide}) get stageNotes {
    const none = (item: '', slide: '');
    final i = item, n = index;
    if (i == null || slide == null) return none;
    final e = TodaysPlan.of(app).onScreens;
    if (e == null) return none;
    var card = -1;
    if (n != null) {
      final starts = slideStarts(slidesOf(i));
      card = starts.lastIndexWhere((start) => start <= n);
    }
    return (item: e.note, slide: card < 0 ? '' : e.slideNote(card));
  }

  /// What was on the screens before each of the last changes, newest last,
  /// for Go back. A change that leaves everything as it was is not kept.
  final List<_Shot> _history = [];
  static const _historyLimit = 30;
  int _recording = 0;

  /// Your picture, once read, for the screens drawn in this app.
  Uint8List? pictureBytes;

  /// Where Your picture is kept on this device, for the second screen.
  String? picturePath;

  /// The picture files of slides and the Standby picture on this device.
  late final pictures = SlidePictureStore(app.port);

  /// The video files of slides and the Standby video on this device.
  late final videos = SlideVideoStore(app.port, pictures);

  /// The pre-service loop, the Standby before the service.
  late final loop = PreServiceLoopController(this);

  LyricsLibrary get library => app.state.lyrics;
  LyricsLook get look => library.look;

  /// The item whose slide is on the screens, if any.
  LyricItem? get item => _find(_itemId);

  LyricItem? _find(String? id) =>
      library.byId(id) ??
      (id != null && _transient?.id == id ? _transient : null);

  /// The kind a screen is told [slide] of [i] is: a slide made in the
  /// slide editor says (a Bible passage slide is a Bible slide, every other
  /// one an announcement, which every screen of any version draws).
  static String screenKind(LyricItem i, [LyricSlide? slide]) =>
      slide != null && slide.kind.isNotEmpty
      ? slide.kind
      : i.kind == 'sermon'
      ? 'announcement'
      : i.kind;

  /// The slides of [i] as its look cuts them (Verses per slide, the band):
  /// see [LyricsLook.cutModeFor].
  List<LyricSlide> slidesOf(LyricItem i) => i.slidesFor(look.cutModeFor(i));

  /// The looked-up passage of the bundled Bible [i] is, cut as the Bible
  /// look says, or null for anything else.
  ScripturePassage? passageOf(LyricItem? i) =>
      i?.passageFor(look.cutModeFor(i));

  /// The look the screens draw now, for the pane (its tag, the dot on the
  /// tab, the strip's cells, the tab Look and Background open on): a slide's
  /// kind's look, the Songs look on a standby screen that has words (Logo,
  /// Welcome, Sermon title). Null while Black is on, for a picture or a
  /// video (shown as they are, see [noLookOnScreens]), and for the
  /// countdown, the clock or nothing. While the pre-service loop shows,
  /// the look of its slide: the Songs look for its countdown slide.
  LookKind? get lookOnScreens {
    if (_black) return null;
    final s = slide;
    if (s != null) {
      return _picture(s) ? null : LyricsLook.kindOf(item, s);
    }
    if (loop.showing) {
      final shown = loop.shownSlide;
      if (shown == null) return LookKind.songs;
      return _picture(shown.slide)
          ? null
          : LyricsLook.kindOf(shown.item, shown.slide);
    }
    if (standingBy && standbyDrawn.contains(standbyKind)) {
      return LookKind.songs;
    }
    return null;
  }

  /// Whether the screens show a picture or a video as it is, with no look:
  /// one of the Library (put up, or in the pre-service loop), or the
  /// Standby picture.
  bool get noLookOnScreens {
    if (_black) return false;
    final s = slide;
    if (s != null) return _picture(s);
    if (loop.showing) {
      final shown = loop.shownSlide;
      return shown != null && _picture(shown.slide);
    }
    return standingBy && standbyKind == 'picture';
  }

  /// A picture full screen; a Picture with caption slide (which has a
  /// layout) sits on the look.
  static bool _picture(LyricSlide s) => s.pic != null && s.deck == null;

  /// The slide on the screens, if any (also while Black hides it). Null
  /// while a verse beyond the passage shows, which is no slide of it.
  int? get index {
    final i = item, n = _index;
    if (i == null || n == null || _out != null) return null;
    final slides = slidesOf(i);
    final passage = passageOf(i), a = _anchor;
    if (passage != null && a != null) {
      return passage.slideOf(a.chapter, a.verse, a.part);
    }
    return n < 0 || n >= slides.length ? null : n;
  }

  LyricSlide? get slide {
    final i = item;
    if (i == null) return null;
    if (_out != null) return passageOf(i)?.outSlide(_out!);
    final n = index;
    return n == null ? null : slidesOf(i)[n];
  }

  /// Whether the screens show a verse beyond the passage that was asked
  /// for.
  bool get beyond => _out != null && slide != null;

  /// For a passage, the verse the slide on the screens starts with.
  ({int chapter, int verse, int part})? get anchor => _anchor;

  bool get black => _black;

  /// Whether lyrics cover anything on the screens showing slides: a
  /// slide, or Black.
  bool get showing => _black || slide != null;

  /// Whether nothing is put up: no slide, not Black, and no Panic screen.
  /// The pre-service loop shows then.
  bool get nothingUp => !showing && _panic == null;

  // ---- Standby -------------------------------------------------------------

  /// Whether the church has a logo to show (Church profile).
  bool get hasLogo => app.state.churchLogo.isNotEmpty;

  /// Whether there is a sermon title to show: a sermon in Today's plan, or
  /// one typed.
  bool get hasSermonTitle => sermonLine.isNotEmpty;

  /// Whether the screens are on a standby screen: cleared or panicked, and
  /// nothing on top.
  bool get standingBy => _standby && !showing;

  /// Whether Panic put the screen up that is showing. Panic set to Black
  /// puts the screens to black, which is not a standby screen.
  bool get panicking =>
      (standingBy && _panic != null) || (_black && _panic == 'black');

  /// The standby screen [choice] (a key of [standbyChoices]) shows: Logo
  /// with no logo set, and Sermon title with no title typed, fall back as
  /// Panic does, so a standby screen is never empty.
  String standbyShown(String choice) => switch (choice) {
    'logo' when !hasLogo => hasSermonTitle ? 'sermon' : 'welcome',
    'sermon' when !hasSermonTitle => 'welcome',
    // Picture with no picture chosen falls back as Automatic does.
    'picture' when !hasStandbyPicture => panicAutomatic,
    _ => choice,
  };

  /// The standby screen the screens show now, or would after Clear: Panic's
  /// when it was pressed, else the one picked in the Standby row.
  String get standbyKind => _panic ?? standbyShown(look.standby);

  /// Panic's own order, the choice Automatic makes: the logo if the church
  /// has one, else the sermon title if one is typed, else Welcome.
  String get panicAutomatic => hasLogo
      ? 'logo'
      : hasSermonTitle
      ? 'sermon'
      : 'welcome';

  /// What Panic shows for [choice] (a key of [panicChoices]): a key of
  /// [standbyChoices], or `black`. A choice that cannot be shown (Logo
  /// with no logo, Sermon title with none typed) falls back as Automatic
  /// does, so Panic never puts up an empty screen.
  String panicShown(String choice) => switch (choice) {
    'logo' when hasLogo => 'logo',
    'sermon' when hasSermonTitle => 'sermon',
    'picture' when hasStandbyPicture => 'picture',
    'welcome' || 'clock' || 'black' => choice,
    _ => panicAutomatic,
  };

  /// The safe screen Panic puts up now, by the choice made in the Standby
  /// row or by holding Panic.
  String get panicKind => panicShown(look.panic);

  /// Whether Panic's [choice] can be shown as it is.
  bool panicAvailable(String choice) =>
      choice == 'auto' || panicShown(choice) == choice;

  /// Whether a Standby picture is chosen.
  bool get hasStandbyPicture => look.standbyPicture != null;

  /// Whether the Standby row's [choice] can be used: Logo needs a logo in
  /// the Church profile.
  bool standbyAvailable(String choice) => choice != 'logo' || hasLogo;

  /// Whether a slide or Black is on at least one screen: showing, and a
  /// group with a screen in it shows slides. This is the job the screen is
  /// kept awake for.
  bool get onScreens =>
      (showing || loop.showing || (standingBy && standbyKind != 'countdown')) &&
      app.screens.slidesReachAScreen;

  /// "Amazing Grace · Verse 2" for status lines. A Bible slide's name is
  /// its reference ("Psalm 23:1-3", "John 3:16"), which already says what
  /// it is, so it is not put after the passage's title again.
  String get statusLine {
    if (_black) return 'Black';
    final s = slide;
    if (s == null) return '';
    final title = item!.title.trim();
    if (item!.kind == 'scripture' ||
        s.label.isEmpty ||
        s.label == title ||
        s.label.startsWith('$title ')) {
      final label = s.label.isEmpty ? title : s.label;
      return s.beyond ? '$label (beyond the passage)' : label;
    }
    return '$title · ${s.label}';
  }

  /// What Next would show now, or null where it would show nothing: the
  /// next slide, or the next verse past the end of a passage.
  LyricSlide? get nextSlide {
    final i = item, current = slide;
    if (i == null || current == null) return null;
    final passage = passageOf(i);
    if (passage != null) {
      final to = passage.step(_place(passage)!, 1, _bible(passage));
      return to == null ? null : passage.slideAt(to);
    }
    final at = index, slides = slidesOf(i);
    if (at != null && at + 1 >= slides.length && _loops(i)) return slides[0];
    return at != null && at + 1 < slides.length ? slides[at + 1] : null;
  }

  /// Whether [i] is an announcement that starts again after its last
  /// slide: Next there goes back to the first, by hand or by itself.
  static bool _loops(LyricItem i) =>
      i.kind == 'announcement' && i.loop && i.slidesFor('fill').length > 1;

  /// The slides of [slides] as the operator sees them: a point shown one
  /// at a time is a step of its slide, not a slide of its own. Each is the
  /// index of the slide's first step.
  static List<int> slideStarts(List<LyricSlide> slides) => [
    for (var i = 0; i < slides.length; i++)
      if (slides[i].step == 0) i,
  ];

  /// The first step of the slide that holds step [index].
  static int slideStart(List<LyricSlide> slides, int index) =>
      index - slides[index].step;

  /// What Next would put up now, for the box by the controls: the next
  /// slide of what is showing (a verse past a passage included), or with
  /// nothing showing the first slide of the song or passage chosen in the
  /// library, which is what Next starts. Null where Next would do nothing.
  ({LyricItem item, LyricSlide slide, bool starts})? upNext(String? selected) {
    final shown = nextSlide;
    if (slide != null) {
      return shown == null ? null : (item: item!, slide: shown, starts: false);
    }
    final chosen = _find(selected);
    if (chosen == null) return null;
    final slides = slidesOf(chosen);
    return slides.isEmpty
        ? null
        : (item: chosen, slide: slides.first, starts: true);
  }

  /// The picture field of [upNext]'s slide, drawn small: no countdown, no
  /// motion.
  Json? nextField(String? selected) {
    final n = upNext(selected);
    if (n == null) return null;
    // Drawn in its own kind's look, as the screens will draw it.
    final k = look.forSlide(n.item, n.slide);
    return {
      'v': 1,
      'key': 'next:${n.item.id}:${n.slide.label}',
      'kind': screenKind(n.item, n.slide),
      ...n.slide.toJson(),
      'bg': n.slide.bg ?? backgroundFor(LyricTarget.second, k),
      'dim': k.dim,
      'size': k.size,
      'align': n.slide.align ?? k.align,
      'motion': false,
      'shadow': k.shadow,
    };
  }

  ScripturePlace? _place(ScripturePassage passage) {
    if (_out != null) return ScripturePlace.out(_out!);
    final at = index;
    return at == null ? null : ScripturePlace.slide(at);
  }

  /// The Bible the passage was looked up in, for stepping past its ends:
  /// null until it has been read, which is started here.
  Bible? _bible(ScripturePassage passage) => BibleLibrary.peek(passage.version);

  void _changed() {
    _syncAuto();
    // A video put up starts now; one taken down is forgotten.
    videoRun;
    app.notifyChanged();
    unawaited(app.pairing.publish());
    // Lyrics on a screen are the job the screen is held awake for.
    unawaited(app.syncScreenAwake());
  }

  // ---- Moving on by itself -------------------------------------------------------

  /// An announcement that moves on by itself: the seconds until its next
  /// slide goes up, counted by the host, so every screen moves at once.
  /// Null while nothing moves on by itself (another kind on the screens,
  /// Black, Clear, Panic, or the last slide of one that does not start
  /// again).
  ///
  /// The same one clock counts the pre-service loop (see
  /// [PreServiceLoopController.left]): the two never run at once, since the
  /// loop shows only while nothing is put up.
  int? get autoLeft => _autoOn ? _autoLeft : null;
  int? _autoLeft;
  Timer? _autoTimer;
  String? _autoAt;

  /// Whether the announcement on the screens starts again after its last
  /// slide, for the pane's line.
  bool get autoLoops => item?.loop ?? false;

  bool get _autoOn {
    final i = item;
    return i != null &&
        i.kind == 'announcement' &&
        i.auto &&
        !_black &&
        slide != null &&
        slidesOf(i).length > 1 &&
        (i.loop || (index ?? 0) < slidesOf(i).length - 1);
  }

  /// What the clock counts now: the announcement's slide, else the loop's
  /// step, else nothing.
  String? get _counting => _autoOn ? '$_itemId:$index' : loop._countingKey;
  int get _countFrom => _autoOn ? item!.seconds : loop._countSeconds;

  /// Starts, restarts or stops the count after any change to what is on
  /// the screens: a new slide (by Next, by hand or by itself) counts from
  /// the start again, so a manual Next never has a slide move on early.
  void _syncAuto() {
    final at = _counting;
    if (at == null) {
      _autoStop();
      return;
    }
    if (at == _autoAt && _autoTimer != null) {
      _autoLeft = math.min(_autoLeft ?? _countFrom, _countFrom);
      return;
    }
    _autoAt = at;
    _autoLeft = _countFrom;
    _autoTimer?.cancel();
    _autoTimer = Timer.periodic(const Duration(seconds: 1), (_) => _autoTick());
  }

  void _autoStop() {
    _autoTimer?.cancel();
    _autoTimer = null;
    _autoLeft = null;
    _autoAt = null;
  }

  void _autoTick() {
    final left = _autoLeft;
    if (left == null || _counting == null) {
      _autoStop();
      app.notifyChanged();
      return;
    }
    // The loop's last minutes: only the time changes, once a second.
    if (!_autoOn && loop.countOnly) {
      app.notifyChanged();
      return;
    }
    if (left > 1) {
      _autoLeft = left - 1;
      app.notifyChanged();
      return;
    }
    _autoAt = null;
    if (!_autoOn) {
      loop._byItself();
      return;
    }
    final i = item!;
    final last = (index ?? 0) >= slidesOf(i).length - 1;
    if (last) {
      show(i.id, 0);
    } else {
      next();
    }
  }

  /// Stops anything moving on by itself; for when the app closes.
  void dispose() => _autoStop();

  /// Puts slide [slideIndex] of a passage that is not in the library on
  /// the ticked screens, exactly as [show] does for a library item.
  void showTransient(
    LyricItem passage, [
    int slideIndex = 0,
    ({int chapter, int verse, int part})? keeping,
  ]) => _recorded(() {
    _transient = passage;
    show(passage.id, slideIndex);
    // A passage that was widened keeps the slide holding the verse that
    // was showing.
    final p = passageOf(passage);
    if (keeping != null &&
        p != null &&
        p.slideOf(keeping.chapter, keeping.verse, keeping.part) != null) {
      _anchor = keeping;
      _changed();
    }
  });

  /// Puts slide [slideIndex] of [id] on the ticked screens.
  void show(String id, int slideIndex) =>
      _recorded(() => _show(id, slideIndex));

  void _show(String id, int slideIndex) {
    final i = _find(id);
    if (i == null || slideIndex < 0 || slideIndex >= slidesOf(i).length) {
      return;
    }
    final fresh = id != _itemId;
    _itemId = id;
    // The note that the pre-service loop ended has been read.
    loop.endedAt = null;
    // Anything in Today's plan that goes up is done.
    TodaysPlan.of(app).markShown(id);
    _index = slideIndex;
    _out = null;
    _standby = false;
    _panic = null;
    final passage = passageOf(i);
    _anchor = passage?.anchorOf(slideIndex);
    // Stepping past the passage needs the Bible: have it read by then.
    if (passage != null) _bible(passage);
    _black = false;
    _changed();
    // A saved passage of the bundled Bible put on the screens is one of
    // the passages sent lately (see [ScriptureMemory]); one from the plan is
    // noted when the plan sends it.
    if (fresh && passage != null && library.byId(id) != null) {
      ScriptureMemory.of(app).sent(BibleReading(i.title, i.version, i.verses));
    }
    // Stored songs lists the most recently used first.
    if (fresh && library.byId(id) != null) {
      unawaited(
        _commit((draft, at) {
          draft.lyrics = draft.lyrics.usedAt(id, at.wall);
        }),
      );
    }
  }

  /// The next slide of the item showing, or of [selected] when nothing
  /// is: its first slide.
  void next({String? selected}) => _step(1, selected);
  void previous({String? selected}) => _step(-1, selected);

  void _step(int by, String? selected) =>
      _recorded(() => _stepNow(by, selected));

  void _stepNow(int by, String? selected) {
    // While the pre-service loop shows, Next and Previous step the loop.
    if (loop.showing) {
      loop.step(by);
      return;
    }
    final current = index;
    final id = current == null && _out == null ? selected : _itemId;
    final i = _find(id);
    if (i == null || slidesOf(i).isEmpty) {
      if (_black) {
        _black = false;
        _changed();
      }
      return;
    }
    if (current == null && _out == null) {
      if (by > 0) show(i.id, 0);
      return;
    }
    final passage = passageOf(i);
    if (passage != null) {
      // One slide at a time through the passage, then on past either end
      // one verse at a time, through the chapter and into the next.
      final to = passage.step(_place(passage)!, by, _bible(passage));
      if (to == null) return;
      if (to.slide != null) {
        show(i.id, to.slide!);
        return;
      }
      _out = to.out;
      _anchor = null;
      _black = false;
      _changed();
      return;
    }
    final count = slidesOf(i).length;
    if (_loops(i) && current! + by >= count) {
      show(i.id, 0);
      return;
    }
    if (_loops(i) && current! + by < 0) {
      show(i.id, count - 1);
      return;
    }
    show(i.id, (current! + by).clamp(0, count - 1));
  }

  /// Takes lyrics off every screen: each goes back to what it shows
  /// without them.
  /// With the screens showing Slides going to the standby screen picked in
  /// the Standby row.
  void clear() {
    if (!showing && _itemId == null && _panic == null) return;
    showStandby();
  }

  /// Puts the standby screen picked in the Standby row on the screens
  /// showing Slides, with or without a slide on them: Clear, and the
  /// button that tries the choice.
  void showStandby() => _recorded(() {
    _itemId = null;
    _index = null;
    _anchor = null;
    _out = null;
    _black = false;
    _standby = true;
    _panic = null;
    _changed();
  });

  /// The sermon title for the Sermon title standby. A screen showing it
  /// follows the typing.
  void setSermonTitle(String value) {
    final title = value.length > standbyTitleLimit
        ? value.substring(0, standbyTitleLimit)
        : value;
    if (title == sermonTitle) return;
    sermonTitle = title;
    if (standingBy) {
      _changed();
    } else {
      app.notifyChanged();
    }
  }

  /// The panic key: whatever is on the screens, slide, Black or standby,
  /// goes at once to the safe screen ([panicKind]).
  void panic() => _recorded(() {
    // Panic takes a scrolling notice off the screens too; Clear, Black and
    // Next leave it running.
    app.notice.stop();
    final kind = panicKind;
    _itemId = null;
    _index = null;
    _anchor = null;
    _out = null;
    // Black as the panic screen is the Black every screen already knows.
    _black = kind == 'black';
    _standby = true;
    _panic = kind;
    _changed();
  });

  /// Black on the ticked screens; again brings the slide back.
  void toggleBlack() => _recorded(() {
    _black = !_black;
    // Bringing Black back off ends a Panic that was Black.
    if (_panic == 'black') _panic = null;
    _changed();
  });

  /// The picture on the screens, when a picture of the Library or a
  /// Picture with caption slide is up (not while Black hides it): what the
  /// pane's Shape on the screens changes.
  SlidePicture? get shownPicture => _black ? null : slide?.pic;

  /// Changes how the picture on the screens meets a screen of another
  /// shape, saved with its item (a picture, or the slide of a sermon or an
  /// announcement that shows it), so the screens change at once.
  Future<bool> setShownPicture(SlidePicture next) async {
    final i = item, s = slide;
    if (i == null || s?.pic == null || library.byId(i.id) == null) return false;
    if (i.kind == 'picture') return save(i.copyWith(picture: next));
    final part = s!.deck?['part'];
    final at = part is String ? int.tryParse(part.split('.').first) : null;
    if (at == null || at < 0 || at >= i.deck.length) return false;
    final deck = [...i.deck];
    deck[at] = deck[at].copyWith(picture: next);
    return save(i.copyWith(deck: deck));
  }

  // ---- A video on the screens ----------------------------------------------

  /// What plays now: the item and its video, or the Standby video; and
  /// where it is in its playing. Memory only, as what is showing is.
  String? _runKey;
  VideoRun? _run;

  /// The clock a video's playing is counted by: the computer's own, to the
  /// millisecond, which is the clock the second screen (another copy of the
  /// app on this computer) counts by too. Not [AppController.now], which is
  /// read once a tick: a video put up would start a moment in. Tests set
  /// it.
  int Function() videoClock = () => DateTime.now().millisecondsSinceEpoch;

  /// The video the screens play now, as [_runKey] names it, with whether
  /// it is the Standby video (which loops with no sound).
  ({String key, SlideVideo video, bool standby})? get _playing {
    final v = shownVideo;
    if (v != null) return (key: '$_itemId|${v.id}', video: v, standby: false);
    // A video of the pre-service loop, played once with no sound.
    if (loop.playingVideo case final v?) {
      return (key: 'loop|${loop._moves}|${v.id}', video: v, standby: false);
    }
    if (standingBy && standbyKind == 'picture') {
      final s = look.standbyVideo;
      if (s != null && look.standbyPicture != null) {
        return (key: 'standby|${s.id}', video: s, standby: true);
      }
    }
    return null;
  }

  /// Where the video on the screens is in its playing; a video just put up
  /// starts from the beginning, playing. Null with no video up.
  VideoRun? get videoRun {
    final p = _playing;
    if (p?.key != _runKey) {
      _runKey = p?.key;
      _run = p == null ? null : VideoRun.start(videoClock());
    }
    return _run;
  }

  /// The video of the slide on the screens (not while Black hides it): what
  /// Play, Pause, Restart and the time left work on.
  SlideVideo? get shownVideo => _black ? null : slide?.vid;

  /// Where the video on the screens is, in milliseconds, and whether a
  /// video played once has ended (it shows its last frame).
  int get videoAt {
    final v = shownVideo, run = videoRun;
    if (v == null || run == null) return 0;
    return run.position(videoClock(), v.ms, loop: v.loop);
  }

  bool get videoEnded {
    final v = shownVideo, run = videoRun;
    if (v == null || run == null) return false;
    return run.ended(videoClock(), v.ms, loop: v.loop);
  }

  /// Whether the video on the screens is playing (not paused or ended).
  bool get videoPlaying =>
      shownVideo != null && (videoRun?.playing ?? false) && !videoEnded;

  void _setRun(VideoRun Function(VideoRun run, SlideVideo v, int now) change) {
    final v = shownVideo, run = videoRun;
    if (v == null || run == null) return;
    final next = change(run, v, videoClock());
    if (next == run) return;
    _run = next;
    _changed();
  }

  /// Play: from where it was paused, or from the start once it has ended.
  void playVideo() => _setRun((r, v, now) => r.play(now, v.ms, loop: v.loop));
  void pauseVideo() => _setRun((r, v, now) => r.pause(now, v.ms, loop: v.loop));
  void restartVideo() => _setRun((r, v, now) => r.restart(now));

  /// Jumps the video on the screens to [ms] into it (the pane's position
  /// slider, let go): every screen that plays it seeks there once, as on
  /// Pause and Play; nothing is sent while the slider is dragged.
  void seekVideo(int ms) =>
      _setRun((r, v, now) => r.seek(now, v.ms, ms, loop: v.loop));

  /// Play or Pause, as the pane's first button does.
  void toggleVideo() => videoPlaying ? pauseVideo() : playVideo();

  /// Changes how the video on the screens plays (Loop or Play once, Sound),
  /// saved with its item, so the screens change at once without starting
  /// it again.
  Future<bool> setShownVideo(SlideVideo next) async {
    final i = item, v = shownVideo, run = videoRun;
    if (i == null || v == null || i.video == null) return false;
    if (library.byId(i.id) == null) return false;
    // Turning Loop on or off keeps the place: the time already played is
    // not counted again.
    if (run != null && next.loop != v.loop) {
      _run = run.rebase(videoClock(), v.ms, loop: v.loop);
    }
    return save(i.copyWith(video: next));
  }

  /// The `vid` field of [video] for this computer's screens that play it:
  /// where its file is, and where it is in its playing. Null where the file
  /// is not on this device (a library restored from another device's
  /// backup): the screens then show its first frame.
  Json? _vidFor(SlideVideo video, {required bool standby, bool mute = false}) {
    final path = videos.path(video.id);
    final run = videoRun;
    if (path == null || run == null || _runKey == null) return null;
    return {
      'id': video.id,
      'path': path,
      'ms': video.ms,
      if (standby || video.loop) 'loop': true,
      if (!standby && !mute && video.sound) 'sound': true,
      ...run.toJson(),
    };
  }

  /// The section of the output pane that is open under the strip of
  /// settings (`screens`, `background`, `look`, `standby`, or `panic` for
  /// the Panic chooser), or null. One at a time; Esc closes it. Not saved.
  String? paneSection;

  /// Opens [section], or closes it when it is the one open.
  void togglePaneSection(String? section) =>
      setPaneSection(paneSection == section ? null : section);

  void setPaneSection(String? section) {
    if (paneSection == section) return;
    paneSection = section;
    app.notifyChanged();
  }

  // ---- Go back ---------------------------------------------------------------

  /// Whether Go back has something to go back to.
  bool get canGoBack => _history.isNotEmpty;

  _Shot get _shot => (
    item: _itemId,
    index: _index,
    anchor: _anchor,
    out: _out,
    black: _black,
    standby: _standby,
    panic: _panic,
    transient: _transient,
  );

  /// Runs a change to what is on the screens and keeps what was there
  /// before for Go back, unless nothing changed. A change made of other
  /// changes (a passage from the plan) is kept once.
  void _recorded(void Function() change) {
    final before = _shot;
    _recording++;
    try {
      change();
    } finally {
      _recording--;
    }
    if (_recording > 0 || _shot == before) return;
    _history.add(before);
    if (_history.length > _historyLimit) _history.removeAt(0);
    // The change has told the screens already; the page learns Go back has
    // something now.
    app.notifyChanged();
  }

  /// Puts the screens back as they were before the last change: the slide,
  /// Black or the standby screen. Anything that is no longer there (a song
  /// deleted since) is passed over to the change before it.
  void goBack() {
    while (_history.isNotEmpty) {
      final s = _history.removeLast();
      if (_restore(s)) {
        _changed();
        return;
      }
    }
    app.notifyChanged();
  }

  bool _restore(_Shot s) {
    final keep = _shot;
    _put(s);
    // A deleted item, or one whose slides are cut differently now, no
    // longer has this slide.
    if (_itemId != null && slide == null) {
      _put(keep);
      return false;
    }
    return true;
  }

  void _put(_Shot s) {
    _transient = s.transient ?? _transient;
    _itemId = s.item;
    _index = s.index;
    _anchor = s.anchor;
    _out = s.out;
    _black = s.black;
    _standby = s.standby;
    _panic = s.panic;
  }

  /// Keeps what is showing in step with the library after an edit or a
  /// delete: a deleted item leaves the screens; an edited one keeps its
  /// place where it still can.
  void libraryChanged() {
    if (_itemId != null && item == null) {
      _itemId = null;
      _index = null;
      _anchor = null;
      _out = null;
      // A slide that went because it was deleted leaves the standby screen.
      _standby = true;
      _panic = null;
    }
  }

  // ---- What screens get --------------------------------------------------

  /// The background of [kind] (a look from [LyricsLook.forSlide]) that
  /// [target] gets: Your picture is not sent to paired stage screens in
  /// phase 1, which show Midnight instead.
  String backgroundFor(LyricTarget target, KindLook kind) {
    final bg = kind.background;
    if (bg.startsWith('custom:') &&
        (target == LyricTarget.stage || pictureBytes == null)) {
      return lyricPictureStandIn;
    }
    if (bg.startsWith('photo:') && !lyricPhotoIds.contains(bg.substring(6))) {
      return lyricPictureStandIn;
    }
    return bg;
  }

  /// Where on the item the screens are, for the key that tells a screen
  /// the slide changed.
  String get _position {
    final o = _out;
    return o == null
        ? '${index ?? -1}'
        : 'out${o.verse.chapter}:${o.verse.verse}:${o.part}';
  }

  /// The `lyrics` field for [target]'s picture, or null when nothing is
  /// showing. Only screens whose group shows Slides get it; older screens
  /// ignore it and keep showing the countdown.
  Json? field(LyricTarget target) {
    if (!app.ready || !showing) return null;
    final s = app.state.session, now = app.now;
    final slide = this.slide;
    // The look of what is showing (under Black, of the slide Black hides),
    // resolved here: every screen, of any version, is sent the background,
    // Dim, size, Align, shadow and band it draws, and never needs to know
    // which kind it is.
    final k = look.forSlide(item, slide);
    final band = _black ? null : bandField(target, item!, slide);
    final credit = _black ? null : creditField(item!, slide);
    final green = k.usesBand && look.bandOnGreen && target.keysBand;
    return slideField(
      target,
      kindLook: k,
      key: '$_itemId:$_position:$_black',
      kind: _black ? null : screenKind(item!, slide),
      slide: _black ? null : slide,
      band: band,
      credit: credit,
      green: green,
      video: shownVideo,
      // A small countdown on the slide while a service runs.
      chip: look.chip && s.active && !(green && (band != null || _black))
          ? (
              text: s.overtime(now) > 0
                  ? '+${formatTime(s.overtime(now))}'
                  : s.formatted(now),
              over: s.overtime(now) > 0,
            )
          : null,
    );
  }

  /// The picture field of [slide] (a [kind] the screens are told), or of
  /// Black when [slide] is null, for [target], drawn with [kindLook], the look
  /// [LyricsLook.forSlide] resolves for it: the one way a slide is drawn,
  /// for a slide put up and for a slide of the pre-service loop alike.
  /// [band] and [credit] are the bottom band and the copyright line;
  /// [video] plays on the screens that play it; [chip] is the small
  /// countdown in the corner.
  Json slideField(
    LyricTarget target, {
    required KindLook kindLook,
    required String key,
    required String? kind,
    required LyricSlide? slide,
    Json? band,
    String? credit,
    bool green = false,
    SlideVideo? video,
    ({String text, bool over})? chip,
    bool mute = false,
  }) {
    final black = slide == null;
    final bg = backgroundFor(target, kindLook);
    return {
      'v': 1,
      'key': key,
      if (black)
        'black': true
      else ...{
        'kind': kind,
        ...slide.toJson(),
        'band': ?band,
        'credit': ?credit,
      },
      // Black is plain green too, where the band is: the mixer then shows
      // the camera alone.
      if (black && green) 'blackGreen': true,
      // A slide made in the slide editor may choose its own background (a
      // drawn one, which every screen has) and where its words sit across.
      'bg': slide?.bg ?? bg,
      if (target == LyricTarget.second &&
          bg.startsWith('custom:') &&
          picturePath != null &&
          (black || slide.bg == null))
        'picture': picturePath,
      // This computer's second screen reads the picture's files by path;
      // paired and web screens are sent a turned or cropped picture as
      // the copy of the part that shows.
      if (!black && slide.pic != null) 'pic': _picFor(slide.pic!, target),
      // And plays a video from its file; every other screen draws its
      // first frame, which is the picture.
      if (target == LyricTarget.second && video != null)
        'vid': ?_vidFor(video, standby: false, mute: mute),
      'dim': kindLook.dim,
      'size': kindLook.size,
      'align': slide?.align ?? kindLook.align,
      'motion': look.moving,
      'shadow': kindLook.shadow,
      if (chip != null) ...{'chip': chip.text, 'chipOver': chip.over},
    };
  }

  /// The `credit` of [slide]'s picture: the copyright line, on the first
  /// slide of a song only, and only where Church profile says to show it.
  /// A screen that does not know it shows the slide as before.
  String? creditField(LyricItem item, LyricSlide? slide) {
    if (!app.state.showCopyright || slide == null || slide.pic != null) {
      return null;
    }
    if (_out != null || index != 0 || screenKind(item, slide) != 'song') {
      return null;
    }
    return copyrightLine(item, app.state.ccliLicence);
  }

  /// The `band` of [slide]'s picture for [target], or null where the words
  /// go across the screen: the band is not in use, or [slide] is not verse
  /// words (a sermon or announcement layout, a picture). A screen that does
  /// not know it draws the words across the screen, as before.
  ///
  /// `h` and `lines` are the band's shape, `op` its panel's opacity, `ref`
  /// and `sub` the two lines at its left, and `green` that it is drawn on
  /// plain green, for a video mixer (only this computer's second screen).
  Json? bandField(LyricTarget target, LyricItem item, LyricSlide? slide) {
    final k = look.forSlide(item, slide);
    if (!k.usesBand || slide == null || slide.pic != null) return null;
    final kind = screenKind(item, slide);
    if (kind != 'song' && kind != 'scripture') return null;
    final shape = k.band;
    final ref = bandReference(slide, item.title, song: kind == 'song');
    return {
      'h': shape.height,
      'lines': shape.lines,
      'op': k.bandOpacity,
      if (look.bandOnGreen && target.keysBand) 'green': true,
      'ref': ref.ref,
      'sub': ref.sub,
    };
  }

  /// The `pic` field of [pic] for [target]. This computer's screens turn
  /// and crop the picture as they draw it, and the second screen (another
  /// copy of the app on this computer) is also told where the files are.
  /// Paired phones and web screens, which may be of a version from before
  /// crops, are sent a turned or cropped picture as the copy of the part
  /// that shows ([SlidePicture.shownJson]), made once when it was cropped:
  /// they draw it as any picture, so every version shows it as it is.
  Json _picFor(SlidePicture pic, LyricTarget target) {
    if (target != LyricTarget.second && pic.cropped) {
      pictures.noteShown(pic);
      return pic.shownJson();
    }
    return {
      ...pic.toJson(),
      if (target == LyricTarget.second) ...pictures.paths(pic),
    };
  }

  /// The most of the church logo's picture data a paired screen is sent in
  /// each picture (the pairing message holds half a megabyte): a bigger
  /// logo shows the church name there instead.
  static const _logoSendLimit = 150000;

  /// The `standby` field for [target]'s picture: what its screens show
  /// after Clear or Panic, or null when they are not on a standby screen
  /// or it is Countdown (which is the group's own countdown, so the
  /// picture is exactly what older screens get). It carries the slide look
  /// (background, dim, size and motion), so a standby screen sits on the
  /// same background as the slides. Web screens get the logo by address,
  /// not in the picture.
  Json? standbyField(LyricTarget target) {
    if (!app.ready || !standingBy) return null;
    final kind = standbyKind;
    if (kind == 'countdown') return null;
    // Standby and Panic are the room's everyday look: the Songs look.
    final k = look.of(LookKind.songs);
    final bg = backgroundFor(target, k);
    final logo = app.state.churchLogo;
    final picture = kind == 'picture' ? look.standbyPicture : null;
    return {
      'v': 1,
      // The Standby picture goes as Welcome with the picture: a screen of a
      // version from before pictures shows Welcome, never an empty screen.
      'kind': kind == 'picture' ? 'welcome' : kind,
      if (picture != null) 'pic': _picFor(picture, target),
      // The Standby video, on a loop with no sound, on this computer's
      // screens that play it.
      if (picture != null &&
          target == LyricTarget.second &&
          look.standbyVideo != null)
        'vid': ?_vidFor(look.standbyVideo!, standby: true),
      'church': app.state.churchName.trim(),
      if (kind == 'sermon') 'sermon': sermonLine,
      if (kind == 'clock')
        'clock': stageClockText(app.now.wall, app.state.clockFormat),
      if (kind == 'logo' &&
          logo.isNotEmpty &&
          (target != LyricTarget.stage || logo.length <= _logoSendLimit))
        'logo': logo,
      'bg': bg,
      if (target == LyricTarget.second &&
          bg.startsWith('custom:') &&
          picturePath != null)
        'picture': picturePath,
      'dim': k.dim,
      'size': k.size,
      'align': k.align,
      'motion': look.moving,
      'shadow': k.shadow,
    };
  }

  /// What the panel's preview shows when the screens are on a standby
  /// screen, as the second screen gets it. Null for Countdown, which the
  /// preview draws as the group's countdown.
  Json? previewStandby() =>
      standbyField(LyricTarget.second)?..remove('picture');

  /// What the panel's preview shows: the slide as the second screen
  /// gets it, whichever groups show slides, so the operator always sees
  /// it.
  Json? previewField() => field(LyricTarget.second)?..remove('picture');

  /// What the panel's preview shows while the pre-service loop shows, as
  /// the second screen gets it, whichever groups show it. A video's first
  /// frame: the preview never plays one.
  Json? previewLoop() => loop.field(LyricTarget.second)
    ?..remove('picture')
    ..remove('vid');

  /// The `confidence` field for a group showing Slides and timer: the
  /// words of the slide on the screens and the label and first line of
  /// the next one. Null with no slide, and while Black is on (the
  /// confidence monitor then shows the countdown).
  Json? confidenceField() {
    if (!app.ready || _black) return null;
    final slide = this.slide, item = this.item;
    if (slide == null || item == null) return null;
    final next = nextSlide;
    String firstLine(LyricSlide s) {
      for (final line in [s.title, ...s.text.split('\n')]) {
        final t = line.trim();
        if (t.isNotEmpty) return t;
      }
      return '';
    }

    final notes = stageNotes;
    return {
      'v': 1,
      'key': '$_itemId:$_position',
      'kind': screenKind(item, slide),
      // The stage notes, for the people on stage only: this group faces
      // them. An older screen ignores the field.
      if (notes.item.isNotEmpty || notes.slide.isNotEmpty)
        'notes': {
          if (notes.item.isNotEmpty) 'item': notes.item,
          if (notes.slide.isNotEmpty) 'slide': notes.slide,
        },
      ...slide.toJson()
        ..remove('deck')
        ..remove('pic'),
      // The time of day, for the monitor's time while no service runs.
      'clock': stageClockText(app.now.wall, app.state.clockFormat),
      // What comes next: on points shown one at a time, the point that
      // appears.
      if (next != null)
        'next': {
          'label': next.label,
          'line': next.lead.isNotEmpty ? next.lead : firstLine(next),
        },
    };
  }

  // ---- Saving --------------------------------------------------------------

  /// Saves after any save already under way, so a change made just after
  /// putting a slide up (which notes the song as used) is never dropped.
  Future<bool> _commit(void Function(AppState draft, Stamp at) change) async {
    for (var i = 0; i < 50 && app.busy; i++) {
      await (app.pendingWrite ??
          Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    return app.commit(change);
  }

  /// Today's plan as it is, saved on this device only. Changes made while a
  /// save is under way are saved after it, newest last, so the plan kept is
  /// always the latest.
  TodaysPlanData? _planToKeep;
  bool _planDirty = false, _keepingPlan = false;
  Future<void> keepPlan(TodaysPlanData? plan) async {
    _planToKeep = plan;
    _planDirty = true;
    if (_keepingPlan) return;
    _keepingPlan = true;
    try {
      while (_planDirty) {
        _planDirty = false;
        final next = _planToKeep;
        await _commit((draft, _) => draft.todaysPlan = next);
      }
    } finally {
      _keepingPlan = false;
    }
  }

  Future<bool> setLook(LyricsLook next) async {
    if (jsonEncode(next.toJson()) == jsonEncode(look.toJson())) return true;
    // The band, its height and its lines cut songs into other slides: the
    // slide on the screens is kept as the part of the song it is in. Only a
    // change to the look of what is showing cuts it again (a change to the
    // Bible look leaves a song where it is).
    final shown = item;
    final cuts =
        shown != null && next.cutModeFor(shown) != look.cutModeFor(shown);
    final place = cuts ? _sectionPlace() : null;
    final saved = await _commit(
      (draft, _) => draft.lyrics = draft.lyrics.withLook(next),
    );
    if (saved) {
      if (cuts) {
        _keepSection(place);
        // A verse beyond the passage was split for the old cut: back to
        // the passage's own slide, which is kept by its verse.
        _out = null;
      }
      _changed();
    }
    return saved;
  }

  static final _continued = RegExp(r' \((\d+)\)$');

  /// Whether a slide called [label] is the first piece of its part (a
  /// part that the band cut in two is "Verse 1 (1)" and "Verse 1 (2)").
  static bool _startsPart(String label) {
    final m = _continued.firstMatch(label);
    return m == null || m[1] == '1';
  }

  /// Where the screens are in a song or pasted words, as which part it is
  /// and how many parts of that name came before, for keeping the place
  /// when the cut changes (null for a passage, which keeps its verse).
  ({String base, int time})? _sectionPlace() {
    final i = item, at = index;
    if (i == null || at == null || passageOf(i) != null) return null;
    final slides = slidesOf(i);
    final base = slides[at].label.replaceFirst(_continued, '');
    var time = -1;
    for (var n = 0; n <= at; n++) {
      if (slides[n].label.replaceFirst(_continued, '') == base &&
          _startsPart(slides[n].label)) {
        time++;
      }
    }
    return (base: base, time: math.max(0, time));
  }

  void _keepSection(({String base, int time})? place) {
    final i = item;
    if (place == null || i == null) return;
    final slides = slidesOf(i);
    if (slides.isEmpty) return;
    var time = -1;
    for (var n = 0; n < slides.length; n++) {
      if (slides[n].label.replaceFirst(_continued, '') != place.base ||
          !_startsPart(slides[n].label)) {
        continue;
      }
      if (++time == place.time) {
        _index = n;
        return;
      }
    }
    _index = (_index ?? 0).clamp(0, slides.length - 1);
  }

  /// Saves [item], new or edited; false with [AppController.error] set
  /// when it cannot be. The version it replaces is kept as an earlier
  /// version (see [LyricHistory]). An item on the screens changes there
  /// only now, and keeps its place: the same slide of the same section
  /// where the song still has it, else the slide at the same number.
  Future<bool> save(LyricItem item) async {
    final before = library.byId(item.id);
    final place = _placeOf(item.id);
    final saved = await _commit((draft, at) {
      draft.lyrics = draft.lyrics.saved(item.copyWith(updated: at.wall));
      if (before != null && !before.sameAs(item)) {
        draft.lyricHistory = draft.lyricHistory.recorded(before);
      }
    });
    if (saved) {
      _keepPlace(place);
      libraryChanged();
      _changed();
    }
    return saved;
  }

  /// Where on [id] the screens are, as a section and which time it plays,
  /// for keeping the place through an edit. Null when it is not showing or
  /// is a passage (which keeps its verse, see [anchor]).
  ({String label, int time, int index})? _placeOf(String id) {
    final i = item, at = index;
    if (_itemId != id || i == null || at == null || passageOf(i) != null) {
      return null;
    }
    final slides = slidesOf(i);
    final label = slides[at].label;
    var time = 0;
    for (var n = 0; n < at; n++) {
      if (slides[n].label == label) time++;
    }
    return (label: label, time: time, index: at);
  }

  void _keepPlace(({String label, int time, int index})? place) {
    final i = item;
    if (place == null || i == null) return;
    final slides = slidesOf(i);
    if (slides.isEmpty) return;
    var time = 0;
    for (var n = 0; n < slides.length; n++) {
      if (slides[n].label != place.label) continue;
      if (time++ == place.time) {
        _index = n;
        return;
      }
    }
    _index = place.index.clamp(0, slides.length - 1);
  }

  Future<bool> delete(String id) async {
    final saved = await _commit(
      (draft, _) => draft.lyrics = draft.lyrics.without(id),
    );
    if (saved) {
      libraryChanged();
      _changed();
    }
    return saved;
  }

  // ---- Changing many at once, and Undo -----------------------------------------

  /// What Undo can take back, newest last.
  final List<LibraryUndo> _undo = [];
  static const _undoLimit = 20;

  bool get canUndo => _undo.isNotEmpty;

  /// What Undo would take back now, in a few words.
  String? get undoWhat => _undo.isEmpty ? null : _undo.last.what;

  /// Keeps [step] for Undo without changing the library (Add to plan,
  /// whose Undo only takes the plan back).
  void keepUndo(LibraryUndo step) {
    _undo.add(step);
    if (_undo.length > _undoLimit) _undo.removeAt(0);
  }

  /// Changes the library in one save ([change] is given the library as it
  /// is and returns it changed) and keeps [undo] for Undo. Earlier
  /// versions are kept of every item it replaces or removes. False with
  /// [AppController.error] set when it cannot be saved.
  Future<bool> changeLibrary(
    LyricsLibrary Function(LyricsLibrary now) change, {
    LibraryUndo? undo,
  }) async {
    final saved = await _commit((draft, _) {
      final before = draft.lyrics;
      final after = change(before);
      var history = draft.lyricHistory;
      for (final old in before.items) {
        final now = after.byId(old.id);
        if (now != null && !identical(now, old) && !now.sameAs(old)) {
          history = history.recorded(old);
        }
      }
      draft.lyrics = after;
      draft.lyricHistory = history;
    });
    if (saved) {
      if (undo != null) {
        _undo.add(undo);
        if (_undo.length > _undoLimit) _undo.removeAt(0);
      }
      libraryChanged();
      _changed();
    }
    return saved;
  }

  /// Takes back [step] (the snack bar's Undo), or the newest change when
  /// null (Ctrl+Z). Returns what was undone, or null when there was
  /// nothing or it could not be saved.
  Future<String?> undo([LibraryUndo? step]) async {
    final s = step ?? (_undo.isEmpty ? null : _undo.last);
    if (s == null || !_undo.remove(s)) return null;
    if (s.libraryUnchanged) {
      s.also?.call();
      return s.what;
    }
    final saved = await _commit(
      (draft, _) => draft.lyrics = s.revert(draft.lyrics),
    );
    if (!saved) {
      _undo.add(s);
      return null;
    }
    s.also?.call();
    libraryChanged();
    _changed();
    return s.what;
  }

  // ---- Your picture --------------------------------------------------------

  /// Reads Your picture from this device, if one was kept.
  Future<void> loadPicture() async {
    // The picture files: where they are, and those nothing shows any more
    // removed (not after a saved state that could not be read, which may
    // name them still).
    await pictures.load(
      keep: app.corrupt
          ? null
          : {
              ...library.pictureIds,
              ...app.state.lyricHistory.pictureIds,
              // The copies of the part that shows of turned or cropped
              // pictures.
              for (final p in library.croppedPictures) p.shownId,
              ...app.state.lyricHistory.shownPictureIds,
            },
    );
    // Those copies not here yet (a library restored or carried from
    // another device) are made once now, in the background.
    unawaited(pictures.makeShownAll(library.croppedPictures));
    await videos.load(
      keep: app.corrupt
          ? null
          : {...library.videoIds, ...app.state.lyricHistory.videoIds},
    );
    try {
      final bytes = await app.port.loadLyricPicture();
      pictureBytes = LyricPictureSource.bytes = bytes;
      picturePath = bytes == null ? null : await app.port.lyricPicturePath();
    } catch (_) {
      pictureBytes = null;
      picturePath = null;
    }
  }

  /// Picks a picture, keeps it on this device and makes it [kind]'s
  /// background. Returns false when nothing was picked or it failed.
  ///
  /// Your picture is one file on this device: a look of the other kind that
  /// shows it is given the new name too, so every screen sees the new one.
  Future<bool> pickPicture([LookKind kind = LookKind.songs]) async {
    final picked = await app.port.pickChurchPhoto();
    if (picked == null) return false;
    final bytes = base64Decode(picked);
    await app.port.saveLyricPicture(bytes);
    pictureBytes = LyricPictureSource.bytes = bytes;
    picturePath = await app.port.lyricPicturePath();
    // A new name each time, so every screen sees it is a new picture.
    var hash = 0;
    for (var i = 0; i < bytes.length; i += 97) {
      hash = (hash * 31 + bytes[i]) & 0x7fffffff;
    }
    final name =
        'custom:${hash.toRadixString(36)}${bytes.length.toRadixString(36)}';
    KindLook named(KindLook k) => k.copyWith(background: name);
    KindLook follow(KindLook k) =>
        k.background.startsWith('custom:') ? named(k) : k;
    final next = look.withKind(kind, named(look.of(kind)));
    final bible = next.bible;
    return setLook(
      next.copyWith(
        songs: follow(next.songs),
        bible: bible == null ? null : follow(bible),
      ),
    );
  }
}
