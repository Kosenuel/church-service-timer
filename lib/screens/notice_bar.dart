import 'dart:async';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/app/notice_controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Asks the Notice bar to open and put the keyboard in its text box: from
/// "Show a notice" in Commands. If no bar is showing, the next one built
/// answers.
class NoticeFocus {
  NoticeFocus._();
  static final requests = ValueNotifier<int>(0);
  static var _pending = false;

  static void request({bool pageShowing = true}) {
    _pending = !pageShowing;
    requests.value++;
  }

  static bool takePending() {
    final p = _pending;
    _pending = false;
    return p;
  }
}

/// The Notice bar: type a short notice, press Show, and it scrolls along
/// the bottom of the screens over whatever they show. One row, with its
/// state and a Show or Stop button, until it is opened; opened it holds the
/// text box, the saved notices, how many times, how fast, and which groups
/// get it. The same bar sits in the "On the screens now" pane on the Slides
/// page and under the stage picture on Live (see
/// docs/SCREENS-PANEL-DESIGN.md, Notices).
class NoticeBar extends StatefulWidget {
  final AppController controller;

  /// False while the controls are locked or this device is not in control.
  final bool enabled;
  const NoticeBar({super.key, required this.controller, this.enabled = true});

  @override
  State<NoticeBar> createState() => _NoticeBarState();
}

class _NoticeBarState extends State<NoticeBar> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _open = false;

  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _text.text = c.notice.text;
    NoticeFocus.requests.addListener(_focusRequested);
    if (NoticeFocus.takePending()) {
      _open = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    NoticeFocus.requests.removeListener(_focusRequested);
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _focusRequested() {
    if (!mounted) return;
    NoticeFocus.takePending();
    setState(() => _open = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  /// Puts [value] in the box. A gap marked `___` is selected, so the
  /// operator types straight into it.
  void _fill(String value) {
    _text.value = TextEditingValue(text: value);
    c.notice.setText(value);
    final at = value.indexOf(noticeBlank);
    _focus.requestFocus();
    if (at >= 0) {
      _text.selection = TextSelection(
        baseOffset: at,
        extentOffset: at + noticeBlank.length,
      );
    } else {
      _text.selection = TextSelection.collapsed(offset: value.length);
    }
    setState(() {});
  }

  void _show() {
    // What is typed goes as it is shown: one line, trimmed.
    if (c.notice.show()) setState(() {});
  }

  Future<void> _remove(int index) async {
    final text = c.notice.settings.saved[index];
    final messenger = ScaffoldMessenger.of(context);
    if (!await c.notice.removeSaved(index)) return;
    messenger
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Removed “$text”',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => unawaited(c.notice.restoreSaved(index, text)),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final n = c.notice;
        final running = n.running;
        return Container(
          key: const ValueKey('notice-bar'),
          decoration: BoxDecoration(
            color: colors.input,
            border: Border.all(color: running ? colors.warning : colors.border),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [_header(colors, n), if (_open) _body(colors, n)],
          ),
        );
      },
    );
  }

  /// "Notice", what it is doing, and while closed a Show or Stop button.
  Widget _header(AppPalette colors, NoticeController n) {
    final running = n.running;
    final quick = running
        ? OutlinedButton(
            key: const ValueKey('notice-quick-stop'),
            onPressed: widget.enabled ? n.stop : null,
            style: _compact,
            child: const Text('Stop'),
          )
        : FilledButton(
            key: const ValueKey('notice-quick-show'),
            onPressed: widget.enabled && n.canShow ? _show : null,
            style: _compact,
            child: const Text('Show'),
          );
    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            expanded: _open,
            child: InkWell(
              key: const ValueKey('notice-toggle'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                child: Row(
                  children: [
                    Icon(
                      Icons.campaign_outlined,
                      size: 20,
                      color: running ? colors.warning : colors.muted,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'NOTICE',
                            style: TextStyle(
                              fontSize: 10,
                              letterSpacing: 1.2,
                              fontWeight: FontWeight.w700,
                              color: _open ? colors.accent : colors.muted,
                            ),
                          ),
                          Text(
                            n.status,
                            key: const ValueKey('notice-status'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: running ? colors.warning : colors.text,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      _open ? Icons.expand_less : Icons.expand_more,
                      size: 20,
                      color: colors.muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (!_open)
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 8),
            child: quick,
          ),
      ],
    );
  }

  static final _compact = ButtonStyle(
    visualDensity: VisualDensity.compact,
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 14, vertical: 0),
    ),
    minimumSize: const WidgetStatePropertyAll(Size(64, 36)),
  );

  Widget _label(String text, AppPalette colors) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 4),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11,
        letterSpacing: .6,
        fontWeight: FontWeight.w600,
        color: colors.muted,
      ),
    ),
  );

  Widget _body(AppPalette colors, NoticeController n) {
    final settings = n.settings;
    final groups = n.app.screens.setup.groups;
    final unticked = [
      for (final g in groups)
        if (!n.targets(g)) g,
    ];
    final running = n.running;
    final can = widget.enabled;
    return Padding(
      key: const ValueKey('notice-body'),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('notice-text'),
            controller: _text,
            focusNode: _focus,
            enabled: can,
            minLines: 2,
            maxLines: 2,
            maxLength: noticeMaxLength,
            textInputAction: TextInputAction.done,
            inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\n'))],
            decoration: InputDecoration(
              labelText: 'Notice text',
              hintText: 'For example: Lost child at the welcome desk',
              isDense: true,
              border: const OutlineInputBorder(),
              // “74 / 120”, as the mockup counts.
              counterText: '',
              helperText: ' ',
              suffix: Text(
                '${_text.text.runes.length} / $noticeMaxLength',
                key: const ValueKey('notice-count'),
                style: TextStyle(fontSize: 11, color: colors.muted),
              ),
            ),
            onChanged: (v) {
              c.notice.setText(v);
              setState(() {});
            },
          ),
          _label('SAVED NOTICES', colors),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (var i = 0; i < settings.saved.length; i++)
                _savedChip(i, settings.saved[i], can),
              ActionChip(
                key: const ValueKey('notice-save'),
                label: const Text('+ Save this notice'),
                visualDensity: VisualDensity.compact,
                onPressed:
                    can &&
                        noticeTextValue(_text.text).isNotEmpty &&
                        settings.withSaved(_text.text) != null
                    ? () async {
                        if (await n.saveCurrent()) setState(() {});
                      }
                    : null,
              ),
            ],
          ),
          _label('HOW MANY TIMES', colors),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final e in noticeTimes.entries)
                ChoiceChip(
                  key: ValueKey('notice-times-${e.key}'),
                  label: Text(e.value),
                  selected: settings.times == e.key,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  onSelected: can ? (_) => unawaited(n.setTimes(e.key)) : null,
                ),
            ],
          ),
          _label('SPEED', colors),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final e in noticeSpeeds.entries)
                ChoiceChip(
                  key: ValueKey('notice-speed-${e.key}'),
                  label: Text(e.value),
                  selected: settings.speed == e.key,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  onSelected: can ? (_) => unawaited(n.setSpeed(e.key)) : null,
                ),
            ],
          ),
          _label('SHOW ON', colors),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final g in groups)
                FilterChip(
                  key: ValueKey('notice-group-${g.id}'),
                  label: Text(g.name),
                  selected: n.targets(g),
                  visualDensity: VisualDensity.compact,
                  onSelected: can ? (on) => n.tick(g.id, on) : null,
                ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                n.customTicks
                    ? 'Chosen for this notice. '
                    : 'Follows each group’s Shows notices switch. ',
                style: TextStyle(fontSize: 12, color: colors.muted),
              ),
              if (n.customTicks)
                TextButton(
                  key: const ValueKey('notice-follow'),
                  onPressed: can ? n.followScreens : null,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text('Follow the Screens page'),
                ),
            ],
          ),
          if (unticked.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '${_names(unticked)} will not see this notice. Tick '
                '${unticked.length == 1 ? 'it' : 'them'} to include '
                '${unticked.length == 1 ? 'it' : 'them'}.',
                key: const ValueKey('notice-unticked'),
                style: TextStyle(fontSize: 12, color: colors.warning),
              ),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                flex: 1,
                child: FilledButton(
                  key: const ValueKey('notice-show'),
                  onPressed: can && n.canShow ? _show : null,
                  child: Text(running ? 'Show again' : 'Show'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 1,
                child: OutlinedButton(
                  key: const ValueKey('notice-stop'),
                  onPressed: can && running ? n.stop : null,
                  child: const Text('Stop now'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Esc does not stop a notice. Stop now or Panic does.',
            style: TextStyle(fontSize: 12, color: colors.muted),
          ),
        ],
      ),
    );
  }

  String _names(List<ScreenGroup> groups) => groups.length == 1
      ? groups.first.name
      : '${groups.take(groups.length - 1).map((g) => g.name).join(', ')} and ${groups.last.name}';

  Widget _savedChip(int index, String text, bool can) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 300),
    child: InputChip(
      key: ValueKey('notice-saved-$index'),
      label: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
      tooltip: text,
      visualDensity: VisualDensity.compact,
      onPressed: can ? () => _fill(text) : null,
      deleteIcon: const Icon(Icons.close, size: 16),
      deleteButtonTooltipMessage: 'Remove this saved notice',
      onDeleted: can ? () => unawaited(_remove(index)) : null,
    ),
  );
}
