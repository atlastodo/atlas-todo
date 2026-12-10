// Port of todo-core's activity.ts and activityFeed.ts (Atlas Todo, AGPL-3.0-only): `activity`
// entries record one change with its actor and time; the feed merges them with comments.

import 'dart:convert';

const taskActivityKinds = [
  'status',
  'due',
  'start',
  'assignee',
  'priority',
  'labels',
  'title',
  'description',
  'move',
  'created',
  'deleted',
  'restored',
];
const projectActivityKinds = [
  'project_renamed',
  'project_archived',
  'project_unarchived',
  'project_deleted',
  'project_restored',
  'section_renamed',
  'section_archived',
  'section_unarchived',
  'section_deleted',
  'section_restored',
  'member_invited',
  'member_joined',
  'member_removed',
];
final _kinds = {...taskActivityKinds, ...projectActivityKinds};
bool isActivityKind(Object? v) => v is String && _kinds.contains(v);

class Activity {
  Activity({
    required this.id,
    this.taskId = '',
    this.projectId,
    this.sectionId,
    required this.actorId,
    required this.kind,
    this.from,
    this.to,
    required this.createdAt,
    this.reverts,
  });
  final String id;

  /// Empty for a project, section or member event.
  final String taskId;
  final String? projectId, sectionId;
  final String actorId;
  final String kind;
  String? from, to;
  int createdAt;
  final String? reverts;

  Map<String, dynamic> toJson() => {
    'id': id,
    'task_id': taskId,
    'project_id': ?projectId,
    'section_id': ?sectionId,
    'actor_id': actorId,
    'kind': kind,
    'from': ?from,
    'to': ?to,
    'created_at': createdAt,
    'reverts': ?reverts,
  };

  /// Null for a kind this version does not know (a newer app's): it is left out.
  static Activity? fromJson(Map<String, dynamic> j) {
    if (!isActivityKind(j['kind'])) return null;
    String? s(Object? v) => v is String && v.isNotEmpty ? v : null;
    return Activity(
      id: j['id'] as String,
      taskId: j['task_id'] is String ? j['task_id'] as String : '',
      projectId: s(j['project_id']),
      sectionId: s(j['section_id']),
      actorId: j['actor_id'] is String ? j['actor_id'] as String : '',
      kind: j['kind'] as String,
      from: j['from'] is String ? j['from'] as String : null,
      to: j['to'] is String ? j['to'] as String : null,
      createdAt: (j['created_at'] as num?)?.toInt() ?? 0,
      reverts: s(j['reverts']),
    );
  }
}

/// Newest first; ties by id.
int compareNewestFirst(Activity a, Activity b) => b.createdAt != a.createdAt
    ? b.createdAt - a.createdAt
    : b.id.compareTo(a.id);

/// Title and description edits within this long of the actor's previous one extend that entry.
const activityMergeMs = 5 * 60 * 1000;

/// An actor reversing their own latest change to a field within this long takes that entry back.
const activityCancelMs = 60 * 1000;

const _merged = {'title', 'description'};

/// FNV-1a (32-bit) over the code points, as `#` and 8 hex digits.
String hashText(String text) {
  var h = 0x811c9dc5;
  for (final ch in text.runes) {
    h ^= ch;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return '#${h.toRadixString(16).padLeft(8, '0')}';
}

/// The field an entry changed, per target; entries sharing a key supersede each other.
String? activityKeyOf(
  String kind, {
  String taskId = '',
  String? projectId,
  String? sectionId,
}) => switch (kind) {
  'created' || 'deleted' || 'restored' => 'task:$taskId:trash',
  'project_renamed' => 'project:$projectId:name',
  'project_archived' || 'project_unarchived' => 'project:$projectId:archive',
  'project_deleted' || 'project_restored' => 'project:$projectId:trash',
  'section_renamed' => 'section:$sectionId:name',
  'section_archived' || 'section_unarchived' => 'section:$sectionId:archive',
  'section_deleted' || 'section_restored' => 'section:$sectionId:trash',
  'member_invited' || 'member_joined' || 'member_removed' => null,
  _ => taskId.isNotEmpty ? 'task:$taskId:$kind' : null,
};

String? _keyOf(Activity a) => activityKeyOf(
  a.kind,
  taskId: a.taskId,
  projectId: a.projectId,
  sectionId: a.sectionId,
);

/// Whether writing [kind] with [to] puts back what [prev] changed.
bool _reverses(Activity prev, String kind, String? to) => switch (kind) {
  'status' => prev.kind == 'status' && prev.to != to,
  'restored' => prev.kind == 'deleted',
  'project_restored' => prev.kind == 'project_deleted',
  'section_restored' => prev.kind == 'section_deleted',
  'project_archived' ||
  'project_unarchived' ||
  'section_archived' ||
  'section_unarchived' => prev.kind != kind,
  'created' || 'deleted' || 'project_deleted' || 'section_deleted' => false,
  'description' => prev.kind == kind && to == hashText(prev.from ?? ''),
  _ => prev.kind == kind && prev.from == to,
};

/// Appends (or merges into the actor's recent entry, or cancels it) one entry in [list]
/// (activity.ts `record`). Returns the entry written or extended, or null for a cancel.
Activity? recordActivity(
  List<Activity> list, {
  required String Function() newId,
  required String actorId,
  required String kind,
  String taskId = '',
  String? projectId,
  String? sectionId,
  String? from,
  String? to,
  required int now,
  bool merge = true,
}) {
  final key = activityKeyOf(
    kind,
    taskId: taskId,
    projectId: projectId,
    sectionId: sectionId,
  );
  Activity? ownRecent(int window) {
    Activity? latest;
    for (final a in list) {
      if (_keyOf(a) != key) continue;
      if (latest == null || compareNewestFirst(a, latest) < 0) latest = a;
    }
    if (latest == null || latest.actorId != actorId || latest.reverts != null) {
      return null;
    }
    if (now < latest.createdAt || now - latest.createdAt > window) return null;
    return latest;
  }

  if (key != null && merge && _merged.contains(kind)) {
    final prev = ownRecent(activityMergeMs);
    if (prev != null) {
      prev
        ..to = to
        ..createdAt = now;
      return prev;
    }
  }
  if (key != null && !_merged.contains(kind)) {
    final prev = ownRecent(activityCancelMs);
    if (prev != null && _reverses(prev, kind, to)) {
      list.remove(prev);
      return null;
    }
  }
  final a = Activity(
    id: newId(),
    taskId: taskId,
    projectId: projectId,
    sectionId: sectionId,
    actorId: actorId,
    kind: kind,
    from: from,
    to: to,
    createdAt: now,
  );
  list.add(a);
  return a;
}

/// `labels` values: the ids, sorted, as a JSON array.
String encodeLabels(Iterable<String> ids) => jsonEncode([...ids]..sort());
List<String> decodeLabels(String? v) {
  if (v == null || v.isEmpty) return const [];
  try {
    final p = jsonDecode(v);
    return p is List
        ? [
            for (final x in p)
              if (x is String) x,
          ]
        : const [];
  } on FormatException {
    return const [];
  }
}

/// `move` values: where the task was or went.
String encodePlace(String? projectId, String? sectionId) =>
    jsonEncode({'project_id': projectId, 'section_id': sectionId});
({String? projectId, String? sectionId})? decodePlace(String? v) {
  if (v == null || v.isEmpty) return null;
  try {
    final p = jsonDecode(v);
    if (p is! Map) return null;
    String? s(Object? x) => x is String && x.isNotEmpty ? x : null;
    return (projectId: s(p['project_id']), sectionId: s(p['section_id']));
  } on FormatException {
    return null;
  }
}

/// An edit that came back to where it started records nothing.
bool isNoOp(Activity a) => switch (a.kind) {
  'title' => a.from == a.to,
  'description' => hashText(a.from ?? '') == a.to,
  _ => false,
};

const activityGroups = [
  'status',
  'dates',
  'assignee',
  'edits',
  'move',
  'lifecycle',
  'projects',
  'members',
  'comments',
];

String activityGroup(String kind) => switch (kind) {
  'status' => 'status',
  'due' || 'start' => 'dates',
  'assignee' => 'assignee',
  'priority' || 'labels' || 'title' || 'description' => 'edits',
  'move' => 'move',
  'created' || 'deleted' || 'restored' => 'lifecycle',
  'member_invited' || 'member_joined' || 'member_removed' => 'members',
  _ => 'projects',
};

/// A `comment` on a task.
class TaskComment {
  TaskComment({
    required this.id,
    required this.taskId,
    required this.authorId,
    required this.body,
    required this.createdAt,
    this.editedAt,
    this.deletedAt,
  });
  final String id, taskId, authorId;
  String body;
  final int createdAt;
  int? editedAt, deletedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'task_id': taskId,
    'author_id': authorId,
    'body': body,
    'created_at': createdAt,
    'edited_at': editedAt,
    'deleted_at': ?deletedAt,
  };
  factory TaskComment.fromJson(Map<String, dynamic> j) => TaskComment(
    id: j['id'] as String,
    taskId: j['task_id'] is String ? j['task_id'] as String : '',
    authorId: j['author_id'] is String ? j['author_id'] as String : '',
    body: j['body'] is String ? j['body'] as String : '',
    createdAt: (j['created_at'] as num?)?.toInt() ?? 0,
    editedAt: (j['edited_at'] as num?)?.toInt(),
    deletedAt: (j['deleted_at'] as num?)?.toInt(),
  );
}

/// One row of a feed: an activity entry or a comment.
class FeedItem {
  FeedItem.activity(Activity this.activity)
    : comment = null,
      id = activity.id,
      at = activity.createdAt,
      actorId = activity.actorId;
  FeedItem.comment(TaskComment this.comment)
    : activity = null,
      id = comment.id,
      at = comment.createdAt,
      actorId = comment.authorId;
  final Activity? activity;
  final TaskComment? comment;
  final String id;
  final int at;
  final String actorId;
}

/// Newest first; `hasMore` when a further page exists (page with the last item's `at`).
({List<FeedItem> items, bool hasMore}) buildActivityFeed({
  required Iterable<Activity> activities,
  Iterable<TaskComment> comments = const [],
  ({Set<String> taskIds, Set<String> projectIds})? scope,
  Set<String>? people,
  Set<String>? groups,
  int? before,
  int? limit,
}) {
  bool keep(int at, String actor) =>
      (before == null || at < before) &&
      (people == null || people.contains(actor));
  bool inScope(Activity a) {
    if (scope == null) return true;
    if (a.taskId.isNotEmpty) return scope.taskIds.contains(a.taskId);
    return a.projectId != null && scope.projectIds.contains(a.projectId);
  }

  final items = <FeedItem>[
    for (final a in activities)
      if (!isNoOp(a) &&
          inScope(a) &&
          keep(a.createdAt, a.actorId) &&
          (groups == null || groups.contains(activityGroup(a.kind))))
        FeedItem.activity(a),
    if (groups == null || groups.contains('comments'))
      for (final c in comments)
        if (c.deletedAt == null &&
            (scope == null || scope.taskIds.contains(c.taskId)) &&
            keep(c.createdAt, c.authorId))
          FeedItem.comment(c),
  ];
  items.sort((a, b) => b.at != a.at ? b.at - a.at : b.id.compareTo(a.id));
  final n = limit ?? items.length;
  return (items: items.take(n).toList(), hasMore: items.length > n);
}

/// AC-4: the "delete my activity after" choices, in days; 0 keeps activity forever.
const activityRetentionChoices = [0, 30, 90, 365];

/// AC-4: the retention that applies: the stricter of the user's and the server's (0 = none).
int effectiveActivityRetention(int mine, int server) {
  if (mine <= 0) return server > 0 ? server : 0;
  if (server <= 0) return mine;
  return mine < server ? mine : server;
}

/// AC-4: the choices offered under a server limit: only stricter ones, and the server's own.
List<int> activityRetentionOptions(int server) => server <= 0
    ? activityRetentionChoices
    : [
        for (final d in activityRetentionChoices)
          if (d > 0 && d < server) d,
        server,
      ];
