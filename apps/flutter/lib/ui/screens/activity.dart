// AC-3/AC-4: the activity feed (after ActivityScreen.tsx) for everything or one project, and the
// task detail's comments-and-activity section (after CommentSection.tsx).

import 'package:material_ui/material_ui.dart';

import '../../core/activity.dart';
import '../../core/format.dart';
import '../../core/zoned_time.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../nav.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../../core/strings.dart';

Map<String, String> get _groupLabels => {
  'status': tr('Completions'),
  'dates': tr('Dates'),
  'edits': tr('Edits'),
  'move': tr('Moves'),
  'lifecycle': tr('Created & deleted'),
  'projects': tr('Projects & sections'),
  'comments': tr('Comments'),
};

String actorName(AppStore store, String id) =>
    id == store.actor || id == 'local'
    ? tr('You')
    : store.memberName(id) ?? tr('Someone');

/// What [a] did, as a sentence after the actor's name. [inTask] words it for the task's own page.
String describeActivity(AppStore store, Activity a, {bool inTask = false}) {
  final task = a.taskId.isEmpty ? null : store.task(a.taskId);
  final name = inTask
      ? tr('this task')
      : (task == null ? tr('a task') : '“${task.title}”');
  String date(String? v) {
    final ms = int.tryParse(v ?? '');
    return ms == null ? '' : formatDue(ms);
  }

  String place(String? v) {
    final p = decodePlace(v);
    if (p == null || p.projectId == null) return tr('Inbox');
    final proj = store.project(p.projectId)?.name ?? tr('a project');
    final sec = p.sectionId == null
        ? null
        : store.sections.where((s) => s.id == p.sectionId).firstOrNull?.name;
    return sec == null ? proj : '$proj / $sec';
  }

  final v = {'task': name, 'from': a.from ?? '', 'to': a.to ?? ''};
  return switch (a.kind) {
    'status' =>
      a.to == 'completed'
          ? tr('completed {{task}}', v)
          : tr('reopened {{task}}', v),
    'due' =>
      a.to == null
          ? tr('cleared the due date of {{task}}', v)
          : tr('set the due date of {{task}} to {{date}}', {
              ...v,
              'date': date(a.to),
            }),
    'start' =>
      a.to == null
          ? tr('cleared the start date of {{task}}', v)
          : tr('set the start date of {{task}} to {{date}}', {
              ...v,
              'date': date(a.to),
            }),
    'priority' => tr('set the priority of {{task}} to {{priority}}', {
      ...v,
      'priority': a.to == '4' ? tr('none') : 'P${a.to}',
    }),
    'labels' => () {
      final names = [
        for (final id in decodeLabels(a.to)) store.label(id)?.name ?? '?',
      ];
      return tr('changed the labels of {{task}} to {{labels}}', {
        ...v,
        'labels': names.isEmpty ? tr('no labels') : names.join(', '),
      });
    }(),
    'title' => tr('renamed “{{from}}” to “{{to}}”', v),
    'description' => tr('edited the description of {{task}}', v),
    'move' => tr('moved {{task}} to {{place}}', {...v, 'place': place(a.to)}),
    'created' => tr('created {{task}}', v),
    'deleted' => tr('deleted {{task}}', v),
    'restored' => tr('restored {{task}}', v),
    'project_renamed' => tr('renamed the project “{{from}}” to “{{to}}”', v),
    'project_archived' => tr('archived the project “{{to}}”', v),
    'project_unarchived' => tr('unarchived the project “{{to}}”', v),
    'project_deleted' => tr('deleted the project “{{to}}”', v),
    'project_restored' => tr('restored the project “{{to}}”', v),
    'section_renamed' => tr('renamed the section “{{from}}” to “{{to}}”', v),
    'section_archived' => tr('archived the section “{{to}}”', v),
    'section_unarchived' => tr('unarchived the section “{{to}}”', v),
    'section_deleted' => tr('deleted the section “{{to}}”', v),
    'section_restored' => tr('restored the section “{{to}}”', v),
    _ => a.kind,
  };
}

String _when(int at, int now) {
  final day = startOfDay(at), today = startOfDay(now);
  final time = formatTime(at);
  if (day == today) return '${tr('Today')} $time';
  if (day == addDays(today, -1)) return '${tr('Yesterday')} $time';
  return '${formatDateLong(at)} $time';
}

class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key, this.projectId});

  /// Only this project's tasks and events; null is everything.
  final String? projectId;
  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  static const _page = 50;
  int _shown = _page;
  String? _group;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final project = widget.projectId == null
        ? null
        : store.project(widget.projectId);
    final scope = widget.projectId == null
        ? null
        : (
            taskIds: {
              for (final t in store.tasks)
                if (t.projectId == widget.projectId) t.id,
            },
            projectIds: {widget.projectId!},
          );
    final feed = buildActivityFeed(
      activities: store.activities,
      comments: store.comments,
      scope: scope,
      groups: _group == null ? null : {_group!},
      limit: _shown,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: project == null
              ? tr('Activity')
              : '${tr('Activity')} · ${project.name}',
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
            children: [
              ContentWidth(
                maxWidth: 720,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          label: Text(tr('All kinds')),
                          selected: _group == null,
                          onSelected: (_) => setState(() => _group = null),
                        ),
                        for (final e in _groupLabels.entries)
                          ChoiceChip(
                            label: Text(e.value),
                            selected: _group == e.key,
                            onSelected: (_) => setState(() => _group = e.key),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (feed.items.isEmpty)
                      EmptyState(
                        icon: Icons.history,
                        title: _group == null
                            ? tr('No activity yet.')
                            : tr('No activity matches these filters.'),
                        message: '',
                      ),
                    for (final i in feed.items) _FeedRow(item: i),
                    if (feed.hasMore)
                      Center(
                        child: TextButton(
                          onPressed: () => setState(() => _shown += _page),
                          child: Text(tr('Load more')),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FeedRow extends StatelessWidget {
  const _FeedRow({required this.item, this.inTask = false});
  final FeedItem item;
  final bool inTask;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final a = item.activity;
    final cm = item.comment;
    final taskId = a?.taskId ?? cm!.taskId;
    final task = taskId.isEmpty ? null : store.task(taskId);
    final who = actorName(store, item.actorId);
    final sentence = a != null
        ? describeActivity(store, a, inTask: inTask)
        : inTask
        ? tr('commented')
        : tr('commented on {{task}}', {
            'task': task == null ? tr('a task') : '“${task.title}”',
          });
    return InkWell(
      key: ValueKey('feed-${item.id}'),
      onTap: inTask || task == null || task.deletedAt != null
          ? null
          : () => Nav.of(context).openTask(task),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              cm != null ? Icons.chat_bubble_outline : _icon(a!.kind),
              size: 17,
              color: c.faint,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '$who ',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        TextSpan(text: sentence),
                      ],
                    ),
                  ),
                  if (cm != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(cm.body, style: TextStyle(color: c.text)),
                    ),
                  Text(
                    _when(item.at, store.now),
                    style: TextStyle(color: c.faint, fontSize: 12),
                  ),
                ],
              ),
            ),
            if (cm != null &&
                inTask &&
                (cm.authorId == store.actor || cm.authorId == 'local'))
              IconBtn(
                icon: Icons.delete_outline,
                size: 16,
                tooltip: tr('Delete comment'),
                onTap: () {
                  store.deleteComment(cm);
                  toast(
                    context,
                    tr('Comment deleted'),
                    action: tr('Undo'),
                    onAction: () => store.deleteComment(cm, deleted: false),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  IconData _icon(String kind) => switch (activityGroup(kind)) {
    'status' => Icons.check_circle_outline,
    'dates' => Icons.event_outlined,
    'edits' => Icons.edit_outlined,
    'move' => Icons.drive_file_move_outline,
    'lifecycle' => Icons.add_circle_outline,
    _ => Icons.folder_outlined,
  };
}

/// AC-2: the task detail's comments and activity, oldest first, with a box to comment.
class TaskActivitySection extends StatefulWidget {
  const TaskActivitySection({super.key, required this.task});
  final Task task;
  @override
  State<TaskActivitySection> createState() => _TaskActivitySectionState();
}

class _TaskActivitySectionState extends State<TaskActivitySection> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _post() {
    final body = _ctrl.text.trim();
    if (body.isEmpty) return;
    context.readStore.addComment(widget.task, body);
    _ctrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final feed = buildActivityFeed(
      activities: store.activities,
      comments: store.comments,
      scope: (taskIds: {widget.task.id}, projectIds: const <String>{}),
    ).items.reversed.toList();
    return Column(
      key: const ValueKey('task-activity'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('Activity'), style: TextStyle(color: c.muted, fontSize: 13)),
        const SizedBox(height: 6),
        if (feed.isEmpty)
          Text(
            tr('No activity yet.'),
            style: TextStyle(color: c.faint, fontSize: 13),
          ),
        for (final i in feed) _FeedRow(item: i, inTask: true),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('comment-field'),
                controller: _ctrl,
                minLines: 1,
                maxLines: 5,
                decoration: InputDecoration(
                  hintText: tr('Write a comment…'),
                  isDense: true,
                ),
                onSubmitted: (_) => _post(),
              ),
            ),
            const SizedBox(width: 6),
            IconBtn(
              icon: Icons.send,
              tooltip: tr('Post comment'),
              onTap: _post,
            ),
          ],
        ),
      ],
    );
  }
}
