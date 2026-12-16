// SE-7c: a dev build's first launch has the sample data; later launches keep what changed.

import 'dart:io';

import 'package:atlas/core/quick_add.dart';
import 'package:atlas/data/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppStore newStore() => AppStore(
  QuickAddLexicons.fromJson(
    File('assets/quick_add_lexicons.json').readAsStringSync(),
  ),
);

void main() {
  test(
    'SE-7c: a dev build starts with the samples, signed out, and keeps changes',
    () async {
      SharedPreferences.setMockInitialValues({});
      final first = newStore();
      await first.load(demo: true);
      expect(
        first.firstRun,
        isFalse,
        reason: 'no setup wizard over the samples',
      );
      expect(first.liveTasks, isNotEmpty);
      expect(first.projects, isNotEmpty);
      expect(first.actorId, isNull);

      first.addTask(title: 'Mine');
      first.deleteTask(first.liveTasks.firstWhere((t) => t.title != 'Mine'));
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final again = newStore();
      await again.load(demo: true);
      expect(again.liveTasks.map((t) => t.title), contains('Mine'));
      expect(again.liveTasks.length, first.liveTasks.length);
    },
  );

  test('SE-7b, SE-7c: a released build still starts empty', () async {
    SharedPreferences.setMockInitialValues({});
    final s = newStore();
    await s.load();
    expect(s.firstRun, isTrue);
    expect(s.liveTasks, isEmpty);
  });

  test('SE-7b: Restore demo data empties the trash too', () async {
    SharedPreferences.setMockInitialValues({});
    final s = newStore();
    await s.load(demo: true);
    s.deleteProject(s.projects.first);
    expect(s.trashItems, isNotEmpty);
    await s.resetDemo();
    expect(s.trashItems, isEmpty);
  });
}
