import 'dart:async';
import 'dart:math' as math;

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/shared/finish_widgets.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/bible_loader.dart';
import 'package:church_service_timer/lyrics/library_list.dart';
import 'package:church_service_timer/lyrics/lyric_photos.dart';
import 'package:church_service_timer/lyrics/lyric_stage.dart';
import 'package:church_service_timer/lyrics/lyrics_page.dart';
import 'package:church_service_timer/shared/app_pickers.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/home_widgets.dart';
import 'package:church_service_timer/shared/ui_tools.dart';
import 'package:flutter/material.dart';

/// One section of a song as it is being edited: its name and its words.
class _SectionDraft {
  final TextEditingController name, words;
  _SectionDraft(String name, String words)
    : name = TextEditingController(text: name),
      words = TextEditingController(text: words);
  void dispose() {
    name.dispose();
    words.dispose();
  }
}

/// Adds or edits a song, a set of Bible verses or an announcement, with
/// the slides it makes beside it. Pops with the saved item.
class LyricEditorPage extends StatefulWidget {
  final AppController controller;
  final LyricItem? item;
  final String kind;

  /// For new Bible verses: start with the paste box, for a translation
  /// that does not come with the app.
  final bool pasted;
  const LyricEditorPage({
    super.key,
    required this.controller,
    this.item,
    this.kind = 'song',
    this.pasted = false,
  });

  @override
  State<LyricEditorPage> createState() => _LyricEditorPageState();
}

class _LyricEditorPageState extends State<LyricEditorPage> {
  AppController get c => widget.controller;
  late final _title = TextEditingController(text: widget.item?.title ?? '');
  late final _words = TextEditingController(text: widget.item?.words ?? '');
  late final _by = TextEditingController(text: widget.item?.by ?? '');
  late final _detail = TextEditingController(text: widget.item?.detail ?? '');
  late final _tags = TextEditingController(
    text: widget.item?.tags.join(', ') ?? '',
  );
  late final _version = TextEditingController(
    text: widget.item?.verses.isEmpty ?? true ? widget.item?.version ?? '' : '',
  );
  late int _lines = widget.item?.linesPerSlide ?? 0;

  /// A song's sections and its order of play (the sections themselves, so
  /// renaming one renames it in the order). Empty order: as listed.
  final _sections = <_SectionDraft>[];
  final _order = <_SectionDraft>[];

  /// Whether the song's sections were changed. A song saved before
  /// sections is shown in sections but kept as its words, exactly, until
  /// one is changed.
  bool _touched = false;

  /// An announcement's first and last day, "2026-11-30" or empty.
  late String _from = widget.item?.from ?? '';
  late String _until = widget.item?.until ?? '';

  /// A set's passages, in order.
  late List<LyricItem> _passages = [...?widget.item?.passages];

  /// Whether the item is archived, kept as it was.
  late bool _archived = widget.item?.archived ?? false;

  /// Which earlier version was put in the editor, to say so.
  String? _restored;

  /// For verses: looked up in the KJV, or pasted from any translation.
  late bool _pasted =
      widget.kind == 'scripture' &&
      (widget.item != null ? widget.item!.verses.isEmpty : widget.pasted);
  late BibleReading? _reading =
      widget.item == null || widget.item!.verses.isEmpty
      ? null
      : BibleReading(
          widget.item!.title,
          widget.item!.version,
          widget.item!.verses,
        );
  String? _problem;

  /// The books a typed name could be, and what followed the name, for the
  /// choices under the field.
  List<String> _choices = const [];
  String _choicesRest = '';

  /// The reference as understood, shown when a spelling was put right.
  String? _understood;
  bool _saving = false;

  String get kind => widget.kind;

  @override
  void initState() {
    super.initState();
    if (kind == 'song') _loadSections(widget.item);
  }

  /// The song's sections as the editor shows them: its own, or for a song
  /// saved as plain words, those words read into sections.
  void _loadSections(LyricItem? item) {
    for (final s in _sections) {
      s.dispose();
    }
    _sections.clear();
    _order.clear();
    if (item != null && item.sections.isNotEmpty) {
      _sections.addAll([
        for (final s in item.sections) _SectionDraft(s.name, s.words),
      ]);
      _orderFrom(item.order);
      return;
    }
    final split = splitSongSections(item?.words ?? '');
    if (split.sections.isEmpty) {
      _sections.add(_SectionDraft('Verse 1', ''));
      return;
    }
    _sections.addAll([
      for (final s in split.sections) _SectionDraft(s.name, s.words),
    ]);
    _orderFrom(split.order);
  }

  void _orderFrom(List<String> names) {
    _order.clear();
    for (final n in names) {
      for (final s in _sections) {
        if (s.name.text.toLowerCase() == n.toLowerCase()) {
          _order.add(s);
          break;
        }
      }
    }
  }

  @override
  void dispose() {
    for (final t in [_title, _words, _by, _detail, _tags, _version]) {
      t.dispose();
    }
    for (final s in _sections) {
      s.dispose();
    }
    super.dispose();
  }

  List<String> get _tagList =>
      lyricTagsFrom(_tags.text.split(',')).take(lyricTagsLimit).toList();

  LyricItem get _draft {
    final item = widget.item;
    // A song saved as plain words stays as its words until its sections
    // change, so opening and saving it changes nothing.
    final plainSong =
        kind == 'song' && !_touched && item != null && item.sections.isEmpty;
    final sections = kind == 'song' && !plainSong
        ? [
            for (final s in _sections)
              LyricSection(
                s.name.text.trim(),
                cleanLyricText(s.words.text).trim(),
              ),
          ]
        : const <LyricSection>[];
    final order = [for (final s in _order) s.name.text.trim()];
    final inTurn =
        order.length == sections.length &&
        [
          for (var i = 0; i < order.length; i++) order[i] == sections[i].name,
        ].every((x) => x);
    return LyricItem(
      id: item?.id ?? newLyricId(),
      kind: kind,
      title: kind == 'scripture' && !_pasted
          ? (_reading?.reference ?? _title.text.trim())
          : _title.text.trim(),
      words: plainSong
          ? item.words
          : kind == 'song' || (kind == 'scripture' && !_pasted) || kind == 'set'
          ? ''
          : _words.text,
      linesPerSlide: kind == 'song' ? _lines : 0,
      by: kind == 'song' ? _by.text.trim() : '',
      version: kind != 'scripture'
          ? ''
          : _pasted
          ? _version.text.trim()
          : (_reading?.version ?? 'KJV'),
      verses: kind == 'scripture' && !_pasted
          ? _reading?.verses ?? const []
          : const [],
      detail: kind == 'announcement' ? _detail.text.trim() : '',
      updated: item?.updated ?? 0,
      tags: _tagList,
      archived: _archived,
      sections: sections,
      order: inTurn ? const [] : order,
      from: kind == 'announcement' ? _from : '',
      until: kind == 'announcement' ? _until : '',
      passages: kind == 'set' ? _passages : const [],
    );
  }

  /// Puts an earlier version in the editor, to look at and save.
  void _restore(LyricItem v) {
    setState(() {
      _title.text = v.title;
      _words.text = v.words;
      _by.text = v.by;
      _detail.text = v.detail;
      _tags.text = v.tags.join(', ');
      _lines = v.linesPerSlide;
      _from = v.from;
      _until = v.until;
      _passages = [...v.passages];
      _archived = v.archived;
      if (kind == 'scripture') {
        _pasted = v.verses.isEmpty;
        _version.text = v.verses.isEmpty ? v.version : '';
        _reading = v.verses.isEmpty
            ? null
            : BibleReading(v.title, v.version, v.verses);
      }
      if (kind == 'song') {
        _loadSections(v);
        _touched = true;
      }
      _restored = _savedWhen(v.updated);
      _problem = null;
    });
  }

  String _savedWhen(int wall) {
    final d = DateTime.fromMillisecondsSinceEpoch(wall);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${libraryDayShort(wall, planDay(c.now.wall))}, ${two(d.hour)}:${two(d.minute)}';
  }

  Future<void> _find() async {
    setState(() {
      _problem = null;
      _choices = const [];
      _understood = null;
    });
    try {
      final bible = await BibleLibrary.load();
      final reading = bible.read(_title.text);
      setState(() {
        _reading = reading;
        _title.text = reading.reference;
        _understood = reading.corrected ? reading.reference : null;
      });
    } on BibleBookChoice catch (e) {
      setState(() {
        _reading = null;
        _choices = e.books;
        _choicesRest = e.rest;
      });
    } on RuleError catch (e) {
      setState(() {
        _reading = null;
        _problem = e.message;
      });
    }
  }

  /// A tapped book: the same reference with that book in front.
  void _choose(String book) {
    _title.text = '$book $_choicesRest';
    _find();
  }

  Future<void> _open() async {
    try {
      final file = await c.port.pickTextFile();
      if (file == null || !mounted) return;
      final content = '${file['content'] ?? ''}';
      if (content.length > lyricWordsLimit) {
        setState(
          () => _problem =
              'That file is too long for one song. Keep it within $lyricWordsLimit characters.',
        );
        return;
      }
      setState(() {
        _words.text = cleanLyricText(content).trim();
        if (kind == 'song') {
          _loadSections(
            LyricItem(
              id: 'file',
              kind: 'song',
              title: 'file',
              words: _words.text,
            ),
          );
          _touched = true;
        }
        if (_title.text.trim().isEmpty) {
          _title.text = '${file['name'] ?? ''}'
              .replaceFirst(RegExp(r'\.txt$', caseSensitive: false), '')
              .trim();
        }
        _problem = null;
      });
    } catch (e) {
      if (mounted)
        setState(
          () => _problem = e is RuleError
              ? e.message
              : 'The file could not be opened.',
        );
    }
  }

  /// Where the problem line is, so a Save pressed at the top of a long
  /// song brings it into view.
  final _problemKey = GlobalKey();

  void _showProblem(String message) {
    setState(() => _problem = message);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final at = _problemKey.currentContext;
      if (at != null && at.mounted) {
        unawaited(Scrollable.ensureVisible(at, alignment: .5));
      }
    });
  }

  Future<void> _save() async {
    final item = _draft;
    try {
      item.validate();
    } on RuleError catch (e) {
      _showProblem(e.message);
      return;
    }
    // A title already in the Library is usually the same song typed twice:
    // offer the one that is there.
    final clash = libraryTitleClash(c.state.lyrics, item);
    final retitled =
        widget.item == null ||
        widget.item!.title.trim().toLowerCase() !=
            item.title.trim().toLowerCase();
    if (clash != null && retitled && kind != 'scripture') {
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          key: const ValueKey('lyrics-duplicate'),
          title: Text('“${clash.title}” is in the Library already'),
          content: Text(
            'There is already ${switch (kind) {
              'announcement' => 'an announcement',
              'set' => 'a set',
              _ => 'a song',
            }} called “${clash.title}” (${clash.summary}). Open that one, or save this as well?',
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
                LyricEditorPage(controller: c, item: clash, kind: clash.kind),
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
      Navigator.of(context).pop(item);
    } else {
      _showProblem(c.error ?? 'It could not be saved. Try again.');
    }
  }

  /// Asks, deletes, and goes back to the page, where Undo is offered.
  Future<void> _delete() async {
    final item = widget.item!;
    final gone = await LibraryActions(context, c).delete([item]);
    if (gone && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.item == null
        ? switch (kind) {
            'scripture' =>
              widget.pasted
                  ? 'Paste from another translation'
                  : 'Add Bible verses',
            'announcement' => 'Add an announcement',
            'set' => 'Add a set of passages',
            _ => 'Add a song',
          }
        : switch (kind) {
            'scripture' => 'Edit Bible verses',
            'announcement' => 'Edit announcement',
            'set' => 'Edit set',
            _ => 'Edit song',
          };
    return Scaffold(
      appBar: AppBar(
        flexibleSpace: finishBar(context),
        title: Text(title),
        actions: [
          if (widget.item != null)
            IconButton(
              key: const ValueKey('lyrics-editor-delete'),
              tooltip: 'Delete',
              onPressed: _saving ? null : _delete,
              icon: const Icon(Icons.delete_outline),
            ),
          const SizedBox(width: 4),
          // Save is always in reach, however long the song; on a phone a
          // round button, so the title keeps its room.
          if (MediaQuery.sizeOf(context).width < 600)
            IconButton.filled(
              key: const ValueKey('lyrics-editor-save'),
              tooltip: _saveWords,
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.check),
            )
          else
            FilledButton.icon(
              key: const ValueKey('lyrics-editor-save'),
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.check, size: 20),
              label: Text(_saveWords),
            ),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, space) {
            final wide = space.maxWidth >= 840;
            // Words sit on cards, so the finish shows and they stay legible.
            final form = AppPanel(child: _form());
            final preview = AppPanel(child: _preview());
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: form),
                            const SizedBox(width: 20),
                            Expanded(child: preview),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [form, const SizedBox(height: 20), preview],
                        ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  String get _saveWords => switch (kind) {
    'scripture' => 'Save verses',
    'announcement' => 'Save announcement',
    'set' => 'Save set',
    _ => 'Save song',
  };

  Widget _form() {
    final colors = appColors(context);
    final muted = TextStyle(fontSize: 12, color: colors.muted);
    final save = FilledButton.icon(
      key: const ValueKey('lyrics-editor-save-foot'),
      onPressed: _saving ? null : _save,
      icon: const Icon(Icons.check, size: 20),
      label: Text(_saveWords),
    );
    final problem = _problem == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 10),
            key: _problemKey,
            child: Text(
              _problem!,
              key: const ValueKey('lyrics-editor-problem'),
              style: TextStyle(color: colors.error),
            ),
          );
    // Under every kind: its tags, and the versions saved before.
    final foot = <Widget>[
      const SizedBox(height: 12),
      _tagsField(),
      if (_restored != null) ...[
        const SizedBox(height: 10),
        Text(
          'The version saved $_restored is in the editor. Save to keep it, or leave to keep things as they were.',
          key: const ValueKey('lyrics-editor-restored'),
          style: TextStyle(fontSize: 13, color: colors.warning),
        ),
      ],
      problem,
      const SizedBox(height: 16),
      Align(alignment: Alignment.centerLeft, child: save),
      ..._earlierVersions(muted),
    ];
    if (kind == 'scripture') return _scriptureForm(foot, muted);
    if (kind == 'set') return _setForm(foot, muted);
    if (kind == 'announcement') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('lyrics-editor-title'),
            controller: _title,
            maxLength: lyricTitleLimit,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Title',
              counterText: '',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('lyrics-editor-words'),
            controller: _words,
            minLines: 4,
            maxLines: 10,
            maxLength: 600,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Words',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('lyrics-editor-detail'),
            controller: _detail,
            maxLength: 120,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Date, time or place (optional)',
              hintText: 'Sunday 30 November · 12:30 · Church hall',
              counterText: '',
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'The title shows large in gold, the words under it. Centre or Left and the background follow the screen look.',
            style: muted,
          ),
          const SizedBox(height: 16),
          _dates(muted),
          ...foot,
        ],
      );
    }
    return _songForm(foot, muted);
  }

  Widget _tagsField() => TextField(
    key: const ValueKey('lyrics-editor-tags'),
    controller: _tags,
    maxLength: 200,
    onChanged: (_) => setState(() {}),
    decoration: const InputDecoration(
      labelText: 'Tags, separated by commas (optional)',
      hintText: 'hymn, Christmas, youth',
      counterText: '',
    ),
  );

  /// The versions of this item saved before, newest first, each a tap from
  /// the editor.
  List<Widget> _earlierVersions(TextStyle muted) {
    final item = widget.item;
    if (item == null) return const [];
    final versions = c.state.lyricHistory.of(item.id);
    final colors = appColors(context);
    return [
      const SizedBox(height: 20),
      Text('RESTORE AN EARLIER VERSION', style: sectionLabelStyle(context)),
      const SizedBox(height: 6),
      if (versions.isEmpty)
        Text(
          'None yet. Each time you save, the version before is kept here: the last $lyricVersionsEach, on this device.',
          key: const ValueKey('lyrics-editor-no-versions'),
          style: muted,
        )
      else ...[
        for (var i = 0; i < versions.length; i++)
          Padding(
            key: ValueKey('lyrics-editor-version-$i'),
            padding: const EdgeInsets.only(bottom: 2),
            child: Row(
              children: [
                Icon(Icons.history, size: 18, color: colors.muted),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        versions[i].updated <= 0
                            ? 'Saved earlier'
                            : 'Saved ${_savedWhen(versions[i].updated)}',
                        style: TextStyle(color: colors.text, fontSize: 14),
                      ),
                      Text(
                        [
                          if (versions[i].title != item.title)
                            '“${versions[i].title}”',
                          versions[i].summaryFor(c.lyrics.look.versesPerSlide),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: muted,
                      ),
                    ],
                  ),
                ),
                TextButton(
                  key: ValueKey('lyrics-editor-restore-$i'),
                  onPressed: _saving ? null : () => _restore(versions[i]),
                  child: const Text('Restore'),
                ),
              ],
            ),
          ),
        Text(
          'Restore puts that version in the editor; nothing changes on the screens or in the Library until you save. Kept on this device only.',
          style: muted,
        ),
      ],
    ];
  }

  /// An announcement's first and last day, each optional.
  Widget _dates(TextStyle muted) {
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
        OutlinedButton.icon(
          key: ValueKey(first ? 'lyrics-editor-from' : 'lyrics-editor-until'),
          onPressed: () => pick(first),
          icon: const Icon(Icons.event_outlined, size: 18),
          label: Text(
            day.isEmpty
                ? '$label: any day'
                : '$label: ${libraryDayName(day, today)}',
          ),
        ),
        if (day.isNotEmpty)
          IconButton(
            key: ValueKey(
              first ? 'lyrics-editor-from-clear' : 'lyrics-editor-until-clear',
            ),
            tooltip: first ? 'No first day' : 'No last day',
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => first ? _from = '' : _until = ''),
            icon: const Icon(Icons.close, size: 18),
          ),
      ],
    );
    final state = _draft.windowOn(today);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            date('Show from', _from, true),
            date('Until', _until, false),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          state == 'expired'
              ? 'Its last day has passed: the Library hides it with the archived items. It can still be sent.'
              : state == 'later'
              ? 'Its first day is still to come: the Library hides it until then. It can still be sent.'
              : 'Outside these days it leaves the Library list by itself (it stays under Archived and expired) and can still be sent if you need it.',
          key: const ValueKey('lyrics-editor-dates-note'),
          style: muted,
        ),
      ],
    );
  }

  /// A set: its name and its passages in order, each moved or taken out.
  Widget _setForm(List<Widget> foot, TextStyle muted) {
    final colors = appColors(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('lyrics-editor-title'),
          controller: _title,
          maxLength: lyricTitleLimit,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Name of the set',
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        Text('PASSAGES, IN ORDER', style: sectionLabelStyle(context)),
        const SizedBox(height: 4),
        for (var i = 0; i < _passages.length; i++)
          Row(
            key: ValueKey('lyrics-editor-passage-$i'),
            children: [
              SizedBox(
                width: 24,
                child: Text('${i + 1}', style: TextStyle(color: colors.muted)),
              ),
              Expanded(
                child: Text(
                  '${_passages[i].title}${_passages[i].version.isEmpty ? '' : ' · ${_passages[i].version}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: 'Move up',
                visualDensity: VisualDensity.compact,
                onPressed: i == 0
                    ? null
                    : () => setState(
                        () => _passages.insert(i - 1, _passages.removeAt(i)),
                      ),
                icon: const Icon(Icons.arrow_upward, size: 18),
              ),
              IconButton(
                tooltip: 'Move down',
                visualDensity: VisualDensity.compact,
                onPressed: i == _passages.length - 1
                    ? null
                    : () => setState(
                        () => _passages.insert(i + 1, _passages.removeAt(i)),
                      ),
                icon: const Icon(Icons.arrow_downward, size: 18),
              ),
              IconButton(
                key: ValueKey('lyrics-editor-passage-remove-$i'),
                tooltip: 'Take it out of the set',
                visualDensity: VisualDensity.compact,
                onPressed: _passages.length == 1
                    ? null
                    : () => setState(() => _passages.removeAt(i)),
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
        const SizedBox(height: 6),
        Text(
          'Adding the set to today’s plan adds these passages in this order. Make a set from today’s plan with Save as a set, or tick Bible verses in the Library.',
          style: muted,
        ),
        ...foot,
      ],
    );
  }

  // ---- A song's sections ------------------------------------------------------------

  void _sectionsChanged() => setState(() => _touched = true);

  /// Whether any section holds more than one part (a blank line, or a
  /// heading such as Chorus), which Split into sections takes apart.
  bool get _canSplit => _sections.any((s) {
    final blocks = songBlocks(s.words.text);
    return blocks.length > 1 || blocks.any((b) => b.heading != null);
  });

  /// Each section that holds several parts becomes a section per part,
  /// named by its heading (or the next Verse); a part that repeats one
  /// already there plays it again in the order instead.
  void _split() {
    final out = <_SectionDraft>[];
    final order = <_SectionDraft>[];
    final asListed = _order.isEmpty;
    final replacing = <_SectionDraft, List<_SectionDraft>>{};
    for (final s in _sections) {
      final blocks = songBlocks(s.words.text);
      if (blocks.length <= 1 && blocks.every((b) => b.heading == null)) {
        out.add(s);
        replacing[s] = [s];
        continue;
      }
      // The section's own name goes to a first part that has no heading.
      final text = blocks.first.heading == null
          ? '${lyricHeading(s.name.text) != null ? s.name.text : ''}\n${s.words.text}'
          : s.words.text;
      final split = splitSongSections(text);
      final made = <String, _SectionDraft>{};
      for (final part in split.sections) {
        var name = part.name;
        var n = 2;
        while ([
          ...out,
          ..._sections.where((x) => !identical(x, s)),
        ].any((x) => x.name.text.toLowerCase() == name.toLowerCase())) {
          name = '${part.name} (${n++})';
        }
        final d = _SectionDraft(
          blocks.first.heading == null &&
                  made.isEmpty &&
                  lyricHeading(s.name.text) == null
              ? s.name.text
              : name,
          part.words,
        );
        made[part.name] = d;
        out.add(d);
      }
      final names = split.order.isEmpty
          ? [for (final p in split.sections) p.name]
          : split.order;
      replacing[s] = [for (final n in names) ?made[n]];
    }
    for (final s in asListed ? _sections : _order) {
      order.addAll(replacing[s] ?? [s]);
    }
    final gone = [
      for (final s in _sections)
        if (!out.contains(s)) s,
    ];
    // Their boxes may still be in the middle of a change: let them go
    // after this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final s in gone) {
        s.dispose();
      }
    });
    setState(() {
      _sections
        ..clear()
        ..addAll(out);
      final inTurn =
          order.length == out.length &&
          [
            for (var i = 0; i < order.length; i++) identical(order[i], out[i]),
          ].every((x) => x);
      _order
        ..clear()
        ..addAll(inTurn ? const [] : order);
      _touched = true;
    });
  }

  /// Words pasted into the one empty section of a new song are taken
  /// apart into sections at once: its blank lines and headings say where.
  void _wordsChanged(_SectionDraft s, String before) {
    if (_sections.length == 1 &&
        before.trim().isEmpty &&
        s.words.text.contains('\n') &&
        _canSplit) {
      _split();
      return;
    }
    _sectionsChanged();
  }

  Widget _songForm(List<Widget> foot, TextStyle muted) {
    final colors = appColors(context);
    final names = <String>{};
    final clash = _sections.any(
      (s) => !names.add(s.name.text.trim().toLowerCase()),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('lyrics-editor-title'),
          controller: _title,
          maxLength: lyricTitleLimit,
          decoration: const InputDecoration(
            labelText: 'Song title',
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('lyrics-editor-by'),
          controller: _by,
          maxLength: 80,
          decoration: const InputDecoration(
            labelText: 'Written by (optional, shown in the list only)',
            counterText: '',
          ),
        ),
        const SizedBox(height: 16),
        Text('SECTIONS', style: sectionLabelStyle(context)),
        const SizedBox(height: 4),
        Text(
          'Type each part once. Paste a whole song into the first box and it is split at its blank lines and at headings such as Verse 1, Chorus or [Bridge].',
          style: muted,
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < _sections.length; i++) _sectionCard(i),
        if (clash)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              'Two sections have the same name. Give each its own.',
              style: TextStyle(color: colors.warning, fontSize: 13),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('lyrics-editor-add-section'),
              onPressed: _sections.length >= lyricSectionsLimit
                  ? null
                  : () {
                      var n = _sections.length + 1;
                      String name() => 'Section $n';
                      while (_sections.any(
                        (s) =>
                            s.name.text.toLowerCase() == name().toLowerCase(),
                      )) {
                        n++;
                      }
                      setState(() {
                        _sections.add(_SectionDraft(name(), ''));
                        _touched = true;
                      });
                    },
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Section'),
            ),
            OutlinedButton.icon(
              key: const ValueKey('lyrics-editor-split'),
              onPressed: _canSplit ? _split : null,
              icon: const Icon(Icons.call_split, size: 18),
              label: const Text('Split into sections'),
            ),
            OutlinedButton.icon(
              key: const ValueKey('lyrics-editor-open'),
              onPressed: _open,
              icon: const Icon(Icons.file_open_outlined, size: 20),
              label: const Text('Open a text file'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _orderOfPlay(muted),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Most lines on a slide',
              style: TextStyle(color: colors.muted),
            ),
            // Chips, each as wide as its words, so they fit a phone.
            Wrap(
              key: const ValueKey('lyrics-editor-lines'),
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final n in lyricLinesChoices)
                  ChoiceChip(
                    label: Text(n == 0 ? 'As typed' : '$n'),
                    selected: _lines == n,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _lines = n),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'As typed keeps each section whole (a blank line inside one still starts a new slide). A number shares a longer section evenly: six lines at most four to a slide are three and three.',
          style: muted,
        ),
        ...foot,
      ],
    );
  }

  /// One section: its name with Play again and Remove beside it, and its
  /// words under them. Tab goes from the name to the words, then to the
  /// two buttons.
  Widget _sectionCard(int i) {
    final s = _sections[i];
    final colors = appColors(context);
    Widget order(double n, Widget child) =>
        FocusTraversalOrder(order: NumericFocusOrder(n), child: child);
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: Container(
        key: ValueKey('lyrics-editor-section-$i'),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(12, 2, 4, 12),
        decoration: BoxDecoration(
          color: colors.text.withValues(alpha: .04),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: order(
                    1,
                    // The name reads as the section's heading: one line,
                    // no box, underlined while it has the keyboard.
                    Semantics(
                      label: 'Section name',
                      child: TextField(
                        key: ValueKey('lyrics-editor-section-name-$i'),
                        controller: s.name,
                        maxLength: lyricSectionNameLength,
                        onChanged: (_) => _sectionsChanged(),
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: colors.accent,
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          filled: false,
                          hintText: 'Section name',
                          counterText: '',
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 8,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: UnderlineInputBorder(
                            borderSide: BorderSide(color: colors.accent),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                order(
                  3,
                  IconButton(
                    key: ValueKey('lyrics-editor-section-play-$i'),
                    tooltip: 'Play it again: add it to the end of the order',
                    onPressed: _order.length >= lyricOrderLimit
                        ? null
                        : () => setState(() {
                            if (_order.isEmpty) _order.addAll(_sections);
                            _order.add(s);
                            _touched = true;
                          }),
                    icon: const Icon(Icons.playlist_add, size: 20),
                  ),
                ),
                order(
                  4,
                  IconButton(
                    key: ValueKey('lyrics-editor-section-remove-$i'),
                    tooltip: 'Remove this section',
                    onPressed: _sections.length == 1
                        ? null
                        : () => setState(() {
                            _sections.removeAt(i);
                            _order.removeWhere((x) => identical(x, s));
                            s.dispose();
                            _touched = true;
                          }),
                    icon: const Icon(Icons.delete_outline, size: 20),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            order(
              2,
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _SectionWords(
                  key: ValueKey('lyrics-editor-section-words-$i'),
                  fieldKey: i == 0
                      ? const ValueKey('lyrics-editor-words')
                      : ValueKey('lyrics-editor-words-$i'),
                  controller: s.words,
                  first: i == 0,
                  onChanged: (before) => _wordsChanged(s, before),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The order of play: a chip for each time a section plays (tap to take
  /// it out), and a chip for each section to add it to the end.
  Widget _orderOfPlay(TextStyle muted) {
    final playing = _order.isEmpty ? _sections : _order;
    final colors = appColors(context);
    return Column(
      key: const ValueKey('lyrics-editor-order'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('ORDER OF PLAY', style: sectionLabelStyle(context)),
        const SizedBox(height: 4),
        Text(
          _order.isEmpty
              ? 'The sections play in the order above. Add a section below to play it again, such as the chorus after each verse.'
              : 'Take a section out with its ×; add one below to play it again.',
          style: muted,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (var i = 0; i < playing.length; i++)
              InputChip(
                key: ValueKey('lyrics-editor-play-$i'),
                label: Text(
                  '${i + 1}. ${playing[i].name.text.trim().isEmpty ? 'Section' : playing[i].name.text.trim()}',
                ),
                visualDensity: VisualDensity.compact,
                selected: _order.isNotEmpty,
                showCheckmark: false,
                onDeleted: playing.length == 1
                    ? null
                    : () => setState(() {
                        if (_order.isEmpty) _order.addAll(_sections);
                        _order.removeAt(i);
                        _touched = true;
                      }),
                deleteButtonTooltipMessage: 'Take out of the order',
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (var i = 0; i < _sections.length; i++)
              ActionChip(
                key: ValueKey('lyrics-editor-play-add-$i'),
                avatar: Icon(Icons.add, size: 16, color: colors.accent),
                label: Text(
                  _sections[i].name.text.trim().isEmpty
                      ? 'Section'
                      : _sections[i].name.text.trim(),
                ),
                visualDensity: VisualDensity.compact,
                onPressed: _order.length >= lyricOrderLimit
                    ? null
                    : () => setState(() {
                        if (_order.isEmpty) _order.addAll(_sections);
                        _order.add(_sections[i]);
                        _touched = true;
                      }),
              ),
            if (_order.isNotEmpty)
              TextButton(
                key: const ValueKey('lyrics-editor-order-reset'),
                onPressed: () => setState(() {
                  _order.clear();
                  _touched = true;
                }),
                child: const Text('Play in the order above'),
              ),
          ],
        ),
      ],
    );
  }

  Widget _scriptureForm(List<Widget> foot, TextStyle muted) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.pasted && widget.item == null)
        Text(
          'For a translation that does not come with the app, such as the NLT, NIV or ESV. King James passages are found with the search box on the Slides page.',
          key: const ValueKey('lyrics-editor-pasted-intro'),
          style: muted,
        )
      else
        SegmentedButton<bool>(
          key: const ValueKey('lyrics-editor-source'),
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Find in the KJV')),
            ButtonSegment(value: true, label: Text('Another translation')),
          ],
          selected: {_pasted},
          onSelectionChanged: (v) => setState(() {
            _pasted = v.single;
            _problem = null;
          }),
        ),
      const SizedBox(height: 16),
      if (!_pasted) ...[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('lyrics-editor-reference'),
                controller: _title,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _find(),
                onChanged: (_) {
                  if (_choices.isNotEmpty || _understood != null) {
                    setState(() {
                      _choices = const [];
                      _understood = null;
                    });
                  }
                },
                decoration: const InputDecoration(
                  labelText: 'Reference',
                  hintText: 'John 3:16-18, Psalm 23, 1 Cor 13:4-7',
                ),
              ),
            ),
            const SizedBox(width: 10),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: FilledButton.tonal(
                key: const ValueKey('lyrics-editor-find'),
                onPressed: _find,
                child: const Text('Find'),
              ),
            ),
          ],
        ),
        if (_choices.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            key: const ValueKey('lyrics-editor-choices'),
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Did you mean:', style: muted),
              for (final book in _choices)
                ActionChip(
                  key: ValueKey('lyrics-editor-choice-$book'),
                  label: Text(book),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _choose(book),
                ),
            ],
          ),
        ],
        if (_understood != null) ...[
          const SizedBox(height: 8),
          Text(
            'Showing $_understood',
            key: const ValueKey('lyrics-editor-understood'),
            style: muted,
          ),
        ],
        const SizedBox(height: 8),
        Text(
          'From the King James Version (1769), which comes with the app. Other translations are under copyright and cannot be included; use Another translation for them.',
          style: muted,
        ),
      ] else ...[
        TextField(
          key: const ValueKey('lyrics-editor-title'),
          controller: _title,
          maxLength: lyricTitleLimit,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Reference',
            hintText: 'Romans 8:28',
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('lyrics-editor-version'),
          controller: _version,
          maxLength: 24,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Translation (optional)',
            hintText: 'NIV, NLT, ESV…',
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('lyrics-editor-words'),
          controller: _words,
          minLines: 6,
          maxLines: 14,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Verse text',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'For a translation that does not come with the app (NLT, NIV, ESV and others): paste the verses from any translation your church has the right to show. A blank line starts a new slide; long text is split by length. The reference and translation show under the words.',
          style: muted,
        ),
      ],
      ...foot,
    ],
  );

  Widget _preview() {
    final colors = appColors(context);
    final item = _draft;
    final look = c.lyrics.look;
    final slides = item.slidesFor(look.versesPerSlide);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('THE SLIDES THIS MAKES', style: sectionLabelStyle(context)),
        const SizedBox(height: 10),
        if (slides.isEmpty)
          Text(
            kind == 'scripture' && !_pasted
                ? 'Type a reference and press Find.'
                : 'The slides appear here as you type.',
            style: TextStyle(color: colors.muted),
          )
        else ...[
          // The first slide as the screens will show it.
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: LyricStage(
                key: const ValueKey('lyrics-editor-preview'),
                data: {
                  'key': 'editor',
                  'kind': kind == 'set' ? 'scripture' : kind,
                  ...slides.first.toJson(),
                  'bg': look.background.startsWith('custom:')
                      ? 'midnight'
                      : look.background,
                  'dim': look.dim,
                  'size': look.size,
                  'align': look.align,
                  'motion': false,
                  'shadow': look.shadow,
                },
              ),
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, space) {
              final count = math.max(1, (space.maxWidth / 170).floor());
              final width = (space.maxWidth - 8 * (count - 1)) / count;
              return LyricSlideRows(
                key: const ValueKey('lyrics-editor-slides'),
                count: slides.length,
                columns: count,
                width: width,
                card: (i) => LyricSlideCard(slide: slides[i], number: i + 1),
              );
            },
          ),
          const SizedBox(height: 8),
          Text(
            slides.length == 1 ? '1 slide' : '${slides.length} slides',
            style: TextStyle(fontSize: 12, color: colors.muted),
          ),
        ],
      ],
    );
  }
}

/// Where the bundled photos come from, each public domain or CC0.
Future<void> showLyricPhotoCredits(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Photo credits'),
    content: SizedBox(
      width: 480,
      child: FutureBuilder<List<Json>>(
        future: lyricPhotoCredits(),
        builder: (context, snap) {
          final credits = snap.data ?? const [];
          return ListView(
            shrinkWrap: true,
            children: [
              for (final c in credits)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${c['title']}'),
                  subtitle: Text(
                    '${c['author']} · ${c['license']}\n${c['source']}',
                  ),
                  isThreeLine: true,
                ),
              const Text(
                'From Wikimedia Commons. None needs credit to be shown on screen; they are listed here with thanks.',
              ),
            ],
          );
        },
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

/// The words box of one section, which tells its page what the words were
/// before each change, so a paste into an empty box can be split.
class _SectionWords extends StatefulWidget {
  final Key fieldKey;
  final TextEditingController controller;
  final bool first;
  final ValueChanged<String> onChanged;
  const _SectionWords({
    super.key,
    required this.fieldKey,
    required this.controller,
    required this.first,
    required this.onChanged,
  });

  @override
  State<_SectionWords> createState() => _SectionWordsState();
}

class _SectionWordsState extends State<_SectionWords> {
  // Read now, not on first use: the first use is after a change.
  late String _before;

  @override
  void initState() {
    super.initState();
    _before = widget.controller.text;
  }

  @override
  void didUpdateWidget(_SectionWords old) {
    super.didUpdateWidget(old);
    if (!identical(old.controller, widget.controller)) {
      _before = widget.controller.text;
    }
  }

  @override
  Widget build(BuildContext context) => TextField(
    key: widget.fieldKey,
    controller: widget.controller,
    minLines: widget.first ? 3 : 2,
    maxLines: 14,
    style: const TextStyle(height: 1.5),
    onChanged: (_) {
      final before = _before;
      _before = widget.controller.text;
      widget.onChanged(before);
    },
    decoration: InputDecoration(
      labelText: 'Words',
      alignLabelWithHint: true,
      hintText: widget.first
          ? 'Amazing grace! How sweet the sound\nThat saved a wretch like me!'
          : null,
    ),
  );
}
