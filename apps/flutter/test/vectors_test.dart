// Runs the Dart port of the Atlas Todo rules against the golden vectors shared by the original
// TypeScript (packages/todo-core) and Rust (crates/atlas-todo-rules) implementations.

import 'dart:convert';
import 'dart:io';

import 'package:atlas/core/filter_query.dart';
import 'package:atlas/core/quick_add.dart';
import 'package:atlas/core/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/zones.dart';

dynamic vectors(String name) =>
    jsonDecode(File('../../test-vectors/$name.json').readAsStringSync());

void main() {
  test('quick_add_lexicons.json matches Rust rules copy', () {
    final flutterLex = File('assets/quick_add_lexicons.json')
        .readAsStringSync();
    final rustLex = File(
      '../../crates/atlas-todo-rules/src/rules/quick_add_lexicons.json',
    ).readAsStringSync();
    expect(flutterLex, rustLex);
  });

  group('recurrence', () {
    final v = vectors('recurrence_vectors');
    for (final c in v['vectors'] as List) {
      test(c['name'], () {
        final next = nextOccurrence(
          c['rule'],
          c['anchor'],
          c['from'],
          zone(c['tz']),
        );
        expect(next, c['expected'], reason: 'expected ${c['expected_local']}');
      });
    }
    for (final c in v['parse'] as List) {
      test(
        'parse ${c['rule']}',
        () => expect(parseRule(c['rule']) != null, c['valid']),
      );
    }
  });

  group('quick add (QA-1)', () {
    final lexicons = QuickAddLexicons.fromJson(
      File('assets/quick_add_lexicons.json').readAsStringSync(),
    );
    for (final c in vectors('quick_add_vectors')['cases'] as List) {
      test('${c['name']} [${c['language'] ?? 'en'}]', () {
        final projects = (c['projects'] as Map?)?.map(
          (k, v) => MapEntry((k as String).toLowerCase(), v as String),
        );
        final labels = (c['labels'] as List?)
            ?.cast<String>()
            .map((l) => l.toLowerCase())
            .toSet();
        final r = parseQuickAdd(
          c['text'],
          c['now'],
          lexicons,
          QuickAddContext(
            zone: zone(c['tz']),
            language: c['language'],
            projectIdByName: projects == null
                ? null
                : (n) => projects[n.toLowerCase()],
            isKnownLabel: labels == null
                ? null
                : (n) => labels.contains(n.toLowerCase()),
          ),
        );
        final e = c['expected'];
        expect(r.title, e['title'], reason: 'title');
        expect(r.priority, e['priority'], reason: 'priority');
        expect(r.dueAt, e['due_at'], reason: 'due_at');
        expect(r.recurrence, e['recurrence'], reason: 'recurrence');
        expect(r.projectId, e['project_id'], reason: 'project_id');
        expect(r.labels, e['labels'], reason: 'labels');
        final dm = e['date_match'];
        if (dm == null) {
          expect(r.dateMatch, isNull, reason: 'date_match');
        } else {
          expect(
            [r.dateMatch?.start, r.dateMatch?.end, r.dateMatch?.text],
            [dm['start'], dm['end'], dm['text']],
            reason: 'date_match',
          );
        }
      });
    }
  });

  group('filters', () {
    final v = vectors('filter_vectors');
    final tasks = [
      for (final t in v['tasks'] as List)
        (
          t['id'] as String,
          FilterTask(
            title: t['title'],
            priority: t['priority'],
            dueAt: t['due_at'],
            isCompleted: t['is_completed'] ?? false,
            labels: (t['labels'] as List).cast<String>(),
            project: t['project'],
          ),
        ),
    ];
    for (final c in v['cases'] as List) {
      test(c['query'], () {
        final r = parseFilter(c['query']);
        if (c.containsKey('error')) {
          expect([r.error, r.at], [c['error'], c['at']]);
          return;
        }
        expect(r.error, isNull);
        final got = [
          for (final (id, t) in tasks)
            if (evaluateFilter(r.ast!, t, now: c['now'], zone: zone(c['tz'])))
              id,
        ];
        expect(got, c['expected']);
      });
    }

    test('extreme due:<N>d overflow returns FilterParseResult.error instead of throwing', () {
      final r = parseFilter('due:999999999999999999999999d');
      expect(r.ok, isFalse);
      expect(r.error, isNotNull);
    });
  });

  test('quick add extreme offsets never throw', () {
    final lexicons = QuickAddLexicons.fromJson(
      File('assets/quick_add_lexicons.json').readAsStringSync(),
    );
    final now = DateTime.utc(2026, 7, 1, 12).millisecondsSinceEpoch;
    for (final text in [
      'Buy milk in 999999999 years',
      'Buy milk in 9999999999999999999999 days',
      'Pay rent in 999999999 months',
      'Call mom in 999999999 weeks',
    ]) {
      final r = parseQuickAdd(text, now, lexicons);
      expect(r.dueAt, isNull, reason: text);
      expect(r.title, text);
    }
  });
}
