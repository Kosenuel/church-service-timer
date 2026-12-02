import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/app/lyrics_controller.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:flutter/material.dart';

/// The stage notes for what is on the screens, in the operator's pane under
/// the status line: "THIS ITEM Band: key of G" and "THIS SLIDE Slow down",
/// with a gold rule down the left as Slides and timer draws them. Nothing
/// at all when there are none, so the pane does not grow.
class PaneStageNotes extends StatelessWidget {
  final ({String item, String slide}) notes;
  const PaneStageNotes({super.key, required this.notes});

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final lines = [
      if (notes.item.isNotEmpty) ('THIS ITEM', notes.item),
      if (notes.slide.isNotEmpty) ('THIS SLIDE', notes.slide),
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('pane-stage-notes'),
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(10, 5, 8, 5),
      decoration: BoxDecoration(
        color: colors.input,
        borderRadius: BorderRadius.circular(8),
        border: Border(left: BorderSide(color: colors.warning, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (what, note) in lines)
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$what  ',
                    style: TextStyle(
                      color: colors.muted,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    ),
                  ),
                  TextSpan(
                    text: note,
                    style: TextStyle(color: colors.warning, fontSize: 13),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
    );
  }
}

/// The live note in the operator's pane: one line typed during the service
/// and sent with Send (or Enter) to the screens facing the stage at once;
/// it stays there until Clear. While one is up the line under the box says
/// what it is.
class LiveNoteRow extends StatefulWidget {
  final AppController app;
  final bool enabled;
  const LiveNoteRow({super.key, required this.app, this.enabled = true});

  @override
  State<LiveNoteRow> createState() => _LiveNoteRowState();
}

class _LiveNoteRowState extends State<LiveNoteRow> {
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _send() {
    final text = _field.text.trim();
    if (text.isEmpty) return;
    widget.app.lyrics.setLiveNote(text);
    _field.clear();
  }

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final note = widget.app.lyrics.liveNote;
    return Column(
      key: const ValueKey('live-note-row'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                label: 'Live note, to the stage screens only',
                child: TextField(
                  key: const ValueKey('live-note-field'),
                  style: const TextStyle(fontSize: 14),
                  controller: _field,
                  enabled: widget.enabled,
                  maxLength: LyricsController.liveNoteLimit,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  // No label above the box, so the pane keeps to a laptop's
                  // height; the hint says what it is for, and a screen reader
                  // hears the same.
                  decoration: const InputDecoration(
                    isDense: true,
                    counterText: '',
                    hintText: 'Live note, e.g. 5 more minutes',
                    semanticCounterText: '',
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: const ValueKey('live-note-send'),
              onPressed: widget.enabled ? _send : null,
              child: const Text('Send'),
            ),
          ],
        ),
        if (note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                Icon(Icons.lock_outline, size: 14, color: colors.success),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'On the stage screens now: “$note”',
                    key: const ValueKey('live-note-now'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.success, fontSize: 12),
                  ),
                ),
                TextButton(
                  key: const ValueKey('live-note-clear'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: widget.enabled
                      ? widget.app.lyrics.clearLiveNote
                      : null,
                  child: const Text('Clear the live note'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
