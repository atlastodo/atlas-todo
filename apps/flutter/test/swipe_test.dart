// Ported from packages/todo-core/src/swipe.test.ts.

import 'package:atlas/core/swipe.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const origin = Offset(100, 100);

  group('classifySwipe (T-SW-1)', () {
    test(
      'a long rightward drag is right',
      () => expect(
        classifySwipe(origin, const Offset(180, 105)),
        SwipeDirection.right,
      ),
    );
    test(
      'a long leftward drag is left',
      () => expect(
        classifySwipe(origin, const Offset(20, 98)),
        SwipeDirection.left,
      ),
    );
    test(
      'none below the distance threshold',
      () => expect(
        classifySwipe(origin, const Offset(140, 100)),
        SwipeDirection.none,
      ),
    );
    test(
      'none for a mostly vertical drag, even if far',
      () => expect(
        classifySwipe(origin, const Offset(170, 220)),
        SwipeDirection.none,
      ),
    );
    test(
      'honours a custom threshold',
      () => expect(
        classifySwipe(
          origin,
          const Offset(130, 100),
          const SwipeConfig(threshold: 20),
        ),
        SwipeDirection.right,
      ),
    );
  });

  group('isHorizontal', () {
    test(
      'true for a clearly horizontal move',
      () => expect(isHorizontal(origin, const Offset(130, 104)), isTrue),
    );
    test(
      'false for a vertical move',
      () => expect(isHorizontal(origin, const Offset(108, 160)), isFalse),
    );
    test(
      'false for a near-zero move',
      () => expect(isHorizontal(origin, const Offset(102, 100)), isFalse),
    );
  });

  test('clampOffset', () {
    expect(clampOffset(30, 96), 30);
    expect(clampOffset(200, 96), 96);
    expect(clampOffset(-200, 96), -96);
  });

  group('resolveTaskSwipe (T-SW-4)', () {
    test('indents a top-level row and outdents a subtask', () {
      expect(
        resolveTaskSwipe(TaskSwipeAction.indent, const TaskSwipeRow()),
        TaskSwipeEffect.indent,
      );
      expect(
        resolveTaskSwipe(
          TaskSwipeAction.indent,
          const TaskSwipeRow(isSubtask: true),
        ),
        TaskSwipeEffect.outdent,
      );
    });
    test('does nothing when the row cannot move a level', () {
      expect(
        resolveTaskSwipe(
          TaskSwipeAction.indent,
          const TaskSwipeRow(canIndent: false),
        ),
        isNull,
      );
      expect(
        resolveTaskSwipe(
          TaskSwipeAction.indent,
          const TaskSwipeRow(isSubtask: true, canOutdent: false),
        ),
        isNull,
      );
    });
    test('maps the other actions straight through', () {
      expect(
        resolveTaskSwipe(TaskSwipeAction.complete, const TaskSwipeRow()),
        TaskSwipeEffect.complete,
      );
      expect(
        resolveTaskSwipe(TaskSwipeAction.schedule, const TaskSwipeRow()),
        TaskSwipeEffect.schedule,
      );
      expect(
        resolveTaskSwipe(TaskSwipeAction.delete, const TaskSwipeRow()),
        TaskSwipeEffect.delete,
      );
      expect(
        resolveTaskSwipe(TaskSwipeAction.none, const TaskSwipeRow()),
        isNull,
      );
    });
    test('nothing at all on a locked row', () {
      for (final a in [
        TaskSwipeAction.complete,
        TaskSwipeAction.schedule,
        TaskSwipeAction.indent,
        TaskSwipeAction.delete,
      ]) {
        expect(resolveTaskSwipe(a, const TaskSwipeRow(locked: true)), isNull);
      }
    });
  });
}
