import 'dart:async';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/app/lyrics_controller.dart';
import 'package:church_service_timer/app/platform.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/library_list.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/editor_save.dart';
import 'package:church_service_timer/shared/finish_widgets.dart';
import 'package:church_service_timer/shared/home_widgets.dart';
import 'package:church_service_timer/shared/ui_tools.dart';
import 'package:flutter/material.dart';

// Import songs and files: choose files (or paste several songs), check what
// was found before anything is added, then add it as one change with Undo.
// See docs/LYRICS-DESIGN.md, "Importing songs".

/// The example the paste box can be filled with: public-domain hymns, the
/// last one ended the way SongSelect ends its lyrics.
const songImportExample = '''Amazing Grace

Verse 1
Amazing grace! How sweet the sound
That saved a wretch like me!
I once was lost, but now am found;
Was blind, but now I see.

Verse 2
’Twas grace that taught my heart to fear,
And grace my fears relieved;
---
Rock of Ages

Rock of Ages, cleft for me,
Let me hide myself in Thee;

Not the labours of my hands
Can fulfil Thy law’s demands;
---
Come Thou Fount of Every Blessing

Verse 1
Come, Thou Fount of every blessing,
Tune my heart to sing Thy grace;

CCLI Song # 108389
Robert Robinson
Public Domain
CCLI License # 1234567
Abide with Me

Abide with me; fast falls the eventide;
The darkness deepens; Lord, with me abide;''';

String _count(int n, String one, [String? many]) =>
    n == 1 ? '1 $one' : '$n ${many ?? '${one}s'}';

/// The page: three steps, Choose, Check and Done.
class SongImportPage extends StatefulWidget {
  final AppController controller;

  /// Start with the paste box in front.
  final bool paste;
  const SongImportPage({
    super.key,
    required this.controller,
    this.paste = false,
  });

  @override
  State<SongImportPage> createState() => _SongImportPageState();
}

class _SongImportPageState extends State<SongImportPage> {
  AppController get c => widget.controller;
  LyricsController get l => c.lyrics;

  /// 0 Choose, 1 Check, 2 Done.
  var _step = 0;
  SongImportPlan? _plan;
  List<SongFileReading> _readings = const [];
  final _paste = TextEditingController();
  late final _tag = TextEditingController(text: 'imported');
  final _pasteFocus = FocusNode();
  final _open = <String>{};
  String? _reading, _problem;
  SongImportResult? _result;
  LibraryUndo? _undo;
  var _adding = false;
  var _undone = false;

  @override
  void initState() {
    super.initState();
    _paste.addListener(() => setState(() {}));
    _tag.addListener(() {
      _plan?.tag = _tag.text;
      setState(() {});
    });
    if (widget.paste) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pasteFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _paste.dispose();
    _tag.dispose();
    _pasteFocus.dispose();
    super.dispose();
  }

  // ---- Choose ---------------------------------------------------------------

  Future<void> _pick() async {
    final List<PickedFile>? files;
    try {
      files = await c.port.pickSongFiles();
    } catch (e) {
      if (mounted)
        setState(() => _problem = 'The files could not be opened: $e');
      return;
    }
    if (files == null || files.isEmpty || !mounted) return;
    final readings = <SongFileReading>[];
    for (var i = 0; i < files.length; i++) {
      setState(() {
        _problem = null;
        _reading = 'Reading ${i + 1} of ${files!.length}…';
      });
      // Let the page draw between files: a long run stays alive.
      await Future<void>.delayed(Duration.zero);
      if (!mounted) return;
      readings.add(readSongFile(files[i].name, files[i].bytes, index: i));
    }
    setState(() => _reading = null);
    _startCheck(readings);
  }

  void _checkPaste() {
    final r = readPastedSongs(_paste.text);
    if (r.songs.isEmpty) return;
    _startCheck([r]);
  }

  void _startCheck(List<SongFileReading> readings) {
    _readings = readings;
    _open.clear();
    _plan = SongImportPlan(readings, c.state.lyrics, tag: _tag.text);
    setState(() => _step = 1);
  }

  // ---- Check ----------------------------------------------------------------

  Future<void> _add() async {
    final plan = _plan;
    if (plan == null || !plan.canAdd || _adding) return;
    setState(() {
      _adding = true;
      _problem = null;
    });
    SongImportResult? made;
    try {
      // The pictures a Library file carries are kept first, so the items
      // that show them do as soon as they are added.
      if (plan.pictures.isNotEmpty) {
        await l.pictures.adopt(plan.pictures);
        // A turned or cropped one travels as it was added: the copy of the
        // part that shows is made here, once.
        await l.pictures.makeShownAll([
          for (final e in plan.entries)
            for (final p in e.item.pictures)
              if (p.cropped) p,
        ]);
      }
      final wall = c.now.wall;
      final noun = plan.entries.every((e) => e.item.kind == 'song')
          ? 'song'
          : 'item';
      final what = [
        if (plan.toAdd > 0) '${_count(plan.toAdd, noun)} added',
        if (plan.toReplace > 0) '${plan.toReplace} replaced',
        if (plan.skipped > 0) '${plan.skipped} skipped',
        if (plan.leftOut.isNotEmpty) '${plan.leftOut.length} left out',
      ].join(', ');
      // One Library change, so Undo and Ctrl+Z take the whole import back.
      final undo = LibraryUndo(
        'Imported: $what.',
        (now) => made == null ? now : made!.revert(now),
      );
      final ok = await l.changeLibrary((now) {
        made = plan.apply(
          onto: now,
          wall: wall,
          newId: newLyricId,
          newTemplateId: newTemplateId,
        );
        return made!.library;
      }, undo: undo);
      if (!mounted) return;
      if (!ok || made == null) {
        setState(() {
          _adding = false;
          _problem = c.error ?? 'That could not be saved. Try again.';
        });
        return;
      }
      setState(() {
        _result = made;
        _undo = undo;
        _undone = false;
        _adding = false;
        _step = 2;
      });
    } on RuleError catch (e) {
      if (mounted) {
        setState(() {
          _adding = false;
          _problem = e.message;
        });
      }
    }
  }

  Future<void> _undoImport() async {
    final step = _undo;
    if (step == null || _undone) return;
    final what = await l.undo(step);
    if (!mounted) return;
    if (what == null) {
      setState(() => _problem = 'The import was undone already.');
      return;
    }
    // Back to the check, against the Library as it is again.
    _plan = SongImportPlan(_readings, c.state.lyrics, tag: _tag.text);
    setState(() {
      _undone = true;
      _problem = null;
      _step = 1;
    });
  }

  void _showInLibrary() {
    final tag = importTagValue(_tag.text);
    final browse = LibraryBrowse.of(c);
    browse.tags.clear();
    if (tag.isNotEmpty) browse.toggleTag(tag);
    Navigator.of(context).pop();
  }

  void _again() {
    setState(() {
      _step = 0;
      _plan = null;
      _readings = const [];
      _result = null;
      _undo = null;
      _problem = null;
    });
  }

  // ---- Build ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final narrow = MediaQuery.sizeOf(context).width < 640;
    return Scaffold(
      // The editors' top bar, so the title starts where theirs do; there is
      // nothing to save here, so no Save button.
      appBar: editorAppBar(
        context,
        title: 'Import songs',
        save: null,
        // The steps are in the bar beside the title where there is room, and
        // under it on a phone.
        actions: narrow
            ? const []
            : [_Steps(step: _step, compact: false), const SizedBox(width: 16)],
        bottom: narrow
            ? PreferredSize(
                preferredSize: const Size.fromHeight(38),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _Steps(step: _step, compact: false),
                ),
              )
            : null,
      ),
      backgroundColor: colors.background,
      body: SafeArea(
        child: switch (_step) {
          0 => _choose(context, narrow),
          1 => _checkList(context, narrow),
          _ => _done(context, narrow),
        },
      ),
    );
  }

  Widget _frame(Widget child) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1000),
      child: child,
    ),
  );

  // ---- Step 1 ---------------------------------------------------------------

  Widget _choose(BuildContext context, bool narrow) {
    final colors = appColors(context);
    final muted = TextStyle(fontSize: 13, color: colors.muted);
    final found = readPastedSongsQuick(_paste.text);
    final files = AppPanel(
      key: const ValueKey('song-import-files'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'From files',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: colors.input,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border),
            ),
            child: Column(
              children: [
                FilledButton(
                  key: const ValueKey('song-import-pick'),
                  onPressed: _reading == null ? _pick : null,
                  child: const Text('Choose files…'),
                ),
                const SizedBox(height: 10),
                Text(
                  _reading ??
                      (c.port.isDesktop
                          ? 'Choose as many as you like. Hold Ctrl to pick several, or Ctrl+A for a whole folder.'
                          : 'Choose as many as you like. Press and hold the first, then tap the others.'),
                  key: const ValueKey('song-import-reading'),
                  textAlign: TextAlign.center,
                  style: muted,
                ),
                if (_reading != null) ...[
                  const SizedBox(height: 10),
                  const LinearProgressIndicator(),
                ],
              ],
            ),
          ),
          if (_problem != null) ...[
            const SizedBox(height: 10),
            Text(
              _problem!,
              style: TextStyle(color: colors.error, fontSize: 13),
            ),
          ],
          const SizedBox(height: 14),
          Text('It reads:', style: muted),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final f in const [
                'Plain text',
                'SongSelect text and .usr',
                'OpenLP (OpenLyrics)',
                'ChordPro',
                'OpenSong',
                'This app’s Library files',
              ])
                _Chip(f),
            ],
          ),
        ],
      ),
    );
    final paste = AppPanel(
      key: const ValueKey('song-import-paste-card'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Paste several songs',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(
              style: muted,
              children: [
                const TextSpan(text: 'Put a line of three dashes '),
                TextSpan(
                  text: '---',
                  style: TextStyle(
                    color: colors.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const TextSpan(
                  text:
                      ' between songs. The first line of each song is its title. Words copied from SongSelect need no dashes: the CCLI lines at the end of each song mark where it stops.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text('Songs', style: muted),
          const SizedBox(height: 4),
          TextField(
            key: const ValueKey('song-import-paste'),
            controller: _paste,
            focusNode: _pasteFocus,
            minLines: 7,
            maxLines: 12,
            keyboardType: TextInputType.multiline,
            spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
            style: const TextStyle(fontSize: 14, height: 1.45),
            decoration: const InputDecoration(
              hintText:
                  'Amazing Grace\n\nVerse 1\nAmazing grace! How sweet the sound…\n---\nRock of Ages\n…',
            ),
          ),
          const SizedBox(height: 10),
          if (found.isNotEmpty)
            Wrap(
              key: const ValueKey('song-import-found'),
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('${_count(found.length, 'song')} found:', style: muted),
                for (final s in found.take(12))
                  _Chip(
                    '${s.item.title} · ${_count(s.item.sections.length, 'section')}${s.item.ccli.isEmpty ? '' : ' · CCLI'}',
                    strong: true,
                  ),
                if (found.length > 12)
                  Text('and ${found.length - 12} more', style: muted),
              ],
            ),
          if (found.isNotEmpty) const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                key: const ValueKey('song-import-example'),
                onPressed: () {
                  _paste.text = songImportExample;
                  _pasteFocus.requestFocus();
                },
                child: const Text('Fill with an example'),
              ),
              FilledButton(
                key: const ValueKey('song-import-paste-check'),
                onPressed: found.isEmpty ? null : _checkPaste,
                child: Text(
                  found.isEmpty
                      ? 'Check these songs'
                      : 'Check ${_count(found.length, 'song')}',
                ),
              ),
            ],
          ),
        ],
      ),
    );
    final legal = Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 18, color: colors.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Only bring in songs your church has the right to show, for example under its CCLI licence. Nothing is fetched from the internet: the words come only from your files.',
              key: const ValueKey('song-import-legal'),
              style: muted,
            ),
          ),
        ],
      ),
    );
    return _frame(
      ListView(
        key: const ValueKey('song-import-choose'),
        padding: EdgeInsets.fromLTRB(
          narrow ? 10 : 16,
          12,
          narrow ? 10 : 16,
          24,
        ),
        children: [
          if (narrow) ...[
            files,
            const SizedBox(height: 10),
            paste,
          ] else
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: files),
                  const SizedBox(width: 14),
                  Expanded(child: paste),
                ],
              ),
            ),
          const SizedBox(height: 12),
          legal,
        ],
      ),
    );
  }

  // ---- Step 2 ---------------------------------------------------------------

  Widget _checkList(BuildContext context, bool narrow) {
    final plan = _plan!;
    final colors = appColors(context);
    final muted = TextStyle(fontSize: 13, color: colors.muted);
    // What the list is made of, top to bottom.
    final rows = <Widget Function()>[];
    rows.add(() => _summary(plan, narrow));
    rows.add(() => _tools(plan, narrow));
    if (_problem != null) {
      rows.add(
        () => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(_problem!, style: TextStyle(color: colors.error)),
        ),
      );
    }
    String? lastFile;
    final counts = <String, int>{};
    for (final e in plan.entries) {
      counts[e.candidate.file] = (counts[e.candidate.file] ?? 0) + 1;
    }
    for (final e in plan.entries) {
      final many = (counts[e.candidate.file] ?? 0) > 1;
      if (many && e.candidate.file != lastFile) {
        final n = counts[e.candidate.file]!;
        rows.add(
          () => Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
            child: Text.rich(
              TextSpan(
                style: muted.copyWith(fontSize: 12),
                children: [
                  TextSpan(text: '${_count(n, 'song')} in one file: '),
                  TextSpan(
                    text: e.candidate.file,
                    style: TextStyle(
                      color: colors.text,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      lastFile = e.candidate.file;
      rows.add(() => _row(plan, e, narrow));
    }
    if (plan.leftOut.isNotEmpty) {
      rows.add(
        () => Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 2),
          child: Text(
            'Left out',
            style: muted.copyWith(fontSize: 12),
            key: const ValueKey('song-import-left-out'),
          ),
        ),
      );
      for (final c in plan.leftOut) {
        rows.add(() => _leftOutRow(c));
      }
    }
    final problems = plan.problems;
    if (problems.isNotEmpty) {
      rows.add(
        () => Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 2),
          child: Text(
            'Could not be read',
            style: muted.copyWith(fontSize: 12),
            key: const ValueKey('song-import-unreadable'),
          ),
        ),
      );
      for (final p in problems) {
        rows.add(() => _problemRow(p));
      }
    }
    final add = plan.toAdd + plan.toReplace;
    return Column(
      children: [
        Expanded(
          child: _frame(
            ListView.builder(
              key: const ValueKey('song-import-list'),
              padding: EdgeInsets.fromLTRB(
                narrow ? 10 : 16,
                12,
                narrow ? 10 : 16,
                12,
              ),
              itemCount: rows.length,
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: rows[i](),
              ),
            ),
          ),
        ),
        FinishBarPlate(
          child: SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: colors.border)),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: Row(
                    children: [
                      OutlinedButton(
                        key: const ValueKey('song-import-cancel'),
                        onPressed: _adding
                            ? null
                            : () => setState(() {
                                _step = 0;
                                _plan = null;
                              }),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          plan.overLimitBy > 0
                              ? 'The Library holds $lyricLibraryLimit items; this is ${plan.overLimitBy} over. Skip some, or delete some first.'
                              : importTagValue(_tag.text).isEmpty
                              ? ''
                              : 'Tagged “${importTagValue(_tag.text)}”',
                          key: const ValueKey('song-import-footnote'),
                          textAlign: TextAlign.end,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: plan.overLimitBy > 0
                              ? TextStyle(color: colors.error, fontSize: 12)
                              : muted.copyWith(fontSize: 12),
                        ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton(
                        key: const ValueKey('song-import-add'),
                        onPressed: plan.canAdd && !_adding ? _add : null,
                        child: Text(
                          add == 0
                              ? 'Nothing to add'
                              : 'Add ${_count(add, plan.entries.every((e) => e.item.kind == 'song') ? 'song' : 'item')}',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _summary(SongImportPlan plan, bool narrow) {
    final colors = appColors(context);
    Widget n(int v, String label, [Color? color, String? key]) => Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          '$v',
          key: key == null ? null : ValueKey(key),
          style: TextStyle(
            fontSize: narrow ? 16 : 18,
            fontWeight: FontWeight.w500,
            color: color ?? colors.text,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(fontSize: 13, color: colors.muted)),
      ],
    );
    final noun = plan.entries.every((e) => e.item.kind == 'song')
        ? 'song'
        : 'item';
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
      child: Wrap(
        key: const ValueKey('song-import-summary'),
        spacing: 18,
        runSpacing: 6,
        children: [
          if (!narrow)
            n(
              plan.found,
              '${plan.found == 1 ? noun : '${noun}s'} found in ${_count(plan.files, 'file')}',
              null,
              'song-import-found-count',
            ),
          n(
            plan.toAdd + plan.toReplace,
            'to add',
            colors.accent,
            'song-import-add-count',
          ),
          if (plan.toReplace > 0)
            n(plan.toReplace, 'to replace', colors.warning),
          n(plan.skipped, 'skipped'),
          if (plan.leftOut.isNotEmpty) n(plan.leftOut.length, 'left out'),
          n(
            plan.unreadable,
            narrow ? 'not read' : 'could not be read',
            colors.error,
          ),
        ],
      ),
    );
  }

  Widget _tools(SongImportPlan plan, bool narrow) {
    final colors = appColors(context);
    final muted = TextStyle(fontSize: 13, color: colors.muted);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
      child: Wrap(
        spacing: 18,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (plan.hasDuplicates)
            Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Songs you have already:', style: muted),
                _Pills<SongChoice>(
                  keyPrefix: 'song-import-all',
                  options: const [
                    (SongChoice.skip, 'Skip all'),
                    (SongChoice.replace, 'Replace all'),
                    (SongChoice.keepBoth, 'Keep both'),
                  ],
                  selected: null,
                  onChanged: (v) => setState(() => plan.chooseAll(v)),
                ),
              ],
            ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Tag them all', style: muted),
              const SizedBox(width: 8),
              SizedBox(
                width: 150,
                child: TextField(
                  key: const ValueKey('song-import-tag'),
                  controller: _tag,
                  maxLength: lyricTagLength,
                  style: const TextStyle(fontSize: 14),
                  decoration: const InputDecoration(
                    isDense: true,
                    counterText: '',
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(SongImportPlan plan, ImportEntry e, bool narrow) {
    final colors = appColors(context);
    final key = e.candidate.key;
    final item = e.item;
    final skipped = e.action == null;
    final open = _open.contains(key);
    final isSong = item.kind == 'song';
    final sectionLine = isSong
        ? item.sections.map((s) => s.name).join(' · ')
        : item.summary;
    final orderLine = isSong && item.order.isNotEmpty
        ? 'Order of play: ${item.order.join(', ')}'
        : '';
    final main = Opacity(
      opacity: skipped ? .5 : 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: item.title,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                if (item.by.isNotEmpty)
                  TextSpan(
                    text: ' · ${item.by}',
                    style: TextStyle(color: colors.muted, fontSize: 13),
                  ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 3),
          Text(
            sectionLine,
            style: TextStyle(fontSize: 12, color: colors.muted),
          ),
          if (orderLine.isNotEmpty)
            Text(
              orderLine,
              style: TextStyle(fontSize: 12, color: colors.muted),
            ),
          for (final n in e.notes)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      n.good ? Icons.check : Icons.info_outline,
                      size: 14,
                      color: n.good ? colors.success : colors.muted,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      n.text,
                      style: TextStyle(
                        fontSize: 12,
                        color: n.good ? colors.success : colors.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    final chip = _Chip(e.candidate.format, strong: true, small: true);
    final link = Semantics(
      button: true,
      child: InkWell(
        key: ValueKey('song-import-peek-$key'),
        onTap: () => setState(() => open ? _open.remove(key) : _open.add(key)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            open ? 'Hide the words' : 'Look inside',
            style: TextStyle(
              fontSize: 12,
              color: colors.accent,
              decoration: TextDecoration.underline,
            ),
          ),
        ),
      ),
    );
    // Beside the words on a computer, one under the other; on a phone in a
    // row under them.
    final side = narrow
        ? Row(children: [chip, const SizedBox(width: 12), link])
        : Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [chip, const SizedBox(height: 4), link],
          );
    return AppPanel(
      key: ValueKey('song-import-row-$key'),
      padding: const EdgeInsets.fromLTRB(8, 8, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(
                key: ValueKey('song-import-on-$key'),
                semanticLabel: 'Bring in ${item.title}',
                value: e.on && e.action != null,
                onChanged: (v) => setState(() => plan.tick(e, v ?? false)),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: narrow
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [main, const SizedBox(height: 4), side],
                        )
                      : main,
                ),
              ),
              if (!narrow) ...[const SizedBox(width: 12), side],
            ],
          ),
          if (e.isDuplicate)
            Padding(
              padding: const EdgeInsets.only(left: 40, top: 6),
              child: _duplicate(plan, e, narrow),
            ),
          if (open)
            Padding(
              padding: const EdgeInsets.only(left: 40, top: 8),
              child: _peek(e, narrow),
            ),
        ],
      ),
    );
  }

  Widget _duplicate(SongImportPlan plan, ImportEntry e, bool narrow) {
    final colors = appColors(context);
    final have = e.existing!;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          e.sameWords
              ? 'You have this song already, with the same words.'
              : 'You have a song with this title already. ${e.difference}',
          key: ValueKey('song-import-dup-${e.candidate.key}'),
          style: TextStyle(fontSize: 13, color: colors.warning),
        ),
        Text(
          'In your Library: ${have.title} · ${have.summary}',
          style: TextStyle(fontSize: 12, color: colors.muted),
        ),
      ],
    );
    final pills = _Pills<SongChoice>(
      keyPrefix: 'song-import-choice-${e.candidate.key}',
      expand: narrow,
      options: const [
        (SongChoice.skip, 'Skip'),
        (SongChoice.replace, 'Replace'),
        (SongChoice.keepBoth, 'Keep both'),
      ],
      selected: e.on ? e.choice : SongChoice.skip,
      onChanged: (v) => setState(() => plan.choose(e, v)),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.warning.withValues(alpha: .35)),
      ),
      child: narrow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [text, const SizedBox(height: 8), pills],
            )
          : Row(
              children: [
                Expanded(child: text),
                const SizedBox(width: 12),
                pills,
              ],
            ),
    );
  }

  Widget _peek(ImportEntry e, bool narrow) {
    final colors = appColors(context);
    final item = e.item;
    final parts = item.kind == 'song'
        ? [for (final s in item.sections) (s.name, s.words)]
        : [
            for (final s in item.slidesFor('fill'))
              (
                s.label,
                [s.title, s.text].where((t) => t.isNotEmpty).join('\n'),
              ),
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (e.candidate.chords > 0 && e.candidate.chordBefore.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _Well(
                  label: 'In the file',
                  child: Text(
                    e.candidate.chordBefore,
                    style: TextStyle(fontSize: 12.5, color: colors.warning),
                  ),
                ),
                _Well(
                  label: 'On the screens',
                  child: Text(
                    e.candidate.chordAfter,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final p in parts.take(40))
              _Well(
                label: p.$1,
                width: narrow ? null : 190,
                child: Text(
                  p.$2,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _leftOutRow(ImportCandidate c) {
    final colors = appColors(context);
    return AppPanel(
      key: ValueKey('song-import-left-out-${c.key}'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.content_copy_outlined, size: 18, color: colors.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(
                  'The same song is in this import twice: only one is added.',
                  style: TextStyle(fontSize: 13, color: colors.muted),
                ),
                Text(
                  c.file,
                  style: TextStyle(fontSize: 12, color: colors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          const _Chip('Left out', strong: true, small: true),
        ],
      ),
    );
  }

  Widget _problemRow(ImportProblem p) {
    final colors = appColors(context);
    return AppPanel(
      key: ValueKey('song-import-problem-${p.name}'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: colors.error.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: colors.error.withValues(alpha: .35)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.warning_amber_rounded, size: 20, color: colors.error),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    p.said,
                    style: TextStyle(fontSize: 13, color: colors.error),
                  ),
                  if (p.fix.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        p.fix,
                        style: TextStyle(fontSize: 12, color: colors.muted),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            const _Chip('Not added', strong: true, small: true),
          ],
        ),
      ),
    );
  }

  // ---- Step 3 ---------------------------------------------------------------

  Widget _done(BuildContext context, bool narrow) {
    final colors = appColors(context);
    final r = _result!;
    final noun = r.brought.every((i) => i.kind == 'song') ? 'song' : 'item';
    final head = [
      if (r.added.isNotEmpty) '${_count(r.added.length, noun)} added',
      if (r.replaced.isNotEmpty) '${r.replaced.length} replaced',
      if (r.skipped > 0) '${r.skipped} skipped',
      if (r.leftOut > 0) '${r.leftOut} left out',
    ].join(', ');
    final tag = importTagValue(_tag.text);
    final sub = [
      if (tag.isNotEmpty)
        'Each is tagged “$tag”, so you can find them together.',
      if (r.replaced.isNotEmpty)
        'The words they replaced are kept as earlier versions.',
      'Undo puts the Library back as it was.',
    ].join(' ');
    final problems = [for (final x in _readings) ...x.problems];
    return _frame(
      ListView(
        key: const ValueKey('song-import-done'),
        padding: EdgeInsets.fromLTRB(
          narrow ? 10 : 16,
          12,
          narrow ? 10 : 16,
          24,
        ),
        children: [
          AppPanel(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.accent.withValues(alpha: .15),
                        border: Border.all(color: colors.accent),
                      ),
                      child: Icon(Icons.check, color: colors.accent, size: 26),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$head.',
                            key: const ValueKey('song-import-done-head'),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            sub,
                            key: const ValueKey('song-import-done-sub'),
                            style: TextStyle(color: colors.muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (_problem != null) ...[
                  const SizedBox(height: 10),
                  Text(_problem!, style: TextStyle(color: colors.error)),
                ],
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      key: const ValueKey('song-import-show'),
                      onPressed: _showInLibrary,
                      child: const Text('Show them in the Library'),
                    ),
                    OutlinedButton(
                      key: const ValueKey('song-import-undo'),
                      onPressed: _undoImport,
                      child: const Text('Undo the import'),
                    ),
                    TextButton(
                      key: const ValueKey('song-import-again'),
                      onPressed: _again,
                      child: const Text('Import more'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
            child: Text(
              'IN THE LIBRARY NOW',
              style: sectionLabelStyle(context),
            ),
          ),
          for (final i in r.brought)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: _libraryRow(
                i,
                replaced: r.replaced.any((o) => o.id == i.id),
              ),
            ),
          if (problems.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              key: const ValueKey('song-import-done-problems'),
              padding: const EdgeInsets.fromLTRB(12, 6, 0, 6),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: colors.error, width: 3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _unreadable(problems),
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                  for (final p in problems)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text.rich(
                        TextSpan(
                          style: TextStyle(fontSize: 13, color: colors.muted),
                          children: [
                            TextSpan(
                              text: p.name,
                              style: TextStyle(
                                color: colors.text,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            TextSpan(
                              text: ': ${p.fix.isEmpty ? p.said : p.fix}',
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// "2 files could not be read", "1 file and 3 songs could not be read".
  String _unreadable(List<ImportProblem> problems) {
    final songs = problems.where((p) => p.song).length;
    final files = problems.length - songs;
    final parts = [
      if (files > 0) _count(files, 'file'),
      if (songs > 0) _count(songs, 'song'),
    ];
    return '${parts.join(' and ')} could not be read';
  }

  Widget _libraryRow(LyricItem i, {required bool replaced}) {
    final colors = appColors(context);
    final line = [
      if (i.by.isNotEmpty) i.by,
      i.kind == 'song'
          ? _count(i.slidesFor('fill').length, 'slide')
          : i.summary,
      ...i.tags.take(2),
    ].join(' · ');
    return AppPanel(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Row(
        children: [
          Icon(libraryKindIcon(i.kind), size: 18, color: colors.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  i.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                Text(
                  line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
            decoration: BoxDecoration(
              color: colors.accent,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              replaced ? 'UPDATED' : 'NEW',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: .8,
                color: colors.background,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The songs a paste holds so far, for the count under the box (read again
/// only when the text changes).
List<ImportCandidate> readPastedSongsQuick(String text) =>
    text.trim().isEmpty ? const [] : readPastedSongs(text).songs;

// ---- Small parts ---------------------------------------------------------------

/// The steps along the top: Choose, Check, Done. On a narrow screen only
/// the step you are on has its name.
class _Steps extends StatelessWidget {
  final int step;
  final bool compact;
  const _Steps({required this.step, required this.compact});

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    const names = ['Choose', 'Check', 'Done'];
    return Row(
      key: const ValueKey('song-import-steps'),
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 3; i++) ...[
          if (i > 0)
            Container(width: compact ? 8 : 14, height: 1, color: colors.border),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i == step ? colors.accent : null,
                    border: Border.all(
                      color: i <= step ? colors.accent : colors.border,
                    ),
                  ),
                  child: Text(
                    '${i + 1}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: i == step
                          ? colors.background
                          : i < step
                          ? colors.accent
                          : colors.muted,
                    ),
                  ),
                ),
                if (!compact || i == step) ...[
                  const SizedBox(width: 6),
                  Text(
                    names[i],
                    style: TextStyle(
                      fontSize: 12,
                      color: i == step ? colors.text : colors.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// A small round-cornered label: a format, a section, a found song.
class _Chip extends StatelessWidget {
  final String text;
  final bool strong, small;
  const _Chip(this.text, {this.strong = false, this.small = false});

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: small ? 8 : 9,
        vertical: small ? 1 : 2,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.border),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: small ? 11 : 12,
          color: strong ? colors.text : colors.muted,
        ),
      ),
    );
  }
}

/// A row of choices in one rounded outline (Skip, Replace, Keep both).
class _Pills<T> extends StatelessWidget {
  final String keyPrefix;
  final List<(T, String)> options;
  final T? selected;
  final ValueChanged<T> onChanged;
  final bool expand;
  const _Pills({
    required this.keyPrefix,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.expand = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final buttons = [
      for (var i = 0; i < options.length; i++)
        () {
          final (value, label) = options[i];
          final on = value == selected;
          final button = InkWell(
            key: ValueKey('$keyPrefix-${value.toString().split('.').last}'),
            onTap: () => onChanged(value),
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: on ? colors.accent.withValues(alpha: .18) : null,
                border: i == 0
                    ? null
                    : Border(left: BorderSide(color: colors.border)),
              ),
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                  color: on ? colors.accent : colors.text,
                ),
              ),
            ),
          );
          final marked = Semantics(button: true, selected: on, child: button);
          return expand ? Expanded(child: marked) : marked;
        }(),
    ];
    return Semantics(
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: colors.border),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            children: buttons,
          ),
        ),
      ),
    );
  }
}

/// A small boxed label and what is under it: a section's words, or a line
/// as it was and as it is.
class _Well extends StatelessWidget {
  final String label;
  final Widget child;
  final double? width;
  const _Well({required this.label, required this.child, this.width});

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    return Container(
      width: width,
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      decoration: BoxDecoration(
        color: colors.input,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 10,
              letterSpacing: 1,
              fontWeight: FontWeight.w500,
              color: colors.muted,
            ),
          ),
          const SizedBox(height: 2),
          child,
        ],
      ),
    );
  }
}
