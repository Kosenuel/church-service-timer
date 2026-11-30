import 'package:church_service_timer/shared/finish_widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Makes a row of a [ReorderableListView] (built with
/// `buildDefaultDragHandles: false`) draggable from anywhere on it: a mouse
/// or pen starts the drag at once, a finger only after pressing and holding,
/// so a swipe still scrolls the page. A plain click or tap is left alone.
///
/// Controls on the row (buttons, menus, a drag handle with a listener of its
/// own) are wrapped in [NoRowDrag] so pressing them is only ever a press.
class RowDrag extends StatefulWidget {
  final int index;
  final bool enabled;
  final Widget child;
  const RowDrag({
    super.key,
    required this.index,
    required this.child,
    this.enabled = true,
  });

  @override
  State<RowDrag> createState() => _RowDragState();
}

class _RowDragState extends State<RowDrag> {
  /// The pointers a [NoRowDrag] inside has claimed. A control's listener sees
  /// a press before this one does (it is deeper in the hit test).
  final _claimed = <int>{};

  void _down(PointerDownEvent event) {
    if (_claimed.remove(event.pointer)) return;
    final list = SliverReorderableList.maybeOf(context);
    if (list == null) return;
    final settings = MediaQuery.maybeGestureSettingsOf(context);
    final touch = event.kind == PointerDeviceKind.touch;
    list.startItemDragReorder(
      index: widget.index,
      event: event,
      recognizer:
          (touch
                ? DelayedMultiDragGestureRecognizer(debugOwner: this)
                : ImmediateMultiDragGestureRecognizer(debugOwner: this))
            ..gestureSettings = settings,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return _RowDragScope(
      claim: _claimed.add,
      child: Listener(onPointerDown: _down, child: widget.child),
    );
  }
}

class _RowDragScope extends InheritedWidget {
  final bool Function(int pointer) claim;
  const _RowDragScope({required this.claim, required super.child});

  @override
  bool updateShouldNotify(_RowDragScope old) => false;
}

/// Keeps a press on [child] from starting the drag of the row it is on.
class NoRowDrag extends StatelessWidget {
  final Widget child;
  const NoRowDrag({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<_RowDragScope>();
    if (scope == null) return child;
    return Listener(onPointerDown: (e) => scope.claim(e.pointer), child: child);
  }
}

/// How the row being dragged looks while it is held: a small lifted card of
/// the finish's own material, or in Flat the raised row it has always been.
/// Everything behind it stays as it is.
///
/// Both lists use this one decorator. A finish draws its material from
/// cached images, so the copy costs nothing per frame.
Widget dragProxy(Widget child, int index, Animation<double> animation) {
  return AnimatedBuilder(
    animation: animation,
    builder: (context, child) {
      final lift = Curves.easeInOut.transform(animation.value);
      return FinishCard(
        radius: 12,
        flat: (c) => Material(
          elevation: 6 * lift,
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: c,
        ),
        child: child!,
      );
    },
    child: child,
  );
}
