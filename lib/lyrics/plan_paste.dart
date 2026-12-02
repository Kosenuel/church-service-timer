import 'dart:async';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/library_list.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:flutter/material.dart';

/// One line of what was pasted, read: the passage it is, or what is wrong.
class PastedLine {
  /// What was typed or pasted.
  final String typed;

  /// What it was read as ("Romans 8:28-30"), for a line that was
  /// understood.
  final String? understood;

  /// The verses, once the Bible has been read to check them.
  final BibleReading? reading;

  /// What to fix, for a line that was not understood.
  final String? problem;
  const PastedLine(this.typed, {this.understood, this.reading, this.problem});

  bool get ok => problem == null && understood != null;
}

/// Reads [text], the preacher's references, for the preview. With the
/// [bible] each is checked against it (a chapter or verse that is not
/// there is a line that was not understood); without it, they are read as
/// references only.
List<PastedLine> readPastedReferences(String text, Bible? bible) {
  final lines = <PastedLine>[];
  for (final line in parseReferenceList(text)) {
    final ref = line.reference;
    if (ref == null) {
      lines.add(PastedLine(line.text, problem: line.problem));
      continue;
    }
    final asked = referenceText(ref);
    if (bible == null) {
      lines.add(PastedLine(line.text, understood: asked));
      continue;
    }
    try {
      final reading = bible.read(asked);
      lines.add(
        PastedLine(line.text, understood: reading.reference, reading: reading),
      );
    } on RuleError catch (e) {
      lines.add(PastedLine(line.text, problem: e.message));
    }
  }
  return lines;
}

/// Opens the box for pasting the preacher's references, such as "John 3:16;
/// Rom 8:28-30, Ps 23", with a preview of what was understood; Add puts
/// the understood ones on the end of the plan, in order, and Make a sermon
/// keeps them as a sermon in the Library, each a Bible passage slide.
Future<void> showPlanPasteDialog(BuildContext context, AppController app) {
  final messenger = ScaffoldMessenger.of(context);
  return showDialog<void>(
    context: context,
    builder: (_) => PlanPasteDialog(
      app: app,
      messenger: messenger,
      onSermon: (readings) {
        if (!context.mounted) return;
        unawaited(
          LibraryActions(context, app).saveSermon([
            for (final r in readings)
              DeckSlide.verse(
                LyricItem(
                  id: 'p',
                  kind: 'scripture',
                  title: r.reference,
                  version: r.version,
                  verses: r.verses,
                ),
              ),
          ]),
        );
      },
    ),
  );
}

class PlanPasteDialog extends StatefulWidget {
  final AppController app;

  /// Where to say what was added once the box has closed.
  final ScaffoldMessengerState messenger;

  /// Makes a sermon of the passages understood, once the box has closed.
  final void Function(List<BibleReading> readings)? onSermon;
  const PlanPasteDialog({
    super.key,
    required this.app,
    required this.messenger,
    this.onSermon,
  });

  @override
  State<PlanPasteDialog> createState() => _PlanPasteDialogState();
}

class _PlanPasteDialogState extends State<PlanPasteDialog> {
  final _text = TextEditingController();
  Bible? _bible;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  /// Reads the Bible to check each line against; until it is read (or when
  /// it cannot be) the lines are only read as references.
  Future<void> _load() async {
    try {
      final bible = await TodaysPlan.bibleLoader('KJV');
      if (mounted) setState(() => _bible = bible);
    } catch (_) {}
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  List<BibleReading> _readings(List<PastedLine> lines) {
    final readings = <BibleReading>[];
    for (final l in lines) {
      if (!l.ok) continue;
      final bible = _bible;
      if (bible == null) continue;
      readings.add(l.reading ?? bible.read(l.understood!));
    }
    return readings;
  }

  void _sermon(List<PastedLine> lines) {
    final readings = _readings(lines);
    Navigator.of(context).pop();
    widget.onSermon?.call(readings);
  }

  void _add(List<PastedLine> lines) {
    final plan = TodaysPlan.of(widget.app);
    final readings = _readings(lines);
    final added = plan.addReadings(readings);
    final already = readings.length - added;
    Navigator.of(context).pop();
    widget.messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            [
              added == 1
                  ? 'Added 1 passage to the plan.'
                  : 'Added $added passages to the plan.',
              if (already > 0)
                already == 1
                    ? '1 was already there.'
                    : '$already were already there.',
            ].join(' '),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    return ListenableBuilder(
      listenable: _text,
      builder: (context, _) {
        final lines = readPastedReferences(_text.text, _bible);
        final good = [
          for (final l in lines)
            if (l.ok) l,
        ];
        final bad = lines.length - good.length;
        final ready = _bible != null;
        final summary = lines.isEmpty
            ? ''
            : [
                if (good.isNotEmpty)
                  good.length == 1
                      ? '1 passage understood'
                      : '${good.length} passages understood',
                if (bad > 0)
                  bad == 1
                      ? '1 line not understood'
                      : '$bad lines not understood',
              ].join(' · ');
        return AlertDialog(
          title: const Text('Paste the preacher’s references'),
          scrollable: true,
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Paste or type the references, one on each line or separated by semicolons, such as John 3:16; Rom 8:28-30; Ps 23.',
                  style: TextStyle(color: colors.muted, fontSize: 13),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('plan-paste-field'),
                  controller: _text,
                  autofocus: true,
                  minLines: 3,
                  maxLines: 6,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline,
                  decoration: const InputDecoration(
                    hintText: 'John 3:16; Rom 8:28-30\nPs 23',
                  ),
                ),
                const SizedBox(height: 10),
                if (lines.isEmpty)
                  Text(
                    'What was understood shows here before anything is added.',
                    key: const ValueKey('plan-paste-hint'),
                    style: TextStyle(color: colors.muted, fontSize: 13),
                  )
                else ...[
                  Text(
                    summary,
                    key: const ValueKey('plan-paste-summary'),
                    style: TextStyle(
                      color: colors.text,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (var i = 0; i < lines.length; i++)
                    _PastedRow(
                      key: ValueKey('plan-paste-line-$i'),
                      line: lines[i],
                    ),
                  if (bad > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Lines that were not understood are left out. Fix them above and they join the list.',
                        style: TextStyle(color: colors.muted, fontSize: 12),
                      ),
                    ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              key: const ValueKey('plan-paste-cancel'),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            if (widget.onSermon != null)
              OutlinedButton(
                key: const ValueKey('plan-paste-sermon'),
                onPressed: ready && good.isNotEmpty
                    ? () => _sermon(lines)
                    : null,
                child: const Text('Make a sermon'),
              ),
            FilledButton(
              key: const ValueKey('plan-paste-add'),
              onPressed: ready && good.isNotEmpty ? () => _add(lines) : null,
              child: Text(
                good.isEmpty
                    ? 'Add to the plan'
                    : good.length == 1
                    ? 'Add 1 to the plan'
                    : 'Add ${good.length} to the plan',
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A line of the preview: a tick and the passage, or a cross, what was
/// typed and what to fix.
class _PastedRow extends StatelessWidget {
  final PastedLine line;
  const _PastedRow({super.key, required this.line});

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final ok = line.ok;
    final same =
        line.understood != null &&
        line.typed.toLowerCase().replaceAll(RegExp(r'\s+'), '') ==
            line.understood!.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            ok ? Icons.check_circle_outline : Icons.error_outline,
            size: 18,
            color: ok ? colors.success : colors.warning,
            semanticLabel: ok ? 'Understood' : 'Not understood',
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ok ? line.understood! : line.typed,
                  style: TextStyle(
                    color: ok ? colors.accent : colors.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (ok && !same)
                  Text(
                    'You typed “${line.typed}”',
                    style: TextStyle(color: colors.muted, fontSize: 12),
                  ),
                if (!ok)
                  Text(
                    line.problem ?? '',
                    style: TextStyle(color: colors.warning, fontSize: 12),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
