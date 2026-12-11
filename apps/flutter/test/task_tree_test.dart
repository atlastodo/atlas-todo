// Ported from packages/todo-core/src/taskTree.test.ts, rank.test.ts and reorder.test.ts.

import 'package:atlas/core/rank.dart';
import 'package:atlas/core/task_tree.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/zones.dart';

typedef Item = ({String id, double sortOrder});

void main() {
  group('rankBetween', () {
    test('0 for an empty list', () => expect(rankBetween(null, null), 0));
    test('before the first', () => expect(rankBetween(null, 5), 4));
    test('after the last', () => expect(rankBetween(5, null), 6));
    test('the midpoint', () => expect(rankBetween(10, 20), 15));
  });

  List<Item> items(List<double> ranks) => [
    for (var i = 0; i < ranks.length; i++) (id: 't$i', sortOrder: ranks[i]),
  ];
  List<String> apply(List<Item> list, List<RankWrite> writes) {
    final rank = {for (final it in list) it.id: it.sortOrder};
    for (final w in writes) {
      rank[w.id] = w.sortOrder;
    }
    final idx =
        [
          for (var i = 0; i < list.length; i++)
            (list[i].id, rank[list[i].id]!, i),
        ]..sort((a, b) {
          final c = a.$2.compareTo(b.$2);
          return c != 0 ? c : a.$3.compareTo(b.$3);
        });
    return [for (final x in idx) x.$1];
  }

  group('reorderRank', () {
    test(
      'a downward move ranks between its new neighbours',
      () => expect(reorderRank(items([10, 20, 30]), 0, 1)!.sortOrder, 25),
    );
    test(
      'an upward move ranks between its new neighbours',
      () => expect(reorderRank(items([10, 20, 30]), 2, 1)!.sortOrder, 15),
    );
    test(
      'to the start',
      () => expect(reorderRank(items([10, 20, 30]), 2, 0)!.sortOrder, 9),
    );
    test(
      'to the end',
      () => expect(reorderRank(items([10, 20, 30]), 0, 2)!.sortOrder, 31),
    );
    test(
      'no-op when not moved',
      () => expect(reorderRank(items([10, 20]), 1, 1), isNull),
    );
    test('guards out-of-range indices', () {
      expect(reorderRank(items([10, 20]), 0, 9), isNull);
      expect(reorderRank(<Item>[], 0, 0), isNull);
    });
  });

  group('tied ranks (T-ST-3)', () {
    List<Item> tied() => [
      (id: 'A', sortOrder: 0),
      (id: 'B', sortOrder: 0),
      (id: 'C', sortOrder: 0),
      (id: 'D', sortOrder: 0),
    ];
    test('moves D to index 1 instead of snapping back', () {
      final m = reorderRank(tied(), 3, 1)!;
      expect(apply(tied(), m.writes), ['A', 'D', 'B', 'C']);
      expect(m.writes.firstWhere((w) => w.id == 'D').sortOrder, m.sortOrder);
    });
    test('renumbers only when the neighbours leave no room', () {
      expect(rankMoveWrites(items([10, 20, 30]), 't2', 1), [
        (id: 't2', sortOrder: 15.0),
      ]);
      final w = rankMoveWrites(tied(), 'D', 1);
      expect(apply(tied(), w), ['A', 'D', 'B', 'C']);
      expect(w.map((x) => x.id), isNot(contains('A')));
    });
    test('30 inserts into one gap stay strictly increasing', () {
      var list = <Item>[(id: 'A', sortOrder: 0), (id: 'B', sortOrder: 1)];
      final expected = ['A', 'B'];
      for (var k = 0; k < 30; k++) {
        final sorted = [...list]
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
        final writes = rankMoveWrites(sorted, 'x$k', 1);
        final rank = {for (final it in list) it.id: it.sortOrder};
        for (final w in writes) {
          rank[w.id] = w.sortOrder;
        }
        list = [
          for (final it in [...list, (id: 'x$k', sortOrder: double.nan)])
            (id: it.id, sortOrder: rank[it.id] ?? double.nan),
        ];
        expected.insert(1, 'x$k');
      }
      final sorted = [...list]
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      expect(sorted.map((e) => e.id), expected);
      for (var i = 1; i < sorted.length; i++) {
        expect(sorted[i].sortOrder, greaterThan(sorted[i - 1].sortOrder));
      }
    });
  });

  group('buildTaskTree / flattenTree', () {
    test('nests children under parents, each level by sort order', () {
      final tree = buildTaskTree([
        task('b', sortOrder: 2),
        task('a', sortOrder: 1),
        task('a2', parentId: 'a', sortOrder: 2),
        task('a1', parentId: 'a', sortOrder: 1),
      ]);
      expect(tree.map((n) => n.task.id), ['a', 'b']);
      expect(tree[0].children.map((n) => [n.task.id, n.depth]), [
        ['a1', 1],
        ['a2', 1],
      ]);
    });
    test(
      'T-ST-4: an orphan renders as a root',
      () => expect(
        buildTaskTree([task('x', parentId: 'gone')]).single.task.id,
        'x',
      ),
    );
    test('pre-order rows with depths and direct-child progress', () {
      final rows = flattenTree([
        task('a', sortOrder: 1),
        task('a1', parentId: 'a', sortOrder: 1),
        task('a2', parentId: 'a', sortOrder: 2, isCompleted: true),
        task('b', sortOrder: 2),
      ]);
      expect(rows.map((r) => [r.task.id, r.depth]), [
        ['a', 0],
        ['a1', 1],
        ['a2', 1],
        ['b', 0],
      ]);
      expect([rows[0].childCount, rows[0].completedChildCount], [1, 1]);
    });
    test('a collapsed task keeps its own row only', () {
      expect(
        flattenTree(
          [task('a'), task('a1', parentId: 'a')],
          collapsed: {'a'},
        ).map((r) => r.task.id),
        ['a'],
      );
    });
    test('subtreeProgress counts recursively', () {
      final tree = buildTaskTree([
        task('a'),
        task('a1', parentId: 'a', isCompleted: true),
        task('a1x', parentId: 'a1'),
        task('a2', parentId: 'a'),
      ]);
      expect(subtreeProgress(tree.single), (done: 1, total: 3));
    });
  });

  group('wouldCycle', () {
    final tasks = [
      task('a'),
      task('a1', parentId: 'a'),
      task('a1x', parentId: 'a1'),
      task('b'),
    ];
    test(
      'rejects nesting under itself',
      () => expect(wouldCycle(tasks, 'a', 'a'), isTrue),
    );
    test(
      'rejects nesting under a descendant',
      () => expect(wouldCycle(tasks, 'a', 'a1x'), isTrue),
    );
    test('allows a valid reparent and reparent to root', () {
      expect(wouldCycle(tasks, 'b', 'a1'), isFalse);
      expect(wouldCycle(tasks, 'a1', null), isFalse);
    });
  });

  group('rankAfterChildren', () {
    test(
      'after the last child',
      () => expect(
        rankAfterChildren([
          task('p'),
          task('c1', parentId: 'p', sortOrder: 3),
          task('c2', parentId: 'p', sortOrder: 7),
        ], 'p'),
        8,
      ),
    );
    test(
      '0 with no children yet',
      () => expect(rankAfterChildren([task('p')], 'p'), 0),
    );
  });

  group('indentTarget / outdentTarget', () {
    test('indents under the preceding sibling', () {
      final r = indentTarget([
        task('a', sortOrder: 10),
        task('b', sortOrder: 20),
        task('c', sortOrder: 30),
      ], 'b')!;
      expect([r.parentId, r.sortOrder], ['a', 0]);
    });
    test(
      'won\'t indent the first item',
      () => expect(
        indentTarget([task('a', sortOrder: 10), task('b', sortOrder: 20)], 'a'),
        isNull,
      ),
    );
    test('T-ST-2: outdents to the grandparent, after the former parent', () {
      final r = outdentTarget([
        task('a', sortOrder: 10),
        task('a1', parentId: 'a', sortOrder: 10),
        task('b', sortOrder: 20),
      ], 'a1')!;
      expect([r.parentId, r.sortOrder], [null, 15]);
    });
    test(
      'won\'t outdent a top-level task',
      () => expect(outdentTarget([task('a')], 'a'), isNull),
    );
    test('never indents across projects', () {
      final tasks = [
        task('proj1-a', projectId: 'p1', sortOrder: 10),
        task('proj1-b', projectId: 'p1', sortOrder: 20),
        task('inbox-a', sortOrder: 15),
        task('inbox-b', sortOrder: 25),
      ];
      expect(indentTarget(tasks, 'inbox-a'), isNull);
      expect(indentTarget(tasks, 'inbox-b')!.parentId, 'inbox-a');
    });
    test('never indents across sections', () {
      final tasks = [
        task('sec1-a', projectId: 'p1', sectionId: 's1', sortOrder: 10),
        task('sec2-a', projectId: 'p1', sectionId: 's2', sortOrder: 15),
        task('sec2-b', projectId: 'p1', sectionId: 's2', sortOrder: 20),
      ];
      expect(indentTarget(tasks, 'sec2-a'), isNull);
      expect(indentTarget(tasks, 'sec2-b')!.parentId, 'sec2-a');
    });
    test('ranks after children in the full pool when given', () {
      final visible = [task('a', sortOrder: 10), task('b', sortOrder: 20)];
      final all = [
        task('a', sortOrder: 10),
        task('hidden', parentId: 'a', sortOrder: 50),
        task('b', sortOrder: 20),
      ];
      expect(indentTarget(visible, 'b', all)!.sortOrder, 51);
    });
  });
}
