/// Song words, Bible verses and announcements for the screens: the saved
/// library, how words become slides, and the look of the slides. See
/// docs/LYRICS-DESIGN.md.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:church_service_timer/domain/domain.dart';

export 'package:church_service_timer/domain/slide_deck.dart';

/// The kinds of thing the library keeps. A `sermon` is slides made in the
/// slide editor. A `set` (0.40) was a named list of Bible passages kept
/// together; one is read as a sermon of Bible passage slides, and such a
/// sermon is saved as a set again (see [LyricItem.setShaped]). A `picture`
/// (0.41) is one picture shown full screen (see [SlidePicture]).
const lyricKinds = {'song', 'scripture', 'announcement', 'sermon', 'picture'};

/// The Library's tabs on the Slides page: one kind each, or all of them.
const slidesTabs = {
  'song',
  'scripture',
  'announcement',
  'sermon',
  'picture',
  'all',
};

/// The Slides page's rows that fold open: the background picker, the
/// look of the words and the Standby screens.
const slidesFoldRows = {'background', 'look', 'standby'};

/// What the screens showing Slides show after Clear, in the order the
/// Standby row lists them. Countdown is what they showed before Standby
/// existed (the group's own timer), so it is the choice nothing saved
/// reads as.
const standbyChoices = {
  'logo': 'Logo',
  'welcome': 'Welcome',
  'clock': 'Clock',
  'countdown': 'Countdown',
  'sermon': 'Sermon title',
  'picture': 'Picture or video',
};

/// What Panic can show, in the order the choosers list them. Automatic is
/// today's order (the logo if there is one, else the sermon title if one
/// is typed, else Welcome) and is what nothing saved reads as. Black puts
/// the screens to black, as the Black button does. Picture shows the
/// Standby picture ([LyricsLook.standbyPicture]).
const panicChoices = {
  'auto': 'Automatic',
  'logo': 'Logo',
  'sermon': 'Sermon title',
  'welcome': 'Welcome',
  'clock': 'Clock',
  'black': 'Black',
  'picture': 'Picture or video',
};

/// The longest sermon title the Standby row takes.
const standbyTitleLimit = 100;

/// The most items the library keeps, and the longest words one may have,
/// so the saved state stays quick to save on every change. A church with a
/// thousand songs has room to spare.
const lyricLibraryLimit = 2000;
const lyricWordsLimit = 12000;
const lyricTitleLimit = 80;

/// Tags: at most this many on an item, each a short word or two.
const lyricTagsLimit = 12;
const lyricTagLength = 24;

/// A song's sections and its order of play, and a set's passages.
const lyricSectionsLimit = 40;

/// A song's CCLI song number: digits, at most this many.
const lyricCcliDigits = 12;

/// A song's copyright line, in characters.
const lyricCopyrightLimit = 200;
const lyricSectionNameLength = 30;
const lyricOrderLimit = 100;
const lyricSetLimit = 30;

/// Lines on a slide: as typed, or at most this many.
const lyricLinesChoices = {0, 2, 3, 4};

/// What one slide shows.
class LyricSlide {
  /// Its name on the operator's slide card: Verse 1, Chorus, Slide 3,
  /// John 3:16-17. Never shown on the screens.
  final String label;

  /// The words, one typed line to a line.
  final String text;

  /// Under the words of a Bible slide: "John 3:16 · KJV".
  final String reference;

  /// An announcement's title and its date, time or place line.
  final String title, detail;

  /// For a slide of a looked-up Bible passage, the footer in two parts:
  /// [passage] is what was asked for ("Zechariah 1:9-10 · KJV") and
  /// [shown] what is showing ("verses 9-10", "verse 11"). A screen that
  /// has them draws one on each side; an older screen draws [reference],
  /// which names the verses showing, so it is never wrong.
  final String passage, shown;

  /// Whether it is a verse after or before the passage that was asked for.
  final bool beyond;

  /// For a slide made in the slide editor: the kind a screen is told it
  /// is (`announcement`, or `scripture` for a Bible passage), whatever the
  /// item's kind; empty for every other slide.
  final String kind;

  /// The background and where the words sit across chosen for this slide
  /// (in the slide editor), or null for the Slides page's.
  final String? bg, align;

  /// The speaker's name, small at the top left of a sermon's slides.
  final String corner;

  /// How a screen that knows the slide editor's layouts draws it (see
  /// [deckScreenSlides]); null for every other slide. A screen that does
  /// not know it draws [title], [text] and [detail] as an announcement.
  final Json? deck;

  /// For points shown one at a time: which step this is (0, the heading
  /// alone) of how many. Every other slide is step 0 of 1.
  final int step, steps;

  /// What this step shows that the one before did not (the point that
  /// appears), for what comes next on Slides and timer.
  final String lead;

  /// The picture it shows (a picture of the Library, or a Picture with
  /// caption slide), as the `pic` field every screen is sent; null for
  /// every other slide. A screen that does not know it, or has not got the
  /// file, draws the words ([title], [text]) instead.
  final SlidePicture? pic;

  /// The video it plays (a picture of the Library that is a video), whose
  /// first frame is [pic]. Not part of [toJson]: only the screens that play
  /// it are sent it (see `LyricsController.field`); every other screen
  /// draws [pic], or the words.
  final SlideVideo? vid;
  const LyricSlide({
    required this.label,
    this.text = '',
    this.reference = '',
    this.title = '',
    this.detail = '',
    this.passage = '',
    this.shown = '',
    this.beyond = false,
    this.kind = '',
    this.bg,
    this.align,
    this.corner = '',
    this.deck,
    this.step = 0,
    this.steps = 1,
    this.lead = '',
    this.pic,
    this.vid,
  });

  LyricSlide copyWith({
    String? label,
    String? text,
    String? shown,
    String? kind,
    String? bg,
    String? align,
    String? corner,
  }) => LyricSlide(
    label: label ?? this.label,
    text: text ?? this.text,
    reference: reference,
    title: title,
    detail: detail,
    passage: passage,
    shown: shown ?? this.shown,
    beyond: beyond,
    kind: kind ?? this.kind,
    bg: bg ?? this.bg,
    align: align ?? this.align,
    corner: corner ?? this.corner,
    deck: deck,
    step: step,
    steps: steps,
    lead: lead,
    pic: pic,
    vid: vid,
  );

  /// Every field is optional on the wire: a screen that does not know one
  /// leaves it out.
  Json toJson() => {
    'label': label,
    'text': text,
    if (reference.isNotEmpty) 'reference': reference,
    if (title.isNotEmpty) 'title': title,
    if (detail.isNotEmpty) 'detail': detail,
    if (passage.isNotEmpty && shown.isNotEmpty) ...{
      'passage': passage,
      'shown': shown,
    },
    if (beyond) 'beyond': true,
    if (corner.isNotEmpty) 'corner': corner,
    if (deck != null) 'deck': deck,
    if (pic != null) 'pic': pic!.toJson(),
  };

  /// What the operator's search and the slide cards read.
  String get plain =>
      [title, text, detail].where((s) => s.isNotEmpty).join('\n');
}

/// One verse of a looked-up reading: chapter, verse and its words.
class LyricVerse {
  final int chapter, verse;
  final String text;
  const LyricVerse(this.chapter, this.verse, this.text);
  Json toJson() => {'c': chapter, 'v': verse, 't': text};
  factory LyricVerse.fromJson(Json j) {
    final c = j['c'], v = j['v'], t = j['t'];
    require(
      c is int && v is int && c > 0 && v > 0 && t is String && t.length <= 2000,
      'A saved Bible verse is not valid.',
    );
    return LyricVerse(c, v, t);
  }
}

/// A named part of a song (Verse 1, Chorus, Bridge), typed once and played
/// as often as the song's order of play says.
class LyricSection {
  final String name, words;
  const LyricSection(this.name, this.words);
  Json toJson() => {'name': name, if (words.isNotEmpty) 'words': words};
  factory LyricSection.fromJson(Json j) {
    final n = j['name'], w = j['words'] ?? '';
    require(n is String && w is String, 'A saved song section is not valid.');
    return LyricSection(n as String, w as String);
  }

  @override
  bool operator ==(Object other) =>
      other is LyricSection && other.name == name && other.words == words;
  @override
  int get hashCode => Object.hash(name, words);
}

/// Tags as typed in the item's editor ("hymn, Christmas"): trimmed, one
/// line each, the same tag only once whatever its capitals.
List<String> lyricTagsFrom(Iterable<String> raw) {
  final seen = <String>{};
  return [
    for (final t in raw)
      if (t.trim().replaceAll(RegExp(r'\s+'), ' ') case final tag
          when tag.isNotEmpty && seen.add(tag.toLowerCase()))
        tag,
  ];
}

/// Whether [day] is a day as the dates of an announcement are kept,
/// "2026-11-30".
bool lyricDayValid(String day) {
  if (!RegExp(r'^\d{4}-\d\d-\d\d$').hasMatch(day)) return false;
  final d = DateTime.tryParse(day);
  return d != null &&
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}' ==
          day;
}

/// A song, Bible verses, an announcement or a sermon in the library.
class LyricItem {
  final String id, kind, title;

  /// A song's words as typed, pasted verse text, or an announcement's body.
  final String words;

  /// For songs: 0 keeps each block as typed, 2 or 4 splits blocks into
  /// slides of that many lines.
  final int linesPerSlide;

  /// A song's writers as one optional credit line, shown in the list (and in
  /// the copyright line under its first slide when Church profile shows
  /// it); a sermon's speaker.
  final String by;

  /// A song's CCLI song number (digits only) and its copyright line, both
  /// optional. Kept from an import or typed in the editor; shown in the
  /// Library and the editor, and on the first slide of the song only when
  /// Church profile says to show them (see [copyrightLine]).
  final String ccli, copyright;

  /// For verses: the translation, `KJV` for looked-up verses, or what the
  /// operator typed for pasted text.
  final String version;

  /// For looked-up verses: the verses themselves, copied in so a saved
  /// reading never depends on a Bible file being there later.
  final List<LyricVerse> verses;

  /// An announcement's date, time or place line (one saved before the
  /// slide editor); a sermon's date or series.
  final String detail;

  /// When it was last saved (wall ms). When it was last on the screens
  /// is ordering state, kept by [LyricsLibrary.lastUsed], not here.
  final int updated;

  /// Free words to find and group items by ("hymn", "Christmas").
  final List<String> tags;

  /// Put away: kept, but out of the Library list until shown again.
  final bool archived;

  /// A song typed in named sections, played in [order]. With none, the
  /// song is its [words] as typed, as every song saved before sections.
  final List<LyricSection> sections;

  /// The order of play by section name ("Verse 1", "Chorus", "Verse 2",
  /// "Chorus"). Empty: the sections as they are listed.
  final List<String> order;

  /// An announcement's first and last day ("2026-11-30"), each optional.
  /// Outside them it is not yet due or expired: out of the Library list
  /// until shown, and still sendable.
  final String from, until;

  /// A set's passages, in order: Bible verses items of their own. Only
  /// while reading a saved set, which becomes a sermon (see [deck]).
  final List<LyricItem> passages;

  /// The slides of a sermon, or of an announcement made in the slide
  /// editor. An announcement saved before it has none and is its title,
  /// [words] and [detail] as one slide, exactly as before.
  final List<DeckSlide> deck;

  /// The look of every slide of [deck], under what a slide chooses for
  /// itself.
  final DeckLook deckLook;

  /// A sermon: the speaker's name small at the top left of every slide but
  /// a Title slide.
  final bool speakerOnSlides;

  /// An announcement: whether it moves on to its next slide by itself,
  /// every [seconds], and starts again after the last when [loop].
  final bool auto, loop;
  final int seconds;

  /// A picture (kind `picture`): the picture it shows full screen, and how
  /// it meets a screen of another shape. Null for every other kind.
  final SlidePicture? picture;

  /// A video (kind `picture`, whose [picture] is then its first frame):
  /// the file it plays and how. Null for a still picture and every other
  /// kind.
  final SlideVideo? video;

  LyricItem({
    required this.id,
    required this.kind,
    required this.title,
    this.words = '',
    this.linesPerSlide = 0,
    this.by = '',
    this.ccli = '',
    this.copyright = '',
    this.version = '',
    this.verses = const [],
    this.detail = '',
    this.updated = 0,
    this.tags = const [],
    this.archived = false,
    this.sections = const [],
    this.order = const [],
    this.from = '',
    this.until = '',
    this.passages = const [],
    this.deck = const [],
    this.deckLook = const DeckLook(),
    this.speakerOnSlides = false,
    this.auto = false,
    this.loop = false,
    this.seconds = deckSecondsDefault,
    this.picture,
    this.video,
  });

  /// Whether it was made in the slide editor: a sermon, or an announcement
  /// of slides.
  bool get isDeck => kind == 'sermon' || deck.isNotEmpty;

  /// Whether it is a sermon of nothing but Bible passages, with none of a
  /// sermon's own choices: what a set was. It is saved as a set, so an
  /// earlier version of the app reads it as one, and a library of sets
  /// saved before sermons is saved exactly as before.
  bool get setShaped =>
      kind == 'sermon' &&
      deck.isNotEmpty &&
      deck.length <= lyricSetLimit &&
      by.isEmpty &&
      detail.isEmpty &&
      !speakerOnSlides &&
      deckLook.isEmpty &&
      deck.every(
        (s) =>
            s.layout == 'verse' &&
            s.passage != null &&
            s.look.isEmpty &&
            !s.reveal &&
            s.ref == s.passage!.title &&
            s.keptFields.isEmpty &&
            s.heading.isEmpty &&
            s.sub.isEmpty,
      );

  /// Whether it holds what only the slide editor makes, which an earlier
  /// version of the app would not show or would lose: a sermon that is not
  /// a set, or an announcement of slides.
  bool get usesSlides =>
      (kind == 'sermon' && !setShaped) ||
      (kind == 'announcement' && deck.isNotEmpty);

  /// Whether it shows a picture (a picture of its own, or a Picture with
  /// caption slide that has one), which a version of the app from before
  /// pictures would lose.
  bool get usesPictures =>
      kind == 'picture' || deck.any((d) => d.picture != null);

  /// Whether it is a video, which a version of the app from before videos
  /// would show as a still picture, and lose.
  bool get usesVideos => video != null;

  /// The pictures it shows, by id.
  Iterable<String> get pictureIds => [
    if (picture != null) picture!.id,
    for (final d in deck)
      if (d.picture != null) d.picture!.id,
  ];

  /// The pictures it shows, with their turn and crop.
  Iterable<SlidePicture> get pictures => [
    ?picture,
    for (final d in deck) ?d.picture,
  ];

  /// Whether a picture it shows is turned or cropped, which a version of
  /// the app from before crops would show whole and lose.
  bool get usesCrops => pictures.any((p) => p.cropped);

  /// The section names in the order they play.
  List<String> get playOrder =>
      order.isNotEmpty ? order : [for (final s in sections) s.name];

  /// Whether it has a CCLI song number or a copyright line, which a version
  /// of the app from before them would lose on saving. Saved state and
  /// backups are then marked as newer (30 and 25), and a Library file 8.
  bool get usesSongDetails => ccli.isNotEmpty || copyright.isNotEmpty;

  /// Whether it holds anything an earlier version of the app does not
  /// know, so would lose if it saved the library again.
  bool get usesNewShape =>
      kind == 'sermon' ||
      usesSlides ||
      usesPictures ||
      usesVideos ||
      tags.isNotEmpty ||
      archived ||
      sections.isNotEmpty ||
      order.isNotEmpty ||
      from.isNotEmpty ||
      until.isNotEmpty ||
      !const {0, 2, 4}.contains(linesPerSlide);

  /// Where an announcement stands on [today] ("2026-11-30"): `later`
  /// before its first day, `expired` after its last, null while it is due
  /// (and for anything without dates).
  String? windowOn(String today) {
    if (from.isNotEmpty && today.compareTo(from) < 0) return 'later';
    if (until.isNotEmpty && today.compareTo(until) > 0) return 'expired';
    return null;
  }

  /// Whether the Library list leaves it out on [today] unless asked to
  /// show archived and expired items.
  bool hiddenOn(String today) => archived || windowOn(today) != null;

  void validate() {
    require(
      lyricKinds.contains(kind),
      'Choose a song, verses or an announcement.',
    );
    require(id.isNotEmpty && id.length <= 40, 'A saved item has no id.');
    require(title.trim().isNotEmpty, switch (kind) {
      'scripture' => 'Enter the reference, such as John 3:16.',
      'announcement' => 'Enter a title.',
      'sermon' => 'Enter the sermon title.',
      'picture' => 'Give the picture a name.',
      _ => 'Enter the song title.',
    });
    require(
      title.runes.length <= lyricTitleLimit && !title.contains('\n'),
      'Keep the title to one line of $lyricTitleLimit characters.',
    );
    require(
      words.length <= lyricWordsLimit,
      'Keep the words within $lyricWordsLimit characters.',
    );
    require(
      lyricLinesChoices.contains(linesPerSlide),
      'Choose As typed, 2, 3 or 4 lines.',
    );
    require(tags.length <= lyricTagsLimit, 'Keep it to $lyricTagsLimit tags.');
    for (final t in tags) {
      require(
        t.trim() == t &&
            t.isNotEmpty &&
            t.runes.length <= lyricTagLength &&
            !t.contains(RegExp('[\n,]')),
        'Keep each tag to a word or two, at most $lyricTagLength letters.',
      );
    }
    require(lyricTagsFrom(tags).length == tags.length, 'Each tag only once.');
    if (sections.isNotEmpty || order.isNotEmpty) {
      require(kind == 'song', 'Only a song has sections.');
      require(
        sections.length <= lyricSectionsLimit,
        'Keep it to $lyricSectionsLimit sections.',
      );
      final names = <String>{};
      for (final s in sections) {
        require(
          s.name.trim() == s.name &&
              s.name.isNotEmpty &&
              s.name.runes.length <= lyricSectionNameLength &&
              !s.name.contains('\n'),
          'Give each section a short name, such as Verse 1 or Chorus.',
        );
        require(
          names.add(s.name.toLowerCase()),
          'Two sections are called “${s.name}”. Give each its own name.',
        );
      }
      require(
        sections.fold(0, (n, s) => n + s.words.length) <= lyricWordsLimit,
        'Keep the words within $lyricWordsLimit characters.',
      );
      require(
        order.length <= lyricOrderLimit,
        'Keep the order of play to $lyricOrderLimit sections.',
      );
      for (final o in order) {
        require(
          names.contains(o.toLowerCase()),
          'The order of play names “$o”, which is not a section.',
        );
      }
    }
    if (from.isNotEmpty || until.isNotEmpty) {
      require(kind == 'announcement', 'Only an announcement has dates.');
      require(
        (from.isEmpty || lyricDayValid(from)) &&
            (until.isEmpty || lyricDayValid(until)),
        'Choose the dates again.',
      );
      require(
        from.isEmpty || until.isEmpty || from.compareTo(until) <= 0,
        'The last day is before the first. Choose the dates again.',
      );
    }
    require(passages.isEmpty, 'Only a set holds passages.');
    require(
      (kind == 'picture') == (picture != null),
      kind == 'picture' ? 'Choose a picture.' : 'Only a picture has one.',
    );
    picture?.validate();
    require(
      video == null || kind == 'picture',
      'Only a picture of the Library can be a video.',
    );
    // A video plays whole: its first frame is not turned or cropped.
    require(
      video == null || !(picture?.cropped ?? false),
      'A video cannot be turned or cropped.',
    );
    video?.validate();
    if (kind == 'sermon') {
      require(deck.isNotEmpty, 'A sermon needs at least one slide.');
    } else {
      require(
        deck.isEmpty || kind == 'announcement',
        'Only a sermon or an announcement has slides.',
      );
    }
    require(
      deck.length <= deckSlidesLimit,
      'Keep it to $deckSlidesLimit slides.',
    );
    for (var i = 0; i < deck.length; i++) {
      deck[i].validate(i + 1);
    }
    require(
      seconds >= deckSecondsLeast && seconds <= deckSecondsMost,
      'Choose between $deckSecondsLeast and $deckSecondsMost seconds a slide.',
    );
    require(
      by.runes.length <= 80 && !by.contains('\n'),
      'Keep the credit to one short line.',
    );
    require(
      ccli.isEmpty || kind == 'song',
      'Only a song has a CCLI number or a copyright line.',
    );
    require(
      ccli.isEmpty || RegExp('^\\d{1,$lyricCcliDigits}\$').hasMatch(ccli),
      'A CCLI song number is digits only, at most $lyricCcliDigits.',
    );
    require(
      copyright.runes.length <= lyricCopyrightLimit &&
          !copyright.contains('\n'),
      'Keep the copyright to one line of $lyricCopyrightLimit characters.',
    );
    require(
      version.runes.length <= 24 && !version.contains('\n'),
      'Keep the translation name short.',
    );
    require(
      detail.runes.length <= 120 && !detail.contains('\n'),
      'Keep the date, time or place to one line.',
    );
    require(verses.length <= 200, 'Choose at most 200 verses at a time.');
    require(slides.isNotEmpty, switch (kind) {
      'scripture' => 'Find the verses or paste their words.',
      'announcement' => 'Enter the title or the words.',
      _ => 'Type or paste the words.',
    });
    require(slides.length <= 200, 'Keep it to at most 200 slides.');
  }

  /// The slides it makes with the default Verses per slide (Fill the
  /// screen), worked out each time, never saved. See [slidesFor].
  late final List<LyricSlide> slides = _slidesFor('fill');

  /// How many slides it shows on the screens: continued slides counted,
  /// the steps of points shown one at a time not.
  int countFor(String mode) =>
      isDeck ? deckSlideCount(slidesFor(mode)) : slidesFor(mode).length;

  final _bySetting = <String, List<LyricSlide>>{};
  final _passages = <String, ScripturePassage?>{};

  /// The slides it makes with the Verses per slide choice [mode] (a key
  /// of [versesPerSlideChoices]): it only changes a looked-up passage of
  /// the bundled Bible; everything else makes the same slides.
  ///
  /// With the bottom band the mode carries the band's shape after it (see
  /// [cutModeOf]): songs and pasted Bible words are cut again to the band's
  /// lines, and so is every Bible passage, also inside a sermon. Every
  /// other slide of a sermon or announcement, and pictures, stay as they
  /// are: they are drawn full screen.
  List<LyricSlide> slidesFor(String mode) =>
      kind != 'scripture' && !isDeck && !mode.contains('@')
      ? slides
      : _bySetting[mode] ??= _slidesFor(mode);

  /// The passage this is, cut by [mode], or null when it is not a
  /// looked-up passage of the bundled Bible.
  ScripturePassage? passageFor(String mode) =>
      _passages.putIfAbsent(mode, () => ScripturePassage.of(this, mode));

  List<LyricSlide> _slidesFor(String mode) {
    final band = BandShape.ofMode(mode);
    final made = _slidesIn(mode);
    // A passage of the bundled Bible and a sermon's Bible slides were cut
    // to the band already; songs and pasted words are cut here.
    final cutAlready =
        isDeck || (kind == 'scripture' && passageFor(mode) != null);
    final words = kind != 'announcement' && kind != 'picture' && !isDeck;
    return band == null || cutAlready || !words ? made : bandSlides(made, band);
  }

  List<LyricSlide> _slidesIn(String mode) => switch (kind) {
    'scripture' => passageFor(mode)?.slides ?? scriptureSlides(this),
    // A sermon, or an announcement of slides: each slide as its layout
    // draws it, a Bible passage cut as it would be on its own.
    _ when isDeck => deckScreenSlides(this, mode),
    // A picture full screen. A screen that does not know pictures, or has
    // not got the file, draws its name as an announcement's title.
    // A video is its first frame there too, and plays where the screen
    // can play it.
    'picture' => [
      LyricSlide(
        label: video == null ? 'Picture' : 'Video',
        kind: 'announcement',
        title: lyricShownLine(title.trim()),
        pic: picture,
        vid: video,
      ),
    ],
    'announcement' => [
      if (title.trim().isNotEmpty || words.trim().isNotEmpty)
        LyricSlide(
          label: 'Announcement',
          title: lyricShownLine(title.trim()),
          text: lyricShownText(cleanLyricText(words)).trim(),
          detail: detail.trim(),
        ),
    ],
    _ when sections.isNotEmpty => songSectionSlides(
      sections,
      playOrder,
      linesPerSlide: linesPerSlide,
    ),
    _ => parseSongSlides(words, linesPerSlide: linesPerSlide),
  };

  /// The line under its title in the list: "John Newton · 4 slides". With
  /// [mode] a Bible passage counts its slides as that Verses per slide
  /// makes them.
  String summaryFor([String mode = 'fill']) {
    final n = countFor(mode);
    final count = n == 1 ? '1 slide' : '$n slides';
    return switch (kind) {
      'scripture' => '${version.isEmpty ? 'Bible verses' : version} · $count',
      'sermon' => [if (by.trim().isNotEmpty) by.trim(), count].join(' · '),
      'announcement' when deck.isNotEmpty =>
        auto ? '$count · moves on every $seconds s' : count,
      'announcement' => detail.isNotEmpty ? detail : 'Announcement',
      'picture' when video != null =>
        'Video · ${video!.length} · ${video!.checked}',
      'picture' => 'Picture · ${picture?.shape ?? 'picture'}',
      _ => by.isEmpty ? count : '$by · $count',
    };
  }

  String get summary => summaryFor();

  /// Everything a search looks in, in small letters, worked out once: the
  /// item never changes, so a library of a thousand songs is searched
  /// without lowering a thousand songs' words at every key.
  late final String searchText = [
    title,
    by,
    ccli,
    copyright,
    words,
    for (final s in sections) ...[s.name, s.words],
    for (final v in verses) v.text,
    ...tags,
    for (final p in passages) p.searchText,
    detail,
    for (final d in deck) d.searchText,
  ].join('\n').toLowerCase();

  /// Which pairs of letters (a to z, one after the other) its search text
  /// has, as bits, worked out once. A search first passes over every item
  /// that lacks one of the query's pairs, which is most of them once two or
  /// three letters are typed, and only reads the words of the rest.
  late final Uint32List letterPairs = lyricLetterPairs(searchText);

  /// Whether a search for [pairs] (see [lyricLetterPairs]) might find it.
  bool mayHave(Uint32List pairs) {
    for (var i = 0; i < pairs.length; i++) {
      final p = pairs[i];
      if (p != 0 && letterPairs[i] & p != p) return false;
    }
    return true;
  }

  /// The title in small letters, for sorting by name.
  late final String sortTitle = title.toLowerCase();

  /// Whether a search for [query] finds it, by its title, its words or a
  /// tag.
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return mayHave(lyricLetterPairs(q)) && searchText.contains(q);
  }

  /// Whether it has the tag [tag], whatever its capitals.
  bool hasTag(String tag) {
    final t = tag.toLowerCase();
    return tags.any((x) => x.toLowerCase() == t);
  }

  LyricItem copyWith({
    String? title,
    String? words,
    int? linesPerSlide,
    String? by,
    String? ccli,
    String? copyright,
    String? version,
    List<LyricVerse>? verses,
    String? detail,
    int? updated,
    String? id,
    List<String>? tags,
    bool? archived,
    List<LyricSection>? sections,
    List<String>? order,
    String? from,
    String? until,
    List<LyricItem>? passages,
    List<DeckSlide>? deck,
    DeckLook? deckLook,
    bool? speakerOnSlides,
    bool? auto,
    bool? loop,
    int? seconds,
    SlidePicture? picture,
    SlideVideo? video,
    bool clearVideo = false,
  }) => LyricItem(
    id: id ?? this.id,
    kind: kind,
    title: title ?? this.title,
    words: words ?? this.words,
    linesPerSlide: linesPerSlide ?? this.linesPerSlide,
    by: by ?? this.by,
    ccli: ccli ?? this.ccli,
    copyright: copyright ?? this.copyright,
    version: version ?? this.version,
    verses: verses ?? this.verses,
    detail: detail ?? this.detail,
    updated: updated ?? this.updated,
    tags: tags ?? this.tags,
    archived: archived ?? this.archived,
    sections: sections ?? this.sections,
    order: order ?? this.order,
    from: from ?? this.from,
    until: until ?? this.until,
    passages: passages ?? this.passages,
    deck: deck ?? this.deck,
    deckLook: deckLook ?? this.deckLook,
    speakerOnSlides: speakerOnSlides ?? this.speakerOnSlides,
    auto: auto ?? this.auto,
    loop: loop ?? this.loop,
    seconds: seconds ?? this.seconds,
    picture: picture ?? this.picture,
    video: clearVideo ? null : video ?? this.video,
  );

  /// Whether [other] holds the same thing, whatever its id and save time:
  /// a save that changed nothing is not kept as an earlier version.
  bool sameAs(LyricItem other) {
    final a = toJson()
      ..remove('id')
      ..remove('updated');
    final b = other.toJson()
      ..remove('id')
      ..remove('updated');
    return jsonEncode(a) == jsonEncode(b);
  }

  Json toJson() => setShaped
      ? {
          'id': id,
          'kind': 'set',
          'title': title,
          'updated': updated,
          if (tags.isNotEmpty) 'tags': tags,
          if (archived) 'archived': true,
          'passages': [
            for (final s in deck) s.passage!.toJson()..remove('updated'),
          ],
        }
      : _toJson();

  Json _toJson() => {
    'id': id,
    'kind': kind,
    'title': title,
    if (words.isNotEmpty) 'words': words,
    if (linesPerSlide != 0) 'linesPerSlide': linesPerSlide,
    if (by.isNotEmpty) 'by': by,
    if (ccli.isNotEmpty) 'ccli': ccli,
    if (copyright.isNotEmpty) 'copyright': copyright,
    if (version.isNotEmpty) 'version': version,
    if (verses.isNotEmpty) 'verses': [for (final v in verses) v.toJson()],
    if (detail.isNotEmpty) 'detail': detail,
    'updated': updated,
    // Each left out at its default, so an item that uses none of them is
    // saved exactly as before they existed.
    if (tags.isNotEmpty) 'tags': tags,
    if (archived) 'archived': true,
    if (sections.isNotEmpty) 'sections': [for (final s in sections) s.toJson()],
    if (order.isNotEmpty) 'order': order,
    if (from.isNotEmpty) 'from': from,
    if (until.isNotEmpty) 'until': until,
    if (passages.isNotEmpty)
      'passages': [for (final p in passages) p.toJson()..remove('updated')],
    if (deck.isNotEmpty) 'deck': [for (final d in deck) d.toJson()],
    if (!deckLook.isEmpty) 'look': deckLook.toJson(),
    if (speakerOnSlides) 'speakerOnSlides': true,
    if (auto) 'auto': true,
    if (loop) 'loop': true,
    if (seconds != deckSecondsDefault) 'seconds': seconds,
    if (picture != null) 'picture': picture!.toJson(),
    if (video != null) 'video': video!.toJson(),
  };

  factory LyricItem.fromJson(Json j) {
    // A set saved before sermons is a sermon of its passages, one Bible
    // passage slide each: on the screens exactly what the set showed.
    if (j['kind'] == 'set') {
      final passages = [
        for (final p in j['passages'] as List? ?? const [])
          LyricItem.passageFromJson(Map<String, dynamic>.from(p as Map)),
      ];
      require(
        passages.isNotEmpty && passages.length <= lyricSetLimit,
        'A saved set is not valid.',
      );
      final item = LyricItem(
        id: j['id'] as String,
        kind: 'sermon',
        title: j['title'] as String,
        updated: j['updated'] as int? ?? 0,
        tags: [for (final t in j['tags'] as List? ?? const []) t as String],
        archived: j['archived'] as bool? ?? false,
        deck: [for (final p in passages) DeckSlide.verse(p)],
      );
      item.validate();
      return item;
    }
    final item = LyricItem(
      id: j['id'] as String,
      kind: j['kind'] as String,
      title: j['title'] as String,
      words: j['words'] as String? ?? '',
      linesPerSlide: j['linesPerSlide'] as int? ?? 0,
      by: j['by'] as String? ?? '',
      ccli: j['ccli'] as String? ?? '',
      copyright: j['copyright'] as String? ?? '',
      version: j['version'] as String? ?? '',
      verses: [
        for (final v in j['verses'] as List? ?? const [])
          LyricVerse.fromJson(Map<String, dynamic>.from(v as Map)),
      ],
      detail: j['detail'] as String? ?? '',
      updated: j['updated'] as int? ?? 0,
      tags: [for (final t in j['tags'] as List? ?? const []) t as String],
      archived: j['archived'] as bool? ?? false,
      sections: [
        for (final s in j['sections'] as List? ?? const [])
          LyricSection.fromJson(Map<String, dynamic>.from(s as Map)),
      ],
      order: [for (final o in j['order'] as List? ?? const []) o as String],
      from: j['from'] as String? ?? '',
      until: j['until'] as String? ?? '',
      deck: [
        for (final d in j['deck'] as List? ?? const [])
          DeckSlide.fromJson(Map<String, dynamic>.from(d as Map)),
      ],
      deckLook: DeckLook.fromJson(j['look']),
      speakerOnSlides: j['speakerOnSlides'] as bool? ?? false,
      auto: j['auto'] as bool? ?? false,
      loop: j['loop'] as bool? ?? false,
      seconds: j['seconds'] as int? ?? deckSecondsDefault,
      picture: SlidePicture.tryRead(j['picture']),
      video: SlideVideo.tryRead(j['video']),
    );
    item.validate();
    return item;
  }

  /// A passage of a set or of a Bible passage slide, read without checking
  /// it on its own: the set or the slide checks it.
  factory LyricItem.passageFromJson(Json j) => LyricItem(
    id: j['id'] as String,
    kind: j['kind'] as String,
    title: j['title'] as String,
    words: j['words'] as String? ?? '',
    version: j['version'] as String? ?? '',
    verses: [
      for (final v in j['verses'] as List? ?? const [])
        LyricVerse.fromJson(Map<String, dynamic>.from(v as Map)),
    ],
  );
}

/// The pairs of small letters a to z found one after the other in [text],
/// as 26 × 26 bits.
Uint32List lyricLetterPairs(String text) {
  final bits = Uint32List(22);
  var last = -1;
  for (var i = 0; i < text.length; i++) {
    final c = text.codeUnitAt(i) - 97;
    if (c < 0 || c > 25) {
      last = -1;
      continue;
    }
    if (last >= 0) {
      final pair = last * 26 + c;
      bits[pair >> 5] |= 1 << (pair & 31);
    }
    last = c;
  }
  return bits;
}

/// A new random id for a library item.
String newLyricId() {
  final r = math.Random.secure();
  return List.generate(12, (_) => r.nextInt(36).toRadixString(36)).join();
}

// ---- Words to slides -----------------------------------------------------

/// Lines as the operator meant them: one kind of line ending, ordinary
/// spaces, no invisible characters, each line trimmed.
String cleanLyricText(String raw) => raw
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n')
    .replaceAll(RegExp('[​‌‍⁠﻿]'), '')
    .replaceAll(RegExp('[\t  -   　]'), ' ')
    .split('\n')
    .map((l) => l.replaceAll(RegExp(' {2,}'), ' ').trim())
    .join('\n');

/// Emphasis marks pasted with the words: `_(x2)_`, `*Chorus*`, `__all__`.
/// Lyrics sites, chat apps and notes apps write italic and bold this way;
/// the app has no emphasis of its own, so the marks were printed on every
/// screen. A pair around words is taken off; a lone `_` or `*` is kept.
final _emphasis = RegExp(
  r'(?<![\p{L}\p{N}_*])([_*]{1,2})(?=\S)(.+?)(?<=\S)\1(?![\p{L}\p{N}_*])',
  unicode: true,
);

/// [line] as a slide shows it: the words as written, without the
/// emphasis marks around them (see [_emphasis]).
String lyricShownLine(String line) {
  var out = line;
  // Twice, for marks inside marks: `*_(x2)_*`.
  for (var i = 0; i < 2; i++) {
    out = out.replaceAllMapped(_emphasis, (m) => m[2]!);
  }
  return out;
}

/// Every line of [text] as a slide shows it.
String lyricShownText(String text) =>
    text.split('\n').map(lyricShownLine).join('\n');

final _heading = RegExp(
  r'^[\[(]?\s*(verse|chorus|refrain|bridge|pre-?\s?chorus|intro|outro|tag|ending)\b\s*(\d{0,2})\s*[\])]?\s*[:.]?$',
  caseSensitive: false,
);

/// A heading line's name ("Verse 1", "Chorus", "Pre-chorus"), or null
/// when [line] is words to show.
String? lyricHeading(String line) {
  final m = _heading.firstMatch(line.trim());
  if (m == null) return null;
  var word = m.group(1)!.toLowerCase().replaceAll(RegExp(r'\s'), '');
  if (word.startsWith('pre')) word = 'pre-chorus';
  final name = '${word[0].toUpperCase()}${word.substring(1)}';
  final number = m.group(2)!;
  return number.isEmpty ? name : '$name $number';
}

/// One block of a song's words: the lines between blank lines, and the
/// heading that named it (null when none did). A heading with no words of
/// its own before the next heading or the end ("Chorus" again at the end
/// of a hymn) is a block with no lines: it says to play that part again.
typedef SongBlock = ({String? heading, List<String> lines});

/// The blocks of a song's [words], as they read: a blank line ends a
/// block; a heading line (Verse 1, Chorus, Bridge…) is not words to show,
/// it names the block after it. A heading in the middle of a block starts
/// a new one, and a heading on its own names the block after it.
List<SongBlock> songBlocks(String words) {
  final blocks = <SongBlock>[];
  String? pending;
  var block = <String>[];
  void flush() {
    if (block.isEmpty) return;
    blocks.add((heading: pending, lines: block));
    block = [];
    pending = null;
  }

  for (final line in cleanLyricText(words).split('\n').map(lyricShownLine)) {
    if (line.isEmpty) {
      flush();
      continue;
    }
    final heading = lyricHeading(line);
    if (heading != null) {
      flush();
      // A heading straight after another names nothing: the first is a
      // part played again.
      if (pending != null) blocks.add((heading: pending, lines: const []));
      pending = heading;
      continue;
    }
    block.add(line);
  }
  flush();
  if (pending != null) blocks.add((heading: pending, lines: const []));
  return blocks;
}

/// [lines] cut into slides of at most [most] lines. With [even] the
/// slides share the lines as evenly as they can (six lines at most four
/// to a slide are three and three, not four and two); without, each slide
/// but the last has [most], as songs saved before sections were cut.
List<List<String>> _cut(List<String> lines, int most, {bool even = false}) {
  if (most <= 0 || lines.length <= most) return [lines];
  if (!even) {
    return [
      for (var i = 0; i < lines.length; i += most)
        lines.sublist(i, math.min(lines.length, i + most)),
    ];
  }
  final count = (lines.length / most).ceil();
  final base = lines.length ~/ count, extra = lines.length % count;
  final out = <List<String>>[];
  var at = 0;
  for (var i = 0; i < count; i++) {
    final size = base + (i < extra ? 1 : 0);
    out.add(lines.sublist(at, at + size));
    at += size;
  }
  return out;
}

/// The slides a song's [words] make. A blank line starts a new slide; a
/// heading line (Verse 1, Chorus, Bridge…) names the slide and is not
/// shown; with [linesPerSlide] 2, 3 or 4 a block is split into slides of
/// that many lines, each keeping the block's name. A block with no heading
/// is named [label], or "Slide N" without one. With [even] long blocks are
/// split evenly (see [_cut]).
List<LyricSlide> parseSongSlides(
  String words, {
  int linesPerSlide = 0,
  String? label,
  bool even = false,
}) {
  final slides = <LyricSlide>[];
  for (final b in songBlocks(words)) {
    for (final lines in _cut(b.lines, linesPerSlide, even: even)) {
      if (lines.isEmpty) continue;
      slides.add(
        LyricSlide(
          label: b.heading ?? label ?? 'Slide ${slides.length + 1}',
          text: lines.join('\n'),
        ),
      );
    }
  }
  return slides;
}

/// The slides of a song typed in [sections], walked in [order] (section
/// names; one not there is passed over). A section's own blank lines still
/// start a new slide, and every slide of it carries its name. Lines on a
/// slide splits a long section evenly.
List<LyricSlide> songSectionSlides(
  List<LyricSection> sections,
  List<String> order, {
  int linesPerSlide = 0,
}) {
  final byName = {for (final s in sections) s.name.toLowerCase(): s};
  return [
    for (final name in order)
      if (byName[name.toLowerCase()] case final s?)
        ...parseSongSlides(
          s.words,
          linesPerSlide: linesPerSlide,
          label: s.name,
          even: true,
        ),
  ];
}

/// Pasted or typed song words in sections, with the order they were in:
/// blank lines part the sections, and headings such as Verse 1, Chorus or
/// [Bridge] name them. A part with no heading is the next Verse; a part
/// that repeats one already there word for word, or a heading again with
/// no words ("Chorus" at the end), plays that section again rather than
/// typing it twice. The order is left empty when it is simply the
/// sections in turn.
({List<LyricSection> sections, List<String> order}) splitSongSections(
  String words,
) {
  final sections = <LyricSection>[];
  final order = <String>[];
  LyricSection? named(String name) {
    for (final s in sections) {
      if (s.name.toLowerCase() == name.toLowerCase()) return s;
    }
    return null;
  }

  String fresh(String name) {
    if (named(name) == null) return name;
    final numbered = RegExp(r'^(.*?)\s*(\d+)$').firstMatch(name);
    for (var n = 2; ; n++) {
      final next = numbered == null ? '$name $n' : '$name ($n)';
      if (named(next) == null) return next;
    }
  }

  var verses = 0;
  for (final b in songBlocks(words)) {
    final text = b.lines.join('\n');
    if (b.lines.isEmpty) {
      final again = b.heading == null ? null : named(b.heading!);
      if (again != null) order.add(again.name);
      continue;
    }
    final same = sections.where((s) => s.words == text).firstOrNull;
    if (same != null && (b.heading == null || named(b.heading!) == same)) {
      order.add(same.name);
      continue;
    }
    String name;
    if (b.heading != null) {
      name = fresh(b.heading!);
    } else {
      do {
        name = 'Verse ${++verses}';
      } while (named(name) != null);
    }
    final numbered = b.heading == null
        ? null
        : RegExp(r'^Verse (\d+)$').firstMatch(name);
    if (numbered != null) verses = math.max(verses, int.parse(numbered[1]!));
    final s = LyricSection(
      name.runes.length > lyricSectionNameLength
          ? String.fromCharCodes(name.runes.take(lyricSectionNameLength))
          : name,
      text,
    );
    sections.add(s);
    order.add(s.name);
  }
  final inTurn =
      order.length == sections.length &&
      [
        for (var i = 0; i < order.length; i++) order[i] == sections[i].name,
      ].every((x) => x);
  return (sections: sections, order: inTurn ? const [] : order);
}

// ---- Bible verses to slides ------------------------------------------------

/// About how many characters of verse go on one slide: large enough to
/// read from the back of a room on a 16:9 screen.
const scriptureSlideChars = 280;

const _superscripts = ['⁰', '¹', '²', '³', '⁴', '⁵', '⁶', '⁷', '⁸', '⁹'];

/// A verse number as small raised digits: ¹⁶.
String superscriptNumber(int n) =>
    n.toString().split('').map((d) => _superscripts[int.parse(d)]).join();

/// "John 3:16", "John 3:16-18" or "John 3:16–4:2" for a run of verses.
String verseRange(String book, List<LyricVerse> verses) {
  if (verses.isEmpty) return book;
  final a = verses.first, b = verses.last;
  if (a.chapter == b.chapter && a.verse == b.verse) {
    return '$book ${a.chapter}:${a.verse}';
  }
  if (a.chapter == b.chapter) return '$book ${a.chapter}:${a.verse}-${b.verse}';
  return '$book ${a.chapter}:${a.verse}–${b.chapter}:${b.verse}';
}

/// Splits one very long verse or paragraph at sentence or clause ends
/// into parts of about [limit] characters.
List<String> splitLongText(String text, int limit) {
  if (text.length <= limit * 1.4) return [text];
  final pieces = RegExp(
    r'[^.;:!?,]+[.;:!?,]*\s*',
  ).allMatches(text).map((m) => m[0]!);
  final parts = <String>[];
  var current = '';
  for (final piece in pieces) {
    if (current.isNotEmpty && current.length + piece.length > limit) {
      parts.add(current.trim());
      current = '';
    }
    current += piece;
  }
  if (current.trim().isNotEmpty) parts.add(current.trim());
  return parts;
}

/// The slides a set of verses makes: looked-up verses grouped by length,
/// or pasted text split at blank lines and by length.
List<LyricSlide> scriptureSlides(LyricItem item) {
  final book = item.title.trim();
  final suffix = item.version.isEmpty ? '' : ' · ${item.version}';
  if (item.verses.isEmpty) {
    // Pasted text, from any translation, with its own reference line.
    final parts = [
      for (final para in lyricShownText(
        cleanLyricText(item.words),
      ).split(RegExp(r'\n\s*\n')))
        if (para.trim().isNotEmpty)
          ...splitLongText(
            para.trim().replaceAll('\n', ' '),
            scriptureSlideChars,
          ),
    ];
    return [
      for (var i = 0; i < parts.length; i++)
        LyricSlide(
          label: parts.length == 1 ? book : '$book (${i + 1})',
          text: parts[i],
          reference: '$book$suffix',
        ),
    ];
  }
  // The book's name, without the chapter and verses the title carries.
  final name = bookOfReference(book);
  final groups = <List<LyricVerse>>[];
  var current = <LyricVerse>[];
  var length = 0;
  for (final v in item.verses) {
    if (current.isNotEmpty &&
        (length + v.text.length > scriptureSlideChars ||
            v.chapter != current.last.chapter)) {
      groups.add(current);
      current = [];
      length = 0;
    }
    current.add(v);
    length += v.text.length + 4;
  }
  if (current.isNotEmpty) groups.add(current);
  final slides = <LyricSlide>[];
  for (final group in groups) {
    final range = verseRange(name, group);
    if (group.length == 1) {
      final parts = splitLongText(group.single.text, scriptureSlideChars);
      for (var i = 0; i < parts.length; i++) {
        slides.add(
          LyricSlide(
            label: parts.length == 1 ? range : '$range (${i + 1})',
            text: parts[i],
            reference: '$range$suffix',
          ),
        );
      }
      continue;
    }
    slides.add(
      LyricSlide(
        label: range,
        text: [
          for (final v in group) '${superscriptNumber(v.verse)} ${v.text}',
        ].join(' '),
        reference: '$range$suffix',
      ),
    );
  }
  return slides;
}

/// "John" from "John 3:16-18"; "1 Corinthians" from "1 Corinthians 13".
String bookOfReference(String reference) => reference
    .replaceFirst(RegExp(r'\s+\d+([:.]\d+)?([-–]\d+([:.]\d+)?)?$'), '')
    .trim();

// ---- The look of the slides -------------------------------------------------

/// The drawn backgrounds, in the order the picker shows them, with the
/// ink that reads on each: light words on dark, dark words on Linen.
const lyricDrawnBackgrounds = <String, String>{
  'black': 'Black',
  'midnight': 'Midnight',
  'aurora': 'Aurora',
  'sunrise': 'Sunrise',
  'mountain_dusk': 'Mountain dusk',
  'starry_night': 'Starry night',
  'candlelight': 'Candlelight',
  'ocean': 'Ocean',
  'forest_mist': 'Forest mist',
  'stained_glass': 'Stained glass',
  'royal_velvet': 'Royal velvet',
  'linen': 'Linen',
};

/// Backgrounds whose words are dark, and which are never dimmed.
const lyricDarkInkBackgrounds = {'linen'};

/// What a paired stage screen shows in place of Your picture, which is
/// not sent to them in phase 1.
const lyricPictureStandIn = 'midnight';

/// Whether [id] names a background this version can draw: a drawn one,
/// `photo:<id>` or `custom:<name>`.
bool lyricBackgroundKnown(String id, Set<String> photos) =>
    lyricDrawnBackgrounds.containsKey(id) ||
    (id.startsWith('photo:') && photos.contains(id.substring(6))) ||
    (id.startsWith('custom:') && id.length > 7);

/// Which of the two looks something on the screens is drawn with, when the
/// look is different for songs and Bible passages ([LyricsLook.perKind]).
/// With the switch off both name the one look.
enum LookKind {
  /// Songs, and everything else with words that has not chosen its own:
  /// announcements, sermon slides other than Bible passages, Standby and
  /// Panic.
  songs,

  /// Bible passages: looked up, pasted, saved, and a Bible passage slide
  /// in a sermon or an announcement.
  bible,
}

/// The part of the look that can differ between songs and Bible passages:
/// the background and what goes with it (Dim, Drop shadow), where the words
/// sit (with the band's height, lines and how dark it is), the text size,
/// Align, and Verses per slide (used only for Bible passages). Everything
/// else is in [LyricsLook] once, for every kind.
class KindLook {
  final String background, size, align;
  final int dim;

  /// A soft drop shadow behind every word on the slides, so they stay
  /// readable on bright or busy pictures. On unless turned off.
  final bool shadow;

  /// How many verses a slide of a Bible passage holds: `fill`, `1`, `2` or
  /// `3` (see [versesPerSlideChoices]). Only Bible passages have verses, so
  /// only the Bible look's (the one look's with the switch off) is used.
  final String versesPerSlide;

  /// Where the words of songs and Bible passages sit: `full` (across the
  /// screen) or `band` (a band at the bottom, see [BandShape]). Sermon and
  /// announcement layouts and pictures are always full screen.
  final String place;

  /// The band's height (a key of [bandHeightChoices]) and lines, and how
  /// dark its panel is (0 to 100). Kept while the band is not in use.
  final String bandHeight;
  final int bandLines, bandOpacity;

  const KindLook({
    this.background = 'mountain_dusk',
    this.place = 'full',
    this.bandHeight = 'third',
    this.bandLines = 3,
    this.bandOpacity = bandOpacityDefault,
    this.dim = 70,
    this.size = 'm',
    this.align = 'center',
    this.versesPerSlide = 'fill',
    this.shadow = true,
  });

  /// Whether the words are in the bottom band, which a version of the app
  /// from before it would draw across the screen and, saving it again,
  /// lose.
  bool get usesBand => place == 'band';

  /// The band's shape (a quarter band holds two lines whatever was asked).
  BandShape get band => BandShape.of(bandHeight, bandLines);

  /// The key a slide cut is made under with this look: Verses per slide,
  /// with the band's shape when the band is in use.
  String get cutMode => cutModeOf(versesPerSlide, usesBand ? band : null);

  bool get darkInk => lyricDarkInkBackgrounds.contains(background);

  KindLook copyWith({
    String? background,
    String? place,
    String? bandHeight,
    int? bandLines,
    int? bandOpacity,
    int? dim,
    String? size,
    String? align,
    String? versesPerSlide,
    bool? shadow,
  }) => KindLook(
    background: background ?? this.background,
    place: place ?? this.place,
    bandHeight: bandHeight ?? this.bandHeight,
    bandLines: bandLines ?? this.bandLines,
    bandOpacity: bandOpacity ?? this.bandOpacity,
    dim: dim ?? this.dim,
    size: size ?? this.size,
    align: align ?? this.align,
    versesPerSlide: versesPerSlide ?? this.versesPerSlide,
    shadow: shadow ?? this.shadow,
  );

  /// The fields as they are saved, in the order the look has always been
  /// written; see [LyricsLook.toJson], which puts the shared ones between.
  Json _head() => {
    'background': background,
    'dim': dim,
    'size': size,
    'align': align,
  };

  Json _tail() => {
    // Left out at the default, so a look that never changed it is saved
    // and backed up exactly as before.
    if (versesPerSlide != 'fill') 'versesPerSlide': versesPerSlide,
    // The band's choices likewise; an earlier version ignores them.
    if (usesBand) 'place': place,
    if (bandHeight != 'third') 'bandHeight': bandHeight,
    if (bandLines != 3) 'bandLines': bandLines,
    if (bandOpacity != bandOpacityDefault) 'bandOpacity': bandOpacity,
  };

  Json toJson() => {..._head(), ..._tail(), if (!shadow) 'shadow': false};

  /// Reads the fields of a saved look; anything missing or unknown is the
  /// default.
  factory KindLook.fromJson(Json? j) {
    const d = KindLook();
    if (j == null) return d;
    T pick<T>(String key, T fallback, bool Function(T v) ok) {
      final v = j[key];
      return v is T && ok(v) ? v : fallback;
    }

    return KindLook(
      background: pick<String>(
        'background',
        d.background,
        (v) =>
            v.length <= 80 &&
            (lyricDrawnBackgrounds.containsKey(v) ||
                v.startsWith('photo:') ||
                v.startsWith('custom:')),
      ),
      dim: pick<int>('dim', d.dim, (v) => v >= 0 && v <= 90),
      size: pick<String>(
        'size',
        d.size,
        (v) => const {'s', 'm', 'l'}.contains(v),
      ),
      align: pick<String>(
        'align',
        d.align,
        (v) => const {'center', 'left'}.contains(v),
      ),
      versesPerSlide: pick<String>(
        'versesPerSlide',
        d.versesPerSlide,
        versesPerSlideChoices.containsKey,
      ),
      place: pick<String>('place', d.place, bandPlaceChoices.containsKey),
      bandHeight: pick<String>(
        'bandHeight',
        d.bandHeight,
        bandHeightChoices.containsKey,
      ),
      bandLines: pick<int>('bandLines', d.bandLines, bandLineChoices.contains),
      bandOpacity: pick<int>(
        'bandOpacity',
        d.bandOpacity,
        (v) => v >= 0 && v <= 100,
      ),
      shadow: pick<bool>('shadow', d.shadow, (_) => true),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is KindLook && jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// How the slides look and where they go. Saved, and in backups.
///
/// The part that can differ between songs and Bible passages is a
/// [KindLook]: [songs] is the one look, used for everything while
/// [perKind] is off, and [bible] the Bible passages' while it is on. What is
/// drawn with which is decided in one place, [forSlide] (and [cutModeFor]
/// for how an item is cut into slides); nothing reads [songs] or [bible] to
/// draw or cut a slide. The rest is shared: Motion, the countdown in the
/// corner, plain green behind the band, Standby, Panic and where slides go.
class LyricsLook {
  /// The look of songs and everything else with words, and with [perKind]
  /// off the one look of everything.
  final KindLook songs;

  /// The Bible passages' look, made when [perKind] is first turned on (a
  /// copy of [songs], so nothing on the screens changes) and kept, unused,
  /// while it is off again. Null until then.
  final KindLook? bible;

  /// Different for songs and Bible passages: Bible passages are drawn and
  /// cut with [bible]. Off by default, so one look is used for everything,
  /// as before.
  final bool perKind;

  final String motion;

  /// What the screens showing Slides show after Clear: a key of
  /// [standbyChoices]. One setting for the whole app.
  final String standby;

  /// What Panic shows: a key of [panicChoices]. One setting for the whole
  /// app, kept and backed up as [standby] is.
  final String panic;
  final bool chip, toSecond, toWeb, toStage;

  /// Whether the band is sent over plain green, for a video mixer: how the
  /// mixer is wired, so the same for every kind.
  final bool bandOnGreen;

  /// The picture the Picture standby (and Panic's Picture) shows: chosen
  /// once, kept in the app's data folder and used every Sunday until it is
  /// changed. Shown as it is, not dimmed and with no words over it.
  final SlidePicture? standbyPicture;

  /// The Standby picture's name, as the Standby section says it (the
  /// picked file's name).
  final String standbyPictureName;

  /// The Standby video, when the file chosen for it is a video: its first
  /// frame is [standbyPicture], which the screens that cannot play it
  /// show. It plays on a loop, with no sound, until a slide goes up.
  final SlideVideo? standbyVideo;

  const LyricsLook({
    this.songs = const KindLook(),
    this.bible,
    this.perKind = false,
    this.bandOnGreen = false,
    this.chip = true,
    this.motion = 'gentle',
    this.standby = 'countdown',
    this.panic = 'auto',
    this.toSecond = true,
    this.toWeb = true,
    this.toStage = false,
    this.standbyPicture,
    this.standbyPictureName = '',
    this.standbyVideo,
  });

  // ---- Which look ------------------------------------------------------------

  /// The look [kind] is drawn with: with [perKind] off, the one look.
  KindLook of(LookKind kind) =>
      perKind && kind == LookKind.bible ? bible ?? songs : songs;

  /// Which look [slide] of [item] is drawn with: a Bible passage, or a
  /// Bible passage slide of a sermon or an announcement, with the Bible
  /// look; everything else with words with the Songs look (an announcement
  /// or sermon slide's own choices still win over it, see
  /// [LyricSlide.bg]). With no item, the Songs look: Standby, Panic, Black.
  static LookKind kindOf(LyricItem? item, [LyricSlide? slide]) =>
      item?.kind == 'scripture' || slide?.kind == 'scripture'
      ? LookKind.bible
      : LookKind.songs;

  /// Which look a slide made in the slide editor is drawn with: a Bible
  /// passage slide the Bible look, every other layout the Songs look (the
  /// same as [kindOf] for the slides it puts on the screens).
  static LookKind kindOfDeckSlide(DeckSlide s) =>
      s.layout == 'verse' ? LookKind.bible : LookKind.songs;

  /// The look [slide] of [item] is drawn with: the one resolver every
  /// screen, preview and editor uses.
  KindLook forSlide(LyricItem? item, [LyricSlide? slide]) =>
      of(kindOf(item, slide));

  /// The key [item]'s slides are cut under. A Bible passage, and a sermon
  /// or an announcement of slides (whose Bible passage slides are the only
  /// ones a mode cuts), follow the Bible look; songs and everything else
  /// the Songs look. So a change to the Bible look never cuts a song again.
  String cutModeFor(LyricItem item) => of(
    item.kind == 'scripture' || item.isDeck ? LookKind.bible : LookKind.songs,
  ).cutMode;

  /// The looks in use: the one look, or both.
  Iterable<KindLook> get inUse => [songs, if (perKind && bible != null) bible!];

  /// Whether a look in use puts words in the bottom band, which a version
  /// of the app from before it would draw across the screen and, saving it
  /// again, lose.
  bool get usesBand => inUse.any((k) => k.usesBand);

  /// Whether the looks differ by kind, which a version of the app from
  /// before it would lose, drawing every passage with the Songs look.
  bool get usesPerKind => perKind;

  /// Every background a look in use names (for the screens that fetch
  /// Your picture by its name).
  Set<String> get backgrounds => {for (final k in inUse) k.background};

  /// With [next] as [kind]'s look. With [perKind] off the one look is
  /// changed, whichever [kind] is.
  LyricsLook withKind(LookKind kind, KindLook next) =>
      perKind && kind == LookKind.bible
      ? copyWith(bible: next)
      : copyWith(songs: next);

  /// With the switch on or off. Turned on for the first time, the Bible look
  /// starts as a copy of the look there is, so nothing on the screens
  /// changes; turned off, the Bible look is kept for next time.
  LyricsLook withPerKind(bool on) =>
      copyWith(perKind: on, bible: on ? bible ?? songs : bible);

  bool get moving => motion == 'gentle';

  /// Whether it uses a picture, which a version of the app from before
  /// pictures would lose.
  bool get usesPictures =>
      standbyPicture != null || standby == 'picture' || panic == 'picture';

  /// Whether the Standby screen is a video, which a version of the app
  /// from before videos would lose.
  bool get usesVideos => standbyVideo != null;

  /// Whether the Standby picture is turned or cropped, which a version of
  /// the app from before crops would show whole and lose.
  bool get usesCrops => standbyPicture?.cropped ?? false;

  LyricsLook copyWith({
    KindLook? songs,
    KindLook? bible,
    bool? perKind,
    bool? bandOnGreen,
    bool? chip,
    String? motion,
    String? standby,
    String? panic,
    bool? toSecond,
    bool? toWeb,
    bool? toStage,
    SlidePicture? standbyPicture,
    String? standbyPictureName,
    bool clearStandbyPicture = false,
    SlideVideo? standbyVideo,
    bool clearStandbyVideo = false,
  }) => LyricsLook(
    songs: songs ?? this.songs,
    bible: bible ?? this.bible,
    perKind: perKind ?? this.perKind,
    bandOnGreen: bandOnGreen ?? this.bandOnGreen,
    chip: chip ?? this.chip,
    motion: motion ?? this.motion,
    standby: standby ?? this.standby,
    panic: panic ?? this.panic,
    toSecond: toSecond ?? this.toSecond,
    toWeb: toWeb ?? this.toWeb,
    toStage: toStage ?? this.toStage,
    standbyPicture: clearStandbyPicture
        ? null
        : standbyPicture ?? this.standbyPicture,
    standbyPictureName: clearStandbyPicture
        ? ''
        : standbyPictureName ?? this.standbyPictureName,
    standbyVideo: clearStandbyPicture || clearStandbyVideo
        ? null
        : standbyVideo ?? this.standbyVideo,
  );

  /// The Songs look's fields at the top level, where the one look has
  /// always been saved, so a look that never used the switch is saved and
  /// backed up exactly as before and an earlier version reads it; the Bible
  /// look under `bible` (kept while the switch is off), and `perKind` only
  /// while it is on.
  Json toJson() => {
    ...songs._head(),
    'chip': chip,
    'motion': motion,
    ...songs._tail(),
    if (bandOnGreen) 'bandOnGreen': true,
    if (standby != 'countdown') 'standby': standby,
    if (panic != 'auto') 'panic': panic,
    if (!songs.shadow) 'shadow': false,
    'second': toSecond,
    'web': toWeb,
    'stage': toStage,
    if (standbyPicture != null) 'standbyPicture': standbyPicture!.toJson(),
    if (standbyPicture != null && standbyPictureName.isNotEmpty)
      'standbyPictureName': standbyPictureName,
    // A video only with its first frame, which every other screen shows.
    if (standbyPicture != null && standbyVideo != null)
      'standbyVideo': standbyVideo!.toJson(),
    if (perKind) 'perKind': true,
    if (bible != null) 'bible': bible!.toJson(),
  };

  /// Reads a saved look; anything missing or unknown is the default.
  factory LyricsLook.fromJson(Json? j) {
    const d = LyricsLook();
    if (j == null) return d;
    T pick<T>(String key, T fallback, bool Function(T v) ok) {
      final v = j[key];
      return v is T && ok(v) ? v : fallback;
    }

    final songs = KindLook.fromJson(j);
    final saved = j['bible'];
    final perKind = j['perKind'] == true;
    return LyricsLook(
      songs: songs,
      // Switched on with no Bible look saved (written by hand): a copy, as
      // turning it on makes.
      bible: saved is Map
          ? KindLook.fromJson(Map<String, dynamic>.from(saved))
          : perKind
          ? songs
          : null,
      perKind: perKind,
      chip: pick<bool>('chip', d.chip, (_) => true),
      motion: pick<String>(
        'motion',
        d.motion,
        (v) => const {'gentle', 'still'}.contains(v),
      ),
      bandOnGreen: pick<bool>('bandOnGreen', d.bandOnGreen, (_) => true),
      standby: pick<String>('standby', d.standby, standbyChoices.containsKey),
      panic: pick<String>('panic', d.panic, panicChoices.containsKey),
      toSecond: pick<bool>('second', d.toSecond, (_) => true),
      toWeb: pick<bool>('web', d.toWeb, (_) => true),
      toStage: pick<bool>('stage', d.toStage, (_) => true),
      standbyPicture: SlidePicture.tryRead(j['standbyPicture']),
      standbyPictureName: pick<String>(
        'standbyPictureName',
        '',
        (v) => v.length <= lyricTitleLimit && !v.contains('\n'),
      ),
      standbyVideo: SlidePicture.tryRead(j['standbyPicture']) == null
          ? null
          : SlideVideo.tryRead(j['standbyVideo']),
    );
  }
}

/// The library and the look, saved as `lyrics` in the app's state.
///
/// Items hold only what each thing is, under an id that never changes,
/// so a program segment can later refer to items by id. Ordering is
/// kept apart, in [lastUsed]; what is selected or showing is not saved.
class LyricsLibrary {
  final List<LyricItem> items;
  final LyricsLook look;

  /// Item id to when it was last put on the screens (wall ms).
  final Map<String, int> lastUsed;

  /// Service templates (since 0.41), in the order they were made. Kept
  /// with the library because their fixed items are Library items.
  final List<PlanTemplate> templates;

  /// The pre-service loop (since 0.41): the Standby before the service.
  /// Kept with the library because its items are Library items.
  final PreServiceLoop loop;
  const LyricsLibrary({
    this.items = const [],
    this.look = const LyricsLook(),
    this.lastUsed = const {},
    this.templates = const [],
    this.loop = const PreServiceLoop(),
  });

  /// Nothing to back up: no items and no templates.
  bool get isEmpty => items.isEmpty && templates.isEmpty;

  /// The template offered first for a new plan, if one is chosen.
  PlanTemplate? get defaultTemplate {
    for (final t in templates) {
      if (t.isDefault) return t;
    }
    return null;
  }

  PlanTemplate? templateById(String id) {
    for (final t in templates) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// Stored songs as the list shows them: most recently used first, then
  /// most recently saved.
  List<LyricItem> get ordered => [...items]
    ..sort((a, b) {
      final used = (lastUsed[b.id] ?? 0).compareTo(lastUsed[a.id] ?? 0);
      return used != 0 ? used : b.updated.compareTo(a.updated);
    });

  /// Items by id, worked out once per list of items (a library never
  /// changes; a change makes a new one).
  static final _index = Expando<Map<String, LyricItem>>('LyricsLibrary');

  LyricItem? byId(String? id) => id == null
      ? null
      : (_index[items] ??= {for (final i in items) i.id: i})[id];

  LyricsLibrary _with({
    List<LyricItem>? items,
    LyricsLook? look,
    Map<String, int>? lastUsed,
    List<PlanTemplate>? templates,
    PreServiceLoop? loop,
  }) => LyricsLibrary(
    items: items ?? this.items,
    look: look ?? this.look,
    lastUsed: lastUsed ?? this.lastUsed,
    templates: templates ?? this.templates,
    loop: loop ?? this.loop,
  );

  /// With [next] as the pre-service loop, checked.
  LyricsLibrary withLoop(PreServiceLoop next) {
    next.validate();
    return _with(loop: next);
  }

  /// Whether Before the service is set to A loop, which a version of the
  /// app from before it would lose: saved state and backups are then
  /// marked as newer.
  bool get usesLoop => loop.on;

  /// With [next] as the templates: each checked, at most
  /// [planTemplateLimit], and at most one the default (the first marked).
  LyricsLibrary withTemplates(List<PlanTemplate> next) {
    require(
      next.length <= planTemplateLimit,
      'Keep at most $planTemplateLimit templates. Delete some first.',
    );
    var hasDefault = false;
    final checked = <PlanTemplate>[];
    for (final t in next) {
      t.validate();
      if (t.isDefault && hasDefault) {
        checked.add(t.copyWith(isDefault: false));
      } else {
        hasDefault = hasDefault || t.isDefault;
        checked.add(t);
      }
    }
    return _with(templates: List.unmodifiable(checked));
  }

  /// Whether it holds service templates, which a version of the app from
  /// before them would lose.
  bool get usesTemplates => templates.isNotEmpty;

  /// With [item] saved: replacing the one with its id, or added.
  LyricsLibrary saved(LyricItem item) => savedAll([item]);

  /// With every one of [list] saved, each replacing the one with its id or
  /// added at the end, in one change (a bulk action, an import, an Undo).
  LyricsLibrary savedAll(Iterable<LyricItem> list) {
    final next = [...items];
    final at = {for (var i = 0; i < next.length; i++) next[i].id: i};
    for (final item in list) {
      item.validate();
      final i = at[item.id];
      if (i != null) {
        next[i] = item;
      } else {
        at[item.id] = next.length;
        next.add(item);
      }
    }
    require(
      next.length <= lyricLibraryLimit,
      'The library can hold $lyricLibraryLimit items. Delete some first.',
    );
    return _with(items: next);
  }

  LyricsLibrary without(String id) => withoutAll({id});

  /// Without the items [ids], and when each was last used.
  LyricsLibrary withoutAll(Set<String> ids) => _with(
    items: [
      for (final i in items)
        if (!ids.contains(i.id)) i,
    ],
    lastUsed: {...lastUsed}..removeWhere((id, _) => ids.contains(id)),
  );

  /// With when items were last used put back (Undo of a delete).
  LyricsLibrary withUsed(Map<String, int> used) => _with(
    lastUsed: {
      ...lastUsed,
      for (final e in used.entries)
        if (byId(e.key) != null) e.key: e.value,
    },
  );

  /// Whether anything in it would be lost by an earlier version of the
  /// app: see [LyricItem.usesNewShape].
  bool get usesNewShape => items.any((i) => i.usesNewShape);

  /// Whether it holds slides made in the slide editor, which a version of
  /// the app from before it would lose: see [LyricItem.usesSlides].
  bool get usesSlides => items.any((i) => i.usesSlides);

  /// Whether it shows pictures (a picture item, a Picture with caption
  /// slide with its picture, or the Standby picture), which a version of
  /// the app from before them would lose.
  bool get usesPictures =>
      look.usesPictures || items.any((i) => i.usesPictures);

  /// Whether a song has a CCLI number or a copyright line (see
  /// [LyricItem.usesSongDetails]).
  bool get usesSongDetails => items.any((i) => i.usesSongDetails);

  /// Whether it plays videos (a video of the Library, or the Standby
  /// video), which a version of the app from before them would lose.
  bool get usesVideos => look.usesVideos || items.any((i) => i.usesVideos);

  /// Whether a picture it shows is turned or cropped (0.41), which a
  /// version of the app from before crops would show whole and lose.
  bool get usesCrops => look.usesCrops || items.any((i) => i.usesCrops);

  /// The pictures it shows that are turned or cropped: each has a copy of
  /// the part that shows ([SlidePicture.shownId]) on this device.
  Iterable<SlidePicture> get croppedPictures => [
    if (look.standbyPicture case final p? when p.cropped) p,
    for (final i in items)
      for (final p in i.pictures)
        if (p.cropped) p,
  ];

  /// Every video it plays, by id: the files kept on this device. A backup
  /// carries only their first frames (in [pictureIds]).
  Set<String> get videoIds => {
    if (look.standbyVideo != null) look.standbyVideo!.id,
    for (final i in items)
      if (i.video != null) i.video!.id,
  };

  /// Every picture it shows, by id: what a backup carries.
  Set<String> get pictureIds => {
    if (look.standbyPicture != null) look.standbyPicture!.id,
    for (final i in items) ...i.pictureIds,
  };

  LyricsLibrary withLook(LyricsLook next) => _with(look: next);

  LyricsLibrary usedAt(String id, int wall) =>
      _with(lastUsed: {...lastUsed, id: wall});

  Json toJson() => {
    'items': [for (final i in items) i.toJson()],
    'look': look.toJson(),
    if (lastUsed.isNotEmpty) 'lastUsed': lastUsed,
    if (templates.isNotEmpty)
      'templates': [for (final t in templates) t.toJson()],
    if (!loop.isDefault) 'loop': loop.toJson(),
  };

  /// The look for a backup: Your picture stays on this device, so a
  /// restored look that named it shows Midnight.
  Json toBackupJson() {
    final j = toJson();
    KindLook away(KindLook k) => k.background.startsWith('custom:')
        ? k.copyWith(background: lyricPictureStandIn)
        : k;
    final bible = look.bible;
    if (look.songs.background.startsWith('custom:') ||
        (bible?.background.startsWith('custom:') ?? false)) {
      j['look'] = look
          .copyWith(
            songs: away(look.songs),
            bible: bible == null ? null : away(bible),
          )
          .toJson();
    }
    return j;
  }

  /// Reads the saved library. Missing (saved data from before lyrics) is
  /// an empty library with the default look. An item that cannot be read
  /// is left out rather than losing the rest.
  factory LyricsLibrary.fromJson(Object? raw) {
    if (raw is! Map) return const LyricsLibrary();
    final j = Map<String, dynamic>.from(raw);
    final items = <LyricItem>[];
    final ids = <String>{};
    for (final e in j['items'] as List? ?? const []) {
      try {
        final item = LyricItem.fromJson(Map<String, dynamic>.from(e as Map));
        if (ids.add(item.id) && items.length < lyricLibraryLimit)
          items.add(item);
      } catch (_) {
        // Left out; the rest of the library still loads.
      }
    }
    final used = j['lastUsed'];
    return LyricsLibrary(
      items: items,
      look: LyricsLook.fromJson(
        j['look'] is Map ? Map<String, dynamic>.from(j['look'] as Map) : null,
      ),
      lastUsed: {
        if (used is Map)
          for (final e in used.entries)
            if (e.key is String && e.value is int && ids.contains(e.key))
              e.key as String: e.value as int,
      },
      templates: readPlanTemplates(j['templates']),
      loop: PreServiceLoop.fromJson(j['loop']),
    );
  }
}

// ---- Standby screens -----------------------------------------------------------

/// The standby screens the host draws itself, by the `kind` its `standby`
/// field carries. Clock and Countdown are not here: a screen draws them
/// with the clock and countdown it already has (see [stageResolveStandby]).
const standbyDrawn = {'logo', 'welcome', 'sermon'};

/// The standby a stage snapshot asks for, or null: no field, a field from
/// a host that sent something else, or a slide or a quick message on top
/// (a slide always wins, and a speaker always sees a message). An older
/// screen never looks at the field, so it keeps showing what it showed
/// before Standby existed.
Json? stageStandby(Json data) {
  final s = data['standby'];
  if (s is! Map ||
      data['quickMessage'] is Map ||
      data['lyrics'] is Map ||
      !const {...standbyDrawn, 'clock', 'countdown'}.contains(s['kind'])) {
    return null;
  }
  return Map<String, dynamic>.from(s);
}

/// The snapshot as a screen draws it with its standby worked out. Clock
/// turns the snapshot into one that shows the time of day, so the flip
/// clock every screen already has is drawn; Countdown and a standby that
/// is not showing leave the countdown as it is. Logo, Welcome and Sermon
/// title keep the field for [stageStandby] to hand to the screen's own
/// standby drawing.
Json stageResolveStandby(Json data) {
  final standby = stageStandby(data);
  if (data['standby'] == null) return data;
  final rest = Map<String, dynamic>.of(data)..remove('standby');
  if (standby == null) return rest;
  switch (standby['kind']) {
    case 'clock':
      final time = '${standby['clock'] ?? ''}';
      if (!RegExp(r'^\d{1,2}:\d\d( [AP]M)?$').hasMatch(time)) return rest;
      return rest
        ..removeWhere((k, _) => stageCueKeys.contains(k))
        ..addAll({
          'outputMode': 'Clock',
          'displayIsTimer': false,
          'displayText': time,
          'clockFace': true,
          'blank': false,
        });
    case 'countdown':
      return rest;
  }
  return data;
}

/// A standby field's words as a slide of the look it carries, so the
/// screens that draw slides draw the standby screen with the same
/// background, size and fit: Welcome, Sermon title, and Logo, whose words
/// are the church name under the logo. A Logo with no picture to draw (the
/// church has none, or the screen was not sent it) is the church name on
/// its own, or Welcome.
Json standbyAsSlide(Json standby) {
  String text(String key) {
    final v = standby[key];
    return v is String
        ? (v.length > standbyTitleLimit ? v.substring(0, standbyTitleLimit) : v)
              .trim()
        : '';
  }

  final kind = standby['kind'], church = text('church');
  final logo = kind == 'logo' && standby['logo'] is String;
  final words = switch (kind) {
    'sermon' => (title: '', text: text('sermon')),
    'logo' when logo => (title: '', text: church),
    _ when church.isNotEmpty => (title: 'Welcome to', text: church),
    _ => (title: 'Welcome', text: 'We are glad you are here.'),
  };
  return {
    'v': 1,
    'key': 'standby:$kind:${words.text}',
    'kind': 'announcement',
    'title': words.title,
    'text': words.text,
    'bg': standby['bg'],
    'picture': standby['picture'],
    // The Standby picture, drawn full screen where the screen has it, and
    // Welcome where it has not.
    if (standby['pic'] is Map) 'pic': standby['pic'],
    // The Standby video, on the screens that play it.
    if (standby['pic'] is Map && standby['vid'] is Map) 'vid': standby['vid'],
    'dim': standby['dim'],
    'size': standby['size'],
    'align': standby['align'],
    'motion': standby['motion'],
    if (standby.containsKey('shadow')) 'shadow': standby['shadow'],
  };
}
