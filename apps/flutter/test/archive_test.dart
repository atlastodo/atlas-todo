// AR-*: archiving tasks and sections, and restoring them from the Archive (after ArchiveScreen.test.tsx).

import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  testWidgets(
    'an archived task or section leaves the lists and comes back on restore',
    (tester) async {
      final store = await pumpApp(tester);
      final p = store.activeProjects.firstWhere(
        (p) => store.sectionsOf(p.id).isNotEmpty,
      );
      final s = store.sectionsOf(p.id).first;
      final inSection = store.liveTasks
          .where((t) => t.sectionId == s.id)
          .toList();
      expect(inSection, isNotEmpty);
      store.setSectionArchived(s, true);
      expect(store.sectionsOf(p.id), isNot(contains(s)));
      expect(store.liveTasks.where((t) => t.sectionId == s.id), isEmpty);
      expect(store.archivedSections, contains(s));
      expect(
        store.archivedTasks,
        isEmpty,
        reason: 'tasks hidden by their section come back with it',
      );
      store.setSectionArchived(s, false);
      expect(
        store.liveTasks.where((t) => t.sectionId == s.id).length,
        inSection.length,
      );

      final t = store.liveTasks.first;
      store.setTaskArchived(t, true);
      expect(store.liveTasks, isNot(contains(t)));
      expect(store.archivedTasks, [t]);
      expect(t.toJson()['archived_at'], isA<int>());
      store.setTaskArchived(t, false);
      expect(store.liveTasks, contains(t));
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'archive a task from its menu (with Undo), then restore it from the Archive',
    (tester) async {
      final store = await pumpApp(tester);
      final t = store.today.firstWhere((t) => t.parentId == null);
      await tester.tap(find.text(t.title).first, buttons: kSecondaryButton);
      await settle(tester);
      await tester.tap(
        find.text('Archive').last,
      ); // the menu's, not the sidebar's
      await settle(tester);
      expect(find.text('Archived “${t.title}”'), findsOneWidget);
      expect(store.archivedTasks, [t]);

      Nav.of(tester.element(find.byType(PageHeader).first))
          .go(const Destination(DestKind.archive));
      await settle(tester);
      expect(find.text(t.title), findsOneWidget);
      await tester.tap(find.text('Restore'));
      await settle(tester);
      expect(store.archivedTasks, isEmpty);
      expect(find.text('Nothing archived'), findsOneWidget);
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
