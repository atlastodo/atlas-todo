// Horizontal swipe gestures on task rows, ported from packages/todo-core/src/swipe.ts.
// Spec: spec/tasks.md, "Swipe". Tests: test/swipe_test.dart.
//
// [classifySwipe] counts a drag only when it travels far enough and is clearly more horizontal than
// vertical, so it never hijacks a scroll. [resolveTaskSwipe] decides what the configured action
// means for one row.

import 'dart:math' as math;
import 'dart:ui' show Offset;

enum SwipeDirection { right, left, none }

/// What a swipe direction is set to do (Settings → Tasks).
enum TaskSwipeAction { complete, schedule, indent, delete, none }

/// What a swipe actually does to one row.
enum TaskSwipeEffect { complete, schedule, indent, outdent, delete }

class SwipeConfig {
  const SwipeConfig({this.threshold = 64, this.axisRatio = 1.5});
  final double threshold;

  /// |dx| must exceed this multiple of |dy| (axis lock against scrolling).
  final double axisRatio;
}

const defaultSwipe = SwipeConfig();

/// How far a row slides to reveal its action.
const maxSwipeReveal = 96.0;

SwipeDirection classifySwipe(
  Offset start,
  Offset end, [
  SwipeConfig config = defaultSwipe,
]) {
  final dx = end.dx - start.dx;
  final dy = end.dy - start.dy;
  if (dx.abs() < config.threshold) return SwipeDirection.none;
  if (dx.abs() < config.axisRatio * dy.abs()) {
    return SwipeDirection.none; // mostly vertical
  }
  return dx > 0 ? SwipeDirection.right : SwipeDirection.left;
}

/// The axis lock of [classifySwipe] without the distance threshold, so the reveal tracks from the first pixel.
bool isHorizontal(
  Offset start,
  Offset end, [
  SwipeConfig config = defaultSwipe,
]) {
  final dx = (end.dx - start.dx).abs();
  final dy = (end.dy - start.dy).abs();
  return dx > 4 && dx >= config.axisRatio * dy;
}

double clampOffset(double dx, double max) => math.max(-max, math.min(max, dx));

class TaskSwipeRow {
  const TaskSwipeRow({
    this.locked = false,
    this.isSubtask = false,
    this.canIndent = true,
    this.canOutdent = true,
  });
  final bool locked;
  final bool isSubtask;
  final bool canIndent;
  final bool canOutdent;
}

/// "indent" nests a top-level row under the row above and lifts a subtask one level.
TaskSwipeEffect? resolveTaskSwipe(TaskSwipeAction action, TaskSwipeRow row) {
  if (row.locked) return null;
  return switch (action) {
    TaskSwipeAction.indent =>
      row.isSubtask
          ? (row.canOutdent ? TaskSwipeEffect.outdent : null)
          : (row.canIndent ? TaskSwipeEffect.indent : null),
    TaskSwipeAction.complete => TaskSwipeEffect.complete,
    TaskSwipeAction.schedule => TaskSwipeEffect.schedule,
    TaskSwipeAction.delete => TaskSwipeEffect.delete,
    TaskSwipeAction.none => null,
  };
}
