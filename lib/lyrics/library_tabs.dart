import 'dart:async';

import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/finish.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

// The two ways to move between the Library's tabs: the row of tab names
// (which scrolls, with an arrow at an end that has tabs out of view) and
// a swipe across the list on a touch screen. See docs/LYRICS-DESIGN.md,
// "The Library tabs".

/// The tab row's height; the chosen tab is underlined along its foot.
const libraryTabHeight = 40.0;

/// The row of Library tab names. It scrolls sideways when the names do not
/// fit: with the mouse wheel over it, by dragging a finger, or, where a mouse
/// is connected, by the small round arrow shown at whichever end has tabs
/// out of view (under a fade of the panel's colour). A phone has its swipe
/// instead, so no arrow is drawn over its names. The chosen tab is always
/// scrolled fully into view, clear of an arrow.
class LibraryTabRow extends StatefulWidget {
  /// The names, in order; the tab at [selected] is chosen.
  final List<String> names;
  final int selected;
  final ValueChanged<int> onSelect;

  /// Each tab's key, for tests and for finding it on the page.
  final Key Function(int index)? tabKey;

  /// Space either side of a name.
  final double pad;
  const LibraryTabRow({
    super.key,
    required this.names,
    required this.selected,
    required this.onSelect,
    this.tabKey,
    this.pad = 10,
  });

  /// How wide the fade and arrow at an end are.
  static const edgeWidth = 52.0;

  @override
  State<LibraryTabRow> createState() => _LibraryTabRowState();
}

class _LibraryTabRowState extends State<LibraryTabRow> {
  final _scroll = ScrollController();
  late List<GlobalKey> _tabs = _keysFor(widget.names.length);
  bool _before = false, _after = false;
  final _mouse = RendererBinding.instance.mouseTracker;

  /// Whether the arrows are drawn: only where there is a mouse to click them.
  bool get _arrows => _mouse.mouseIsConnected;

  static List<GlobalKey> _keysFor(int n) => [
    for (var i = 0; i < n; i++) GlobalKey(),
  ];

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_measure);
    _mouse.addListener(_mouseChanged);
    _afterLayout(() {
      _measure();
      _reveal(animate: false);
    });
  }

  @override
  void didUpdateWidget(LibraryTabRow old) {
    super.didUpdateWidget(old);
    if (old.names.length != widget.names.length) {
      _tabs = _keysFor(widget.names.length);
    }
    if (old.selected != widget.selected ||
        old.pad != widget.pad ||
        old.names.length != widget.names.length) {
      _afterLayout(() => _reveal(animate: old.pad == widget.pad));
    }
  }

  /// A mouse plugged in or out: the arrows come or go, and the chosen tab
  /// is kept clear of them.
  void _mouseChanged() {
    if (!mounted) return;
    setState(() {});
    _afterLayout(_reveal);
  }

  @override
  void dispose() {
    _mouse.removeListener(_mouseChanged);
    _scroll.dispose();
    super.dispose();
  }

  void _afterLayout(VoidCallback then) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) then();
    });
  }

  /// Which ends have tabs out of view, for the arrows.
  void _measure() {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    final before = p.pixels > 1, after = p.pixels < p.maxScrollExtent - 1;
    if (before != _before || after != _after) {
      setState(() {
        _before = before;
        _after = after;
      });
    }
  }

  void _moveTo(double to, {bool animate = true}) {
    final p = _scroll.position;
    final target = to.clamp(p.minScrollExtent, p.maxScrollExtent);
    if ((target - p.pixels).abs() < .5) return;
    if (!animate || reduceAppMotion(context)) {
      _scroll.jumpTo(target);
    } else {
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// Scrolls so the chosen tab is whole, and not under an arrow: the side
  /// that has more tabs beyond it keeps room for its arrow.
  void _reveal({bool animate = true}) {
    if (!_scroll.hasClients || widget.selected >= _tabs.length) return;
    final tab = _tabs[widget.selected].currentContext?.findRenderObject();
    final row = context.findRenderObject();
    if (tab is! RenderBox || row is! RenderBox || !tab.attached) return;
    final left = row.globalToLocal(tab.localToGlobal(Offset.zero)).dx;
    final right = left + tab.size.width;
    final room = _arrows ? LibraryTabRow.edgeWidth - 8 : 0.0;
    final lead = widget.selected > 0 ? room : 0.0;
    final trail = widget.selected < _tabs.length - 1 ? room : 0.0;
    final pixels = _scroll.position.pixels;
    if (left < lead) {
      _moveTo(pixels + left - lead, animate: animate);
    } else if (right > row.size.width - trail) {
      _moveTo(pixels + right - (row.size.width - trail), animate: animate);
    }
  }

  void _page(int by) {
    final p = _scroll.position;
    _moveTo(p.pixels + by * p.viewportDimension * .7);
  }

  /// The mouse wheel over the row scrolls it sideways; at either end, or
  /// when every tab fits, the wheel is left to the list under it.
  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_scroll.hasClients) return;
    final d = event.scrollDelta;
    final by = d.dx.abs() > d.dy.abs() ? d.dx : d.dy;
    final p = _scroll.position;
    final to = (p.pixels + by).clamp(p.minScrollExtent, p.maxScrollExtent);
    if ((to - p.pixels).abs() < .5) return;
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (_) => _scroll.jumpTo(to),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final fade = finishLook(context).panel;
    return SizedBox(
      height: libraryTabHeight,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (_) {
          _afterLayout(_measure);
          return false;
        },
        child: Stack(
          children: [
            Positioned.fill(
              child: Listener(
                onPointerSignal: _wheel,
                child: SingleChildScrollView(
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  physics: const ClampingScrollPhysics(),
                  child: Row(
                    children: [
                      for (var i = 0; i < widget.names.length; i++)
                        _TabName(
                          key: _tabs[i],
                          tabKey: widget.tabKey?.call(i),
                          name: widget.names[i],
                          selected: i == widget.selected,
                          pad: widget.pad,
                          onTap: () => widget.onSelect(i),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (_arrows && _before)
              _Edge(
                key: const ValueKey('lyrics-tabs-earlier'),
                start: true,
                fade: fade,
                border: colors.border,
                label: 'Earlier tabs',
                onTap: () => _page(-1),
              ),
            if (_arrows && _after)
              _Edge(
                key: const ValueKey('lyrics-tabs-more'),
                start: false,
                fade: fade,
                border: colors.border,
                label: 'More tabs',
                onTap: () => _page(1),
              ),
          ],
        ),
      ),
    );
  }
}

class _TabName extends StatelessWidget {
  final Key? tabKey;
  final String name;
  final bool selected;
  final double pad;
  final VoidCallback onTap;
  const _TabName({
    super.key,
    required this.tabKey,
    required this.name,
    required this.selected,
    required this.pad,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final slow = reduceAppMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 150);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        key: tabKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          height: libraryTabHeight,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: Align(
              alignment: Alignment.bottomCenter,
              widthFactor: 1,
              child: AnimatedContainer(
                duration: slow,
                padding: const EdgeInsets.only(bottom: 11),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      width: 2,
                      color: selected ? colors.accent : Colors.transparent,
                    ),
                  ),
                ),
                child: Text(
                  name,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 13,
                    fontFamily: appFontFamily,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? colors.text : colors.muted,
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

/// A fade of the panel's colour over the end of the row with a small round
/// arrow on it.
class _Edge extends StatelessWidget {
  final bool start;
  final Color fade, border;
  final String label;
  final VoidCallback onTap;
  const _Edge({
    super.key,
    required this.start,
    required this.fade,
    required this.border,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final clear = fade.withValues(alpha: 0);
    return Positioned(
      top: 0,
      bottom: 2,
      left: start ? 0 : null,
      right: start ? null : 0,
      width: LibraryTabRow.edgeWidth,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: start ? Alignment.centerLeft : Alignment.centerRight,
            end: start ? Alignment.centerRight : Alignment.centerLeft,
            colors: [fade, fade, clear],
            stops: const [0, .62, 1],
          ),
        ),
        child: Align(
          alignment: start ? Alignment.centerLeft : Alignment.centerRight,
          child: Tooltip(
            message: label,
            child: Semantics(
              button: true,
              label: label,
              excludeSemantics: true,
              onTap: onTap,
              child: Material(
                color: fade,
                shape: CircleBorder(side: BorderSide(color: border)),
                child: InkResponse(
                  onTap: onTap,
                  customBorder: const CircleBorder(),
                  child: SizedBox.square(
                    dimension: 28,
                    child: Icon(
                      start ? Icons.chevron_left : Icons.chevron_right,
                      size: 20,
                      color: colors.text,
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

// ---- Swiping the list ------------------------------------------------------------

/// Lets a finger swipe the Library list to the next or previous tab. The
/// rows follow the finger, then slide off and the next tab's slide in,
/// with the app's usual curve; with Reduced motion the tab just changes.
///
/// The swipe is for a finger or pen only (a mouse drag selects and scrolls,
/// and the PC has the tab row's arrows, the wheel and Ctrl+Tab). It starts
/// only on the list, under [listTop], and loses to anything sideways or
/// tappable deeper in the list; a vertical drag still scrolls it. Only the
/// tab on screen is built, so a long list stays lazy.
class LibrarySwipe extends StatefulWidget {
  /// Builds the scrolling list. Wrap the rows (not the box, tabs and tools
  /// above them) in [SliverShift] with the [shift] given, so only they move.
  final Widget Function(BuildContext context, ValueListenable<double> shift)
  builder;

  /// Where the list starts, as a position on the screen: a drag that
  /// begins above it is left to what is there.
  final double Function() listTop;

  /// Whether there is a tab in [direction] (+1 the next, -1 the previous).
  final bool Function(int direction) canMove;

  /// Shows that tab; called when the old rows have slid away.
  final void Function(int direction) onMove;
  final bool enabled;
  const LibrarySwipe({
    super.key,
    required this.builder,
    required this.listTop,
    required this.canMove,
    required this.onMove,
    this.enabled = true,
  });

  /// The share of the width a slow swipe has to cover.
  static const distanceFraction = .3;

  /// A flick faster than this (logical pixels a second) is enough.
  static const flingVelocity = 700.0;

  /// How much of the finger's travel the rows follow where there is no
  /// tab to go to.
  static const resistance = .25;

  @override
  State<LibrarySwipe> createState() => _LibrarySwipeState();
}

class _LibrarySwipeState extends State<LibrarySwipe>
    with SingleTickerProviderStateMixin {
  final _shift = ValueNotifier<double>(0);
  late final _motion = AnimationController(vsync: this);
  double _raw = 0;
  bool _busy = false;

  @override
  void dispose() {
    _motion.dispose();
    _shift.dispose();
    super.dispose();
  }

  double get _width => (context.size?.width ?? 0).clamp(1, double.infinity);

  /// Moves the rows from where they are to [to].
  Future<void> _slide(double to, {int ms = 220}) async {
    final from = _shift.value;
    if ((to - from).abs() < 1) {
      _shift.value = to;
      return;
    }
    void tick() => _shift.value =
        from + (to - from) * Curves.easeOutCubic.transform(_motion.value);
    _motion
      ..duration = Duration(milliseconds: ms)
      ..addListener(tick);
    try {
      await _motion.forward(from: 0);
    } finally {
      _motion.removeListener(tick);
    }
    if (mounted) _shift.value = to;
  }

  int _directionOf(double travel) => travel < 0 ? 1 : -1;

  void _update(double delta) {
    if (_busy) return;
    _raw += delta;
    if (reduceAppMotion(context)) return;
    final room = widget.canMove(_directionOf(_raw));
    final follow = room ? _raw : _raw * LibrarySwipe.resistance;
    _shift.value = follow.clamp(-_width, _width);
  }

  /// The gesture was taken away (a vertical scroll won): the rows go back.
  void _cancel() {
    _raw = 0;
    if (!_busy && !reduceAppMotion(context)) unawaited(_slide(0, ms: 180));
  }

  Future<void> _end(double velocity) async {
    if (_busy) return;
    final width = _width;
    final far = _raw.abs() >= width * LibrarySwipe.distanceFraction;
    final fast = velocity.abs() >= LibrarySwipe.flingVelocity;
    // The travel when it is clear, otherwise the flick.
    final sign = far ? _raw.sign : (fast ? velocity.sign : 0.0);
    final direction = _directionOf(sign);
    final go = sign != 0 && widget.canMove(direction);
    _raw = 0;
    final quick = reduceAppMotion(context);
    if (!go) {
      if (!quick) await _slide(0, ms: 180);
      return;
    }
    if (quick) {
      widget.onMove(direction);
      return;
    }
    _busy = true;
    try {
      final left = (1 - (_shift.value.abs() / width)).clamp(.3, 1.0);
      await _slide(-direction * width, ms: (180 * left).round());
      if (!mounted) return;
      widget.onMove(direction);
      _shift.value = direction * width;
      await _slide(0);
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Always in the tree, so turning the swipe off (while searching) does
    // not rebuild the list under it and lose its place.
    return RawGestureDetector(
      gestures: {
        _ListDrag: GestureRecognizerFactoryWithHandlers<_ListDrag>(
          () => _ListDrag(debugOwner: this),
          (r) => r
            ..allowed = ((p) =>
                widget.enabled && !_busy && p.dy >= widget.listTop())
            ..onStart = ((_) {
              // Caught again while springing back: the finger takes over.
              _motion.stop();
              _raw = 0;
            })
            ..onUpdate = ((d) => _update(d.primaryDelta ?? 0))
            ..onEnd = ((d) => _end(d.primaryVelocity ?? 0))
            ..onCancel = _cancel,
        ),
      },
      child: widget.builder(context, _shift),
    );
  }
}

/// A sideways drag by a finger or pen that starts where [allowed] says.
class _ListDrag extends HorizontalDragGestureRecognizer {
  bool Function(Offset position) allowed = (_) => true;

  _ListDrag({super.debugOwner})
    : super(
        supportedDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
          PointerDeviceKind.invertedStylus,
        },
      );

  @override
  bool isPointerAllowed(PointerEvent event) =>
      allowed(event.position) && super.isPointerAllowed(event);
}

/// Draws [sliver] moved sideways by [shift], and hit-tests it there. Only
/// painting moves: the rows are laid out, built and scrolled as ever.
class SliverShift extends SingleChildRenderObjectWidget {
  final ValueListenable<double> shift;
  const SliverShift({super.key, required this.shift, required Widget sliver})
    : super(child: sliver);

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderSliverShift(shift);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderSliverShift renderObject,
  ) => renderObject.shift = shift;
}

class RenderSliverShift extends RenderProxySliver {
  RenderSliverShift(this._shift);

  ValueListenable<double> _shift;
  set shift(ValueListenable<double> value) {
    if (identical(value, _shift)) return;
    if (attached) _shift.removeListener(markNeedsPaint);
    _shift = value;
    if (attached) _shift.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _shift.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _shift.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null || !child.geometry!.visible) return;
    context.paintChild(child, offset + Offset(_shift.value, 0));
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    final child = this.child;
    return child != null &&
        child.geometry!.hitTestExtent > 0 &&
        child.hitTest(
          result,
          mainAxisPosition: mainAxisPosition,
          crossAxisPosition: crossAxisPosition - _shift.value,
        );
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    transform.multiply(Matrix4.translationValues(_shift.value, 0, 0));
  }
}
