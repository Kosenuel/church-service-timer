import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Opens a row's menu where the mouse's right button was pressed: the same
/// entries and the same handler as the row's three-dot button, which builds
/// them from the same function. The menu stays on the screen, as any menu
/// does. A finger has no right button, so a phone does not change; a press
/// and hold keeps what it did.
///
/// With [enabled] false (the row is switched off, or being ticked in select
/// mode) a right-click does nothing.
class RightClickMenu<T> extends StatelessWidget {
  final bool enabled;

  /// The row's entries, as its three-dot button builds them.
  final List<PopupMenuEntry<T>> Function(BuildContext context) itemBuilder;

  /// What the row does with the entry chosen, as for the button.
  final ValueChanged<T> onSelected;

  /// Read to a screen reader as the menu's name.
  final String? semanticLabel;
  final Widget child;
  const RightClickMenu({
    super.key,
    required this.enabled,
    required this.itemBuilder,
    required this.onSelected,
    this.semanticLabel,
    required this.child,
  });

  Future<void> _open(BuildContext context, Offset at) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final point = overlay.globalToLocal(at);
    final choice = await showMenu<T>(
      context: context,
      position: RelativeRect.fromSize(
        Rect.fromLTWH(point.dx, point.dy, 1, 1),
        overlay.size,
      ),
      semanticLabel: semanticLabel,
      items: itemBuilder(context),
    );
    if (choice is T && context.mounted) onSelected(choice);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    supportedDevices: const {
      PointerDeviceKind.mouse,
      PointerDeviceKind.stylus,
      PointerDeviceKind.invertedStylus,
    },
    onSecondaryTapUp: enabled
        ? (d) => unawaited(_open(context, d.globalPosition))
        : null,
    child: child,
  );
}
