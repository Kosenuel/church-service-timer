import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/finish.dart';
import 'package:church_service_timer/shared/finish_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// What every full-page editor shares: the Save button in the top bar,
// Ctrl+S, and the question when leaving with changes. The song, slide and
// picture editors, the program, warning, church profile and appearance
// pages each pass in whether anything is unsaved and how to save; they do
// not draw their own.

/// The width from which the top bar has room for the words "Unsaved
/// changes" beside Save; below it, or with very large text, the note is
/// only its gold dot, so the title keeps its room.
const _noteWidth = 760.0;

/// The Save button for an editor's top bar (put it last in the bar's
/// actions), with a note to its left saying whether anything is unsaved.
///
/// It is a normal-height button, level with the bar's other buttons. While
/// nothing has changed it is grey and cannot be pressed and the note says
/// "Saved"; once something has changed it is the bright button and the note
/// is a gold dot with "Unsaved changes". On a phone it is the round tick.
class EditorSaveButton extends StatelessWidget {
  /// Whether there is anything to save.
  final bool unsaved;

  /// An item never saved before that has nothing in it yet says "Not saved
  /// yet" where a saved one says "Saved".
  final bool fresh;
  final bool saving;
  final VoidCallback onSave;

  /// What is being saved, for the button's words and tooltip: "song".
  final String what;

  /// The key of the button itself.
  final Key? buttonKey;
  const EditorSaveButton({
    super.key,
    this.buttonKey,
    required this.unsaved,
    required this.onSave,
    required this.what,
    this.fresh = false,
    this.saving = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final width = MediaQuery.sizeOf(context).width;
    final phone = width < 600;
    final words =
        width >= _noteWidth && MediaQuery.textScalerOf(context).scale(12) <= 18;
    final press = unsaved && !saving ? onSave : null;
    final Widget button;
    if (phone) {
      button = unsaved
          ? IconButton.filled(
              key: buttonKey,
              onPressed: press,
              tooltip: 'Save $what',
              // The bar's own icon colour would wash the tick out on lime.
              icon: Icon(
                Icons.check,
                color: Theme.of(context).colorScheme.onPrimary,
              ),
            )
          : IconButton.outlined(
              key: buttonKey,
              onPressed: null,
              tooltip: 'Nothing to save',
              style: IconButton.styleFrom(
                disabledForegroundColor: colors.muted,
                side: BorderSide(color: colors.border),
              ),
              icon: const Icon(Icons.check),
            );
    } else {
      final shape = finishLook(context).active ? null : const StadiumBorder();
      final style = ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 18),
        ),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: shape == null ? null : WidgetStatePropertyAll(shape),
      );
      button = unsaved
          ? FilledButton(
              key: buttonKey,
              onPressed: press,
              style: style,
              child: const Text('Save'),
            )
          : OutlinedButton(
              key: buttonKey,
              onPressed: null,
              // Quiet, not struck out: it says there is nothing to save.
              style: style.merge(
                ButtonStyle(
                  foregroundColor: WidgetStatePropertyAll(colors.muted),
                  side: WidgetStatePropertyAll(
                    BorderSide(color: colors.border),
                  ),
                ),
              ),
              child: const Text('Save'),
            );
    }
    final note = unsaved
        ? Semantics(
            label: 'Unsaved changes',
            excludeSemantics: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: colors.warning,
                    shape: BoxShape.circle,
                  ),
                ),
                if (words) ...[
                  const SizedBox(width: 6),
                  Text(
                    'Unsaved changes',
                    maxLines: 1,
                    style: TextStyle(fontSize: 12, color: colors.warning),
                  ),
                ],
              ],
            ),
          )
        : words
        ? Text(
            fresh ? 'Not saved yet' : 'Saved',
            maxLines: 1,
            style: TextStyle(fontSize: 12, color: colors.muted),
          )
        : null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (note != null) ...[note, SizedBox(width: phone ? 4 : 12)],
        button,
        const SizedBox(width: 16),
      ],
    );
  }
}

/// The top bar of a full-page editor, the same in each: the back arrow,
/// the [title] one line long from the same inset, the editor's own
/// [actions] (Undo, a menu, Delete), then [save]. A [bottom] is the
/// running-service bar a page shows while a service runs. A page with
/// nothing to save (Import songs) leaves [save] out and keeps the same
/// title and insets.
AppBar editorAppBar(
  BuildContext context, {
  required String title,
  Key? titleKey,
  List<Widget> actions = const [],
  required EditorSaveButton? save,
  PreferredSizeWidget? bottom,
}) => AppBar(
  bottom: bottom,
  flexibleSpace: finishBar(context),
  titleSpacing: 0,
  title: Text(
    title,
    key: titleKey,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  ),
  actions: [
    ...actions,
    if (save != null) ...[const SizedBox(width: 4), save],
  ],
);

/// What the person chose when asked about leaving with unsaved changes.
enum LeaveChoice { save, discard, keepEditing }

/// Asks what to do with changes that are not saved. The buttons carry keys
/// `<keyPrefix>-leave-save`, `-discard` and `-keep`. [question] and
/// [discardNote] say it in the page's own words; the defaults are the Slides
/// editors'.
Future<LeaveChoice> askToLeave(
  BuildContext context, {
  required String keyPrefix,
  required String what,
  String? question,
  String? discardNote,
}) async {
  final choice = await showDialog<LeaveChoice>(
    context: context,
    builder: (context) => AlertDialog(
      key: ValueKey('$keyPrefix-leave'),
      title: Text(question ?? 'Save the changes to this $what?'),
      content: Text(
        discardNote ??
            'If you discard them, the Library and the screens stay as they were.',
      ),
      actions: [
        TextButton(
          key: ValueKey('$keyPrefix-leave-keep'),
          onPressed: () => Navigator.pop(context, LeaveChoice.keepEditing),
          child: const Text('Keep editing'),
        ),
        TextButton(
          key: ValueKey('$keyPrefix-leave-discard'),
          onPressed: () => Navigator.pop(context, LeaveChoice.discard),
          child: const Text('Discard'),
        ),
        FilledButton(
          key: ValueKey('$keyPrefix-leave-save'),
          onPressed: () => Navigator.pop(context, LeaveChoice.save),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  return choice ?? LeaveChoice.keepEditing;
}

/// Wraps an editor page: Ctrl+S (Command+S on a Mac) saves, and leaving
/// with changes that are not saved asks first (Back, or the arrow).
class EditorSavePage extends StatelessWidget {
  final bool unsaved, saving;

  /// Saves; closes the page itself when it worked.
  final Future<void> Function() onSave;

  /// Called when the changes are discarded, before the page closes: for a
  /// page that keeps a draft of its changes, to drop it.
  final VoidCallback? onDiscard;
  final String keyPrefix, what;

  /// The question and what Discard means, when not the Slides editors'.
  final String? question, discardNote;

  /// Whether the page takes the keyboard when it opens, so Ctrl+S works
  /// before anything is clicked. A page that holds the keyboard itself
  /// passes false.
  final bool takeKeyboard;
  final Widget child;
  const EditorSavePage({
    super.key,
    required this.unsaved,
    required this.saving,
    required this.onSave,
    required this.keyPrefix,
    required this.what,
    required this.child,
    this.onDiscard,
    this.question,
    this.discardNote,
    this.takeKeyboard = true,
  });

  void _save() {
    if (unsaved && !saving) onSave();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !unsaved,
    onPopInvokedWithResult: (popped, _) async {
      if (popped) return;
      final choice = await askToLeave(
        context,
        keyPrefix: keyPrefix,
        what: what,
        question: question,
        discardNote: discardNote,
      );
      if (!context.mounted) return;
      switch (choice) {
        case LeaveChoice.save:
          await onSave();
        case LeaveChoice.discard:
          onDiscard?.call();
          Navigator.of(context).pop();
        case LeaveChoice.keepEditing:
      }
    },
    child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
      },
      child: takeKeyboard
          ? Focus(autofocus: true, skipTraversal: true, child: child)
          : child,
    ),
  );
}
