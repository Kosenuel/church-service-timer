import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/lyric_backgrounds.dart';
import 'package:church_service_timer/lyrics/lyric_photos.dart';
import 'package:church_service_timer/lyrics/scripture_memory.dart';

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
  stage,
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
  /// the Ready tray sends. Kept in memory with the rest of what is showing.
  LyricItem? _transient;

  /// Your picture, once read, for the screens drawn in this app.
  Uint8List? pictureBytes;

  /// Where Your picture is kept on this device, for the second screen.
  String? picturePath;

  LyricsLibrary get library => app.state.lyrics;
  LyricsLook get look => library.look;

  /// The item whose slide is on the screens, if any.
  LyricItem? get item => _find(_itemId);

  LyricItem? _find(String? id) =>
      library.byId(id) ??
      (id != null && _transient?.id == id ? _transient : null);

  /// The slides of [i] as Verses per slide cuts them.
  List<LyricSlide> slidesOf(LyricItem i) => i.slidesFor(look.versesPerSlide);

  /// The looked-up passage of the bundled Bible [i] is, cut as Verses per
  /// slide says, or null for anything else.
  ScripturePassage? passageOf(LyricItem? i) =>
      i?.passageFor(look.versesPerSlide);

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

  /// Whether a slide or Black is on at least one screen: showing, and a
  /// group with a screen in it shows slides. This is the job the screen is
  /// kept awake for.
  bool get onScreens => showing && app.screens.slidesReachAScreen;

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
    return at != null && at + 1 < slides.length ? slides[at + 1] : null;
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
    app.notifyChanged();
    unawaited(app.pairing.publish());
    // Lyrics on a screen are the job the screen is held awake for.
    unawaited(app.syncScreenAwake());
  }

  /// Puts slide [slideIndex] of a passage that is not in the library on
  /// the ticked screens, exactly as [show] does for a library item.
  void showTransient(
    LyricItem passage, [
    int slideIndex = 0,
    ({int chapter, int verse, int part})? keeping,
  ]) {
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
  }

  /// Puts slide [slideIndex] of [id] on the ticked screens.
  void show(String id, int slideIndex) {
    final i = _find(id);
    if (i == null || slideIndex < 0 || slideIndex >= slidesOf(i).length) {
      return;
    }
    final fresh = id != _itemId;
    _itemId = id;
    _index = slideIndex;
    _out = null;
    final passage = passageOf(i);
    _anchor = passage?.anchorOf(slideIndex);
    // Stepping past the passage needs the Bible: have it read by then.
    if (passage != null) _bible(passage);
    _black = false;
    _changed();
    // A saved passage of the bundled Bible put on the screens is one of
    // the passages sent lately (see [ScriptureMemory]); one from Ready is
    // noted when Ready sends it.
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

  void _step(int by, String? selected) {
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
    show(i.id, (current! + by).clamp(0, slidesOf(i).length - 1));
  }

  /// Takes lyrics off every screen: each goes back to what it shows
  /// without them.
  void clear() {
    if (!showing && _itemId == null) return;
    _itemId = null;
    _index = null;
    _anchor = null;
    _out = null;
    _black = false;
    _changed();
  }

  /// Black on the ticked screens; again brings the slide back.
  void toggleBlack() {
    _black = !_black;
    _changed();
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
    }
  }

  // ---- What screens get --------------------------------------------------

  /// The background [target] gets: Your picture is not sent to paired
  /// stage screens in phase 1, which show Midnight instead.
  String backgroundFor(LyricTarget target) {
    final bg = look.background;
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
    final bg = backgroundFor(target);
    final slide = this.slide;
    return {
      'v': 1,
      'key': '$_itemId:$_position:$_black',
      if (_black)
        'black': true
      else ...{
        'kind': item!.kind,
        ...slide!.toJson(),
      },
      'bg': bg,
      if (target == LyricTarget.second &&
          bg.startsWith('custom:') &&
          picturePath != null)
        'picture': picturePath,
      'dim': look.dim,
      'size': look.size,
      'align': look.align,
      'motion': look.moving,
      // A small countdown on the slide while a service runs.
      if (look.chip && s.active) ...{
        'chip': s.overtime(now) > 0
            ? '+${formatTime(s.overtime(now))}'
            : s.formatted(now),
        'chipOver': s.overtime(now) > 0,
      },
    };
  }

  /// What the panel's preview shows: the slide as the second screen
  /// gets it, whichever groups show slides, so the operator always sees
  /// it.
  Json? previewField() => field(LyricTarget.second)?..remove('picture');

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

    return {
      'v': 1,
      'key': '$_itemId:$_position',
      'kind': item.kind,
      ...slide.toJson(),
      // The time of day, for the monitor's time while no service runs.
      'clock': stageClockText(app.now.wall, app.state.clockFormat),
      if (next != null) 'next': {'label': next.label, 'line': firstLine(next)},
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

  Future<bool> setLook(LyricsLook next) async {
    if (jsonEncode(next.toJson()) == jsonEncode(look.toJson())) return true;
    final saved = await _commit(
      (draft, _) => draft.lyrics = draft.lyrics.withLook(next),
    );
    if (saved) _changed();
    return saved;
  }

  /// Saves [item], new or edited; false with [AppController.error] set
  /// when it cannot be.
  Future<bool> save(LyricItem item) async {
    final saved = await _commit((draft, at) {
      draft.lyrics = draft.lyrics.saved(item.copyWith(updated: at.wall));
    });
    if (saved) {
      libraryChanged();
      _changed();
    }
    return saved;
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

  // ---- Your picture --------------------------------------------------------

  /// Reads Your picture from this device, if one was kept.
  Future<void> loadPicture() async {
    try {
      final bytes = await app.port.loadLyricPicture();
      pictureBytes = LyricPictureSource.bytes = bytes;
      picturePath = bytes == null ? null : await app.port.lyricPicturePath();
    } catch (_) {
      pictureBytes = null;
      picturePath = null;
    }
  }

  /// Picks a picture, keeps it on this device and makes it the
  /// background. Returns false when nothing was picked or it failed.
  Future<bool> pickPicture() async {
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
    return setLook(
      look.copyWith(
        background:
            'custom:${hash.toRadixString(36)}${bytes.length.toRadixString(36)}',
      ),
    );
  }
}
