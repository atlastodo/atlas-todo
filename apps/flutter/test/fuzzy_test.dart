// Ported from todo-core's fuzzy.test.ts.

import 'package:atlas/core/fuzzy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('scoreMatch', () {
    test('matches subsequences and rejects non-matches', () {
      expect(scoreMatch('Today', 'tod'), isNotNull);
      expect(scoreMatch('Today', 'tdy'), isNotNull);
      expect(scoreMatch('Today', 'xyz'), isNull);
    });
    test('scores a contiguous prefix higher than a scattered match', () {
      expect(
        scoreMatch('calendar', 'cal')!,
        greaterThan(scoreMatch('critical apple lemon', 'cal')!),
      );
    });
    test('treats an empty query as a neutral match', () {
      expect(scoreMatch('anything', ''), 0);
    });
  });

  group('filterActions', () {
    final items = [
      ('Today', null),
      ('Upcoming', null),
      ('Calendar', null),
      ('Open board: Work', 'project'),
    ];
    List<(String, String?)> run(String q) =>
        filterActions(q, items, label: (i) => i.$1, keywords: (i) => i.$2);
    test(
      'returns everything in order for an empty query',
      () => expect(run(''), items),
    );
    test('keeps only matching items, best first', () {
      final out = run('cal');
      expect(out.first.$1, 'Calendar');
      expect(out.any((i) => i.$1 == 'Upcoming'), isFalse);
    });
    test(
      'matches on keywords too',
      () =>
          expect(run('project').map((i) => i.$1), contains('Open board: Work')),
    );
  });
}
