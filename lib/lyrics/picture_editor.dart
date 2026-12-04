import 'dart:async';
import 'dart:math' as math;

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/shared/editor_save.dart';
import 'package:church_service_timer/lyrics/library_list.dart';
import 'package:church_service_timer/lyrics/media_drop.dart';
import 'package:church_service_timer/lyrics/picture_controls.dart';
import 'package:church_service_timer/lyrics/picture_crop.dart';
import 'package:church_service_timer/lyrics/slide_pictures.dart';
import 'package:church_service_timer/lyrics/slide_videos.dart';
import 'package:church_service_timer/lyrics/video_controls.dart';
import 'package:church_service_timer/shared/device_words.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/app_menu.dart';
import 'package:church_service_timer/shared/home_widgets.dart';
import 'package:flutter/material.dart';

/// Adds a picture or a video to the Library: the file window first, which
/// offers both (nothing opens if no file is chosen), then the editor with
/// it. Or edits [item]. [pick] reads the file another way (one dropped on
/// the window), with the same checks.
Future<LyricItem?> openPictureEditor(
  BuildContext context,
  AppController controller, {
  LyricItem? item,
  Future<Json?> Function()? pick,
}) async {
  AddedMedia? added;
  if (item == null) {
    added = await pickAndKeepMedia(
      context,
      controller.lyrics,
      pick ?? controller.port.pickSlideMedia,
    );
    if (added == null || !context.mounted) return null;
  }
  return Navigator.of(context).push<LyricItem>(
    MaterialPageRoute(
      builder: (_) => PictureEditorPage(
        controller: controller,
        item: item,
        added: added?.picture,
        addedVideo: added?.video,
      ),
    ),
  );
}

/// A picture of the Library: its name, the picture as the main screen, an
/// older projector and a phone show it, and how it meets a screen of
/// another shape (see docs/LYRICS-DESIGN.md, "Pictures as slides"). A
/// video is edited here too: its first frame is the picture, with Loop or
/// Play once and Sound ("Videos as slides"). Nothing is saved, and the
/// screens do not change, until Save.
class PictureEditorPage extends StatefulWidget {
  final AppController controller;
  final LyricItem? item;

  /// The picture or the video just picked, for a new one.
  final AddedPicture? added;
  final AddedVideo? addedVideo;
  const PictureEditorPage({
    super.key,
    required this.controller,
    this.item,
    this.added,
    this.addedVideo,
  });

  /// Wide enough for the controls beside the screens.
  static const wideWidth = 900.0;

  @override
  State<PictureEditorPage> createState() => _PictureEditorPageState();
}

class _PictureEditorPageState extends State<PictureEditorPage> {
  AppController get c => widget.controller;
  late final _name = TextEditingController(
    text:
        widget.item?.title ??
        pictureNameFrom(widget.added?.name ?? widget.addedVideo?.name ?? ''),
  );
  late SlidePicture _picture =
      widget.item?.picture ??
      widget.added?.picture ??
      widget.addedVideo!.picture;
  late AddedPicture? _added = widget.added;

  /// The video, when it is one: its first frame is [_picture].
  late SlideVideo? _video = widget.item?.video ?? widget.addedVideo?.video;
  late AddedVideo? _addedVideo = widget.addedVideo;
  bool _heavySeen = false, _saving = false;

  /// The item as the editor opened, to tell what has changed since.
  late final LyricItem _opened;

  String get _what => _video == null ? 'picture' : 'video';
  String? _problem;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
    _opened = _draft;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  LyricItem get _draft =>
      (widget.item ??
              LyricItem(
                id: newLyricId(),
                kind: 'picture',
                title: '',
                picture: _picture,
              ))
          .copyWith(
            title: _name.text.trim(),
            picture: _picture,
            video: _video,
            clearVideo: _video == null,
          );

  /// Whether there is anything to save: something changed since it opened,
  /// or a new picture that can be saved as it is.
  bool get _unsaved {
    final now = _draft;
    if (!now.sameAs(_opened)) return true;
    if (widget.item != null) return false;
    try {
      now.validate();
      return true;
    } on RuleError {
      return false;
    }
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _save() async {
    final item = _draft;
    try {
      item.validate();
    } on RuleError catch (e) {
      setState(() => _problem = e.message);
      _say(e.message);
      return;
    }
    setState(() => _saving = true);
    // A turned or cropped picture: the copy of the part that shows, for
    // the soft sides and the phones and web screens, is made once, before
    // the screens are sent it.
    if (item.picture case final p? when p.cropped) {
      await c.lyrics.pictures.makeShown(p);
      if (!mounted) return;
    }
    final ok = await c.lyrics.save(item);
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      Navigator.of(context).pop(item);
    } else {
      _say(c.error ?? 'The $_what could not be saved.');
    }
  }

  Future<void> _change({Future<Json?> Function()? pick}) async {
    final added = await pickAndKeepMedia(
      context,
      c.lyrics,
      pick ?? c.port.pickSlideMedia,
    );
    if (added == null || !mounted) return;
    final picture = added.picture?.picture ?? added.video!.picture;
    final video = added.video?.video;
    setState(() {
      _added = added.picture;
      _addedVideo = added.video;
      _heavySeen = false;
      // The new file keeps Fit or Fill and the sides, and a video keeps
      // Loop and Sound; what stays in view is the middle again, as it is
      // another picture.
      _picture = picture.copyWith(fit: _picture.fit, sides: _picture.sides);
      _video = video == null
          ? null
          : _video == null
          ? video
          : video.copyWith(loop: _video!.loop, sound: _video!.sound);
      if (_name.text.trim().isEmpty) {
        _name.text = pictureNameFrom(added.picture?.name ?? added.video!.name);
      }
    });
  }

  /// A new turn or crop: shown on the screens here at once, with the soft
  /// copy of the part that shows made once for it (in memory until Save).
  void _cropped(SlidePicture next) {
    setState(() => _picture = next);
    unawaited(
      c.lyrics.pictures.softPreview(next).then((_) {
        if (mounted && _picture == next) setState(() {});
      }),
    );
  }

  /// What files dragged over the editor would do: the first picture or
  /// video replaces its file, as Change picture… does.
  MediaDropWords _dropWords(List<String> paths) {
    final s = sortDroppedFiles(paths);
    final media = [...s.pictures, ...s.videos];
    if (media.isEmpty) {
      return (
        ok: false,
        title: 'Only a picture or a video can be used here',
        detail: 'JPEG, PNG and WebP pictures, and MP4 videos.',
      );
    }
    final kind = s.pictures.contains(media.first) ? 'picture' : 'video';
    return (
      ok: true,
      title: 'Drop to use this $kind instead',
      detail: paths.length > 1
          ? 'Only one file is used: ${droppedFileName(media.first)}.'
          : 'Fit or Fill and the sides are kept; the crop starts again.',
    );
  }

  /// A file dropped on the editor: the first picture or video replaces its
  /// file, as Change picture… does, with the same checks.
  void _dropped(List<String> paths) {
    if (_saving) return;
    final s = sortDroppedFiles(paths);
    final media = [...s.pictures, ...s.videos];
    if (media.isEmpty) {
      _say(
        'Only a picture or a video can be used here: JPEG, PNG and WebP pictures, and MP4 videos.',
      );
      return;
    }
    if (paths.length > 1) {
      _say('Only one file is used here: ${droppedFileName(media.first)}.');
    }
    unawaited(_change(pick: () => c.port.slideMediaAt(media.first)));
  }

  /// Remove it: a heavy video just picked is not added after all.
  void _removeHeavy() {
    if (widget.item == null) {
      Navigator.of(context).pop();
      return;
    }
    // Changing the file of a video already kept: it stays as it was.
    setState(() {
      _picture = widget.item!.picture!;
      _video = widget.item!.video;
      _addedVideo = null;
      _added = null;
    });
  }

  Future<void> _lighter() async {
    try {
      final light = await c.lyrics.pictures.lighter(_picture);
      if (!mounted) return;
      setState(() {
        _picture = light.picture;
        _added = null;
      });
      _say('Made lighter: ${pictureFileSize(light.bytes)}.');
    } catch (e) {
      if (mounted)
        _say(e is RuleError ? e.message : 'It could not be made lighter.');
    }
  }

  Future<void> _delete() async {
    final gone = await LibraryActions(context, c).delete([widget.item!]);
    if (gone && mounted) {
      Navigator.of(context).pop();
    }
  }

  /// The slide as the screens are sent it.
  Json get _field => {
    'v': 1,
    'key': 'picture-editor',
    'kind': 'announcement',
    'title': _name.text.trim(),
    'text': '',
    'pic': _picture.toJson(),
    'bg': 'black',
    'dim': 0,
    'size': 'm',
    'align': 'center',
    'motion': false,
  };

  /// The file's line: what it is, its size, and for a video how long it
  /// plays and what the check found.
  String get _fileLine {
    final v = _video;
    if (v == null) {
      final p = _picture;
      return [
        'Picture · ${p.shape}',
        '${p.shownWidth} × ${p.shownHeight}',
        if (p.crop != slidePictureWhole)
          'cropped from ${p.turnedWidth} × ${p.turnedHeight}',
        if (p.turn != 0) 'rotated',
        if (_added != null) pictureFileSize(_added!.bytes),
      ].join(' · ');
    }
    return [
      'Video · ${v.length}',
      '${v.width} × ${v.height}',
      if (v.fps > 0) '${v.fps.round()} frames a second',
      if (_addedVideo != null && _addedVideo!.bytes > 0)
        pictureFileSize(_addedVideo!.bytes),
      v.heavy ? 'may stutter here' : 'checked: plays smoothly here',
    ].join(' · ');
  }

  Widget _details() {
    final colors = appColors(context);
    final muted = TextStyle(fontSize: 12, color: colors.muted);
    final added = _added, video = _video, addedVideo = _addedVideo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('picture-name'),
          controller: _name,
          maxLength: lyricTitleLimit,
          decoration: InputDecoration(
            labelText: 'Name',
            hintText: 'Church front',
            counterText: '',
            isDense: true,
            errorText: _problem,
          ),
          onSubmitted: (_) => unawaited(_save()),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                _fileLine,
                key: const ValueKey('picture-file'),
                style: video != null && video.heavy
                    ? muted.copyWith(color: colors.warning)
                    : muted,
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              key: const ValueKey('picture-change'),
              onPressed: _change,
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              child: Text(video == null ? 'Change picture…' : 'Change file…'),
            ),
          ],
        ),
        if (video != null && !SlideVideoFiles.has(video.id)) ...[
          const SizedBox(height: 8),
          Text(
            deviceText(
              'The video file is not on this phone: a backup or a Library file carries only its first frame. The screens show that, still, until you choose the file again with Change file….',
            ),
            key: const ValueKey('video-missing'),
            style: muted.copyWith(color: colors.warning),
          ),
        ],
        if (addedVideo != null && addedVideo.heavy && !_heavySeen) ...[
          const SizedBox(height: 10),
          HeavyVideoNote(
            added: addedVideo,
            name: _name.text.trim(),
            onUse: () => setState(() => _heavySeen = true),
            onRemove: _removeHeavy,
          ),
        ],
        if (added != null && added.heavy && !_heavySeen) ...[
          const SizedBox(height: 10),
          HeavyPictureNote(
            added: added,
            name: _name.text.trim(),
            onLighter: _lighter,
            onKeep: () => setState(() => _heavySeen = true),
          ),
        ],
        if (video == null) ...[
          const SizedBox(height: 14),
          _heading('CROP AND ROTATE'),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, room) => PictureCropControls(
              picture: _picture,
              width: math.min(room.maxWidth, 372),
              height: 240,
              onChanged: _cropped,
            ),
          ),
        ],
        const SizedBox(height: 14),
        _heading('SHAPE ON THE SCREENS'),
        const SizedBox(height: 4),
        PictureShapeControls(
          picture: _picture,
          what: _what,
          onChanged: (p) => setState(() {
            _picture = p;
          }),
        ),
        if (video != null) ...[
          const SizedBox(height: 8),
          VideoPlayControls(
            video: video,
            onChanged: (v) => setState(() {
              _video = v;
            }),
          ),
        ],
      ],
    );
  }

  Widget _heading(String text) => Text(
    text,
    style: TextStyle(
      fontSize: 11,
      letterSpacing: 1.1,
      fontWeight: FontWeight.w600,
      color: appColors(context).muted,
    ),
  );

  List<Widget> _notes(TextStyle muted) => _video != null
      ? [
          const SizedBox(height: 12),
          Text(
            'These show the video’s first frame. The video plays ${desktopWording ? 'on this computer’s second screen and in Full screen' : 'in Full screen'}; paired phones and web screens show the first frame, so the Wi-Fi never carries video. A phone or a web page of an older version shows the name instead.',
            style: muted,
          ),
          const SizedBox(height: 6),
          Text(
            deviceText(
              'The app keeps its own copy of the video on this phone, checked when it was added, and a soft copy of the first frame for the sides. Backups and Library files carry only the first frame and the name, never the video.',
            ),
            style: muted,
          ),
        ]
      : [
          const SizedBox(height: 12),
          Text(
            'Fit shows the whole picture: a poster with words wants Fit. Fill covers the screen and cuts the edges: a wide photo usually wants Fill. Each picture keeps its own choice.',
            style: muted,
          ),
          const SizedBox(height: 6),
          Text(
            'The app keeps its own copy, at most $slidePictureLongest px on its longer side, with a soft copy made once, so nothing is blurred while the service runs. Paired phones and web screens show it too; a phone or a web page of an older version shows the name instead.',
            style: muted,
          ),
        ];

  @override
  Widget build(BuildContext context) {
    final name = _name.text.trim().isEmpty ? 'Untitled' : _name.text.trim();
    final colors = appColors(context);
    final muted = TextStyle(fontSize: 12, color: colors.muted);
    final unsaved = _unsaved;
    return EditorSavePage(
      unsaved: unsaved,
      saving: _saving,
      onSave: _save,
      keyPrefix: 'picture-editor',
      what: _what,
      child: _dropArea(
        Scaffold(
          appBar: editorAppBar(
            context,
            title:
                '${widget.item == null ? 'New $_what' : 'Edit $_what'} · $name',
            titleKey: const ValueKey('picture-editor-title'),
            actions: [
              if (widget.item != null)
                PopupMenuButton<String>(
                  key: const ValueKey('picture-editor-menu'),
                  tooltip: 'More',
                  onSelected: (_) => unawaited(_delete()),
                  itemBuilder: (ctx) => appMenuEntries<String>(ctx, [
                    AppMenuAction(
                      'delete',
                      'Delete this $_what…',
                      destructive: true,
                      key: const ValueKey('picture-editor-delete'),
                    ),
                  ]),
                ),
            ],
            save: EditorSaveButton(
              buttonKey: const ValueKey('picture-editor-save'),
              unsaved: unsaved,
              fresh: widget.item == null,
              saving: _saving,
              onSave: _save,
              what: _what,
            ),
          ),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, space) {
                if (space.maxWidth >= PictureEditorPage.wideWidth) {
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 400,
                          child: AppPanel(
                            key: const ValueKey('picture-editor-details'),
                            padding: const EdgeInsets.all(14),
                            child: _details(),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: AppPanel(
                            key: const ValueKey('picture-editor-preview'),
                            padding: const EdgeInsets.all(14),
                            child: LayoutBuilder(
                              builder: (context, room) => Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  PictureScreensPreview(
                                    field: _field,
                                    width: math.min(room.maxWidth, 620),
                                  ),
                                  ..._notes(muted),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }
                return ListView(
                  key: const ValueKey('picture-editor-narrow'),
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                  children: [
                    AppPanel(
                      padding: const EdgeInsets.all(12),
                      child: LayoutBuilder(
                        builder: (context, room) => PictureScreensPreview(
                          field: _field,
                          width: room.maxWidth,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    AppPanel(
                      key: const ValueKey('picture-editor-details'),
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [_details(), ..._notes(muted)],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// On a computer, a picture or video dropped on the window replaces the
  /// file, and while files are dragged over it the editor says so.
  Widget _dropArea(Widget child) => c.port.isDesktop
      ? MediaDropArea(
          keyPrefix: 'picture-editor-drop',
          describe: _dropWords,
          onDrop: _dropped,
          child: child,
        )
      : child;
}
