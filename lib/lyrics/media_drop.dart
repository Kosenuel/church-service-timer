import 'dart:async';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/picture_controls.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/finish_widgets.dart';
import 'package:church_service_timer/shared/ui_tools.dart';
import 'package:church_service_timer/shared/window_drops.dart';
import 'package:flutter/material.dart';

/// What files dragged over a page would do if dropped, as the highlight
/// says it: whether the page takes them, and two lines of words.
typedef MediaDropWords = ({bool ok, String title, String detail});

/// A file's name as the summary says it: its last part, without the
/// folder.
String droppedFileName(String path) {
  final parts = path.split(RegExp(r'[\\/]'))..removeWhere((p) => p.isEmpty);
  return parts.isEmpty ? path : parts.last;
}

/// The files of [paths] by what they are: pictures, videos, and the rest
/// (other kinds of file, folders).
({List<String> pictures, List<String> videos, List<String> others})
sortDroppedFiles(List<String> paths) {
  final pictures = <String>[], videos = <String>[], others = <String>[];
  for (final p in paths) {
    switch (slideMediaKind(p)) {
      case 'picture':
        pictures.add(p);
      case 'video':
        videos.add(p);
      default:
        others.add(p);
    }
  }
  return (pictures: pictures, videos: videos, others: others);
}

/// "3 pictures and 1 video", "1 picture", "2 videos".
String mediaCount(int pictures, int videos) => [
  if (pictures > 0) '$pictures ${pictures == 1 ? 'picture' : 'pictures'}',
  if (videos > 0) '$videos ${videos == 1 ? 'video' : 'videos'}',
].join(' and ');

/// What the Slides page says of files dragged over it.
MediaDropWords slidesDropWords(List<String> paths, {bool locked = false}) {
  if (locked) {
    return (
      ok: false,
      title: 'Controls are locked',
      detail: 'Unlock them to add pictures and videos to the Library.',
    );
  }
  final s = sortDroppedFiles(paths);
  final media = s.pictures.length + s.videos.length;
  if (media == 0) {
    return (
      ok: false,
      title: 'Only pictures and videos can be added here',
      detail: 'JPEG, PNG and WebP pictures, and MP4 videos.',
    );
  }
  final left = s.others.length;
  return (
    ok: true,
    title: media == 1 && left == 0
        ? 'Drop to add this ${s.pictures.isEmpty ? 'video' : 'picture'} to the Library'
        : 'Drop to add ${mediaCount(s.pictures.length, s.videos.length)} to the Library',
    detail: left > 0
        ? '${left == 1 ? '1 file is' : '$left files are'} not a picture or a video and will be left out.'
        : media == 1
        ? 'Its editor opens, as with + Picture.'
        : 'Each is checked as + Picture checks it.',
  );
}

/// Takes files dropped on the app's window while this page is in front
/// (a PC), and while files are dragged over the window shows where they
/// will go: the page washed over, outlined in the accent colour, and a
/// card in the middle saying what a drop would do ([describe]). Drawn
/// only while files are over the window, from plain boxes.
class MediaDropArea extends StatefulWidget {
  final Widget child;
  final MediaDropWords Function(List<String> paths) describe;
  final void Function(List<String> paths) onDrop;

  /// Keys of its parts start with this.
  final String keyPrefix;

  /// Whether it still takes drops while something is open over it (its
  /// own window counting the files being added), to say it is busy.
  final bool Function()? busy;
  const MediaDropArea({
    super.key,
    required this.child,
    required this.describe,
    required this.onDrop,
    this.keyPrefix = 'media-drop',
    this.busy,
  });

  @override
  State<MediaDropArea> createState() => _MediaDropAreaState();
}

class _MediaDropAreaState extends State<MediaDropArea> {
  late final _taker = WindowDropTaker(
    inFront: () =>
        mounted &&
        ((ModalRoute.of(context)?.isCurrent ?? true) ||
            (widget.busy?.call() ?? false)),
    take: (paths) => widget.onDrop(paths),
  );

  @override
  void initState() {
    super.initState();
    WindowDrops.add(_taker);
  }

  @override
  void dispose() {
    WindowDrops.remove(_taker);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      widget.child,
      ValueListenableBuilder<List<String>?>(
        valueListenable: WindowDrops.over,
        builder: (context, over, _) {
          if (over == null || WindowDrops.taker != _taker) {
            return const SizedBox.shrink();
          }
          return Positioned.fill(
            child: IgnorePointer(child: _highlight(widget.describe(over))),
          );
        },
      ),
    ],
  );

  Widget _highlight(MediaDropWords words) {
    final colors = appColors(context);
    final tone = words.ok ? colors.accent : colors.warning;
    final k = widget.keyPrefix;
    return ColoredBox(
      key: ValueKey('$k-highlight'),
      color: colors.background.withValues(alpha: .72),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tone.withValues(alpha: .08),
            border: Border.all(color: tone, width: 2),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: FinishSurface(
                  radius: 16,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: tone.withValues(alpha: .16),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            words.ok
                                ? Icons.add_photo_alternate_outlined
                                : Icons.block,
                            color: tone,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Flexible(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                words.title,
                                key: ValueKey('$k-title'),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                words.detail,
                                key: ValueKey('$k-detail'),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: colors.muted,
                                ),
                              ),
                            ],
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
      ),
    );
  }
}

/// A picture or video of the Library just made from a dropped file, and
/// what is said of it.
typedef _Added = ({LyricItem item, String? heavy});

/// Adds the pictures and videos of [paths] to the Library, each checked
/// and kept as + Picture does it ([DevicePort.slideMediaAt], then the
/// same store), saved at once with its file's name, one after another
/// while a small window counts them. Then one message says what was added
/// and what was not, and why, in the same words + Picture uses, and which
/// are heavy. Returns how many were added.
Future<int> addDroppedMedia(
  BuildContext context,
  AppController c,
  List<String> paths,
) async {
  final s = sortDroppedFiles(paths);
  final media = [...s.pictures, ...s.videos];
  final refused = <String>[
    for (final p in s.others)
      p.endsWith('/') || p.endsWith(r'\')
          ? '${droppedFileName(p)} is a folder'
          : '${droppedFileName(p)} is not a picture or a video',
  ];
  final added = <_Added>[];
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final done = ValueNotifier(0);
  var shown = media.isNotEmpty;
  if (shown) {
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          key: const ValueKey('media-drop-adding'),
          content: Row(
            children: [
              const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: ValueListenableBuilder<int>(
                  valueListenable: done,
                  builder: (context, n, _) => Text(
                    'Checking each file and keeping a copy of it on this computer… ${n + 1 > media.length ? media.length : n + 1} of ${media.length}',
                  ),
                ),
              ),
            ],
          ),
        ),
      ).whenComplete(() => shown = false),
    );
  }
  try {
    for (final path in media) {
      final name = droppedFileName(path);
      try {
        final one = await _addOne(c, path);
        if (one == null) {
          refused.add('$name could not be read');
        } else {
          added.add(one);
        }
      } catch (e) {
        refused.add(
          '$name: ${e is RuleError ? e.message : 'it could not be used ($e)'}',
        );
      }
      done.value++;
    }
  } finally {
    if (shown) navigator.pop();
    done.dispose();
  }
  final pictures = added.where((a) => a.item.video == null).length;
  final videos = added.length - pictures;
  final words = [
    if (added.isNotEmpty)
      'Added ${mediaCount(pictures, videos)} to the Library.'
    else
      'Nothing was added.',
    if (refused.isNotEmpty)
      '${refused.length == 1 ? '1 was' : '${refused.length} were'} not added: ${refused.map(_unstopped).join('; ')}.',
    for (final a in added)
      if (a.heavy != null) a.heavy!,
  ].join(' ');
  showAppSnack(
    messenger,
    appSnackBar(
      key: const ValueKey('media-drop-summary'),
      content: Text(words),
      duration: Duration(seconds: refused.isEmpty ? 6 : 12),
    ),
  );
  return added.length;
}

/// [words] without the full stop at their end, to go in a list.
String _unstopped(String words) =>
    words.endsWith('.') ? words.substring(0, words.length - 1) : words;

/// Reads, checks and keeps one dropped file and saves it as an item.
Future<_Added?> _addOne(AppController c, String path) async {
  final picked = await c.port.slideMediaAt(path);
  if (picked == null) return null;
  final l = c.lyrics;
  final LyricItem item;
  String? heavy;
  if (picked['video'] == null) {
    final a = await l.pictures.addPicked(picked);
    final name = _droppedName(a.name, path);
    item = LyricItem(
      id: newLyricId(),
      kind: 'picture',
      title: name,
      picture: a.picture,
    );
    if (a.heavy) {
      heavy =
          '$name is a heavy file (${pictureFileSize(a.bytes)}): open it to make it lighter.';
    }
  } else {
    final a = await l.videos.addPicked(picked);
    final name = _droppedName(a.name, path);
    item = LyricItem(
      id: newLyricId(),
      kind: 'picture',
      title: name,
      picture: a.picture,
      video: a.video,
    );
    if (a.heavy) {
      heavy =
          '$name may stutter on this computer: open it to keep it or remove it.';
    }
  }
  item.validate();
  final ok = await l.save(item);
  if (!ok) throw RuleError(c.error ?? 'It could not be saved.');
  return (item: item, heavy: heavy);
}

/// A file's name (without its ending) as an item's name: its words, and
/// no longer than a title may be.
String pictureNameFrom(String file) {
  final t = file.replaceAll(RegExp(r'[_]+'), ' ').trim();
  return t.length > lyricTitleLimit ? t.substring(0, lyricTitleLimit) : t;
}

/// The name of an item made from the dropped file [path], whose picked
/// name is [picked] (without its ending; empty when the port gave none).
String _droppedName(String picked, String path) {
  final name = pictureNameFrom(
    picked.isNotEmpty
        ? picked
        : droppedFileName(
            path,
          ).replaceFirst(RegExp(r'\.[A-Za-z0-9]{1,5}$'), ''),
  );
  return name.isEmpty ? 'Picture' : name;
}

/// Files dropped on the Slides page: one picture or video opens its
/// editor, exactly as + Picture does after the file window; several are
/// added to the Library at once ([addDroppedMedia]). Anything else is
/// refused in plain words. Returns the ids of the items added (the one
/// saved from the editor, or all of them), empty when none was.
Future<List<String>> dropOnSlides(
  BuildContext context,
  AppController c,
  List<String> paths, {
  bool locked = false,
  required Future<LyricItem?> Function(Future<Json?> Function() pick)
  openEditor,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String words) => showAppSnack(
    messenger,
    appSnackBar(
      key: const ValueKey('media-drop-summary'),
      content: Text(words),
      duration: const Duration(seconds: 8),
    ),
  );
  if (locked) {
    say('Controls are locked. Unlock them to add pictures and videos.');
    return const [];
  }
  final s = sortDroppedFiles(paths);
  final media = [...s.pictures, ...s.videos];
  if (media.isEmpty) {
    say(
      '${paths.length == 1 ? '${droppedFileName(paths.single)} is not a picture or a video' : 'These are not pictures or videos'}. '
      'The Library takes JPEG, PNG and WebP pictures, and MP4 videos.',
    );
    return const [];
  }
  if (media.length == 1 && s.others.isEmpty) {
    final saved = await openEditor(() => c.port.slideMediaAt(media.single));
    return saved == null ? const [] : [saved.id];
  }
  final before = {for (final i in c.state.lyrics.items) i.id};
  if (!context.mounted) return const [];
  await addDroppedMedia(context, c, paths);
  return [
    for (final i in c.state.lyrics.items)
      if (!before.contains(i.id)) i.id,
  ];
}
