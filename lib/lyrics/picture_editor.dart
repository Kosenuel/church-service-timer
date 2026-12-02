import 'dart:async';
import 'dart:math' as math;

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/library_list.dart';
import 'package:church_service_timer/lyrics/picture_controls.dart';
import 'package:church_service_timer/lyrics/slide_pictures.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/app_menu.dart';
import 'package:church_service_timer/shared/finish_widgets.dart';
import 'package:church_service_timer/shared/home_widgets.dart';
import 'package:flutter/material.dart';

/// Adds a picture to the Library: the file window first (nothing opens if
/// none is chosen), then the editor with it. Or edits [item].
Future<LyricItem?> openPictureEditor(
  BuildContext context,
  AppController controller, {
  LyricItem? item,
}) async {
  AddedPicture? added;
  if (item == null) {
    added = await pickAndKeepPicture(
      context,
      controller.lyrics.pictures,
      controller.port.pickSlidePicture,
    );
    if (added == null || !context.mounted) return null;
  }
  return Navigator.of(context).push<LyricItem>(
    MaterialPageRoute(
      builder: (_) =>
          PictureEditorPage(controller: controller, item: item, added: added),
    ),
  );
}

/// A picture of the Library: its name, the picture as the main screen, an
/// older projector and a phone show it, and how it meets a screen of
/// another shape (see docs/LYRICS-DESIGN.md, "Pictures as slides"). Nothing
/// is saved, and the screens do not change, until Save.
class PictureEditorPage extends StatefulWidget {
  final AppController controller;
  final LyricItem? item;

  /// The picture just picked, for a new one.
  final AddedPicture? added;
  const PictureEditorPage({
    super.key,
    required this.controller,
    this.item,
    this.added,
  });

  /// Wide enough for the controls beside the screens.
  static const wideWidth = 900.0;

  @override
  State<PictureEditorPage> createState() => _PictureEditorPageState();
}

class _PictureEditorPageState extends State<PictureEditorPage> {
  AppController get c => widget.controller;
  late final _name = TextEditingController(
    text: widget.item?.title ?? _nameFrom(widget.added?.name ?? ''),
  );
  late SlidePicture _picture = widget.item?.picture ?? widget.added!.picture;
  late AddedPicture? _added = widget.added;
  bool _heavySeen = false, _changed = false, _saving = false;
  String? _problem;

  /// A file's name as an item's name: its words, and no longer than a
  /// title may be.
  static String _nameFrom(String file) {
    final t = file.replaceAll(RegExp(r'[_]+'), ' ').trim();
    return t.length > lyricTitleLimit ? t.substring(0, lyricTitleLimit) : t;
  }

  @override
  void initState() {
    super.initState();
    _name.addListener(() {
      if (!_changed && _name.text != (widget.item?.title ?? '')) {
        setState(() => _changed = true);
      }
    });
    if (widget.item == null) _changed = true;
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
          .copyWith(title: _name.text.trim(), picture: _picture);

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
    final ok = await c.lyrics.save(item);
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      _changed = false;
      Navigator.of(context).pop(item);
    } else {
      _say(c.error ?? 'The picture could not be saved.');
    }
  }

  Future<void> _change() async {
    final added = await pickAndKeepPicture(
      context,
      c.lyrics.pictures,
      c.port.pickSlidePicture,
    );
    if (added == null || !mounted) return;
    setState(() {
      _added = added;
      _heavySeen = false;
      _changed = true;
      // The new picture keeps Fit or Fill and the sides; what stays in view
      // is the middle again, as it is another picture.
      _picture = added.picture.copyWith(
        fit: _picture.fit,
        sides: _picture.sides,
      );
      if (_name.text.trim().isEmpty) _name.text = _nameFrom(added.name);
    });
  }

  Future<void> _lighter() async {
    try {
      final light = await c.lyrics.pictures.lighter(_picture);
      if (!mounted) return;
      setState(() {
        _picture = light.picture;
        _added = null;
        _changed = true;
      });
      _say('Made lighter: ${pictureFileSize(light.bytes)}.');
    } catch (e) {
      if (mounted)
        _say(e is RuleError ? e.message : 'It could not be made lighter.');
    }
  }

  Future<bool> _leave() async {
    if (!_changed) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('picture-editor-leave'),
        title: const Text('Leave without saving?'),
        content: const Text(
          'The changes to this picture are not saved. The Library and the screens stay as they were.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            key: const ValueKey('picture-editor-leave-yes'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    return leave ?? false;
  }

  Future<void> _delete() async {
    final gone = await LibraryActions(context, c).delete([widget.item!]);
    if (gone && mounted) {
      _changed = false;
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

  Widget _details() {
    final colors = appColors(context);
    final muted = TextStyle(fontSize: 12, color: colors.muted);
    final added = _added;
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
                [
                  'Picture · ${_picture.shape}',
                  '${_picture.width} × ${_picture.height}',
                  if (added != null) pictureFileSize(added.bytes),
                ].join(' · '),
                key: const ValueKey('picture-file'),
                style: muted,
              ),
            ),
            OutlinedButton(
              key: const ValueKey('picture-change'),
              onPressed: _change,
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              child: const Text('Change picture…'),
            ),
          ],
        ),
        if (added != null && added.heavy && !_heavySeen) ...[
          const SizedBox(height: 10),
          HeavyPictureNote(
            added: added,
            name: _name.text.trim(),
            onLighter: _lighter,
            onKeep: () => setState(() => _heavySeen = true),
          ),
        ],
        const SizedBox(height: 14),
        Text(
          'SHAPE ON THE SCREENS',
          style: TextStyle(
            fontSize: 11,
            letterSpacing: 1.1,
            fontWeight: FontWeight.w600,
            color: colors.muted,
          ),
        ),
        const SizedBox(height: 4),
        PictureShapeControls(
          picture: _picture,
          onChanged: (p) => setState(() {
            _picture = p;
            _changed = true;
          }),
        ),
      ],
    );
  }

  List<Widget> _notes(TextStyle muted) => [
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
    final phone = MediaQuery.sizeOf(context).width < 600;
    final name = _name.text.trim().isEmpty ? 'Untitled' : _name.text.trim();
    final colors = appColors(context);
    final muted = TextStyle(fontSize: 12, color: colors.muted);
    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (popped, _) async {
        if (popped) return;
        if (await _leave() && context.mounted) {
          _changed = false;
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          flexibleSpace: finishBar(context),
          titleSpacing: 0,
          title: Text(
            '${widget.item == null ? 'New picture' : 'Edit picture'} · $name',
            key: const ValueKey('picture-editor-title'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            if (widget.item != null)
              PopupMenuButton<String>(
                key: const ValueKey('picture-editor-menu'),
                tooltip: 'More',
                onSelected: (_) => unawaited(_delete()),
                itemBuilder: (ctx) => appMenuEntries<String>(ctx, [
                  const AppMenuAction(
                    'delete',
                    'Delete this picture…',
                    destructive: true,
                    key: ValueKey('picture-editor-delete'),
                  ),
                ]),
              ),
            const SizedBox(width: 4),
            if (phone)
              IconButton.filled(
                key: const ValueKey('picture-editor-save'),
                tooltip: 'Save picture',
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.check),
              )
            else
              FilledButton.icon(
                key: const ValueKey('picture-editor-save'),
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.check, size: 20),
                label: const Text('Save picture'),
              ),
            const SizedBox(width: 12),
          ],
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
    );
  }
}
