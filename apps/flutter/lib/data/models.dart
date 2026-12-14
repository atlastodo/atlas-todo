// Entity models, after packages/todo-core/src/types.ts and habits.ts (Atlas Todo, AGPL-3.0-only).
// Timestamps are Unix ms. Local-only: no owner, sync or encryption fields.

enum ProjectView { list, board }

class Task {
  Task({
    required this.id,
    required this.title,
    this.projectId,
    this.sectionId,
    this.parentId,
    this.notes = '',
    this.priority = 4,
    this.startAt,
    this.dueAt,
    this.isCompleted = false,
    this.completedAt,
    this.deletedAt,
    this.archivedAt,
    this.recurrence,
    this.estimateMin,
    this.labelIds = const [],
    this.sortOrder = 0,
    this.assigneeId,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  String title;

  /// SH-8: who the task is assigned to, in a shared project (a member's user id).
  String? assigneeId;
  String? projectId;
  String? sectionId;
  String? parentId;
  String notes;

  /// 1 (highest) … 4 (none).
  int priority;
  int? startAt;
  int? dueAt;
  bool isCompleted;
  int? completedAt;
  int? deletedAt;

  /// Tucked away in the Archive (AR-1): out of every list, restorable.
  int? archivedAt;
  String? recurrence;

  /// Estimated minutes; the calendar's week view uses it as the block length.
  int? estimateMin;
  List<String> labelIds;
  double sortOrder;
  final int createdAt;
  int updatedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'project_id': projectId,
    'section_id': sectionId,
    'parent_id': parentId,
    'notes': notes,
    'priority': priority,
    'start_at': startAt,
    'due_at': dueAt,
    'is_completed': isCompleted,
    'completed_at': completedAt,
    'deleted_at': deletedAt,
    'archived_at': archivedAt,
    'recurrence': recurrence,
    'estimate_min': estimateMin,
    'label_ids': labelIds,
    'sort_order': sortOrder,
    'assignee_id': ?assigneeId,
    'created_at': createdAt,
    'updated_at': updatedAt,
  };

  factory Task.fromJson(Map<String, dynamic> j) => Task(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    projectId:
        j['project_id'] is String && (j['project_id'] as String).isNotEmpty
        ? j['project_id'] as String
        : null,
    sectionId: j['section_id'] as String?,
    parentId: j['parent_id'] as String?,
    notes: j['notes'] as String? ?? '',
    priority: (j['priority'] as num?)?.toInt() ?? 4,
    startAt: (j['start_at'] as num?)?.toInt(),
    dueAt: (j['due_at'] as num?)?.toInt(),
    isCompleted: j['is_completed'] as bool? ?? false,
    completedAt: (j['completed_at'] as num?)?.toInt(),
    deletedAt: (j['deleted_at'] as num?)?.toInt(),
    archivedAt: (j['archived_at'] as num?)?.toInt(),
    recurrence: j['recurrence'] as String?,
    estimateMin: (j['estimate_min'] as num?)?.toInt(),
    labelIds: ((j['label_ids'] as List?) ?? const []).cast<String>().toList(),
    sortOrder: (j['sort_order'] as num?)?.toDouble() ?? 0,
    assigneeId:
        j['assignee_id'] is String && (j['assignee_id'] as String).isNotEmpty
        ? j['assignee_id'] as String
        : null,
    createdAt: (j['created_at'] as num?)?.toInt() ?? 0,
    updatedAt: (j['updated_at'] as num?)?.toInt() ?? 0,
  );
}

/// SH: a member of a shared project, as the server's `project_member` rows say (read only).
class ProjectMember {
  const ProjectMember({
    required this.projectId,
    required this.userId,
    this.email = '',
    this.displayName = '',
    this.role = 'editor',
    this.state = 'active',
  });
  final String projectId, userId, email, displayName, role, state;

  String get name => displayName.isNotEmpty ? displayName : email;
  bool get active => state == 'active';

  Map<String, dynamic> toJson() => {
    'project_id': projectId,
    'user_id': userId,
    'email': email,
    'display_name': displayName,
    'role': role,
    'state': state,
  };
  factory ProjectMember.fromJson(Map<String, dynamic> j) => ProjectMember(
    projectId: j['project_id'] as String? ?? '',
    userId: j['user_id'] as String? ?? '',
    email: j['email'] as String? ?? '',
    displayName: j['display_name'] as String? ?? '',
    role: j['role'] as String? ?? 'editor',
    state: j['state'] as String? ?? 'active',
  );
}

class Project {
  Project({
    required this.id,
    required this.name,
    required this.color,
    this.oldFavorite = false,
    this.view = ProjectView.list,
    this.sortOrder = 0,
    this.archivedAt,
    this.icon = 'hash',
    this.kind = 'project',
    this.parentId,
    this.deletedAt,
  });
  final String id;
  String name;
  String color;

  /// PF-1: 'project', or 'folder' (holds projects, never tasks).
  final String kind;
  bool get isFolder => kind == 'folder';

  /// The folder this sits in; null at the top level.
  String? parentId;

  /// One of `ui/icons.dart`'s names (IC-1); unknown names show as `hash`.
  String icon;

  /// P-7: the project's older `is_favorite` flag, kept as it came and never written: favourites
  /// are the user's own (`AppStore.isFavoriteProject`).
  final bool oldFavorite;
  ProjectView view;
  double sortOrder;
  int? archivedAt;

  /// L-6: in the trash since (null: not deleted).
  int? deletedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'color': color,
    'is_favorite': oldFavorite,
    'default_view': view.name,
    'sort_order': sortOrder,
    'archived_at': archivedAt,
    'icon': icon,
    'kind': kind,
    'parent_id': parentId,
    'deleted_at': deletedAt,
  };

  factory Project.fromJson(Map<String, dynamic> j) => Project(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    color: j['color'] as String? ?? '#6366f1',
    oldFavorite: j['is_favorite'] as bool? ?? false,
    view: j['default_view'] == 'board' ? ProjectView.board : ProjectView.list,
    sortOrder: (j['sort_order'] as num?)?.toDouble() ?? 0,
    archivedAt: (j['archived_at'] as num?)?.toInt(),
    icon: j['icon'] is String && (j['icon'] as String).isNotEmpty
        ? j['icon'] as String
        : 'hash',
    deletedAt: (j['deleted_at'] as num?)?.toInt(),
    kind: j['kind'] == 'folder' ? 'folder' : 'project',
    parentId: j['parent_id'] is String && (j['parent_id'] as String).isNotEmpty
        ? j['parent_id'] as String
        : null,
  );
}

class Section {
  Section({
    required this.id,
    required this.projectId,
    required this.name,
    this.sortOrder = 0,
    this.archivedAt,
    this.deletedAt,
  });
  final String id;
  String projectId;
  String name;
  double sortOrder;

  /// Archived with its tasks (AR-2).
  int? archivedAt;

  /// L-6: in the trash since (null: not deleted).
  int? deletedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'project_id': projectId,
    'name': name,
    'sort_order': sortOrder,
    'archived_at': archivedAt,
    'deleted_at': deletedAt,
  };
  factory Section.fromJson(Map<String, dynamic> j) => Section(
    id: j['id'] as String,
    projectId: j['project_id'] as String,
    name: j['name'] as String? ?? '',
    sortOrder: (j['sort_order'] as num?)?.toDouble() ?? 0,
    archivedAt: (j['archived_at'] as num?)?.toInt(),
    deletedAt: (j['deleted_at'] as num?)?.toInt(),
  );
}

class Label {
  Label({
    required this.id,
    required this.name,
    required this.color,
    this.deletedAt,
  });
  final String id;
  String name;
  String color;

  /// L-6: in the trash since (null: not deleted).
  int? deletedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'color': color,
    'deleted_at': deletedAt,
  };
  factory Label.fromJson(Map<String, dynamic> j) => Label(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    color: j['color'] as String? ?? '#6366f1',
    deletedAt: (j['deleted_at'] as num?)?.toInt(),
  );
}

class SavedFilter {
  SavedFilter({
    required this.id,
    required this.name,
    required this.query,
    required this.color,
    this.oldFavorite = false,
    this.icon = '',
    this.deletedAt,
  });
  final String id;
  String name;
  String query;
  String color;

  /// IC-1; '' is the default filter icon.
  String icon;

  /// F-5: the filter's older favourite flag (`pinned` on the wire), kept as it came and never
  /// written: favourites are the user's own (`AppStore.isFavoriteFilter`).
  final bool oldFavorite;

  /// L-6: in the trash since (null: not deleted).
  int? deletedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'query': query,
    'color': color,
    'is_favorite': oldFavorite,
    'icon': icon,
    'deleted_at': deletedAt,
  };
  factory SavedFilter.fromJson(Map<String, dynamic> j) => SavedFilter(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    query: j['query'] as String? ?? '',
    color: j['color'] as String? ?? '#6366f1',
    oldFavorite: j['is_favorite'] as bool? ?? false,
    icon: j['icon'] as String? ?? '',
    deletedAt: (j['deleted_at'] as num?)?.toInt(),
  );
}

enum HabitGoal { daily, weekly, interval }

enum HabitKind { habit, group }

HabitGoal _goalOf(Object? raw) => raw == 'weekly'
    ? HabitGoal.weekly
    : raw == 'interval'
    ? HabitGoal.interval
    : HabitGoal.daily;

List<int> _weekdaysOf(Object? raw) => raw is List
    ? [
        for (final n in raw)
          if (n is num && n >= 0 && n <= 6) n.toInt(),
      ]
    : <int>[];

int _targetOf(Object? raw) => raw is num && raw >= 1 ? raw.floor() : 1;

/// One schedule version, in force from [from] (a date key) until the next.
class HabitSchedule {
  const HabitSchedule({
    required this.from,
    required this.goal,
    this.days = const [],
    this.target = 1,
  });
  final String from;
  final HabitGoal goal;
  final List<int> days;
  final int target;

  HabitSchedule withFrom(String f) =>
      HabitSchedule(from: f, goal: goal, days: days, target: target);

  Map<String, dynamic> toJson() => {
    'from': from,
    'goal_kind': goal.name,
    'days': days,
    'target': target,
  };
  static HabitSchedule? fromJson(Object? j) {
    if (j is! Map) return null;
    final from = j['from'];
    if (from is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(from)) {
      return null;
    }
    return HabitSchedule(
      from: from,
      goal: _goalOf(j['goal_kind']),
      days: _weekdaysOf(j['days']),
      target: _targetOf(j['target']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is HabitSchedule &&
      other.from == from &&
      other.goal == goal &&
      other.target == target &&
      other.days.join(',') == days.join(',');
  @override
  int get hashCode => Object.hash(from, goal, target, days.join(','));
  @override
  String toString() => 'HabitSchedule($from, ${goal.name}, $days, $target)';
}

class Habit {
  Habit({
    required this.id,
    required this.name,
    required this.color,
    this.goal = HabitGoal.daily,
    this.days = const [],
    this.target = 1,
    this.notes = '',
    this.scheduleHistory = const [],
    this.archivedAt,
    required this.createdAt,
    this.sortOrder = 0,
    this.kind = HabitKind.habit,
    this.parentId,
    this.steps = const [],
    String? icon,
    this.reminderTime,
    this.deletedAt,
  }) : icon = icon ?? (kind == HabitKind.group ? 'folder' : 'hash');
  final String id;
  String name;
  String color;

  /// IC-1: `hash` for a habit, `folder` for a routine, unless chosen.
  String icon;

  /// A group is a routine: a container that records nothing itself. Groups never nest (spec H-10).
  final HabitKind kind;
  bool get isGroup => kind == HabitKind.group;

  /// The group this habit belongs to, if any.
  String? parentId;

  /// An ordered checklist shown on the card ("1. cleanse", "2. moisturize").
  List<String> steps;

  /// HR-1: a daily nudge at this local time ('HH:MM') on scheduled days; null for none.
  String? reminderTime;

  /// `daily` (one a day on [days]), `weekly` ([target] a week), or `interval` (once every [target] days).
  HabitGoal goal;

  /// Weekdays a daily habit is due on, Sunday = 0. Empty means every day.
  List<int> days;
  int target;
  String notes;

  /// Earlier schedule versions, oldest first, so editing the goal never re-judges the past.
  List<HabitSchedule> scheduleHistory;
  int? archivedAt;

  /// L-6: in the trash since (null: not deleted).
  int? deletedAt;
  final int createdAt;
  double sortOrder;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'color': color,
    'goal_kind': goal.name,
    'days': days,
    'target': target,
    'notes': notes,
    'schedule_history': [for (final h in scheduleHistory) h.toJson()],
    'archived_at': archivedAt,
    'created_at': createdAt,
    'sort_order': sortOrder,
    'kind': kind.name,
    'parent_id': parentId,
    'steps': steps,
    'icon': icon,
    'reminder_time': reminderTime,
    'deleted_at': deletedAt,
  };
  factory Habit.fromJson(Map<String, dynamic> j) => Habit(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    color: j['color'] as String? ?? '#6366f1',
    goal: _goalOf(j['goal_kind']),
    days: _weekdaysOf(j['days']),
    target: _targetOf(j['target']),
    notes: j['notes'] as String? ?? '',
    scheduleHistory: [
      for (final e in (j['schedule_history'] as List? ?? const []))
        ?HabitSchedule.fromJson(e),
    ]..sort((a, b) => a.from.compareTo(b.from)),
    archivedAt: (j['archived_at'] as num?)?.toInt(),
    deletedAt: (j['deleted_at'] as num?)?.toInt(),
    createdAt: (j['created_at'] as num?)?.toInt() ?? 0,
    sortOrder: (j['sort_order'] as num?)?.toDouble() ?? 0,
    kind: j['kind'] == 'group' ? HabitKind.group : HabitKind.habit,
    parentId: j['parent_id'] as String?,
    reminderTime:
        j['reminder_time'] is String &&
            RegExp(r'^\d\d:\d\d$').hasMatch(j['reminder_time'] as String)
        ? j['reminder_time'] as String
        : null,
    steps: [
      for (final e in (j['steps'] as List? ?? const []))
        if (e is String) e,
    ],
    icon: j['icon'] is String && (j['icon'] as String).isNotEmpty
        ? j['icon'] as String
        : null,
  );
}

enum CheckinState { done, skip }

class HabitCheckin {
  HabitCheckin({
    required this.habitId,
    required this.date,
    this.state = CheckinState.done,
    this.createdAt = 0,
  });
  final String habitId;

  /// When it was recorded; a check-in recorded on a later day than [date] is a backfill.
  final int createdAt;

  /// Local calendar date, `YYYY-MM-DD`.
  final String date;
  CheckinState state;

  Map<String, dynamic> toJson() => {
    'habit_id': habitId,
    'date': date,
    'state': state.name,
    'created_at': createdAt,
  };
  factory HabitCheckin.fromJson(Map<String, dynamic> j) => HabitCheckin(
    habitId: j['habit_id'] as String,
    date: j['date'] as String,
    state: j['state'] == 'skip' ? CheckinState.skip : CheckinState.done,
    createdAt: (j['created_at'] as num?)?.toInt() ?? 0,
  );
}

/// FO-3: time actually focused in one work phase, synced as a `focus_session` (task_id '' when the
/// session belonged to no task).
class FocusSession {
  FocusSession({
    required this.id,
    this.taskId,
    required this.startedAt,
    required this.endedAt,
    required this.durationMs,
    required this.createdAt,
  });
  final String id;
  final String? taskId;
  final int startedAt, endedAt, durationMs, createdAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'task_id': taskId ?? '',
    'started_at': startedAt,
    'ended_at': endedAt,
    'duration_ms': durationMs,
    'created_at': createdAt,
  };
  factory FocusSession.fromJson(Map<String, dynamic> j) => FocusSession(
    id: j['id'] as String,
    taskId: j['task_id'] is String && (j['task_id'] as String).isNotEmpty
        ? j['task_id'] as String
        : null,
    startedAt: (j['started_at'] as num?)?.toInt() ?? 0,
    endedAt: (j['ended_at'] as num?)?.toInt() ?? 0,
    durationMs: (j['duration_ms'] as num?)?.toInt() ?? 0,
    createdAt: (j['created_at'] as num?)?.toInt() ?? 0,
  );
}
