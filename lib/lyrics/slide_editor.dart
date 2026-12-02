import 'dart:async';
import 'dart:math' as math;

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/app/lyrics_controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/library_list.dart';
import 'package:church_service_timer/lyrics/lyric_backgrounds.dart';
import 'package:church_service_timer/lyrics/lyric_editors.dart';
import 'package:church_service_timer/lyrics/lyric_stage.dart';
import 'package:church_service_timer/lyrics/picture_controls.dart';
import 'package:church_service_timer/lyrics/picture_editor.dart';
import 'package:church_service_timer/lyrics/plan_panel.dart';
import 'package:church_service_timer/lyrics/slide_pictures.dart';
import 'package:church_service_timer/shared/app_menu.dart';
import 'package:church_service_timer/shared/app_pickers.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/finish_widgets.dart';
import 'package:church_service_timer/shared/home_widgets.dart';
import 'package:church_service_timer/shared/ui_tools.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Opens the editor for [item], or for a new item of [kind]: the slide
/// editor for sermons and announcements, the song and Bible verses editor
/// for the rest. Pops with the saved item.
Future<LyricItem?> openLyricEditor(
  BuildContext context,
  AppController controller, {
  LyricItem? item,
  String kind = 'song',
  bool pasted = false,
}) {
  final k = item?.kind ?? kind;
  if (k == 'picture') return openPictureEditor(context, controller, item: item);
  return Navigator.of(context).push<LyricItem>(
    MaterialPageRoute(
      builder: (_) => k == 'sermon' || k == 'announcement'
          ? SlideEditorPage(controller: controller, item: item, kind: k)
          : LyricEditorPage(
              controller: controller,
              item: item,
              kind: k,
              pasted: pasted,
            ),
    ),
  );
}

/// What the editor's Undo puts back: the slides, the one chosen and the
/// item's look.
typedef _Snap = ({List<DeckSlide> slides, int sel, DeckLook look});

/// The slide editor, for a sermon or an announcement: a strip of its slides
/// to choose, move, copy and delete; the chosen slide's layout and words;
/// and the slide as the screens will show it, with its look for this slide
/// only or for every slide. Nothing on the screens changes until Save.
/// Three columns on a computer; one on a phone (the strip as a sideways row,
/// then the picture, then the words). See docs/LYRICS-DESIGN.md, "Sermons
/// and the slide editor".
class SlideEditorPage extends StatefulWidget {
  final AppController controller;
  final LyricItem? item;

  /// `sermon` or `announcement`.
  final String kind;
  const SlideEditorPage({
    super.key,
    required this.controller,
    this.item,
    this.kind = 'sermon',
  });

  /// Wide enough for the three columns.
  static const wideWidth = 1180.0;

  @override
  State<SlideEditorPage> createState() => _SlideEditorPageState();
}

class _SlideEditorPageState extends State<SlideEditorPage> {
  AppController get c => widget.controller;
  bool get _sermon => widget.kind == 'sermon';
  String get _kindWord => _sermon ? 'sermon' : 'announcement';

  late final _title = TextEditingController(text: widget.item?.title ?? '');
  late final _speaker = TextEditingController(text: widget.item?.by ?? '');
  late final _when = TextEditingController(
    text: _sermon ? widget.item?.detail ?? '' : '',
  );
  late final _tags = TextEditingController(
    text: widget.item?.tags.join(', ') ?? '',
  );
  late final _seconds = TextEditingController(
    text: '${widget.item?.seconds ?? deckSecondsDefault}',
  );
  late bool _every = widget.item?.speakerOnSlides ?? false;
  late bool _auto = widget.item?.auto ?? false;
  late bool _loop = widget.item?.loop ?? false;
  late String _from = widget.item?.from ?? '';
  late String _until = widget.item?.until ?? '';
  late bool _archived = widget.item?.archived ?? false;

  late List<DeckSlide> _slides = _start();
  late DeckLook _look = widget.item?.deckLook ?? const DeckLook();
  int _sel = 0;

  /// Which part of the chosen slide the picture shows (a continued slide).
  int _part = 0;

  /// The look tabs: this slide only, or every slide.
  bool _everySlide = false;

  /// Previewing as the screens will show it: the step showing, and for an
  /// announcement that moves on by itself, the seconds left.
  int? _play;
  int? _playLeft;
  Timer? _playTimer;

  final List<_Snap> _undo = [];
  bool _changed = false, _saving = false;
  String? _problem;
  String? _restored;

  /// The words of the chosen slide, one box per field, made again when
  /// another slide is chosen.
  final _fields = <String, TextEditingController>{};
  final _points = <TextEditingController>[];
  final _pointFocus = <FocusNode>[];
  final _firstField = FocusNode(debugLabel: 'First field of the slide');
  final _strip = FocusNode(debugLabel: 'Slides, in order');
  final _page = FocusNode(debugLabel: 'Slide editor');
  final _stripScroll = ScrollController();

  /// A Bible passage being looked up, and what the lookup said.
  Timer? _lookup;
  String? _passageProblem;

  List<DeckSlide> _start() {
    final item = widget.item;
    if (item == null) {
      return [
        _sermon
            ? const DeckSlide(layout: 'title')
            : const DeckSlide(layout: 'text'),
      ];
    }
    return [...deckOf(item)];
  }

  @override
  void initState() {
    super.initState();
    _loadFields();
    for (final t in [_title, _speaker, _when, _tags]) {
      t.addListener(_itemTyped);
    }
  }

  void _itemTyped() {
    if (!_changed) _changed = true;
    setState(() {});
  }

  @override
  void dispose() {
    _playTimer?.cancel();
    _lookup?.cancel();
    for (final t in [_title, _speaker, _when, _tags, _seconds]) {
      t.dispose();
    }
    _disposeFields();
    _firstField.dispose();
    _strip.dispose();
    _page.dispose();
    _stripScroll.dispose();
    super.dispose();
  }

  // ---- The chosen slide's words ----------------------------------------------

  DeckSlide get _cur => _slides[_sel];

  void _disposeFields() {
    for (final t in _fields.values) {
      t.dispose();
    }
    for (final t in _points) {
      t.dispose();
    }
    for (final f in _pointFocus) {
      f.dispose();
    }
    _fields.clear();
    _points.clear();
    _pointFocus.clear();
  }

  /// Boxes for the chosen slide's words. Typing changes the slide at once
  /// (and the picture), never the screens.
  void _loadFields() {
    _disposeFields();
    final s = _cur;
    for (final f in const [
      'heading',
      'sub',
      'date',
      'time',
      'place',
      'text',
      'who',
      'ref',
    ]) {
      final t = TextEditingController(text: s.field(f));
      t.addListener(() => _typed(f, t.text));
      _fields[f] = t;
    }
    for (final p in s.points) {
      _addPointBox(p);
    }
    _passageProblem = null;
  }

  void _addPointBox(String text, [int? at]) {
    final t = TextEditingController(text: text);
    t.addListener(_pointsTyped);
    final f = FocusNode();
    if (at == null) {
      _points.add(t);
      _pointFocus.add(f);
    } else {
      _points.insert(at, t);
      _pointFocus.insert(at, f);
    }
  }

  void _typed(String field, String value) {
    final s = _cur;
    if (s.field(field) == value) return;
    _changed = true;
    final next = switch (field) {
      'heading' => s.copyWith(heading: value),
      'sub' => s.copyWith(sub: value),
      'date' => s.copyWith(date: value),
      'time' => s.copyWith(time: value),
      'place' => s.copyWith(place: value),
      'text' => s.copyWith(text: value),
      'who' => s.copyWith(who: value),
      'ref' => s.copyWith(ref: value),
      _ => s,
    };
    setState(() {
      _slides[_sel] = next;
      _stopPlay();
    });
    if (field == 'ref') _findSoon();
  }

  void _pointsTyped() {
    final now = [for (final t in _points) t.text];
    final s = _cur;
    if (now.length == s.points.length &&
        [
          for (var i = 0; i < now.length; i++) now[i] == s.points[i],
        ].every((x) => x)) {
      return;
    }
    _changed = true;
    setState(() {
      _slides[_sel] = s.copyWith(points: now);
      _stopPlay();
    });
  }

  /// Looks the typed passage up a moment after typing stops, with the same
  /// reader as the search box.
  void _findSoon() {
    _lookup?.cancel();
    _lookup = Timer(const Duration(milliseconds: 350), () => _find());
  }

  Future<void> _find() async {
    _lookup?.cancel();
    final at = _sel;
    final ref = _slides[at].ref.trim();
    if (ref.isEmpty) {
      setState(() {
        _slides[at] = _slides[at].copyWith(clearPassage: true);
        _passageProblem = null;
      });
      return;
    }
    String? problem;
    LyricItem? passage;
    try {
      // Read already, as it is once the Slides page has opened: no wait.
      final bible = BibleLibrary.peek('KJV') ?? await BibleLibrary.load();
      final reading = bible.read(ref);
      passage = LyricItem(
        id: 'p',
        kind: 'scripture',
        title: reading.reference,
        version: reading.version,
        verses: reading.verses,
      );
    } on BibleBookChoice catch (e) {
      problem = 'Which book: ${e.books.join(', ')}?';
    } on RuleError catch (e) {
      problem = e.message;
    } catch (_) {
      problem = 'The Bible could not be read. Try again.';
    }
    if (!mounted || at >= _slides.length || _slides[at].ref.trim() != ref) {
      return;
    }
    setState(() {
      _slides[at] = passage == null
          ? _slides[at].copyWith(clearPassage: true)
          : _slides[at].copyWith(passage: passage);
      if (at == _sel) _passageProblem = problem;
    });
  }

  // ---- Changes to the slides, with Undo ------------------------------------------

  void _snap() {
    _undo.add((slides: [..._slides], sel: _sel, look: _look));
    if (_undo.length > 40) _undo.removeAt(0);
    _changed = true;
  }

  void _doUndo() {
    if (_undo.isEmpty) {
      _say('Nothing to undo');
      return;
    }
    final u = _undo.removeLast();
    setState(() {
      _slides = u.slides;
      _look = u.look;
      _sel = math.min(u.sel, _slides.length - 1);
      _part = 0;
      _stopPlay();
      _loadFields();
    });
  }

  void _say(String message, {VoidCallback? undo}) =>
      planSay(context, message, undo: undo);

  void _choose(int i, {bool focus = false}) {
    final to = i.clamp(0, _slides.length - 1);
    setState(() {
      _stopPlay();
      if (to != _sel) {
        _sel = to;
        _part = 0;
        _loadFields();
      }
    });
    if (focus) _strip.requestFocus();
    _showChosen();
  }

  /// Each slide in the strip, for bringing the chosen one into view.
  final _thumbKeys = <int, GlobalKey>{};

  /// Scrolls the strip to the chosen slide: near it first when it is not
  /// built yet (the strip builds only what is in view), then exactly.
  void _showChosen([bool again = true]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final at = _thumbKeys[_sel]?.currentContext;
      if (at != null) {
        unawaited(
          Scrollable.ensureVisible(
            at,
            alignment: .5,
            duration: reduceAppMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 150),
          ),
        );
        return;
      }
      if (!again || !_stripScroll.hasClients) return;
      final p = _stripScroll.position;
      final each =
          (p.maxScrollExtent + p.viewportDimension) /
          math.max(1, _slides.length);
      _stripScroll.jumpTo(
        (each * _sel).clamp(p.minScrollExtent, p.maxScrollExtent),
      );
      _showChosen(false);
    });
  }

  void _move(int by) {
    final a = _sel, b = _sel + by;
    if (b < 0 || b >= _slides.length) return;
    setState(() {
      _snap();
      final s = _slides.removeAt(a);
      _slides.insert(b, s);
      _sel = b;
      _stopPlay();
    });
    _strip.requestFocus();
    _showChosen();
  }

  void _reorder(int from, int to) {
    if (to == from) return;
    setState(() {
      _snap();
      final s = _slides.removeAt(from);
      _slides.insert(to, s);
      _sel = to;
      _part = 0;
      _stopPlay();
      _loadFields();
    });
    _showChosen();
  }

  void _copy() {
    if (_slides.length >= deckSlidesLimit) {
      _say('A $_kindWord holds $deckSlidesLimit slides.');
      return;
    }
    setState(() {
      _snap();
      _slides.insert(_sel + 1, _cur);
      _sel++;
      _part = 0;
      _stopPlay();
      _loadFields();
    });
    _say('Made a copy: it is slide ${_sel + 1}');
    _showChosen();
  }

  void _delete() {
    if (_slides.length < 2) {
      _say('A $_kindWord keeps at least one slide');
      return;
    }
    final at = _sel;
    final gone = _slides[at];
    setState(() {
      _snap();
      _slides.removeAt(at);
      _sel = math.min(at, _slides.length - 1);
      _part = 0;
      _stopPlay();
      _loadFields();
    });
    _say(
      'Deleted slide ${at + 1} (${deckLayouts[gone.layout]})',
      undo: _doUndo,
    );
    _strip.requestFocus();
  }

  void _add() {
    if (_slides.length >= deckSlidesLimit) {
      _say('A $_kindWord holds $deckSlidesLimit slides.');
      return;
    }
    setState(() {
      _snap();
      _slides.insert(
        _sel + 1,
        _sermon
            ? const DeckSlide(layout: 'bullets', points: [''])
            : const DeckSlide(layout: 'text'),
      );
      _sel++;
      _part = 0;
      _stopPlay();
      _loadFields();
    });
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _firstField.requestFocus(),
    );
    _showChosen();
  }

  void _layout(String to) {
    if (_cur.layout == to) return;
    setState(() {
      _snap();
      _slides[_sel] = _cur.withLayout(to);
      _part = 0;
      _stopPlay();
      _loadFields();
    });
    if (to == 'verse' && _cur.ref.trim().isNotEmpty && _cur.passage == null) {
      unawaited(_find());
    }
  }

  void _setLook(String key, String? value) {
    setState(() {
      _snap();
      if (_everySlide) {
        _look = _look.withChoice(key, value);
      } else {
        // Choosing what every slide has already is no choice of this
        // slide's own.
        final base = _look[key];
        _slides[_sel] = _cur.copyWith(
          look: _cur.look.withChoice(key, value == base ? null : value),
        );
      }
      _part = 0;
      _stopPlay();
    });
  }

  void _reset() {
    setState(() {
      _snap();
      _slides[_sel] = _cur.copyWith(look: const DeckLook());
      _part = 0;
      _stopPlay();
    });
    _say('Slide ${_sel + 1} now follows the $_kindWord’s look', undo: _doUndo);
  }

  // ---- The item -------------------------------------------------------------------

  int get _secondsValue {
    final n = int.tryParse(_seconds.text.trim()) ?? deckSecondsDefault;
    return n.clamp(deckSecondsLeast, deckSecondsMost);
  }

  List<String> get _tagList =>
      lyricTagsFrom(_tags.text.split(',')).take(lyricTagsLimit).toList();

  /// The item as it would be saved now.
  LyricItem get _draft {
    final item = widget.item;
    final base = LyricItem(
      id: item?.id ?? newLyricId(),
      kind: widget.kind,
      title: _title.text.trim(),
      by: _sermon ? _speaker.text.trim() : '',
      detail: _sermon ? _when.text.trim() : '',
      updated: item?.updated ?? 0,
      tags: _tagList,
      archived: _archived,
      from: _sermon ? '' : _from,
      until: _sermon ? '' : _until,
      deck: [
        // A found passage is saved under the name it was found as.
        for (final s in _slides)
          s.layout == 'verse' && s.passage != null
              ? s.copyWith(ref: s.passage!.title)
              : s,
      ],
      deckLook: _look,
      speakerOnSlides: _sermon && _every,
      auto: !_sermon && _auto,
      loop: !_sermon && _loop,
      seconds: _sermon ? deckSecondsDefault : _secondsValue,
    );
    return _sermon ? base : deckSettled(base);
  }

  /// The draft for the picture: as it will be on the screens.
  LyricItem get _shown => LyricItem(
    id: widget.item?.id ?? 'draft',
    kind: widget.kind,
    title: _title.text.trim().isEmpty ? 'Untitled' : _title.text.trim(),
    by: _speaker.text.trim(),
    deck: _slides,
    deckLook: _look,
    speakerOnSlides: _sermon && _every,
  );

  String get _mode => c.lyrics.look.versesPerSlide;
  String get _cut => c.lyrics.look.cutMode;

  List<List<LyricSlide>> _groups() => deckScreenGroups(_shown, _cut);

  Future<void> _save() async {
    if (_lookup?.isActive ?? false) await _find();
    final item = _draft;
    try {
      item.validate();
    } on RuleError catch (e) {
      setState(() => _problem = e.message);
      _say(e.message);
      return;
    }
    final clash = libraryTitleClash(c.state.lyrics, item);
    final retitled =
        widget.item == null ||
        widget.item!.title.trim().toLowerCase() !=
            item.title.trim().toLowerCase();
    if (clash != null && retitled && mounted) {
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          key: const ValueKey('lyrics-duplicate'),
          title: Text('“${clash.title}” is in the Library already'),
          content: Text(
            'There is already ${_sermon ? 'a sermon' : 'an announcement'} called “${clash.title}” (${clash.summary}). Open that one, or save this as well?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              key: const ValueKey('lyrics-duplicate-save'),
              onPressed: () => Navigator.pop(context, 'save'),
              child: const Text('Save anyway'),
            ),
            FilledButton(
              key: const ValueKey('lyrics-duplicate-open'),
              onPressed: () => Navigator.pop(context, 'open'),
              child: const Text('Open the one there'),
            ),
          ],
        ),
      );
      if (!mounted || choice == null) return;
      if (choice == 'open') {
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<LyricItem>(
            builder: (_) =>
                SlideEditorPage(controller: c, item: clash, kind: clash.kind),
          ),
        );
        return;
      }
    }
    setState(() => _saving = true);
    final ok = await c.lyrics.save(item);
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      _changed = false;
      Navigator.of(context).pop(item);
    } else {
      final why = c.error ?? 'It could not be saved. Try again.';
      setState(() => _problem = why);
      _say(why);
    }
  }

  Future<void> _deleteItem() async {
    final gone = await LibraryActions(context, c).delete([widget.item!]);
    if (gone && mounted) {
      _changed = false;
      Navigator.of(context).pop();
    }
  }

  /// Puts an earlier version in the editor, to look at and save.
  void _restore(LyricItem v) {
    setState(() {
      _snap();
      _title.text = v.title;
      _speaker.text = v.by;
      if (_sermon) _when.text = v.detail;
      _tags.text = v.tags.join(', ');
      _every = v.speakerOnSlides;
      _auto = v.auto;
      _loop = v.loop;
      _seconds.text = '${v.seconds}';
      _from = v.from;
      _until = v.until;
      _archived = v.archived;
      _slides = [...deckOf(v)];
      if (_slides.isEmpty) _slides = [const DeckSlide(layout: 'text')];
      _look = v.deckLook;
      _sel = 0;
      _part = 0;
      _stopPlay();
      _loadFields();
      final d = DateTime.fromMillisecondsSinceEpoch(v.updated);
      String two(int n) => n.toString().padLeft(2, '0');
      _restored =
          '${libraryDayShort(v.updated, planDay(c.now.wall))}, ${two(d.hour)}:${two(d.minute)}';
    });
  }

  Future<void> _versions() async {
    final item = widget.item;
    if (item == null) return;
    final versions = c.state.lyricHistory.of(item.id);
    final today = planDay(c.now.wall);
    final chosen = await showDialog<LyricItem>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('slide-editor-versions'),
        title: const Text('Restore an earlier version'),
        content: SizedBox(
          width: 420,
          child: versions.isEmpty
              ? Text(
                  'None yet. Each time you save, the version before is kept here: the last $lyricVersionsEach, on this device.',
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < versions.length; i++)
                      ListTile(
                        key: ValueKey('slide-editor-version-$i'),
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.history),
                        title: Text(
                          versions[i].updated <= 0
                              ? 'Saved earlier'
                              : 'Saved ${libraryDayShort(versions[i].updated, today)}',
                        ),
                        subtitle: Text(
                          [
                            if (versions[i].title != item.title)
                              '“${versions[i].title}”',
                            versions[i].summaryFor(_cut),
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: TextButton(
                          key: ValueKey('slide-editor-restore-$i'),
                          onPressed: () => Navigator.pop(context, versions[i]),
                          child: const Text('Restore'),
                        ),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (chosen != null && mounted) _restore(chosen);
  }

  // ---- Previewing as the screens will show it --------------------------------------

  /// Every step the screens will show, in order: each slide, its continued
  /// slides, and each point shown one at a time.
  List<({int slide, LyricSlide shown, int part})> _steps() {
    final out = <({int slide, LyricSlide shown, int part})>[];
    final groups = _groups();
    for (var i = 0; i < groups.length; i++) {
      var part = -1;
      for (final s in groups[i]) {
        if (s.step == 0) part++;
        out.add((slide: i, shown: s, part: part));
      }
    }
    return out;
  }

  void _startPlay() {
    final steps = _steps();
    final at = steps.indexWhere((s) => s.slide == _sel);
    setState(() {
      _play = math.max(0, at);
      _playLeft = !_sermon && _auto ? _secondsValue : null;
    });
    _playTimer?.cancel();
    if (!_sermon && _auto) {
      _playTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (_play == null) return;
        final left = (_playLeft ?? _secondsValue) - 1;
        if (left > 0) {
          setState(() => _playLeft = left);
          return;
        }
        final n = _steps().length;
        if (_play! >= n - 1 && !_loop) {
          setState(() => _playLeft = 0);
          return;
        }
        _step(1);
      });
    }
  }

  void _stopPlay() {
    _play = null;
    _playLeft = null;
    _playTimer?.cancel();
    _playTimer = null;
  }

  void _step(int by) {
    final steps = _steps();
    if (_play == null || steps.isEmpty) return;
    final loops = !_sermon && _loop;
    var at = _play! + by;
    if (at >= steps.length) at = loops ? 0 : steps.length - 1;
    if (at < 0) at = loops ? steps.length - 1 : 0;
    setState(() {
      _play = at;
      _playLeft = !_sermon && _auto ? _secondsValue : null;
      if (steps[at].slide != _sel) {
        _sel = steps[at].slide;
        _loadFields();
      }
      _part = steps[at].part;
    });
  }

  // ---- Keys -------------------------------------------------------------------------

  bool get _typing {
    final focus = FocusManager.instance.primaryFocus?.context;
    return focus != null &&
        (focus.widget is EditableText ||
            focus.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  KeyEventResult _pageKeys(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final ctrl =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    if (ctrl &&
        !HardwareKeyboard.instance.isShiftPressed &&
        e.logicalKey == LogicalKeyboardKey.keyZ &&
        !_typing) {
      _doUndo();
      return KeyEventResult.handled;
    }
    if (_play != null && !_typing && !_strip.hasPrimaryFocus) {
      if (e.logicalKey == LogicalKeyboardKey.space ||
          e.logicalKey == LogicalKeyboardKey.arrowRight) {
        _step(1);
        return KeyEventResult.handled;
      }
      if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
        _step(-1);
        return KeyEventResult.handled;
      }
      if (e.logicalKey == LogicalKeyboardKey.escape) {
        setState(_stopPlay);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _stripKeys(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final k = e.logicalKey;
    final alt = HardwareKeyboard.instance.isAltPressed;
    final back =
        k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowLeft;
    final on =
        k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.arrowRight;
    if (alt && (back || on)) {
      _move(back ? -1 : 1);
      return KeyEventResult.handled;
    }
    if (back || on) {
      _choose(_sel + (back ? -1 : 1), focus: true);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.home) {
      _choose(0, focus: true);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.end) {
      _choose(_slides.length - 1, focus: true);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.delete) {
      _delete();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      _firstField.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ---- The page --------------------------------------------------------------------

  Future<bool> _leave() async {
    if (!_changed) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('slide-editor-leave'),
        title: const Text('Leave without saving?'),
        content: Text(
          'The changes to this $_kindWord are not saved. The Library and the screens stay as they were.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            key: const ValueKey('slide-editor-leave-yes'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    return leave ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final title = _title.text.trim().isEmpty ? 'Untitled' : _title.text.trim();
    final phone = MediaQuery.sizeOf(context).width < 600;
    final groups = _groups();
    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (popped, _) async {
        if (popped) return;
        if (await _leave() && context.mounted) {
          _changed = false;
          Navigator.of(context).pop();
        }
      },
      child: Focus(
        focusNode: _page,
        onKeyEvent: _pageKeys,
        child: Scaffold(
          appBar: AppBar(
            flexibleSpace: finishBar(context),
            titleSpacing: 0,
            title: Text(
              '${widget.item == null ? (_sermon ? 'New sermon' : 'New announcement') : (_sermon ? 'Edit sermon' : 'Edit announcement')} · $title',
              key: const ValueKey('slide-editor-title'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              IconButton(
                key: const ValueKey('slide-editor-undo'),
                tooltip: 'Undo (Ctrl+Z)',
                onPressed: _undo.isEmpty ? null : _doUndo,
                icon: const Icon(Icons.undo),
              ),
              if (widget.item != null)
                PopupMenuButton<String>(
                  key: const ValueKey('slide-editor-menu'),
                  tooltip: 'More',
                  onSelected: (v) => v == 'versions'
                      ? unawaited(_versions())
                      : unawaited(_deleteItem()),
                  itemBuilder: (ctx) => appMenuEntries<String>(ctx, [
                    const AppMenuAction(
                      'versions',
                      'Restore an earlier version…',
                      key: ValueKey('slide-editor-versions-open'),
                    ),
                    AppMenuAction(
                      'delete',
                      'Delete this $_kindWord…',
                      destructive: true,
                      key: const ValueKey('slide-editor-delete'),
                    ),
                  ]),
                ),
              const SizedBox(width: 4),
              if (phone)
                IconButton.filled(
                  key: const ValueKey('slide-editor-save'),
                  tooltip: 'Save $_kindWord',
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.check),
                )
              else
                FilledButton.icon(
                  key: const ValueKey('slide-editor-save'),
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.check, size: 20),
                  label: Text('Save $_kindWord'),
                ),
              const SizedBox(width: 12),
            ],
          ),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, space) {
                final wide = space.maxWidth >= SlideEditorPage.wideWidth;
                final head = _head(wide);
                if (wide) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        head,
                        const SizedBox(height: 10),
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                width: 228,
                                child: _stripColumn(groups, wide: true),
                              ),
                              const SizedBox(width: 12),
                              Expanded(child: _formColumn(groups, wide: true)),
                              const SizedBox(width: 12),
                              SizedBox(
                                width: math.min(
                                  492,
                                  math.max(380, space.maxWidth * .36),
                                ),
                                child: _previewColumn(groups, wide: true),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }
                return ListView(
                  key: const ValueKey('slide-editor-narrow'),
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                  children: [
                    head,
                    const SizedBox(height: 10),
                    _stripColumn(groups, wide: false),
                    const SizedBox(height: 10),
                    _previewColumn(groups, wide: false),
                    const SizedBox(height: 10),
                    _formColumn(groups, wide: false),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  // ---- The item's own fields ----------------------------------------------------------

  Widget _field(
    String key,
    TextEditingController t,
    String label, {
    String? hint,
    int limit = 120,
    FocusNode? focus,
    int? lines,
    ValueChanged<String>? submitted,
  }) => TextField(
    key: ValueKey(key),
    controller: t,
    focusNode: focus,
    maxLength: limit,
    minLines: lines,
    maxLines: lines == null ? 1 : 12,
    onSubmitted: submitted,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      counterText: '',
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      alignLabelWithHint: lines != null,
    ),
  );

  Widget _switch(String key, bool on, String label, ValueChanged<bool> set) =>
      MergeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Switch(key: ValueKey(key), value: on, onChanged: set),
            const SizedBox(width: 6),
            Flexible(child: Text(label)),
          ],
        ),
      );

  Widget _head(bool wide) {
    Widget box(Widget child, double width) =>
        SizedBox(width: wide ? width : double.infinity, child: child);
    final colors = appColors(context);
    final today = planDay(c.now.wall);
    Future<void> pick(bool first) async {
      final now = DateTime.parse(today);
      final current = DateTime.tryParse(first ? _from : _until);
      final picked = await showAppDatePicker(
        context,
        initialDate: current ?? now,
        firstDate: DateTime(now.year - 2),
        lastDate: DateTime(now.year + 5),
        currentDate: now,
        helpText: first ? 'Show from' : 'Show until',
      );
      if (picked == null || !mounted) return;
      final day = planDay(picked.millisecondsSinceEpoch);
      setState(() {
        _changed = true;
        if (first) {
          _from = day;
          if (_until.isNotEmpty && _until.compareTo(day) < 0) _until = day;
        } else {
          _until = day;
          if (_from.isNotEmpty && _from.compareTo(day) > 0) _from = day;
        }
      });
    }

    Widget date(String label, String day, bool first) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: OutlinedButton.icon(
            key: ValueKey(first ? 'lyrics-editor-from' : 'lyrics-editor-until'),
            onPressed: () => pick(first),
            icon: const Icon(Icons.event_outlined, size: 18),
            label: Text(
              day.isEmpty
                  ? '$label: any day'
                  : '$label: ${libraryDayName(day, today)}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        if (day.isNotEmpty)
          IconButton(
            key: ValueKey(
              first ? 'lyrics-editor-from-clear' : 'lyrics-editor-until-clear',
            ),
            tooltip: first ? 'No first day' : 'No last day',
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() {
              _changed = true;
              first ? _from = '' : _until = '';
            }),
            icon: const Icon(Icons.close, size: 18),
          ),
      ],
    );
    final fields = _sermon
        ? <Widget>[
            box(
              _field(
                'slide-editor-item-title',
                _title,
                'Sermon title',
                limit: lyricTitleLimit,
              ),
              250,
            ),
            box(_field('slide-editor-speaker', _speaker, 'Speaker'), 170),
            box(
              _field(
                'slide-editor-when',
                _when,
                'Date or series',
                hint: '7 December · Advent series',
              ),
              200,
            ),
            box(
              _field(
                'lyrics-editor-tags',
                _tags,
                'Tags, separated by commas',
                limit: 200,
              ),
              180,
            ),
            _switch(
              'slide-editor-every',
              _every,
              'Speaker’s name small on every slide',
              (v) => setState(() {
                _changed = true;
                _every = v;
              }),
            ),
          ]
        : <Widget>[
            box(
              _field(
                'slide-editor-item-title',
                _title,
                'Title',
                limit: lyricTitleLimit,
              ),
              220,
            ),
            box(
              _field(
                'lyrics-editor-tags',
                _tags,
                'Tags, separated by commas',
                limit: 200,
              ),
              170,
            ),
            date('Show from', _from, true),
            date('Until', _until, false),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: _switch(
                    'slide-editor-auto',
                    _auto,
                    'Move on by itself every',
                    (v) => setState(() {
                      _changed = true;
                      _auto = v;
                      _stopPlay();
                    }),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 64,
                  child: TextField(
                    key: const ValueKey('slide-editor-seconds'),
                    controller: _seconds,
                    enabled: _auto,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    maxLength: 3,
                    onChanged: (_) => setState(() => _changed = true),
                    decoration: const InputDecoration(
                      counterText: '',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text('seconds', style: TextStyle(color: colors.text)),
              ],
            ),
            _switch(
              'slide-editor-loop',
              _loop,
              'Start again after the last',
              (v) => setState(() {
                _changed = true;
                _loop = v;
              }),
            ),
          ];
    return AppPanel(
      key: const ValueKey('slide-editor-head'),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: fields,
          ),
          if (_restored != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'The version saved $_restored is in the editor. Save to keep it, or leave to keep things as they were.',
                key: const ValueKey('lyrics-editor-restored'),
                style: TextStyle(fontSize: 13, color: colors.warning),
              ),
            ),
          if (_problem != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _problem!,
                key: const ValueKey('lyrics-editor-problem'),
                style: TextStyle(color: colors.error),
              ),
            ),
        ],
      ),
    );
  }

  // ---- The strip ----------------------------------------------------------------------

  Json _fieldOf(LyricSlide s, String key) {
    final l = c.lyrics;
    return {
      'v': 1,
      'key': key,
      'kind': LyricsController.screenKind(_shown, s),
      ...s.toJson(),
      'bg': s.bg ?? l.backgroundFor(LyricTarget.second),
      'dim': l.look.dim,
      'size': l.look.size,
      'align': s.align ?? l.look.align,
      'motion': false,
      'shadow': l.look.shadow,
    };
  }

  /// A slide drawn small, exactly as the screens draw it.
  Widget _mini(LyricSlide? s, String key) => AspectRatio(
    aspectRatio: 16 / 9,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: ColoredBox(
        color: Colors.black,
        child: ExcludeSemantics(
          child: s == null
              ? Center(
                  child: Text(
                    'Empty slide',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: .7),
                      fontSize: 11,
                    ),
                  ),
                )
              : LyricStage(data: _fieldOf(s, key)),
        ),
      ),
    ),
  );

  /// The full picture of each part of [group]: a part's last step, with all
  /// its points.
  List<LyricSlide> _partsOf(List<LyricSlide> group) => [
    for (var i = 0; i < group.length; i++)
      if (i == group.length - 1 || group[i + 1].step == 0) group[i],
  ];

  Widget _thumb(int i, List<LyricSlide> group, {required bool wide}) {
    final colors = appColors(context);
    final s = _slides[i];
    final parts = _partsOf(group);
    final selected = i == _sel;
    final small = TextStyle(fontSize: 11, color: colors.muted);
    final more = parts.length - 1;
    return Padding(
      key: ValueKey('slide-thumb-$i-${identityHashCode(s)}'),
      padding: wide
          ? const EdgeInsets.only(bottom: 8)
          : const EdgeInsets.only(right: 8),
      child: Semantics(
        selected: selected,
        button: true,
        label:
            'Slide ${i + 1}, ${deckLayouts[s.layout]}${more > 0 ? ', continues on $more more' : ''}',
        child: ReorderableDragStartListener(
          key: _thumbKeys.putIfAbsent(i, GlobalKey.new),
          index: i,
          enabled: _slides.length > 1,
          child: Material(
            color: selected
                ? colors.accent.withValues(alpha: .14)
                : colors.input,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: selected ? colors.accent : colors.border,
                width: 2,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: ValueKey('slide-thumb-tap-$i'),
              onTap: () => _choose(i, focus: true),
              child: SizedBox(
                width: wide ? null : 170,
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(2, 0, 2, 4),
                          child: Row(
                            children: [
                              Text(
                                '${i + 1}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: colors.text,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  deckLayouts[s.layout]!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: small,
                                ),
                              ),
                              if (!s.look.isEmpty)
                                Tooltip(
                                  message: 'Changed for this slide only',
                                  child: _dot(colors.warning),
                                ),
                            ],
                          ),
                        ),
                        _mini(parts.isEmpty ? null : parts.first, 'thumb:$i:0'),
                        for (var p = 1; p < parts.length; p++) ...[
                          const SizedBox(height: 5),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border(
                                top: BorderSide(color: colors.warning),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(2, 4, 2, 4),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.subdirectory_arrow_right,
                                    size: 13,
                                    color: colors.warning,
                                  ),
                                  const SizedBox(width: 3),
                                  Expanded(
                                    child: Text(
                                      '${i + 1} continued${parts.length > 2 ? ' (${p + 1})' : ''}',
                                      key: ValueKey(
                                        'slide-thumb-continued-$i-$p',
                                      ),
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: colors.warning,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          _mini(parts[p], 'thumb:$i:$p'),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _stripColumn(List<List<LyricSlide>> groups, {required bool wide}) {
    final colors = appColors(context);
    final total = groups.fold(0, (n, g) => n + _partsOf(g).length);
    final extra = total - _slides.length;
    Widget tool(String key, String tip, IconData icon, VoidCallback? on) =>
        IconButton(
          key: ValueKey(key),
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          onPressed: on,
          icon: Icon(icon, size: 20),
        );
    final list = Focus(
      focusNode: _strip,
      onKeyEvent: _stripKeys,
      child: Semantics(
        label: 'Slides, in order',
        child: ReorderableListView.builder(
          key: const ValueKey('slide-strip'),
          scrollController: _stripScroll,
          buildDefaultDragHandles: false,
          scrollDirection: wide ? Axis.vertical : Axis.horizontal,
          shrinkWrap: !wide,
          itemCount: _slides.length,
          onReorderItem: _reorder,
          proxyDecorator: (child, _, _) =>
              Material(color: Colors.transparent, child: child),
          itemBuilder: (context, i) => wide
              ? _thumb(i, groups[i], wide: wide)
              : Align(
                  key: ValueKey(
                    'slide-thumb-row-$i-${identityHashCode(_slides[i])}',
                  ),
                  alignment: Alignment.topCenter,
                  child: _thumb(i, groups[i], wide: wide),
                ),
        ),
      ),
    );
    return AppPanel(
      key: const ValueKey('slide-editor-strip'),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'SLIDES · ${_slides.length}${extra > 0 ? ' (+$extra continued)' : ''}',
            key: const ValueKey('slide-strip-label'),
            style: sectionLabelStyle(context),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              tool(
                'slide-up',
                'Move the slide up (Alt+Up)',
                Icons.arrow_upward,
                _sel == 0 ? null : () => _move(-1),
              ),
              tool(
                'slide-down',
                'Move the slide down (Alt+Down)',
                Icons.arrow_downward,
                _sel == _slides.length - 1 ? null : () => _move(1),
              ),
              tool(
                'slide-copy',
                'Make a copy of the slide',
                Icons.copy_outlined,
                _copy,
              ),
              tool(
                'slide-delete',
                'Delete the slide (Delete key)',
                Icons.delete_outline,
                _slides.length < 2 ? null : _delete,
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (wide)
            Expanded(child: list)
          else
            SizedBox(height: _stripHeight(groups), child: list),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const ValueKey('slide-add'),
            onPressed: _add,
            child: const Text('+ Add a slide'),
          ),
          const SizedBox(height: 6),
          Text(
            'Up and Down choose · Alt with them moves · drag to reorder · Ctrl+Z undoes',
            style: TextStyle(fontSize: 12, color: colors.muted),
          ),
        ],
      ),
    );
  }

  /// The sideways strip's height on a phone: the tallest slide in it, with
  /// its continued slides under it.
  double _stripHeight(List<List<LyricSlide>> groups) {
    final scale = MediaQuery.textScalerOf(context).scale(11) / 11;
    final most = groups.fold(1, (n, g) => math.max(n, _partsOf(g).length));
    const picture = 160 * 9 / 16;
    final label = 18 * scale;
    return 14 + label + picture + (most - 1) * (picture + label + 13);
  }

  // ---- The form -----------------------------------------------------------------------

  Widget _formColumn(List<List<LyricSlide>> groups, {required bool wide}) {
    final colors = appColors(context);
    final s = _cur;
    final muted = TextStyle(fontSize: 12, color: colors.muted);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'SLIDE ${_sel + 1} OF ${_slides.length} · ${deckLayouts[s.layout]!.toUpperCase()}',
          key: const ValueKey('slide-form-label'),
          style: sectionLabelStyle(context),
        ),
        const SizedBox(height: 8),
        _layoutButtons(),
        const SizedBox(height: 12),
        ..._layoutFields(s, groups[_sel], muted),
        if (s.keptFields.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            key: const ValueKey('slide-form-kept'),
            padding: const EdgeInsets.only(left: 10),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: colors.border, width: 2)),
            ),
            child: Text(
              'Also kept on this slide, not shown in this layout: ${s.keptFields.map((f) => DeckSlide.fieldNames[f]).join(', ')}. Choose another layout to use them again.',
              style: muted,
            ),
          ),
        ],
      ],
    );
    return AppPanel(
      key: const ValueKey('slide-editor-form'),
      padding: EdgeInsets.zero,
      child: wide
          ? ListView(
              key: const ValueKey('slide-form-scroll'),
              padding: const EdgeInsets.all(14),
              children: [body],
            )
          : Padding(padding: const EdgeInsets.all(14), child: body),
    );
  }

  Widget _layoutButtons() {
    final colors = appColors(context);
    return LayoutBuilder(
      builder: (context, space) {
        final columns = space.maxWidth >= 520
            ? 7
            : space.maxWidth >= 380
            ? 4
            : 3;
        const gap = 6.0;
        final width = (space.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          key: const ValueKey('slide-layouts'),
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final e in deckLayouts.entries)
              SizedBox(
                width: width,
                child: Semantics(
                  selected: _cur.layout == e.key,
                  button: true,
                  label: e.value,
                  child: Material(
                    color: _cur.layout == e.key
                        ? colors.accent.withValues(alpha: .14)
                        : colors.input,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: BorderSide(
                        color: _cur.layout == e.key
                            ? colors.accent
                            : colors.border,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: ValueKey('slide-layout-${e.key}'),
                      onTap: () => _layout(e.key),
                      child: ExcludeSemantics(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(4, 5, 4, 4),
                          child: Column(
                            children: [
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 74),
                                child: AspectRatio(
                                  aspectRatio: 16 / 9,
                                  child: CustomPaint(
                                    painter: _LayoutShape(
                                      e.key,
                                      line: colors.muted,
                                      frame: colors.border,
                                      heading: _cur.layout == e.key
                                          ? colors.accent
                                          : colors.warning,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                e.value,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                style: TextStyle(
                                  fontSize: 11,
                                  height: 1.2,
                                  color: _cur.layout == e.key
                                      ? colors.accent
                                      : colors.text,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  List<Widget> _layoutFields(
    DeckSlide s,
    List<LyricSlide> group,
    TextStyle muted,
  ) {
    final colors = appColors(context);
    const gap = SizedBox(height: 10);
    Widget f(
      String name,
      String label, {
      String? hint,
      int limit = deckLineLength,
      bool first = false,
      int? lines,
      ValueChanged<String>? submitted,
    }) => _field(
      'slide-field-$name',
      _fields[name]!,
      label,
      hint: hint,
      limit: limit,
      focus: first ? _firstField : null,
      lines: lines,
      submitted: submitted,
    );
    final size = s.look.over(_look).size;
    final parts = deckParts(s, size);
    final meter = deckContinuing.contains(s.layout)
        ? _meter(s, size, parts.length)
        : const <Widget>[];
    switch (s.layout) {
      case 'title':
        final fill = [
          _speaker.text.trim(),
          _when.text.split('·').first.trim(),
        ].where((x) => x.isNotEmpty).join(' · ');
        return [
          f(
            'heading',
            _sermon ? 'Heading (the sermon title)' : 'Heading',
            first: true,
          ),
          gap,
          f(
            'sub',
            'Line under it (optional)',
            hint: _sermon ? 'Speaker, date or series' : 'A short line',
          ),
          if (_sermon && _title.text.trim().isNotEmpty) ...[
            gap,
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                key: const ValueKey('slide-fill-title'),
                onPressed: () {
                  setState(_snap);
                  _fields['heading']!.text = _title.text.trim();
                  _fields['sub']!.text = fill;
                },
                child: Text(
                  'Fill in from the sermon: ${[_title.text.trim(), if (fill.isNotEmpty) fill].join(' · ')}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ];
      case 'details':
        return [
          f('heading', 'Heading', first: true),
          gap,
          LayoutBuilder(
            builder: (context, space) {
              final two = space.maxWidth >= 360;
              final date = f('date', 'Date', hint: 'Saturday 13 December');
              final time = f('time', 'Time', hint: '10 am');
              return two
                  ? Row(
                      children: [
                        Expanded(child: date),
                        const SizedBox(width: 10),
                        Expanded(child: time),
                      ],
                    )
                  : Column(children: [date, gap, time]);
            },
          ),
          gap,
          f('place', 'Place', hint: 'Church hall'),
        ];
      case 'bullets':
        final starts = {
          for (final p in parts.skip(1))
            if (p.points.isNotEmpty) p.points.first,
        };
        return [
          f('heading', 'Heading', first: true),
          gap,
          Text('Points (Enter adds the next one)', style: muted),
          const SizedBox(height: 4),
          for (var i = 0; i < _points.length; i++) ...[
            if (starts.contains(i))
              Container(
                key: ValueKey('slide-continues-$i'),
                margin: const EdgeInsets.symmetric(vertical: 4),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.warning),
                ),
                child: Row(
                  children: [
                    Icon(Icons.arrow_downward, size: 14, color: colors.warning),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Continues on the next slide from here',
                        style: TextStyle(fontSize: 12, color: colors.warning),
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: colors.warning,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: _pointBox(i)),
                  IconButton(
                    key: ValueKey('slide-point-remove-$i'),
                    tooltip: 'Remove point ${i + 1}',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _removePoint(i),
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ],
              ),
            ),
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              key: const ValueKey('slide-point-add'),
              onPressed: _points.length >= deckPointsLimit
                  ? null
                  : () => _insertPoint(_points.length),
              child: const Text('+ Point'),
            ),
          ),
          gap,
          ...meter,
          gap,
          _switch(
            'slide-reveal',
            s.reveal,
            'Show the points one at a time: each Next shows the next point',
            (v) => setState(() {
              _snap();
              _slides[_sel] = _cur.copyWith(reveal: v);
              _stopPlay();
            }),
          ),
        ];
      case 'text':
        return [
          f('heading', 'Heading (optional)', first: true),
          gap,
          f('text', 'Words', limit: deckTextLength, lines: 4),
          gap,
          f('sub', 'Small line under the words (optional)'),
          gap,
          ...meter,
        ];
      case 'quote':
        return [
          f('text', 'The quote', limit: deckTextLength, lines: 4, first: true),
          gap,
          f('who', 'Who said it', hint: 'Name, or book and verse'),
          gap,
          ...meter,
        ];
      case 'verse':
        final p = s.passage;
        final n = group.length;
        return [
          f(
            'ref',
            'Passage',
            hint: 'John 3:16 or Psalm 23:1-3',
            first: true,
            submitted: (_) => unawaited(_find()),
          ),
          gap,
          Container(
            key: const ValueKey('slide-passage-note'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: p == null ? colors.warning : colors.border,
              ),
            ),
            child: Text(
              p != null
                  ? 'Found in the ${p.version == 'KJV' ? 'King James Version' : p.version}: ${p.title}, ${p.verses.length == 1 ? '1 verse' : '${p.verses.length} verses'}. ${n == 1 ? '1 slide' : '$n slides'} with Verses per slide set to ${versesPerSlideChoices[_mode] ?? 'Fill the screen'} (on the Slides page, under Look, for every passage).'
                  : _passageProblem ??
                        (s.ref.trim().isEmpty
                            ? 'Type a reference, as in the search box.'
                            : 'Looking it up…'),
              style: TextStyle(
                fontSize: 12,
                color: p == null ? colors.warning : colors.muted,
              ),
            ),
          ),
        ];
      case 'picture':
        final pic = s.picture;
        return [
          Row(
            children: [
              Expanded(
                child: Text(
                  pic == null
                      ? 'No picture chosen yet. Until one is, the screens show the caption alone.'
                      : 'Picture · ${pic.shape} · ${pic.width} × ${pic.height}',
                  key: const ValueKey('slide-picture-file'),
                  style: muted,
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                key: const ValueKey('slide-picture-choose'),
                onPressed: _choosePicture,
                child: Text(
                  pic == null ? 'Choose a picture…' : 'Change picture…',
                ),
              ),
            ],
          ),
          if (_heavy case final added? when pic?.id == added.picture.id) ...[
            gap,
            HeavyPictureNote(
              added: added,
              name: deckSlideName(s, _sel),
              onLighter: () => unawaited(_lighter()),
              onKeep: () => setState(() => _heavy = null),
            ),
          ],
          gap,
          f('heading', 'Caption (optional)', first: true),
          if (pic != null) ...[
            gap,
            PictureShapeControls(
              key: ValueKey('slide-picture-shape-$_sel'),
              picture: pic,
              keyPrefix: 'slide-picture',
              what: 'picture',
              onChanged: (p) => setState(() {
                _snap();
                _changed = true;
                _slides[_sel] = _cur.copyWith(picture: p);
                _stopPlay();
              }),
            ),
          ],
        ];
    }
    return const [];
  }

  List<Widget> _meter(DeckSlide s, String? size, int parts) {
    final colors = appColors(context);
    final m = deckLinesMeter(s, size);
    if (m.need == 0) return const [];
    final over = parts > 1;
    final ink = over ? colors.warning : colors.success;
    final heading = lyricShownLine(s.heading.trim());
    final name = s.layout == 'quote' || heading.isEmpty
        ? 'Continued'
        : '$heading, continued';
    return [
      Row(
        key: const ValueKey('slide-meter'),
        children: [
          Flexible(
            child: Text(
              over
                  ? 'Needs ${m.need} lines; ${m.fit} fit at this size'
                  : 'Fits: ${m.need} of ${m.fit} lines',
              style: TextStyle(
                fontSize: 12,
                color: over ? colors.warning : colors.muted,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: math.min(1, m.need / math.max(1, m.fit)),
                minHeight: 5,
                color: ink,
                backgroundColor: colors.border,
              ),
            ),
          ),
        ],
      ),
      if (over) ...[
        const SizedBox(height: 8),
        Container(
          key: const ValueKey('slide-continued-note'),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: colors.warning),
          ),
          child: Text(
            'This carries on over $parts slides, so the words stay readable from the back. The extra slide${parts > 2 ? 's are' : ' is'} called “$name”, as shown in the strip. To keep it on one slide, shorten it or choose Smaller text.',
            style: TextStyle(fontSize: 12, color: colors.warning),
          ),
        ),
      ],
    ];
  }

  Widget _pointBox(int i) => Focus(
    onKeyEvent: (node, e) {
      if (e is! KeyDownEvent) return KeyEventResult.ignored;
      if (e.logicalKey == LogicalKeyboardKey.enter ||
          e.logicalKey == LogicalKeyboardKey.numpadEnter) {
        _insertPoint(i + 1);
        return KeyEventResult.handled;
      }
      if (e.logicalKey == LogicalKeyboardKey.backspace &&
          _points[i].text.isEmpty &&
          _points.length > 1) {
        _removePoint(i, focusBefore: true);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    skipTraversal: true,
    child: TextField(
      key: ValueKey('slide-point-$i'),
      controller: _points[i],
      focusNode: _pointFocus[i],
      maxLength: deckPointLength,
      decoration: InputDecoration(
        counterText: '',
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        hintText: 'Point ${i + 1}',
      ),
      inputFormatters: [FilteringTextInputFormatter.deny('\n')],
    ),
  );

  void _insertPoint(int at) {
    if (_points.length >= deckPointsLimit) return;
    setState(() {
      _addPointBox('', at);
      _slides[_sel] = _cur.copyWith(points: [for (final t in _points) t.text]);
      _changed = true;
      _stopPlay();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (at < _pointFocus.length) _pointFocus[at].requestFocus();
    });
  }

  void _removePoint(int i, {bool focusBefore = false}) {
    setState(() {
      _snap();
      _points.removeAt(i).dispose();
      _pointFocus.removeAt(i).dispose();
      if (_points.isEmpty) _addPointBox('');
      _slides[_sel] = _cur.copyWith(points: [for (final t in _points) t.text]);
      _stopPlay();
    });
    if (focusBefore) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final to = math.max(0, i - 1);
        if (to < _pointFocus.length) _pointFocus[to].requestFocus();
      });
    }
  }

  // ---- The picture and the look ------------------------------------------------------

  Widget _previewColumn(List<List<LyricSlide>> groups, {required bool wide}) {
    final colors = appColors(context);
    final s = _cur;
    final group = groups[_sel];
    final parts = _partsOf(group);
    final steps = _play == null ? null : _steps();
    final at = steps == null ? null : steps[math.min(_play!, steps.length - 1)];
    _part = math.min(_part, math.max(0, parts.length - 1));
    final shown = at?.shown ?? (parts.isEmpty ? null : parts[_part]);
    final muted = TextStyle(fontSize: 12, color: colors.muted);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('ON THE SCREENS', style: sectionLabelStyle(context)),
            if (_play != null)
              _badge('As the screens will show it')
            else if (parts.length > 1)
              for (var j = 0; j < parts.length; j++)
                ChoiceChip(
                  key: ValueKey('slide-part-$j'),
                  showCheckmark: false,
                  label: Text(
                    j == 0
                        ? 'Slide ${_sel + 1}'
                        : '${_sel + 1} continued${parts.length > 2 ? ' (${j + 1})' : ''}',
                  ),
                  selected: j == _part,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() => _part = j),
                )
            else if (s.layout == 'bullets' && s.reveal)
              _badge('Points one at a time'),
          ],
        ),
        const SizedBox(height: 8),
        Semantics(
          label: 'The slide as the screens will show it',
          child: Stack(
            children: [
              _mini(shown, 'preview:$_sel'),
              if (s.layout == 'picture' && s.picture == null && _play == null)
                Positioned.fill(
                  child: IgnorePointer(child: _pictureStandIn(shown)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (steps == null)
          OutlinedButton.icon(
            key: const ValueKey('slide-play'),
            onPressed: _startPlay,
            icon: const Icon(Icons.play_arrow),
            label: const Text('Preview as the screens will show it'),
          )
        else
          _playControls(steps, at!),
        const SizedBox(height: 10),
        SegmentedButton<bool>(
          key: const ValueKey('slide-look-scope'),
          showSelectedIcon: false,
          style: const ButtonStyle(
            visualDensity: VisualDensity.compact,
            padding: WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 6),
            ),
            textStyle: WidgetStatePropertyAll(
              TextStyle(fontSize: 13, fontFamily: appFontFamily),
            ),
          ),
          segments: [
            const ButtonSegment(value: false, label: Text('This slide only')),
            ButtonSegment(
              value: true,
              label: Text(
                'Every slide (the $_kindWord’s look)',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
          selected: {_everySlide},
          onSelectionChanged: (v) => setState(() => _everySlide = v.first),
        ),
        const SizedBox(height: 10),
        ..._lookRows(),
        const SizedBox(height: 8),
        if (!_everySlide)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton(
                key: const ValueKey('slide-reset'),
                onPressed: s.look.isEmpty ? null : _reset,
                child: Text('Reset to the $_kindWord’s look'),
              ),
              Text(
                s.look.isEmpty
                    ? 'This slide follows the $_kindWord’s look'
                    : '${s.look.count} ${s.look.count == 1 ? 'change' : 'changes'} for this slide only (marked with a dot)',
                key: const ValueKey('slide-reset-note'),
                style: TextStyle(
                  fontSize: 12,
                  color: s.look.isEmpty ? colors.muted : colors.warning,
                ),
              ),
            ],
          )
        else
          Text(
            'Changes here apply to every slide of this $_kindWord, except what a slide has changed for itself.',
            style: muted,
          ),
        const SizedBox(height: 8),
        Text(
          'Fonts, the drop shadow and Dim are set once, on the Slides page under Look, for everything on the screens.',
          style: muted,
        ),
      ],
    );
    return AppPanel(
      key: const ValueKey('slide-editor-preview'),
      padding: EdgeInsets.zero,
      child: wide
          ? ListView(
              key: const ValueKey('slide-preview-scroll'),
              padding: const EdgeInsets.all(14),
              children: [body],
            )
          : Padding(padding: const EdgeInsets.all(14), child: body),
    );
  }

  /// A picture just picked that is heavy, until it is dealt with.
  AddedPicture? _heavy;

  /// Chooses the picture of the Picture with caption slide chosen.
  Future<void> _choosePicture() async {
    final added = await pickAndKeepPicture(
      context,
      c.lyrics.pictures,
      c.port.pickSlidePicture,
    );
    if (added == null || !mounted) return;
    final before = _cur.picture;
    setState(() {
      _snap();
      _changed = true;
      // Another picture keeps Fit or Fill and the sides chosen.
      _slides[_sel] = _cur.copyWith(
        picture: before == null
            ? added.picture
            : added.picture.copyWith(fit: before.fit, sides: before.sides),
      );
      _heavy = added.heavy ? added : null;
      _stopPlay();
    });
  }

  Future<void> _lighter() async {
    final pic = _cur.picture;
    if (pic == null) return;
    try {
      final light = await c.lyrics.pictures.lighter(pic);
      if (!mounted) return;
      setState(() {
        _snap();
        _changed = true;
        _slides[_sel] = _cur.copyWith(picture: light.picture);
        _heavy = null;
      });
      _say('Made lighter: ${pictureFileSize(light.bytes)}.');
    } catch (e) {
      if (mounted) _say('It could not be made lighter.');
    }
  }

  /// The stand-in picture of a Picture with caption slide with no picture
  /// chosen yet, in the editor only: the screens show the caption alone.
  Widget _pictureStandIn(LyricSlide? s) => LayoutBuilder(
    builder: (context, space) {
      final w = space.maxWidth;
      return Align(
        alignment: const Alignment(0, -.35),
        child: Container(
          key: const ValueKey('slide-picture-stand-in'),
          width: w * .5,
          height: w * .5 * 9 / 16,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(w * .012),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xff5b7fb8), Color(0xff1b1830)],
            ),
          ),
          child: Icon(
            Icons.image_outlined,
            color: Colors.white.withValues(alpha: .6),
            size: w * .08,
          ),
        ),
      );
    },
  );

  /// The small dot that marks a choice made for one slide.
  Widget _dot(Color color) => Container(
    width: 7,
    height: 7,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );

  Widget _badge(String text) {
    final colors = appColors(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.warning),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, color: colors.warning)),
    );
  }

  Widget _playControls(
    List<({int slide, LyricSlide shown, int part})> steps,
    ({int slide, LyricSlide shown, int part}) at,
  ) {
    final colors = appColors(context);
    final loops = !_sermon && _loop;
    final s = at.shown;
    final where =
        'Slide ${at.slide + 1}${at.part > 0 ? ' continued' : ''} · ${_play! + 1} of ${steps.length} steps';
    final what = _playLeft != null
        ? 'Next slide by itself in $_playLeft s${loops ? ' · starts again after the last' : ''}'
        : s.steps > 1
        ? (s.step == 0
              ? 'heading only, points to come'
              : 'point ${s.step} of ${s.steps - 1}${s.step == s.steps - 1 ? ' (all shown)' : ''}')
        : deckLayouts[_slides[at.slide].layout]!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            OutlinedButton(
              key: const ValueKey('slide-play-previous'),
              onPressed: _play == 0 && !loops ? null : () => _step(-1),
              child: const Text('Previous'),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: FilledButton(
                key: const ValueKey('slide-play-next'),
                onPressed: () => _step(1),
                child: const Text('Next'),
              ),
            ),
            const SizedBox(width: 6),
            OutlinedButton(
              key: const ValueKey('slide-play-stop'),
              onPressed: () => setState(_stopPlay),
              child: const Text('Stop'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          children: [
            Text(where, style: TextStyle(fontSize: 12, color: colors.muted)),
            Text(
              what,
              key: const ValueKey('slide-play-where'),
              style: TextStyle(fontSize: 12, color: colors.muted),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _lookRows() {
    final colors = appColors(context);
    final s = _cur;
    final app = c.lyrics.look;
    // What applies now: this slide's choice, else the item's, else the
    // Slides page's.
    final effective = _everySlide ? _look : s.look.over(_look);
    String value(String key) =>
        effective[key] ??
        switch (key) {
          'across' => app.align == 'left' ? 'left' : 'center',
          'upDown' => 'middle',
          'size' => 'normal',
          'heading' => 'gold',
          _ => '',
        };
    bool changed(String key) => !_everySlide && s.look[key] != null;
    Widget label(String key, String text) => Row(
      children: [
        Flexible(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12,
              color: changed(key) ? colors.warning : colors.muted,
            ),
          ),
        ),
        if (changed(key)) ...[const SizedBox(width: 4), _dot(colors.warning)],
      ],
    );
    Widget chips(String key, Map<String, String> options) => Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final e in options.entries)
          ChoiceChip(
            key: ValueKey('slide-look-$key-${e.key}'),
            showCheckmark: false,
            label: Text(e.value),
            selected: value(key) == e.key,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => _setLook(key, e.key),
          ),
      ],
    );
    Widget swatch(
      String key,
      String? v,
      String name,
      Widget fill, {
      required bool on,
    }) => Tooltip(
      message: name,
      child: Semantics(
        selected: on,
        button: true,
        label: name,
        child: InkWell(
          key: ValueKey('slide-look-$key-${v ?? 'screens'}'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => _setLook(key, v),
          child: Container(
            width: 34,
            height: 24,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: on ? colors.accent : colors.border,
                width: 2,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: fill,
            ),
          ),
        ),
      ),
    );
    final bg = effective.background;
    final rows = <(String, String, Widget)>[
      ('across', 'Across', chips('across', deckAcross)),
      ('upDown', 'Up and down', chips('upDown', deckUpDown)),
      ('size', 'Text size', chips('size', deckSizes)),
      (
        'heading',
        'Heading colour',
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final e in deckHeadingColours.entries)
              swatch(
                'heading',
                e.key,
                e.value,
                ColoredBox(color: Color(deckHeadingInk[e.key]!)),
                on: value('heading') == e.key,
              ),
          ],
        ),
      ),
      (
        'background',
        'Background',
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            swatch(
              'background',
              null,
              'As on the Slides page',
              LyricBackground(
                id: c.lyrics.backgroundFor(LyricTarget.second),
                moving: false,
              ),
              on: bg == null,
            ),
            for (final e in deckBackgrounds.entries)
              swatch(
                'background',
                e.key,
                e.value,
                LyricBackground(id: e.key, moving: false),
                on: bg == e.key,
              ),
          ],
        ),
      ),
    ];
    return [
      LayoutBuilder(
        builder: (context, space) {
          final beside = space.maxWidth >= 380;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (key, name, control) in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: beside
                      ? Row(
                          children: [
                            SizedBox(width: 110, child: label(key, name)),
                            Expanded(child: control),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            label(key, name),
                            const SizedBox(height: 4),
                            control,
                          ],
                        ),
                ),
            ],
          );
        },
      ),
    ];
  }
}

/// The small picture of a layout on its button, drawn from the mockup's
/// shapes on an 80 × 45 grid.
class _LayoutShape extends CustomPainter {
  final String layout;
  final Color line, frame, heading;
  const _LayoutShape(
    this.layout, {
    required this.line,
    required this.frame,
    required this.heading,
  });

  static const _shapes = <String, List<(double, double, double, double, bool)>>{
    'title': [(22, 18, 36, 6, true), (28, 28, 24, 3, false)],
    'details': [
      (20, 11, 40, 6, true),
      (26, 21, 28, 3, false),
      (30, 27, 20, 3, false),
      (28, 33, 24, 3, false),
    ],
    'bullets': [
      (12, 8, 34, 5, true),
      (12, 18, 3, 3, true),
      (18, 18, 40, 3, false),
      (12, 26, 3, 3, true),
      (18, 26, 34, 3, false),
      (12, 34, 3, 3, true),
      (18, 34, 44, 3, false),
    ],
    'text': [
      (22, 9, 36, 5, true),
      (12, 19, 56, 3, false),
      (12, 25, 56, 3, false),
      (12, 31, 56, 3, false),
      (22, 37, 36, 3, false),
    ],
    'quote': [
      (36, 7, 8, 7, true),
      (16, 18, 48, 3, false),
      (20, 24, 40, 3, false),
      (30, 32, 20, 3, true),
    ],
    'verse': [
      (12, 10, 56, 3, false),
      (12, 16, 56, 3, false),
      (12, 22, 56, 3, false),
      (18, 28, 44, 3, false),
      (8, 38, 20, 2, true),
      (56, 38, 16, 2, true),
    ],
    'picture': [(22, 7, 36, 22, false), (26, 34, 28, 3, true)],
  };

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 80, sy = size.height / 45;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(.5, .5, size.width - 1, size.height - 1),
        Radius.circular(4 * sx),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = frame,
    );
    final shapes =
        _shapes[layout] ?? const <(double, double, double, double, bool)>[];
    for (final (x, y, w, h, head) in shapes) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x * sx, y * sy, w * sx, h * sy),
          Radius.circular(math.min(w, h) / 2 * sx),
        ),
        Paint()..color = head ? heading : line,
      );
    }
  }

  @override
  bool shouldRepaint(_LayoutShape old) =>
      old.layout != layout ||
      old.line != line ||
      old.frame != frame ||
      old.heading != heading;
}
