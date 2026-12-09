// A row that reveals a quick action on a horizontal swipe (spec/tasks.md T-SW-1…6), after
// apps/mobile/src/ui/SwipeableRow.tsx. The thresholds and axis lock come from lib/core/swipe.dart.

import 'package:material_ui/material_ui.dart';

import '../../core/swipe.dart';
import '../../core/haptics.dart';

class SwipeAction {
  const SwipeAction({
    required this.icon,
    required this.color,
    required this.onTrigger,
    required this.label,
  });
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTrigger;
}

class SwipeableRow extends StatefulWidget {
  const SwipeableRow({
    super.key,
    required this.child,
    this.right,
    this.left,
    this.enabled = true,
    this.background,
  });

  /// What a swipe to the right does; null leaves that direction still.
  final SwipeAction? right;
  final SwipeAction? left;
  final bool enabled;
  final Color? background;
  final Widget child;

  @override
  State<SwipeableRow> createState() => _SwipeableRowState();
}

class _SwipeableRowState extends State<SwipeableRow>
    with SingleTickerProviderStateMixin {
  /// Leaves the leftmost strip to the drawer's edge swipe on phones.
  static const _edgeGuard = 28.0;

  late final _settle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  double _offset = 0;
  double _settleFrom = 0;
  Offset? _start;
  Offset _last = Offset.zero;
  bool _crossed = false;

  @override
  void initState() {
    super.initState();
    _settle.addListener(
      () => setState(
        () => _offset =
            _settleFrom * (1 - Curves.easeOut.transform(_settle.value)),
      ),
    );
  }

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }

  double _allowed(double dx) {
    if (widget.right == null && dx > 0) return 0;
    if (widget.left == null && dx < 0) return 0;
    return dx;
  }

  void _onStart(DragStartDetails d) {
    final narrow = MediaQuery.sizeOf(context).width < 900;
    _start = narrow && d.globalPosition.dx < _edgeGuard
        ? null
        : d.globalPosition;
    _last = d.globalPosition;
    _settle.stop();
  }

  void _onUpdate(DragUpdateDetails d) {
    if (_start == null) return;
    _last = d.globalPosition;
    final dx = _allowed(_last.dx - _start!.dx);
    final past = dx.abs() >= defaultSwipe.threshold;
    if (past != _crossed) {
      _crossed = past;
      if (past) Haptics.selection();
    }
    setState(() => _offset = clampOffset(dx, maxSwipeReveal));
  }

  void _onEnd(DragEndDetails d) {
    final start = _start;
    _start = null;
    _crossed = false;
    if (start != null) {
      final end = Offset(start.dx + _allowed(_last.dx - start.dx), _last.dy);
      switch (classifySwipe(start, end)) {
        case SwipeDirection.right:
          widget.right?.onTrigger();
        case SwipeDirection.left:
          Haptics.impact();
          widget.left?.onTrigger();
        case SwipeDirection.none:
          break;
      }
    }
    _springBack();
  }

  void _springBack() {
    if (!mounted || _offset == 0) return;
    _settleFrom = _offset;
    _settle.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || (widget.right == null && widget.left == null)) {
      return widget.child;
    }
    final progress = (_offset.abs() / defaultSwipe.threshold).clamp(0.0, 1.0);
    final action = _offset > 0
        ? widget.right
        : (_offset < 0 ? widget.left : null);
    return GestureDetector(
      onHorizontalDragStart: _onStart,
      onHorizontalDragUpdate: _onUpdate,
      onHorizontalDragEnd: _onEnd,
      onHorizontalDragCancel: () {
        _start = null;
        _springBack();
      },
      child: ClipRect(
        child: Stack(
          children: [
            if (action != null)
              Positioned.fill(
                child: Container(
                  color: action.color.withValues(alpha: 0.12 * progress),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  alignment: _offset > 0
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  child: Opacity(
                    opacity: progress,
                    child: Tooltip(
                      message: action.label,
                      child: Icon(action.icon, size: 22, color: action.color),
                    ),
                  ),
                ),
              ),
            Transform.translate(
              offset: Offset(_offset, 0),
              child: ColoredBox(
                color:
                    widget.background ??
                    Theme.of(context).scaffoldBackgroundColor,
                child: widget.child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
