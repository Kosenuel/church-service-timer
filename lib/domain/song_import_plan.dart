/// The check before songs are added: which songs are in the Library
/// already, what to do about each (Skip, Replace, Keep both), the tag to
/// give them all, and the one Library change that adds them. Plain Dart;
/// see docs/LYRICS-DESIGN.md, "Importing songs".
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:church_service_timer/domain/lyrics.dart';
import 'package:church_service_timer/domain/lyrics_library.dart';
import 'package:church_service_timer/domain/plan_templates.dart';
import 'package:church_service_timer/domain/song_import.dart';

/// What to do with a song that is in the Library already.
enum SongChoice { skip, replace, keepBoth }

/// The tag as the Library keeps it: a word or two, no commas, at most
/// [lyricTagLength] letters; empty means no tag.
String importTagValue(String raw) {
  final t = raw
      .replaceAll(RegExp(r'[\n,]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return t.runes.length <= lyricTagLength
      ? t
      : String.fromCharCodes(t.runes.take(lyricTagLength)).trim();
}

/// A song's words as a key, so two copies of a song compare the same
/// whatever their capitals, punctuation, line breaks, section names or
/// repeats: the letters of each distinct slide, in order. Anything but a
/// song compares as it is saved.
String songWordsKey(LyricItem item) {
  if (item.kind != 'song') {
    return jsonEncode(
      item.toJson()
        ..remove('id')
        ..remove('updated'),
    );
  }
  final seen = <String>{};
  final out = <String>[];
  for (final s in item.slidesFor('fill')) {
    final t = s.text.toLowerCase().replaceAll(
      RegExp(r'[^\p{L}\p{N}]+', unicode: true),
      '',
    );
    if (t.isNotEmpty && seen.add(t)) out.add(t);
  }
  return out.join('|');
}

/// One song in the check list.
class ImportEntry {
  final ImportCandidate candidate;

  /// The song in the Library with the same title (or the same id, for a
  /// Library file), and whether its words are the same.
  final LyricItem? existing;
  final bool sameWords;

  /// What else to say about it: its own notes, and that a repeat was left
  /// out.
  final List<ImportNote> notes;
  ImportEntry(this.candidate, this.existing, this.sameWords, this.notes);

  LyricItem get item => candidate.item;

  /// Ticked to be brought in, and what to do when the Library has it.
  bool on = true;
  SongChoice choice = SongChoice.skip;

  /// Whether it is in the Library already.
  bool get isDuplicate => existing != null;

  /// What will happen to it.
  SongChoice? get action {
    if (!on) return null;
    if (existing == null) return SongChoice.keepBoth;
    return choice == SongChoice.skip ? null : choice;
  }

  /// "The file has 4 slides. Yours has 2." for a song whose words differ.
  String get difference {
    // Slides counted once each: a chorus played again is not another slide.
    int slides(LyricItem i) => i.kind == 'song'
        ? songWordsKey(i).split('|').where((s) => s.isNotEmpty).length
        : i.slidesFor('fill').length;
    final ours = slides(existing!);
    final theirs = slides(item);
    return ours == theirs
        ? 'The words are not the same as yours.'
        : 'The ${candidate.format == formatPasted ? 'pasted words have' : 'file has'} $theirs ${theirs == 1 ? 'slide' : 'slides'}. Yours ${ours == 1 ? 'has 1' : 'has $ours'}.';
  }
}

/// What adding the songs did, for the message and for Undo.
class SongImportResult {
  final LyricsLibrary library;
  final List<String> added;
  final List<LyricItem> replaced;
  final List<PlanTemplate> templates;
  final int skipped, leftOut;
  final List<LyricItem> brought;
  SongImportResult({
    required this.library,
    required this.added,
    required this.replaced,
    required this.templates,
    required this.skipped,
    required this.leftOut,
    required this.brought,
  });

  /// The Library as it was: the songs added are taken out again, the ones
  /// replaced have their old words back (whatever else was changed since
  /// stays).
  LyricsLibrary revert(LyricsLibrary now) {
    final newTemplates = {for (final t in templates) t.id};
    return now
        .withoutAll(added.toSet())
        .savedAll([
          for (final r in replaced)
            if (now.byId(r.id) != null) r,
        ])
        .withTemplates([
          for (final t in now.templates)
            if (!newTemplates.contains(t.id)) t,
        ]);
  }
}

/// The files that were read, the songs in them and what to do with each.
class SongImportPlan {
  final List<SongFileReading> readings;
  final LyricsLibrary library;
  final List<ImportEntry> entries = [];

  /// The songs left out because the same song is in this import already
  /// (the one before it is the one that is added).
  final leftOut = <ImportCandidate>[];

  /// The tag every song brought in is given; empty for none.
  String tag;
  SongImportPlan(this.readings, this.library, {this.tag = 'imported'}) {
    final seen = <String, ImportEntry>{};
    for (final r in readings) {
      for (final c in r.songs) {
        final key =
            '${c.item.kind}|${c.item.title.trim().toLowerCase()}|${songWordsKey(c.item)}';
        final first = seen[key];
        if (first != null) {
          leftOut.add(c);
          continue;
        }
        final existing =
            library.byId(c.item.id) ?? libraryTitleClash(library, c.item);
        final same =
            existing != null && songWordsKey(existing) == songWordsKey(c.item);
        final e = ImportEntry(c, existing, same, [
          if (c.item.kind == 'song' && c.item.usesSongDetails)
            ImportNote(
              true,
              '${[if (c.item.ccli.isNotEmpty) 'CCLI song number ${c.item.ccli}', if (c.item.copyright.isNotEmpty) '“${c.item.copyright}”'].join(' and ')} kept as the song’s details.',
            ),
          ...c.notes,
        ]);
        // Same words: Skip is chosen. Different words: Keep both is chosen,
        // and Replace is one tap (the old words are kept as an earlier
        // version).
        e.choice = same ? SongChoice.skip : SongChoice.keepBoth;
        seen[key] = e;
        entries.add(e);
      }
    }
  }

  /// Files that could not be read at all, and songs in files that could not.
  List<ImportProblem> get problems => [for (final r in readings) ...r.problems];

  int get files => readings.length;
  int get found => entries.length;
  int get toAdd => entries.where((e) => e.action == SongChoice.keepBoth).length;
  int get toReplace =>
      entries.where((e) => e.action == SongChoice.replace).length;
  int get skipped => found - toAdd - toReplace;
  int get unreadable => problems.length;
  bool get hasDuplicates => entries.any((e) => e.isDuplicate);

  /// Songs the Library would hold after adding, against its limit.
  int get overLimitBy {
    final after = library.items.length + toAdd;
    return after > lyricLibraryLimit ? after - lyricLibraryLimit : 0;
  }

  bool get canAdd => toAdd + toReplace > 0 && overLimitBy == 0;

  /// All the songs that are in the Library already: Skip all, Replace all
  /// or Keep both.
  void chooseAll(SongChoice choice) {
    for (final e in entries) {
      if (!e.isDuplicate) continue;
      e.choice = choice;
      e.on = true;
    }
  }

  /// The tick box of [e], as the check list has it: unticking a song that
  /// is here already skips it, ticking it again keeps both.
  void tick(ImportEntry e, bool value) {
    e.on = value;
    if (e.isDuplicate) {
      e.choice = value
          ? (e.choice == SongChoice.skip ? SongChoice.keepBoth : e.choice)
          : SongChoice.skip;
    }
  }

  void choose(ImportEntry e, SongChoice choice) {
    e.choice = choice;
    e.on = true;
  }

  /// [onto] (the Library as it is when the change is made, else as it was
  /// checked) with the songs added, replaced and tagged, and the templates
  /// that came with them, in one change for Undo.
  SongImportResult apply({
    LyricsLibrary? onto,
    required int wall,
    required String Function() newId,
    required String Function() newTemplateId,
  }) {
    final library = onto ?? this.library;
    final label = importTagValue(tag);
    List<String> tagsFor(List<String> own) => label.isEmpty
        ? own
        : lyricTagsFrom([...own, label]).take(lyricTagsLimit).toList();
    final taken = {for (final i in library.items) i.id};
    final save = <LyricItem>[];
    final added = <String>[];
    final replaced = <LyricItem>[];
    final brought = <LyricItem>[];
    final ids = <String, String>{};
    for (final e in entries) {
      final existing = e.existing;
      final action = e.action;
      if (action == null) {
        if (existing != null) ids.putIfAbsent(e.item.id, () => existing.id);
        continue;
      }
      if (action == SongChoice.replace && existing != null) {
        ids.putIfAbsent(e.item.id, () => existing.id);
        if (replaced.any((r) => r.id == existing.id)) continue;
        replaced.add(existing);
        final next = e.item.copyWith(
          id: existing.id,
          updated: wall,
          tags: tagsFor(lyricTagsFrom([...existing.tags, ...e.item.tags])),
        );
        save.add(next);
        brought.add(next);
        continue;
      }
      // Added: a Library file's own id when it is free, otherwise a new one.
      var id = e.candidate.format == formatLibrary ? e.item.id : newId();
      while (taken.contains(id)) {
        id = newId();
      }
      taken.add(id);
      added.add(id);
      ids.putIfAbsent(e.item.id, () => id);
      final next = e.item.copyWith(
        id: id,
        updated: wall,
        tags: tagsFor(e.item.tags),
      );
      save.add(next);
      brought.add(next);
    }
    final next = library.savedAll(save);
    final templates = importedTemplates(
      next,
      [for (final r in readings) ...r.templates],
      ids,
      newId: newTemplateId,
    );
    return SongImportResult(
      library: next.withTemplates([...next.templates, ...templates]),
      added: added,
      replaced: replaced,
      templates: templates,
      skipped: skipped,
      leftOut: leftOut.length,
      brought: brought,
    );
  }

  /// The pictures Library files carried, by id.
  Map<String, Uint8List> get pictures => {
    for (final r in readings) ...r.pictures,
  };
}
