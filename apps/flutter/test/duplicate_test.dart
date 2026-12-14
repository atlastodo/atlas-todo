// Ported from packages/todo-core/src/duplicateProject.test.ts, duplicateSection.test.ts and
// sectionOps.test.ts.

import 'package:atlas/core/duplicate.dart';
import 'package:atlas/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/zones.dart' show task;

String Function() seqIds() {
  var n = 0;
  return () => 'new-${++n}';
}

Project project({ProjectView view = ProjectView.list}) =>
    Project(id: 'p', name: 'Launch', color: '#ff0000', view: view);

void main() {
  group('planProjectDuplicate', () {
    test('copies the project with a (copy) name, carrying the colour and a fresh id', () {
      final plan = planProjectDuplicate(
        project(),
        [],
        [],
        mkId: seqIds(),
        now: 5000,
      );
      expect(plan.project.id, 'new-1');
      expect(plan.project.name, 'Launch (copy)');
      expect(plan.project.color, '#ff0000');
      expect(plan.project.sortOrder, 5000);
    });

    test('carries a board default view', () {
      expect(
        planProjectDuplicate(
          project(view: ProjectView.board),
          [],
          [],
          mkId: seqIds(),
          now: 5000,
        ).project.view,
        ProjectView.board,
      );
    });

    test('remaps section ids and points tasks at the copied sections', () {
      final sections = [
        Section(id: 's1', projectId: 'p', name: 'Todo', sortOrder: 1),
      ];
      final plan = planProjectDuplicate(
        project(),
        sections,
        [task('t1', sectionId: 's1', title: 'A')],
        mkId: seqIds(),
        now: 1,
      );
      // ids: new-1 project, new-2 section, new-3 task
      expect(plan.sections.single.id, 'new-2');
      expect(plan.sections.single.projectId, 'new-1');
      expect(plan.sections.single.name, 'Todo');
      expect(plan.sections.single.sortOrder, 1);
      final t = plan.tasks.single;
      expect(
        (t.id, t.projectId, t.sectionId, t.title),
        ('new-3', 'new-1', 'new-2', 'A'),
      );
    });

    test('drops completed tasks and starts copies open', () {
      final plan = planProjectDuplicate(
        project(),
        [],
        [
          task('t1', title: 'Open'),
          task('t2', title: 'Done', isCompleted: true, completedAt: 99),
        ],
        mkId: seqIds(),
        now: 1,
      );
      expect(plan.tasks.map((t) => t.title), ['Open']);
      expect(plan.tasks.single.isCompleted, isFalse);
    });

    test("remaps a sub-task's parent link within the copy", () {
      final plan = planProjectDuplicate(
        project(),
        [],
        [
          task('parent', title: 'Parent'),
          task('child', title: 'Child', parentId: 'parent'),
        ],
        mkId: seqIds(),
        now: 1,
      );
      final parent = plan.tasks.firstWhere((t) => t.title == 'Parent');
      expect(
        plan.tasks.firstWhere((t) => t.title == 'Child').parentId,
        parent.id,
      );
    });

    test('drops a section link that is not part of the copy', () {
      final plan = planProjectDuplicate(
        project(),
        [],
        [task('t1', sectionId: 'gone', title: 'Loose')],
        mkId: seqIds(),
        now: 1,
      );
      expect(plan.tasks.single.sectionId, isNull);
      expect(plan.tasks.single.projectId, 'new-1');
    });

    test('carries descriptive fields but drops completion', () {
      final rich =
          task('t1', title: 'Rich', priority: 1, dueAt: 123, estimateMin: 30)
            ..notes = 'n'
            ..labelIds = ['l1'];
      final t = planProjectDuplicate(
        project(),
        [],
        [rich],
        mkId: seqIds(),
        now: 1,
      ).tasks.single;
      expect((t.notes, t.priority, t.dueAt, t.estimateMin), ('n', 1, 123, 30));
      expect(t.labelIds, ['l1']);
      expect(t.completedAt, isNull);
    });

    test('preserves project.icon and excludes archived tasks', () {
      final src = Project(
        id: 'p',
        name: 'Launch',
        color: '#ff0000',
        icon: 'rocket',
      );
      final archived = task('t2', title: 'Archived')..archivedAt = 500;
      final plan = planProjectDuplicate(
        src,
        [],
        [task('t1', title: 'Open'), archived],
        mkId: seqIds(),
        now: 1,
      );
      expect(plan.project.icon, 'rocket');
      expect(plan.tasks.map((t) => t.title), ['Open']);
    });
  });

  group('planSectionDuplicate', () {
    final section = Section(
      id: 's1',
      projectId: 'p',
      name: 'Todo',
      sortOrder: 1,
    );

    test('copies the section with a (copy) name and a fresh id', () {
      final plan = planSectionDuplicate(section, [], mkId: seqIds(), now: 7);
      expect(
        (
          plan.section.id,
          plan.section.name,
          plan.section.projectId,
          plan.section.sortOrder,
        ),
        ('new-1', 'Todo (copy)', 'p', 7.0),
      );
    });

    test("clones the section's open tasks into the new section, dropping completed and other sections", () {
      final plan = planSectionDuplicate(
        section,
        [
          task('a', projectId: 'p', sectionId: 's1', title: 'Keep'),
          task(
            'b',
            projectId: 'p',
            sectionId: 's1',
            title: 'Done',
            isCompleted: true,
          ),
          task('c', projectId: 'p', sectionId: 's2', title: 'Elsewhere'),
        ],
        mkId: seqIds(),
        now: 1,
      );
      expect(plan.tasks.map((t) => t.title), ['Keep']);
      expect(plan.tasks.single.sectionId, 'new-1');
      expect(plan.tasks.single.projectId, 'p');
    });

    test("remaps a sub-task's parent link within the copy", () {
      final plan = planSectionDuplicate(
        section,
        [
          task('parent', projectId: 'p', sectionId: 's1', title: 'Parent'),
          task(
            'child',
            projectId: 'p',
            sectionId: 's1',
            parentId: 'parent',
            title: 'Child',
          ),
        ],
        mkId: seqIds(),
        now: 1,
      );
      expect(plan.tasks.last.parentId, plan.tasks.first.id);
    });
  });

  group('moveSectionToProject', () {
    test('re-parents the section and every task in it, keeping section_id', () {
      final s = Section(id: 's1', projectId: 'p1', name: 'Todo');
      final inside = task('a', projectId: 'p1', sectionId: 's1');
      final outside = task('b', projectId: 'p1');
      final deleted = task('c', projectId: 'p1', sectionId: 's1')
        ..deletedAt = 5;
      moveSectionToProject(s, 'p2', [inside, outside, deleted], 42);
      expect(s.projectId, 'p2');
      expect(
        (inside.projectId, inside.sectionId, inside.updatedAt),
        ('p2', 's1', 42),
      );
      expect(outside.projectId, 'p1');
      expect(deleted.projectId, 'p1');
    });
  });
}
