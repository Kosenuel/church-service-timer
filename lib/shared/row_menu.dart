import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Opens the three-dot menu of the row inside it when the mouse's right
/// button is pressed anywhere on the row: the very same menu the button
/// opens, in the same place. A finger has no right button, so a phone does
/// not change; a press and hold keeps what it did.
///
/// The row holds one [PopupMenuButton]; with none (or it switched off) a
/// right-click does nothing.
class RightClickMenu extends StatelessWidget {
  final bool enabled;
  final Widget child;
  const RightClickMenu({super.key, required this.enabled, required this.child});

  void _open(BuildContext context) {
    PopupMenuButtonState<dynamic>? found;
    void visit(Element e) {
      if (found != null) return;
      if (e is StatefulElement && e.state is PopupMenuButtonState) {
        found = e.state as PopupMenuButtonState<dynamic>;
        return;
      }
      e.visitChildren(visit);
    }

    (context as Element).visitChildren(visit);
    found?.showButtonMenu();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    supportedDevices: const {
      PointerDeviceKind.mouse,
      PointerDeviceKind.stylus,
      PointerDeviceKind.invertedStylus,
    },
    onSecondaryTap: enabled ? () => _open(context) : null,
    child: child,
  );
}
