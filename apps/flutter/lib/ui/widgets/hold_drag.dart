// N-8c: two-stage touch hold & drag disambiguation (Gesture 1).
//
// Holding a draggable item arms it softly in place after [holdArmDelay] (~220 ms) without entering
// the drag animation: moving past [holdDragMoveThreshold] (10 px) lifts into the drag animation,
// while holding still until [holdMenuDelay] (~460 ms) opens the action menu immediately while the
// finger is still down. Moving before the arm delay rejects cleanly so scrolling and horizontal
// swipe win untouched.

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../theme.dart';

/// How long a stationary press waits before arming for drag (subtle in-place highlight, no drag card).
const holdArmDelay = Duration(milliseconds: 220);

/// Total stationary hold duration before the action menu opens while the finger is still down.
const holdMenuDelay = Duration(milliseconds: 460);

/// Movement distance while armed that transitions from armed press into the drag/move animation.
const holdDragMoveThreshold = 10.0;

bool _isTouchKind(PointerDeviceKind kind) =>
    kind == PointerDeviceKind.touch || kind == PointerDeviceKind.stylus;

/// A [MultiDragGestureRecognizer] that implements N-8c's two-stage hold:
/// - Rejects on early movement (> hit slop before [armDelay]) so scroll & swipe win.
/// - Arms at [armDelay] without calling [onStart] yet (no drag overlay/animation).
/// - Starts the drag on movement > [moveThreshold] while armed.
/// - Fires [onHoldMenu] on touch at [menuDelay] if still stationary, without ever starting a drag.
class TwoStageHoldDragRecognizer extends MultiDragGestureRecognizer {
  TwoStageHoldDragRecognizer({
    this.armDelay = holdArmDelay,
    this.menuDelay = holdMenuDelay,
    this.moveThreshold = holdDragMoveThreshold,
    this.onArmedChanged,
    this.onHoldMenu,
    super.debugOwner,
    super.supportedDevices,
    super.allowedButtonsFilter,
  });

  final Duration armDelay;
  final Duration menuDelay;
  final double moveThreshold;
  final ValueChanged<bool>? onArmedChanged;
  final ValueChanged<Offset>? onHoldMenu;

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) =>
      _TwoStagePointerState(
        event.position,
        event.kind,
        gestureSettings,
        armDelay: armDelay,
        menuDelay: menuDelay,
        moveThreshold: moveThreshold,
        onArmedChanged: onArmedChanged,
        onHoldMenu: onHoldMenu,
      );

  @override
  String get debugDescription => 'two-stage hold multidrag';
}

class _TwoStagePointerState extends MultiDragPointerState {
  _TwoStagePointerState(
    super.initialPosition,
    super.kind,
    super.gestureSettings, {
    required Duration armDelay,
    required Duration menuDelay,
    required this.moveThreshold,
    required this.onArmedChanged,
    required this.onHoldMenu,
  }) : _menuWait = menuDelay > armDelay ? menuDelay - armDelay : Duration.zero {
    _armTimer = Timer(armDelay, _onArm);
  }

  final Duration _menuWait;
  final double moveThreshold;
  final ValueChanged<bool>? onArmedChanged;
  final ValueChanged<Offset>? onHoldMenu;

  Timer? _armTimer;
  Timer? _menuTimer;
  GestureMultiDragStartCallback? _starter;
  bool _accepted = false;
  bool _armed = false;
  bool _started = false;
  bool _menuFired = false;
  bool _cancelled = false;

  void _cancelTimers() {
    _armTimer?.cancel();
    _armTimer = null;
    _menuTimer?.cancel();
    _menuTimer = null;
  }

  void _setArmed(bool value) {
    if (_armed == value) return;
    _armed = value;
    onArmedChanged?.call(value);
  }

  void _onArm() {
    _armTimer = null;
    if (_cancelled || _menuFired || _started) return;
    _setArmed(true);
    if (!_accepted) {
      resolve(GestureDisposition.accepted);
    }
    if (onHoldMenu != null && _isTouchKind(kind)) {
      _menuTimer = Timer(_menuWait, _onMenu);
    }
  }

  void _onMenu() {
    _menuTimer = null;
    if (_cancelled || _started || _menuFired) return;
    _menuFired = true;
    _starter = null;
    _setArmed(false);
    onHoldMenu?.call(initialPosition);
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) {
    _accepted = true;
    if (_cancelled || _menuFired) return;
    _starter = starter;
  }

  @override
  void checkForResolutionAfterMove() {
    if (_cancelled || _menuFired || _started) return;
    final delta = pendingDelta;
    if (delta == null) return;
    if (!_armed) {
      if (delta.distance > computeHitSlop(kind, gestureSettings)) {
        _cancelled = true;
        _starter = null;
        _cancelTimers();
        if (!_accepted) {
          resolve(GestureDisposition.rejected);
        }
      }
      return;
    }
    if (delta.distance >= moveThreshold) {
      _started = true;
      _cancelTimers();
      _setArmed(false);
      final starter = _starter;
      _starter = null;
      starter?.call(initialPosition);
    }
  }

  @override
  void rejected() {
    _cancelled = true;
    _starter = null;
    _cancelTimers();
    _setArmed(false);
    super.rejected();
  }

  @override
  void dispose() {
    _cancelTimers();
    _starter = null;
    _setArmed(false);
    super.dispose();
  }
}

/// Wraps a draggable [child] with N-8c's two-stage hold:
/// - Soft in-place armed highlight at [holdArmDelay] (no drag animation yet).
/// - Moving past [holdDragMoveThreshold] starts the [Draggable] with [feedback].
/// - Holding still until [holdMenuDelay] on touch invokes [onHoldMenu] immediately while held.
class HoldToDragOrMenu<T extends Object> extends StatefulWidget {
  const HoldToDragOrMenu({
    super.key,
    required this.data,
    required this.feedback,
    required this.child,
    this.childWhenDragging,
    this.dragAnchorStrategy = childDragAnchorStrategy,
    this.onDragStarted,
    this.onDragEnd,
    this.onHoldMenu,
    this.borderRadius = BorderRadius.zero,
  });

  final T data;
  final Widget feedback;
  final Widget child;
  final Widget? childWhenDragging;
  final DragAnchorStrategy dragAnchorStrategy;
  final VoidCallback? onDragStarted;
  final DragEndCallback? onDragEnd;
  final ValueChanged<Offset>? onHoldMenu;
  final BorderRadius borderRadius;

  @override
  State<HoldToDragOrMenu<T>> createState() => _HoldToDragOrMenuState<T>();
}

class _HoldToDragOrMenuState<T extends Object>
    extends State<HoldToDragOrMenu<T>> {
  bool _armed = false;

  void _onArmedChanged(bool armed) {
    if (!mounted || _armed == armed) return;
    if (armed) Haptics.impact(light: true);
    setState(() => _armed = armed);
  }

  void _onHoldMenu(Offset position) {
    if (!mounted) return;
    widget.onHoldMenu?.call(position);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final body = AnimatedScale(
      scale: _armed ? 0.985 : 1.0,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        foregroundDecoration: _armed
            ? BoxDecoration(
                color: c.accent.withValues(alpha: 0.08),
                borderRadius: widget.borderRadius,
              )
            : null,
        child: widget.child,
      ),
    );
    return _TwoStageDraggable<T>(
      data: widget.data,
      feedback: widget.feedback,
      childWhenDragging: widget.childWhenDragging,
      dragAnchorStrategy: widget.dragAnchorStrategy,
      onDragStarted: () {
        Haptics.impact();
        widget.onDragStarted?.call();
      },
      onDragEnd: widget.onDragEnd,
      onArmedChanged: _onArmedChanged,
      onHoldMenu: widget.onHoldMenu == null ? null : _onHoldMenu,
      child: body,
    );
  }
}

class _TwoStageDraggable<T extends Object> extends Draggable<T> {
  const _TwoStageDraggable({
    required super.data,
    required super.feedback,
    required super.child,
    super.childWhenDragging,
    super.dragAnchorStrategy,
    super.onDragStarted,
    super.onDragEnd,
    required this.onArmedChanged,
    required this.onHoldMenu,
  });

  final ValueChanged<bool> onArmedChanged;
  final ValueChanged<Offset>? onHoldMenu;

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) => TwoStageHoldDragRecognizer(
    onArmedChanged: onArmedChanged,
    onHoldMenu: onHoldMenu,
    allowedButtonsFilter: allowedButtonsFilter,
  )..onStart = onStart;
}

/// N-8c for [ReorderableListView] items (e.g. Habits in "All"): arms softly in place without
/// lifting the reorder proxy; moving > 10 px starts the reorder drag, while holding still opens
/// [onHoldMenu] immediately while the finger is still down.
class TwoStageReorderableDragListener extends StatefulWidget {
  const TwoStageReorderableDragListener({
    super.key,
    required this.index,
    required this.child,
    this.onHoldMenu,
    this.enabled = true,
    this.borderRadius = BorderRadius.zero,
  });

  final int index;
  final Widget child;
  final ValueChanged<Offset>? onHoldMenu;
  final bool enabled;
  final BorderRadius borderRadius;

  @override
  State<TwoStageReorderableDragListener> createState() =>
      _TwoStageReorderableDragListenerState();
}

class _TwoStageReorderableDragListenerState
    extends State<TwoStageReorderableDragListener> {
  bool _armed = false;

  void _onArmedChanged(bool armed) {
    if (!mounted || _armed == armed) return;
    if (armed) Haptics.impact(light: true);
    setState(() => _armed = armed);
  }

  void _onHoldMenu(Offset position) {
    if (!mounted) return;
    widget.onHoldMenu?.call(position);
  }

  void _startDragging(BuildContext context, PointerDownEvent event) {
    final list = SliverReorderableList.maybeOf(context);
    list?.startItemDragReorder(
      index: widget.index,
      event: event,
      recognizer: TwoStageHoldDragRecognizer(
        debugOwner: this,
        onArmedChanged: _onArmedChanged,
        onHoldMenu: widget.onHoldMenu == null ? null : _onHoldMenu,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final body = AnimatedScale(
      scale: _armed ? 0.985 : 1.0,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        foregroundDecoration: _armed
            ? BoxDecoration(
                color: c.accent.withValues(alpha: 0.08),
                borderRadius: widget.borderRadius,
              )
            : null,
        child: widget.child,
      ),
    );
    return Listener(
      onPointerDown: widget.enabled ? (e) => _startDragging(context, e) : null,
      child: body,
    );
  }
}
