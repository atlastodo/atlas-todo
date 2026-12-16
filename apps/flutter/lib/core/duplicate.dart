// Duplicating and moving projects and sections, after packages/todo-core/src/duplicateProject.ts,
// duplicateSection.ts and sectionOps.ts. The original plans field writes; this port has plain
// objects, so a plan is the new objects themselves. Pure given `mkId` and `now`.

import 'strings.dart';
import '../data/models.dart';

typedef ProjectCopy = ({
  Project project,
  List<Section> sections,
  List<Task> tasks,
});
typedef SectionCopy = ({Section section, List<Task> tasks});

Task _copyTask(
  Task t,
  String id,
  String projectId,
  String? sectionId,
  String? parentId,
  int now,
) => Task(
  id: id,
  title: t.title,
  projectId: projectId,
  sectionId: sectionId,
  parentId: parentId,
  notes: t.notes,
  priority: t.priority,
  startAt: t.startAt,
  dueAt: t.dueAt,
  recurrence: t.recurrence,
  estimateMin: t.estimateMin,
  labelIds: [...t.labelIds],
  sortOrder: t.sortOrder,
  createdAt: now,
  updatedAt: now,
);

/// Copies of [openTasks] in [projectId]. A section link is kept only when [newSectionId] maps it, a
/// parent link only when the parent is in the copy. Copies start open.
List<Task> openTaskCopies(
  List<Task> openTasks,
  String projectId,
  String? Function(Task) newSectionId, {
  required String Function() mkId,
  required int now,
}) {
  // Mint ids for all tasks first so parent links can be remapped in one pass.
  final ids = {for (final t in openTasks) t.id: mkId()};
  return [
    for (final t in openTasks)
      _copyTask(
        t,
        ids[t.id]!,
        projectId,
        newSectionId(t),
        t.parentId == null ? null : ids[t.parentId],
        now,
      ),
  ];
}

/// Deep duplicate: the project as "… (copy)", its sections and its open tasks, through fresh ids.
ProjectCopy planProjectDuplicate(
  Project project,
  List<Section> sections,
  List<Task> tasks, {
  required String Function() mkId,
  required int now,
}) {
  final copy = Project(
    id: mkId(),
    name: tr('{{title}} (copy)', {'title': project.name}),
    color: project.color,
    icon: project.icon,
    view: project.view,
    sortOrder: now.toDouble(),
  );
  final sectionIds = <String, String>{};
  final newSections = [
    for (final s in sections)
      Section(
        id: sectionIds[s.id] = mkId(),
        projectId: copy.id,
        name: s.name,
        sortOrder: s.sortOrder,
      ),
  ];
  // A section link pointing outside the copy (e.g. a deleted section) is dropped.
  final open = tasks
      .where(
        (t) => !t.isCompleted && t.deletedAt == null && t.archivedAt == null,
      )
      .toList();
  final newTasks = openTaskCopies(
    open,
    copy.id,
    (t) => t.sectionId == null ? null : sectionIds[t.sectionId],
    mkId: mkId,
    now: now,
  );
  return (project: copy, sections: newSections, tasks: newTasks);
}

/// One section as "… (copy)" with its open tasks, in the same project.
SectionCopy planSectionDuplicate(
  Section section,
  List<Task> tasks, {
  required String Function() mkId,
  required int now,
}) {
  final copy = Section(
    id: mkId(),
    projectId: section.projectId,
    name: tr('{{title}} (copy)', {'title': section.name}),
    sortOrder: now.toDouble(),
  );
  final open = tasks
      .where(
        (t) =>
            t.sectionId == section.id &&
            !t.isCompleted &&
            t.deletedAt == null &&
            t.archivedAt == null,
      )
      .toList();
  return (
    section: copy,
    tasks: openTaskCopies(
      open,
      section.projectId,
      (_) => copy.id,
      mkId: mkId,
      now: now,
    ),
  );
}

/// Moves [section] to [targetProjectId]. Tasks carry a redundant project id that must move in
/// lockstep or they are orphaned; deleted tasks are left alone.
void moveSectionToProject(
  Section section,
  String targetProjectId,
  Iterable<Task> tasks,
  int now,
) {
  section.projectId = targetProjectId;
  for (final t in tasks) {
    if (t.sectionId == section.id &&
        t.projectId != targetProjectId &&
        t.deletedAt == null) {
      t.projectId = targetProjectId;
      t.updatedAt = now;
    }
  }
}
