// Habits (spec/habits.md H-1…H-9), after apps/mobile/src/screens/HabitsScreen.tsx,
// ui/HabitWeekStrip.tsx, ui/AddHabitSheet.tsx and screens/HabitDetailScreen.tsx. All schedule and
// streak maths is lib/core/habits.dart; this file only draws it.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/calendar.dart';
import '../../core/collate.dart';
import '../../core/format.dart';
import '../../core/habit_groups.dart';
import '../../core/habits.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../../core/haptics.dart';
import '../icons.dart';
import '../../core/strings.dart';
import '../widgets/hold_drag.dart';
import '../widgets/sheet.dart';

List<String> get _monthNames => monthsHeading;
List<String> get _weekdayShort => [
  tr('Sun'),
  tr('Mon'),
  tr('Tue'),
  tr('Wed'),
  tr('Thu'),
  tr('Fri'),
  tr('Sat'),
];

/// "4 days" for a daily habit, "2 periods" for the rest, like the original's streakDays/streakPeriods.
String streakLabel(Habit h, int n) => h.goal == HabitGoal.daily
    ? trn('{{count}} day', '{{count}} days', n)
    : trn('{{count}} period', '{{count}} periods', n);

String _stateLabel(CheckinState? s) => switch (s) {
  CheckinState.done => tr('done'),
  CheckinState.skip => tr('skipped'),
  null => tr('not recorded'),
};

/// Cycles [day] clear → done → skip → clear, with an Undo toast (H-5).
void cycleWithUndo(BuildContext context, Habit h, String day) {
  final store = context.readStore;
  final r = store.cycleCheckin(h, day);
  r.next == CheckinState.done ? Haptics.success() : Haptics.selection();
  final what = switch (r.next) {
    CheckinState.done => tr('Checked in {{name}}', {'name': h.name}),
    CheckinState.skip => tr('Skipped {{name}}', {'name': h.name}),
    null => tr('Cleared {{name}}', {'name': h.name}),
  };
  toast(
    context,
    what,
    action: tr('Undo'),
    onAction: () => store.setCheckin(h, day, r.previous),
  );
}

class HabitsScreen extends StatefulWidget {
  const HabitsScreen({super.key});
  @override
  State<HabitsScreen> createState() => _HabitsScreenState();
}

class _HabitsScreenState extends State<HabitsScreen> {
  bool _yesterday = false;
  bool _dueOnly = true;
  bool _showArchived = false;
  final _collapsed = <String>{};

  Future<void> _newGroup() async {
    final store = context.readStore;
    final name = await promptText(
      context,
      title: tr('New group'),
      hint: tr('Group name'),
      action: tr('Add'),
    );
    if (name != null && name.trim().isNotEmpty) {
      store.addHabitGroup(
        name.trim(),
        projectColors[store.habits.length % projectColors.length],
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final wso = store.prefs.weekStartsOn;
    final today = store.todayKey;
    final shown = _yesterday ? shiftDateKey(today, -1) : today;
    final shownMs = dateKeyToMs(shown);
    final hidden = hiddenHabitIds(store.habits);
    final live = store.habits.where((h) => !hidden.contains(h.id)).toList();
    final plain = live.where((h) => !h.isGroup).toList();
    bool due(Habit h) => isActiveToday(h, store.statesOf(h), shownMs, wso);

    // H-1 "Due": habits in play on the shown day. A routine shows when a member is in play, or when it
    // is empty, so it can still be filled.
    final dueIds = {
      for (final h in plain)
        if (due(h)) h.id,
    };
    bool shownInDue(Habit h) => h.isGroup
        ? (habitGroupMembers(live, h.id).isEmpty ||
              habitGroupMembers(live, h.id).any((m) => dueIds.contains(m.id)))
        : dueIds.contains(h.id);
    final listed = _dueOnly ? live.where(shownInDue).toList() : live;
    final rows = flattenHabitGroups(listed, (id) => !_collapsed.contains(id));
    final offToday = plain.length - dueIds.length;
    final archived = store.habits.where((h) => h.archivedAt != null).toList();

    Widget row(HabitListRow r) => switch (r) {
      GroupRow(:final group, :final memberCount, :final expanded) => _GroupCard(
        key: ValueKey(group.id),
        group: group,
        memberCount: memberCount,
        expanded: expanded,
        onToggle: () => setState(
          () =>
              expanded ? _collapsed.add(group.id) : _collapsed.remove(group.id),
        ),
      ),
      HabitRow(:final habit, :final depth) when depth == 0 => KeyedSubtree(
        key: ValueKey(habit.id),
        child: _HabitCard(
          habit: habit,
          shown: shown,
          today: today,
          yesterday: _yesterday,
        ),
      ),
      // H-16: a member keeps its width, marked by a bar in its routine's colour.
      HabitRow(:final habit) => Stack(
        key: ValueKey(habit.id),
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 14),
            child: _HabitCard(
              habit: habit,
              shown: shown,
              today: today,
              yesterday: _yesterday,
            ),
          ),
          Positioned(
            left: 4,
            top: 4,
            bottom: 4,
            width: 4,
            child: DecoratedBox(
              key: ValueKey('routine-bar-${habit.id}'),
              decoration: BoxDecoration(
                color: hex(
                  store.habits
                          .where((g) => g.id == habit.parentId)
                          .firstOrNull
                          ?.color ??
                      habit.color,
                ),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ],
      ),
    };

    // As high as the taller one, when a label wraps.
    final buttons = IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: DashedAddButton(
              label: tr('Add habit'),
              onTap: () => showHabitEditor(context),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: DashedAddButton(
              label: tr('New group'),
              icon: Icons.create_new_folder_outlined,
              onTap: _newGroup,
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: tr('Habits'),
          subtitle: _yesterday
              ? tr('Yesterday, {{date}}', {
                  'date': formatDayHeadingShort(shownMs),
                })
              : formatDayHeadingShort(shownMs),
          // Phones have the Add habit button right under the toggles; a second + would be noise.
          actions: [
            if (!isPhone(context))
              IconBtn(
                icon: Icons.add,
                tooltip: tr('Add habit'),
                onTap: () => showHabitEditor(context),
              ),
          ],
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
            children: [
              ContentWidth(
                maxWidth: 820,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Full-width, stacked, as in the original.
                    Segmented<bool>(
                      expand: true,
                      value: _yesterday,
                      options: [(false, tr('Today')), (true, tr('Yesterday'))],
                      onChanged: (v) => setState(() => _yesterday = v),
                    ),
                    const SizedBox(height: 8),
                    Segmented<bool>(
                      expand: true,
                      value: _dueOnly,
                      options: [(true, tr('Due')), (false, tr('All'))],
                      onChanged: (v) => setState(() => _dueOnly = v),
                    ),
                    const SizedBox(height: 12),
                    buttons,
                    const SizedBox(height: 10),
                    if (live.isEmpty)
                      EmptyState(
                        icon: Icons.local_fire_department_outlined,
                        title: tr('No habits yet'),
                        message: tr(
                          'Add one to start a streak. Check in from the list, or back-fill the last week.',
                        ),
                      )
                    else if (rows.isEmpty)
                      Column(
                        children: [
                          EmptyState(
                            icon: Icons.check_circle_outline,
                            title: _yesterday
                                ? tr('No habits were due yesterday')
                                : tr('No habits due today'),
                          ),
                          TextButton(
                            onPressed: () => setState(() => _dueOnly = false),
                            child: Text(tr('Show all habits')),
                          ),
                        ],
                      )
                    else if (_dueOnly)
                      for (final r in rows)
                        isPhone(context)
                            ? GestureDetector(
                                onLongPressStart: (_) {
                                  Haptics.impact();
                                  _showHabitRowActionSheet(context, r);
                                },
                                child: row(r),
                              )
                            : row(r)
                    else
                      // H-6: reorder by long-press drag in "All", among siblings (a member within its routine).
                      ReorderableListView(
                        shrinkWrap: true,
                        buildDefaultDragHandles: false,
                        physics: const NeverScrollableScrollPhysics(),
                        proxyDecorator: (child, _, _) => Material(
                          color: Colors.transparent,
                          elevation: 6,
                          child: child,
                        ),
                        onReorderItem: (from, to) {
                          final moving = switch (rows[from]) {
                            GroupRow(:final group) => group,
                            HabitRow(:final habit) => habit,
                          };
                          final target = switch (rows[to]) {
                            GroupRow(:final group) => group,
                            HabitRow(:final habit) => habit,
                          };
                          var siblings = habitSiblings(live, moving);
                          var at = siblings.indexOf(target);
                          if (at < 0) {
                            // H-15: across a routine's edge a habit joins the routine it lands in, or
                            // leaves its routine for the top level. Routines never nest.
                            if (moving.isGroup) return;
                            final into = target.isGroup
                                ? null
                                : target.parentId;
                            if (into == moving.parentId ||
                                !store.moveHabit(moving, into)) {
                              return;
                            }
                            final now = store.habits
                                .where(
                                  (h) =>
                                      !hiddenHabitIds(store.habits)
                                          .contains(h.id),
                                )
                                .toList();
                            siblings = habitSiblings(now, moving);
                            at = siblings.indexOf(target);
                            if (at < 0) return;
                            toast(
                              context,
                              into == null
                                  ? tr('Took {{name}} out of its routine', {
                                      'name': moving.name,
                                    })
                                  : tr('Moved {{name}} into {{routine}}', {
                                      'name': moving.name,
                                      'routine': store.habits
                                          .firstWhere((g) => g.id == into)
                                          .name,
                                    }),
                            );
                          }
                          siblings
                            ..remove(moving)
                            ..insert(at, moving);
                          store.reorderHabits(siblings);
                        },
                        children: [
                          for (var i = 0; i < rows.length; i++)
                            if (isPhone(context))
                              TwoStageReorderableDragListener(
                                key: ValueKey(rows[i].key),
                                index: i,
                                borderRadius: BorderRadius.circular(14),
                                onHoldMenu: (_) {
                                  Haptics.impact();
                                  _showHabitRowActionSheet(context, rows[i]);
                                },
                                child: row(rows[i]),
                              )
                            else
                              ReorderableDelayedDragStartListener(
                                key: ValueKey(rows[i].key),
                                index: i,
                                child: row(rows[i]),
                              ),
                        ],
                      ),
                    if (_dueOnly && offToday > 0 && rows.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2, bottom: 6),
                        child: Text(
                          _yesterday
                              ? trn(
                                  "{{count}} habit isn't scheduled yesterday.",
                                  "{{count}} habits aren't scheduled yesterday.",
                                  offToday,
                                )
                              : trn(
                                  "{{count}} habit isn't scheduled today.",
                                  "{{count}} habits aren't scheduled today.",
                                  offToday,
                                ),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: c.faint, fontSize: 13),
                        ),
                      ),
                    const SizedBox(height: 10),
                    const _Legend(),
                    if (archived.isNotEmpty && !_dueOnly) ...[
                      const SizedBox(height: 20),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          alignment: Alignment.centerLeft,
                          foregroundColor: c.muted,
                        ),
                        onPressed: () =>
                            setState(() => _showArchived = !_showArchived),
                        icon: Icon(
                          _showArchived ? Icons.expand_less : Icons.expand_more,
                          size: 18,
                        ),
                        label: Text(
                          tr('Archived ({{count}})', {
                            'count': archived.length,
                          }),
                        ),
                      ),
                      if (_showArchived)
                        for (final h in archived)
                          ListTile(
                            dense: true,
                            leading: Icon(
                              iconFor(h.icon),
                              color: hex(h.color).withValues(alpha: 0.5),
                            ),
                            title: Text(
                              h.name,
                              style: TextStyle(color: c.faint),
                            ),
                            trailing: TextButton(
                              onPressed: () => store.archiveHabit(h, false),
                              child: Text(tr('Unarchive')),
                            ),
                          ),
                    ],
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

/// A routine's header row (H-10): its name, its combined streak, and today across its members.
class _GroupCard extends StatelessWidget {
  const _GroupCard({
    super.key,
    required this.group,
    required this.memberCount,
    required this.expanded,
    required this.onToggle,
  });
  final Habit group;
  final int memberCount;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final g = group;
    final wso = store.prefs.weekStartsOn;
    final members = store.groupMembers(g);
    final streak = habitGroupStreak(members, store.now, wso);
    final today = habitGroupToday(members, store.now, wso);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 8, 4, 8),
        decoration: BoxDecoration(
          color: c.raised,
          border: Border.all(color: c.border),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            IconBtn(
              icon: expanded ? Icons.expand_more : Icons.chevron_right,
              tooltip: expanded
                  ? tr('Collapse {{name}}', {'name': g.name})
                  : tr('Expand {{name}}', {'name': g.name}),
              onTap: onToggle,
            ),
            Icon(iconFor(g.icon), size: 18, color: hex(g.color)),
            const SizedBox(width: 8),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => openHabit(context, g),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      g.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Wrap(
                      spacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.local_fire_department,
                              size: 15,
                              color: Color(0xFFF97316),
                            ),
                            const SizedBox(width: 3),
                            Text(
                              trn('{{count}} day', '{{count}} days', streak),
                              style: TextStyle(fontSize: 12.5, color: c.muted),
                            ),
                          ],
                        ),
                        Text(
                          memberCount == 0
                              ? tr('No habits yet')
                              : today == null || today.due == 0
                              ? tr('Nothing due today')
                              : tr('{{done}} of {{due}} today', {
                                  'done': today.done,
                                  'due': today.due,
                                }),
                          style: TextStyle(fontSize: 12.5, color: c.muted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (isPhone(context))
              IconBtn(
                tooltip: tr('Actions for {{name}}', {'name': g.name}),
                icon: Icons.more_vert,
                color: c.faint,
                onTap: () => _showGroupActionSheet(context, g),
              )
            else
              MenuBtn<String>(
                tooltip: tr('Actions for {{name}}', {'name': g.name}),
                icon: Icons.more_vert,
                color: c.faint,
                onSelected: (v) => _runGroupAction(context, g, v),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'add',
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.add),
                      title: Text(tr('Add habit to group')),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'rename',
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.edit_outlined),
                      title: Text(tr('Rename')),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'archive',
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.archive_outlined),
                      title: Text(tr('Archive')),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.delete_outline),
                      title: Text(tr('Delete')),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showHabitRowActionSheet(BuildContext context, HabitListRow r) =>
    switch (r) {
      GroupRow(:final group) => _showGroupActionSheet(context, group),
      HabitRow(:final habit) => _showHabitActionSheet(context, habit),
    };

Future<void> _showGroupActionSheet(BuildContext context, Habit g) async {
  final v = await showActionSheet<String>(
    context,
    key: const ValueKey('habit-action-sheet'),
    title: g.name,
    groups: [
      SheetActionGroup(
        actions: [
          SheetAction('add', Icons.add, tr('Add habit to group')),
          SheetAction('rename', Icons.edit_outlined, tr('Rename')),
        ],
      ),
      SheetActionGroup(
        actions: [
          SheetAction('archive', Icons.archive_outlined, tr('Archive')),
          SheetAction(
            'delete',
            Icons.delete_outline,
            tr('Delete'),
            danger: true,
          ),
        ],
      ),
    ],
  );
  if (v != null && context.mounted) await _runGroupAction(context, g, v);
}

Future<void> _runGroupAction(BuildContext context, Habit g, String v) async {
  final store = context.readStore;
  switch (v) {
    case 'add':
      showHabitEditor(context, groupId: g.id);
    case 'rename':
      final name = await promptText(
        context,
        title: tr('Rename group'),
        initial: g.name,
      );
      if (name != null && name.trim().isNotEmpty) {
        store.updateHabit(g, (x) => x.name = name.trim());
      }
    case 'archive':
      store.archiveHabit(g, true);
      if (context.mounted) {
        toast(
          context,
          tr('Archived {{name}}', {'name': g.name}),
          action: tr('Undo'),
          onAction: () => store.archiveHabit(g, false),
        );
      }
    case 'delete':
      store.deleteHabit(g);
      if (context.mounted) {
        toast(
          context,
          tr('Deleted {{name}}', {'name': g.name}),
          action: tr('Undo'),
          onAction: () => store.restoreItem(TrashKind.habit, g.id),
        );
      }
  }
}

Future<void> _showHabitActionSheet(BuildContext context, Habit h) async {
  final store = context.readStore;
  final inGroup =
      h.parentId != null &&
      store.habits.any((g) => g.id == h.parentId && g.isGroup);
  final v = await showActionSheet<String>(
    context,
    key: const ValueKey('habit-action-sheet'),
    title: h.name,
    groups: [
      SheetActionGroup(
        actions: [
          SheetAction('edit', Icons.edit_outlined, tr('Edit')),
          if (inGroup)
            SheetAction(
              'ungroup',
              Icons.drive_file_move_rtl_outlined,
              tr('Remove from group'),
            )
          else
            SheetAction(
              'group',
              Icons.drive_file_move_outlined,
              tr('Move to group'),
            ),
        ],
      ),
      SheetActionGroup(
        actions: [
          SheetAction('archive', Icons.archive_outlined, tr('Archive')),
          SheetAction(
            'delete',
            Icons.delete_outline,
            tr('Delete'),
            danger: true,
          ),
        ],
      ),
    ],
  );
  if (v != null && context.mounted) await _runHabitAction(context, h, v);
}

Future<void> _runHabitAction(BuildContext context, Habit h, String v) async {
  final store = context.readStore;
  switch (v) {
    case 'edit':
      showHabitEditor(context, habit: h);
    case 'group':
      await _moveHabitToGroup(context, h);
    case 'ungroup':
      store.moveHabit(h, null);
    case 'archive':
      store.archiveHabit(h, true);
      toast(
        context,
        tr('Archived {{name}}', {'name': h.name}),
        action: tr('Undo'),
        onAction: () => store.archiveHabit(h, false),
      );
    case 'delete':
      if (await confirm(
        context,
        title: tr('Delete “{{name}}”?', {'name': h.name}),
        message: tr('Its check-ins and streaks are deleted too.'),
      )) {
        store.deleteHabit(h);
      }
  }
}

Future<void> _moveHabitToGroup(BuildContext context, Habit habit) async {
  final store = context.readStore;
  final groups = store.activeHabits.where((g) => g.isGroup).toList();
  final target = isPhone(context) && groups.isNotEmpty
      ? await showActionSheet<String>(
          context,
          title: tr('Move “{{name}}” to', {'name': habit.name}),
          actions: [
            for (final g in groups)
              SheetAction(g.id, iconFor(g.icon), g.name, color: hex(g.color)),
          ],
        )
      : await showDialog<String>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: Text(tr('Move “{{name}}” to', {'name': habit.name})),
            children: [
              if (groups.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(tr('No groups yet. Make one with New group.')),
                ),
              for (final g in groups)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, g.id),
                  child: Row(
                    children: [
                      Icon(iconFor(g.icon), color: hex(g.color), size: 18),
                      const SizedBox(width: 10),
                      Text(g.name),
                    ],
                  ),
                ),
            ],
          ),
        );
  if (target != null) store.moveHabit(habit, target);
}

class _HabitCard extends StatefulWidget {
  const _HabitCard({
    required this.habit,
    required this.shown,
    required this.today,
    required this.yesterday,
  });
  final Habit habit;
  final String shown;
  final String today;
  final bool yesterday;

  @override
  State<_HabitCard> createState() => _HabitCardState();
}

class _HabitCardState extends State<_HabitCard> {
  bool _steps = false;

  Habit get habit => widget.habit;
  String get shown => widget.shown;
  String get today => widget.today;
  bool get yesterday => widget.yesterday;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final h = habit;
    final wso = store.prefs.weekStartsOn;
    final states = store.statesOf(h);
    final color = hex(h.color);
    final shownState = states[shown];
    final streak = currentStreak(h, states, dateKeyToMs(today), wso);
    final period = currentPeriod(h, states, dateKeyToMs(shown), wso);

    // N-22: a button that says whether the day is done.
    final check = TapTarget(
      label: yesterday
          ? tr('Mark {{name}} done yesterday', {'name': h.name})
          : tr('Mark {{name}} done today', {'name': h.name}),
      checked: shownState == CheckinState.done,
      onTap: () => cycleWithUndo(context, h, shown),
      builder: (_, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: shownState == CheckinState.done ? color : null,
          border: Border.all(
            color: shownState == null && !focused
                ? color.withValues(alpha: 0.55)
                : color,
            width: focused ? 3.5 : 2,
          ),
        ),
        child: switch (shownState) {
          CheckinState.done => const Icon(
            Icons.check,
            color: Colors.white,
            size: 22,
          ),
          CheckinState.skip => Icon(Icons.redo, color: color, size: 18),
          null => null,
        },
      ),
    );

    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(iconFor(h.icon), size: 15, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                h.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.local_fire_department,
                  size: 15,
                  color: Color(0xFFF97316),
                ),
                const SizedBox(width: 3),
                Flexible(
                  child: Text(
                    streakLabel(h, streak),
                    style: TextStyle(fontSize: 12.5, color: c.muted),
                  ),
                ),
              ],
            ),
            if (period != null && period.target > 0)
              Text(
                tr('{{done}} of {{target}}', {
                  'done': period.done,
                  'target': period.target,
                }),
                style: TextStyle(fontSize: 12.5, color: c.muted),
              ),
          ],
        ),
      ],
    );

    final menu = isPhone(context)
        ? IconBtn(
            tooltip: tr('Actions for {{name}}', {'name': h.name}),
            icon: Icons.more_vert,
            color: c.faint,
            onTap: () => _showHabitActionSheet(context, h),
          )
        : MenuBtn<String>(
            tooltip: tr('Actions for {{name}}', {'name': h.name}),
            icon: Icons.more_vert,
            color: c.faint,
            onSelected: (v) => _runHabitAction(context, h, v),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'edit',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.edit_outlined),
                  title: Text(tr('Edit')),
                ),
              ),
              if (h.parentId != null &&
                  store.habits.any((g) => g.id == h.parentId && g.isGroup))
                PopupMenuItem(
                  value: 'ungroup',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.drive_file_move_rtl_outlined),
                    title: Text(tr('Remove from group')),
                  ),
                )
              else
                PopupMenuItem(
                  value: 'group',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.drive_file_move_outlined),
                    title: Text(tr('Move to group')),
                  ),
                ),
              PopupMenuItem(
                value: 'archive',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.archive_outlined),
                  title: Text(tr('Archive')),
                ),
              ),
              PopupMenuItem(
                value: 'delete',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.delete_outline),
                  title: Text(tr('Delete')),
                ),
              ),
            ],
          );

    final stepsToggle = h.steps.isEmpty
        ? null
        : IconBtn(
            icon: _steps ? Icons.checklist : Icons.checklist_outlined,
            size: 19,
            color: _steps ? c.accentText : c.faint,
            tooltip: _steps
                ? tr('Hide steps for {{name}}', {'name': h.name})
                : tr('Show steps for {{name}}', {'name': h.name}),
            onTap: () => setState(() => _steps = !_steps),
          );
    final stepsList = !_steps || h.steps.isEmpty
        ? null
        : Padding(
            padding: const EdgeInsets.only(left: 54, top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < h.steps.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      '${i + 1}. ${h.steps[i]}',
                      style: TextStyle(color: c.muted, fontSize: 13.5),
                    ),
                  ),
              ],
            ),
          );

    // N-15: seven fixed circles; where they do not fit (large text, a narrow card) they shrink.
    final strip = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: _WeekStrip(habit: h, states: states, shown: shown, today: today),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Hover(
        cursor: SystemMouseCursors.click,
        builder: (_, hovered) => GestureDetector(
          onTap: () => openHabit(context, h),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
            decoration: BoxDecoration(
              color: hovered ? c.hover : c.surface,
              border: Border.all(color: c.border),
              borderRadius: BorderRadius.circular(14),
            ),
            child: LayoutBuilder(
              builder: (context, box) {
                // Wide cards put the strip beside the name, like the original's STRIP_INLINE_MIN_WIDTH.
                if (box.maxWidth >= 600) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          check,
                          const SizedBox(width: 14),
                          Expanded(child: title),
                          ?stepsToggle,
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: box.maxWidth / 2,
                            ),
                            child: strip,
                          ),
                          menu,
                        ],
                      ),
                      ?stepsList,
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        check,
                        const SizedBox(width: 14),
                        Expanded(child: title),
                        ?stepsToggle,
                        menu,
                      ],
                    ),
                    ?stepsList,
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: strip,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The last seven days ending on the shown day (H-4).
class _WeekStrip extends StatelessWidget {
  const _WeekStrip({
    required this.habit,
    required this.states,
    required this.shown,
    required this.today,
  });
  final Habit habit;
  final CheckinStates states;
  final String shown;
  final String today;

  @override
  Widget build(BuildContext context) {
    final wso = context.store.prefs.weekStartsOn;
    final days = [for (var i = 6; i >= 0; i--) shiftDateKey(shown, -i)];
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (final d in days)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _weekdayShort[weekdayOfKey(d)],
                  style: TextStyle(
                    fontSize: 11,
                    color: d == shown ? context.c.accentText : context.c.faint,
                    fontWeight: d == shown ? FontWeight.w700 : null,
                  ),
                ),
                const SizedBox(height: 4),
                DayCircle(
                  habit: habit,
                  day: d,
                  state: dayStateOn(habit, states, d, shown, wso),
                  isToday: d == today,
                  label: '$d: ${_stateLabel(states[d])}',
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// One day of a habit, in the strip and the detail calendar. Tapping cycles it (H-5).
class DayCircle extends StatelessWidget {
  const DayCircle({
    super.key,
    required this.habit,
    required this.day,
    required this.state,
    required this.isToday,
    required this.label,
    this.size = 30,
    this.dim = false,
  });
  final Habit habit;
  final String day;
  final DayState state;
  final bool isToday;
  final String label;
  final double size;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final color = hex(habit.color);
    final future = day.compareTo(context.store.todayKey) > 0;
    final (Color? fill, Color fg) = switch (state) {
      DayState.done => (color, Colors.white),
      DayState.missed => (c.selected, c.muted),
      _ => (null, state == DayState.off ? c.faint : c.text),
    };
    Widget circle = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fill,
        border: isToday
            ? Border.all(color: c.accent, width: 2)
            : state == DayState.open
            ? Border.all(color: c.border, width: 1.5)
            : null,
      ),
      child: Text(
        '${int.parse(day.substring(8))}',
        style: TextStyle(
          fontSize: size * 0.4,
          color: fg,
          fontWeight: state == DayState.done ? FontWeight.w600 : null,
        ),
      ),
    );
    if (state == DayState.skipped) {
      circle = CustomPaint(painter: _DashedCircle(color), child: circle);
    }
    return Semantics(
      container: true,
      label: label,
      button: !future,
      excludeSemantics: true,
      child: Opacity(
        opacity: dim || future ? 0.35 : 1,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: future ? null : () => cycleWithUndo(context, habit, day),
          child: MouseRegion(
            cursor: future ? MouseCursor.defer : SystemMouseCursors.click,
            child: circle,
          ),
        ),
      ),
    );
  }
}

class _DashedCircle extends CustomPainter {
  _DashedCircle(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final r = Rect.fromLTWH(1, 1, size.width - 2, size.height - 2);
    const dashes = 12;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(
        r,
        i * 2 * math.pi / dashes,
        math.pi / dashes,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DashedCircle old) => old.color != color;
}

/// H-7.
class _Legend extends StatelessWidget {
  const _Legend();
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget item(Widget dot, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        dot,
        const SizedBox(width: 6),
        Flexible(
          child: Text(label, style: TextStyle(fontSize: 12.5, color: c.muted)),
        ),
      ],
    );
    Widget circle({Color? fill, Border? border}) => Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fill,
        border: border,
      ),
    );
    return Wrap(
      spacing: 16,
      runSpacing: 8,
      children: [
        item(circle(fill: c.accent), tr('Done')),
        item(circle(fill: c.selected), tr('Missed')),
        item(
          SizedBox(
            width: 12,
            height: 12,
            child: CustomPaint(painter: _DashedCircle(c.muted)),
          ),
          tr('Skipped'),
        ),
        item(
          circle(border: Border.all(color: c.border, width: 1.5)),
          tr('Not done yet'),
        ),
        item(
          circle(border: Border.all(color: c.accent, width: 2)),
          tr('Today'),
        ),
      ],
    );
  }
}

// ─── Add / edit (H-8) ────────────────────────────────────────────────────────

Future<void> showHabitEditor(
  BuildContext context, {
  Habit? habit,
  String? groupId,
}) => openOnce(context, 'habit-editor', () {
  final wide = !isPhone(context);
  if (wide) {
    return showDialog(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: HabitEditor(habit: habit, groupId: groupId),
        ),
      ),
    );
  }
  return showSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: HabitEditor(habit: habit, groupId: groupId),
    ),
  );
});

class HabitEditor extends StatefulWidget {
  const HabitEditor({super.key, this.habit, this.groupId});
  final Habit? habit;

  /// For a new habit: the routine it joins.
  final String? groupId;
  @override
  State<HabitEditor> createState() => _HabitEditorState();
}

class _HabitEditorState extends State<HabitEditor> {
  late final _name = TextEditingController(text: widget.habit?.name ?? '');
  late final _notes = TextEditingController(text: widget.habit?.notes ?? '');
  late final _steps = TextEditingController(
    text: widget.habit?.steps.join('\n') ?? '',
  );
  late String _color =
      widget.habit?.color ??
      projectColors[context.readStore.habits.length % projectColors.length];
  late String _icon = widget.habit?.icon ?? 'hash';
  late HabitGoal _goal = widget.habit?.goal ?? HabitGoal.daily;
  late final Set<int> _days = {...?widget.habit?.days};
  late int _weekly = widget.habit?.goal == HabitGoal.weekly
      ? widget.habit!.target
      : 3;
  late int _interval = widget.habit?.goal == HabitGoal.interval
      ? widget.habit!.target
      : 2;
  late String? _reminder = widget.habit?.reminderTime;

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    _steps.dispose();
    super.dispose();
  }

  bool get _valid => _name.text.trim().isNotEmpty;

  void _save() {
    if (!_valid) return;
    final store = context.readStore;
    final days = _days.toList()..sort();
    final target = switch (_goal) {
      HabitGoal.daily => 1,
      HabitGoal.weekly => _weekly,
      HabitGoal.interval => _interval,
    };
    final h = widget.habit;
    final steps = [
      for (final l in _steps.text.split('\n'))
        if (l.trim().isNotEmpty) l.trim(),
    ];
    if (h == null) {
      final added = store.addHabit(
        _name.text.trim(),
        _color,
        goal: _goal,
        days: _goal == HabitGoal.daily ? days : const [],
        target: target,
        notes: _notes.text.trim(),
        steps: steps,
      );
      if (_icon != added.icon || _reminder != null) {
        store.updateHabit(
          added,
          (x) => x
            ..icon = _icon
            ..reminderTime = _reminder,
        );
      }
      if (widget.groupId != null) store.moveHabit(added, widget.groupId);
    } else {
      store.updateHabit(h, (x) {
        x.name = _name.text.trim();
        x.color = _color;
        x.icon = _icon;
        x.notes = _notes.text.trim();
        x.steps = steps;
        x.reminderTime = _reminder;
      });
      store.setHabitGoal(
        h,
        goal: _goal,
        days: _goal == HabitGoal.daily ? days : const [],
        target: target,
      );
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final wso = context.store.prefs.weekStartsOn;
    Widget stepper(
      int value,
      int min,
      int max,
      ValueChanged<int> set,
      String unit,
    ) => Row(
      children: [
        IconBtn(
          icon: Icons.remove,
          tooltip: tr('Decrease'),
          onTap: value > min ? () => set(value - 1) : null,
        ),
        SizedBox(
          width: 36,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
        ),
        IconBtn(
          icon: Icons.add,
          tooltip: tr('Increase'),
          onTap: value < max ? () => set(value + 1) : null,
        ),
        const SizedBox(width: 8),
        Text(unit, style: TextStyle(color: c.muted)),
      ],
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.habit == null ? tr('New habit') : tr('Edit habit'),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            autofocus: widget.habit == null,
            decoration: InputDecoration(
              labelText: tr('Name'),
              hintText: tr('Meditate'),
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final col in projectColors)
                ColorSwatchButton(
                  color: hex(col),
                  name: colorName(col),
                  selected: col == _color,
                  onTap: () => setState(() => _color = col),
                ),
            ],
          ),
          const SizedBox(height: 14),
          IconChoice(
            value: _icon,
            color: hex(_color),
            onChanged: (v) => setState(() => _icon = v),
          ),
          const SizedBox(height: 20),
          Caps(tr('Goal'), color: c.faint),
          const SizedBox(height: 8),
          Segmented<HabitGoal>(
            value: _goal,
            options: [
              (HabitGoal.daily, tr('Daily')),
              (HabitGoal.weekly, tr('Weekly')),
              (HabitGoal.interval, tr('Every N days')),
            ],
            onChanged: (g) => setState(() => _goal = g),
          ),
          const SizedBox(height: 12),
          switch (_goal) {
            HabitGoal.daily => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < 7; i++)
                      Semantics(
                        label: tr('Toggle {{day}}', {
                          'day': _weekdayShort[(wso + i) % 7],
                        }),
                        excludeSemantics: true,
                        child: FilterChip(
                          label: Text(_weekdayShort[(wso + i) % 7]),
                          showCheckmark: false,
                          selected: _days.contains((wso + i) % 7),
                          onSelected: (on) => setState(
                            () => on
                                ? _days.add((wso + i) % 7)
                                : _days.remove((wso + i) % 7),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _days.isEmpty || _days.length == 7
                      ? tr('Every day')
                      : tr('Only on the chosen days'),
                  style: TextStyle(color: c.faint, fontSize: 12.5),
                ),
              ],
            ),
            HabitGoal.weekly => stepper(
              _weekly,
              1,
              7,
              (v) => setState(() => _weekly = v),
              tr('times a week'),
            ),
            HabitGoal.interval => stepper(
              _interval,
              2,
              30,
              (v) => setState(() => _interval = v),
              tr('days between'),
            ),
          },
          const SizedBox(height: 16),
          TextField(
            controller: _notes,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(
              labelText: tr('Notes'),
              hintText: tr('Why, when, how'),
            ),
          ),
          const SizedBox(height: 14),
          // HR-1
          Row(
            children: [
              Icon(Icons.notifications_none, size: 18, color: c.muted),
              const SizedBox(width: 8),
              Expanded(child: Text(tr('Daily reminder'))),
              TextButton(
                key: const ValueKey('habit-reminder'),
                onPressed: () async {
                  final parts = (_reminder ?? '09:00').split(':');
                  final t = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(
                      hour: int.parse(parts[0]),
                      minute: int.parse(parts[1]),
                    ),
                  );
                  if (t != null) {
                    setState(
                      () => _reminder =
                          '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}',
                    );
                  }
                },
                child: Text(_reminder ?? tr('Off')),
              ),
              if (_reminder != null)
                IconBtn(
                  icon: Icons.close,
                  size: 16,
                  tooltip: tr('No reminder'),
                  onTap: () => setState(() => _reminder = null),
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _steps,
            minLines: 2,
            maxLines: 8,
            decoration: InputDecoration(
              labelText: tr('Steps'),
              hintText: tr('One per line: cleanse, moisturize…'),
              helperText: tr('Shown as a checklist on the card'),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr('Cancel')),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _valid ? _save : null,
                child: Text(
                  widget.habit == null ? tr('Add habit') : tr('Save'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── Detail (H-9) ────────────────────────────────────────────────────────────

Future<void> openHabit(BuildContext context, Habit h) {
  final store = context.readStore;
  final nav = Navigator.of(context);
  // From the quick Habits dialog (H-12): close it, then show the habit.
  if (context.getInheritedWidgetOfExactType<_InHabitsDialog>() != null) {
    nav.pop();
  }
  return nav.push(
    MaterialPageRoute(
      builder: (_) => StoreScope(
        store: store,
        child: h.isGroup
            ? HabitGroupDetailScreen(groupId: h.id)
            : HabitDetailScreen(habitId: h.id),
      ),
    ),
  );
}

class _InHabitsDialog extends InheritedWidget {
  const _InHabitsDialog({required super.child});
  @override
  bool updateShouldNotify(_InHabitsDialog oldWidget) => false;
}

/// H-12: the full Habits screen over whatever is showing (the `h` key, or the add button's hold on
/// phones). Wide: a centred dialog; narrow: a tall sheet pulled down to close. Nothing while habits
/// are turned off.
Future<void> showHabitsDialog(BuildContext context) =>
    openOnce(context, 'habits', () async {
      final store = context.readStore;
      if (!store.prefs.habitsEnabled) return;
      final wide = !isPhone(context);
      const body = _InHabitsDialog(child: HabitsScreen());
      if (wide) {
        final size = MediaQuery.sizeOf(context);
        await showDialog<void>(
          context: context,
          builder: (ctx) => Dialog(
            key: const ValueKey('habits-dialog'),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: 760,
              height: size.height * 0.85,
              child: Stack(
                children: [
                  body,
                  Positioned(
                    top: 8,
                    right: 8,
                    child: IconBtn(
                      icon: Icons.close,
                      tooltip: tr('Close'),
                      onTap: () => Navigator.of(ctx).pop(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      } else {
        await showSheet<void>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          useSafeArea: true,
          builder: (ctx) => SizedBox(
            key: const ValueKey('habits-dialog'),
            height: MediaQuery.sizeOf(ctx).height * 0.9,
            child: body,
          ),
        );
      }
    });

class HabitDetailScreen extends StatefulWidget {
  const HabitDetailScreen({super.key, required this.habitId});
  final String habitId;
  @override
  State<HabitDetailScreen> createState() => _HabitDetailScreenState();
}

class _HabitDetailScreenState extends State<HabitDetailScreen> {
  late DateTime _month = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final h = store.habits.where((x) => x.id == widget.habitId).firstOrNull;
    if (h == null) return const Scaffold(body: SizedBox());
    final wso = store.prefs.weekStartsOn;
    final states = store.statesOf(h);
    final now = store.now;
    final today = store.todayKey;
    final from = math.min(
      h.createdAt,
      states.keys.isEmpty
          ? now
          : dateKeyToMs(
              states.keys.reduce((a, b) => a.compareTo(b) < 0 ? a : b),
            ),
    );
    final rate = completionRate(h, states, from, now, wso);
    final strength = strengthSeries(h, states, now - 90 * 86400000, now, wso);
    final next = nextDue(h, states, now, wso);

    Widget tile(String value, String label, IconData icon, Color color) =>
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            border: Border.all(color: c.border),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(height: 8),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(label, style: TextStyle(color: c.muted, fontSize: 12.5)),
            ],
          ),
        );

    final grid = monthGrid(_month.year, _month.month - 1, wso);
    final goalText = switch (h.goal) {
      HabitGoal.daily =>
        h.days.isEmpty || h.days.length == 7
            ? tr('Every day')
            : tr('On {{days}}', {
                'days': [for (final d in h.days) _weekdayShort[d]].join(', '),
              }),
      HabitGoal.weekly => trn(
        '{{count}} time a week',
        '{{count}} times a week',
        h.target,
      ),
      HabitGoal.interval => trn('Every day', 'Every {{count}} days', h.target),
    };

    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.bg,
        surfaceTintColor: Colors.transparent,
        title: Row(
          children: [
            Icon(iconFor(h.icon), color: hex(h.color)),
            const SizedBox(width: 6),
            Flexible(child: Text(h.name, overflow: TextOverflow.ellipsis)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: tr('Edit'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => showHabitEditor(context, habit: h),
          ),
          IconButton(
            tooltip: h.archivedAt == null ? tr('Archive') : tr('Unarchive'),
            icon: Icon(
              h.archivedAt == null
                  ? Icons.archive_outlined
                  : Icons.unarchive_outlined,
            ),
            onPressed: () {
              final archiving = h.archivedAt == null;
              store.archiveHabit(h, archiving);
              if (archiving) Navigator.pop(context);
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          ContentWidth(
            maxWidth: 720,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  [
                    goalText,
                    if (next != null && next != today)
                      tr('next due {{date}}', {
                        'date': formatDayHeadingShort(dateKeyToMs(next)),
                      }),
                  ].join(' · '),
                  style: TextStyle(color: c.muted),
                ),
                if (h.notes.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(h.notes),
                  ),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, box) {
                    final cols = box.maxWidth >= 560 ? 4 : 2;
                    final w = (box.maxWidth - (cols - 1) * 10) / cols;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final t in [
                          tile(
                            streakLabel(h, currentStreak(h, states, now, wso)),
                            tr('Current streak'),
                            Icons.local_fire_department,
                            const Color(0xFFF97316),
                          ),
                          tile(
                            streakLabel(h, bestStreak(h, states, now, wso)),
                            tr('Best streak'),
                            Icons.emoji_events_outlined,
                            const Color(0xFFF59E0B),
                          ),
                          tile(
                            '${(rate.rate * 100).round()}%',
                            tr('Completion'),
                            Icons.percent,
                            c.accent,
                          ),
                          tile(
                            '${totalCheckins(states)}',
                            tr('Check-ins'),
                            Icons.check_circle_outline,
                            const Color(0xFF10B981),
                          ),
                        ])
                          SizedBox(width: w, child: t),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_monthNames[_month.month - 1]} ${_month.year}',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconBtn(
                      icon: Icons.chevron_left,
                      tooltip: tr('Previous month'),
                      onTap: () => setState(
                        () => _month = DateTime(_month.year, _month.month - 1),
                      ),
                    ),
                    IconBtn(
                      icon: Icons.chevron_right,
                      tooltip: tr('Next month'),
                      onTap: () => setState(
                        () => _month = DateTime(_month.year, _month.month + 1),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (final l in weekdayLabels(wso))
                      Expanded(
                        child: Center(
                          child: Text(
                            l,
                            style: TextStyle(fontSize: 12, color: c.faint),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                for (final week in grid)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        for (final d in week)
                          Expanded(
                            child: Center(
                              child: DayCircle(
                                habit: h,
                                day: dateKeyFromMs(d.date),
                                state: dayStateOn(
                                  h,
                                  states,
                                  dateKeyFromMs(d.date),
                                  today,
                                  wso,
                                ),
                                isToday: dateKeyFromMs(d.date) == today,
                                label:
                                    '${dateKeyFromMs(d.date)}: ${_stateLabel(states[dateKeyFromMs(d.date)])}',
                                size: 34,
                                dim: !d.inMonth,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 24),
                Text(
                  tr('Strength'),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  tr(
                    'How established the habit is: recent check-ins count most.',
                  ),
                  style: TextStyle(color: c.faint, fontSize: 12.5),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 140,
                  child: CustomPaint(
                    painter: _StrengthChart(
                      [for (final p in strength) p.score],
                      hex(h.color),
                      c.divider,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  tr('{{percent}}% today', {
                    'percent':
                        ((strength.isEmpty ? 0 : strength.last.score) * 100)
                            .round(),
                  }),
                  style: TextStyle(color: c.muted, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StrengthChart extends CustomPainter {
  _StrengthChart(this.scores, this.color, this.grid);
  final List<double> scores;
  final Color color;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    final gp = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final f in [0.0, 0.5, 1.0]) {
      final y = size.height * (1 - f);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gp);
    }
    if (scores.length < 2) return;
    final path = Path();
    for (var i = 0; i < scores.length; i++) {
      final p = Offset(
        size.width * i / (scores.length - 1),
        size.height * (1 - scores[i].clamp(0, 1)),
      );
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    final area = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(area, Paint()..color = color.withValues(alpha: 0.12));
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_StrengthChart old) =>
      old.scores != scores || old.color != color;
}

// ─── Routine detail (H-14) ──────────────────────────────────────────────────

/// A routine in full, after HabitGroupDetailScreen.tsx: how it has gone as one thing (streaks, the
/// 90-day rate, today, and the day it last broke and who broke it), each member's 90-day rate worst
/// first, and the members in the routine's own order, each with its streak, to open or take out.
class HabitGroupDetailScreen extends StatelessWidget {
  const HabitGroupDetailScreen({super.key, required this.groupId});
  final String groupId;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final g = store.habits
        .where((x) => x.id == groupId && x.isGroup)
        .firstOrNull;
    if (g == null) {
      return Scaffold(
        appBar: AppBar(),
        body: EmptyState(
          icon: Icons.local_fire_department_outlined,
          title: tr('Routine not found'),
          message: tr('It may have been deleted.'),
        ),
      );
    }
    final wso = store.prefs.weekStartsOn;
    final now = store.now;
    final todayKey = store.todayKey;
    final members = store.groupMembers(g);
    final from = dateKeyToMs(shiftDateKey(todayKey, -89));
    final streak = habitGroupStreak(members, now, wso);
    final best = habitGroupBestStreak(members, now, wso);
    final today = habitGroupToday(members, now, wso);
    final rate = habitGroupRate(members, from, now, wso);
    final broke = habitGroupBreak(members, now, wso);
    final brokeNames = broke == null
        ? ''
        : [
            for (final id in broke.missing)
              ?members.where((m) => m.habit.id == id).firstOrNull?.habit.name,
          ].join(', ');
    final standing =
        [
          for (final m in members)
            (
              habit: m.habit,
              rate: completionRate(m.habit, m.states, from, now, wso).rate,
              streak: currentStreak(m.habit, m.states, now, wso),
            ),
        ]..sort((a, b) {
          final r = a.rate.compareTo(b.rate);
          return r != 0
              ? r
              : compareText(a.habit.name, b.habit.name, Strings.language);
        });
    String days(int n) => trn('{{count}} day', '{{count}} days', n);

    Widget stat(String value, String label) => Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          border: Border.all(color: c.border),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            Text(label, style: TextStyle(color: c.muted, fontSize: 12.5)),
          ],
        ),
      ),
    );
    Widget heading(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(0, 24, 0, 8),
      child: Text(
        t,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      ),
    );

    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.bg,
        surfaceTintColor: Colors.transparent,
        title: Row(
          children: [
            Icon(iconFor(g.icon), color: hex(g.color)),
            const SizedBox(width: 6),
            Flexible(child: Text(g.name, overflow: TextOverflow.ellipsis)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: tr('Routine icon'),
            icon: Icon(iconFor(g.icon)),
            onPressed: () async {
              final icon = await pickIcon(
                context,
                current: g.icon,
                color: hex(g.color),
              );
              if (icon != null) store.updateHabit(g, (x) => x.icon = icon);
            },
          ),
          IconButton(
            tooltip: tr('Rename routine'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final name = await promptText(
                context,
                title: tr('Rename routine'),
                initial: g.name,
              );
              if (name != null && name.trim().isNotEmpty) {
                store.updateHabit(g, (x) => x.name = name.trim());
              }
            },
          ),
          IconButton(
            tooltip: g.archivedAt == null
                ? tr('Archive routine')
                : tr('Restore'),
            icon: Icon(
              g.archivedAt == null
                  ? Icons.archive_outlined
                  : Icons.unarchive_outlined,
            ),
            onPressed: () {
              final archiving = g.archivedAt == null;
              store.archiveHabit(g, archiving);
              if (archiving) {
                toast(
                  context,
                  tr('Archived {{name}}', {'name': g.name}),
                  action: tr('Undo'),
                  onAction: () => store.archiveHabit(g, false),
                );
                Navigator.pop(context);
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          ContentWidth(
            maxWidth: 720,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    stat(days(streak), tr('Current streak')),
                    const SizedBox(width: 10),
                    stat(days(best), tr('Best streak')),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    stat('${(rate.rate * 100).round()}%', tr('Last 90 days')),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  today == null || today.due == 0
                      ? tr('Nothing due today')
                      : tr('{{done}} of {{due}} done today', {
                          'done': today.done,
                          'due': today.due,
                        }),
                  style: TextStyle(color: c.muted),
                ),
                if (members.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      broke == null || brokeNames.isEmpty
                          ? tr('Never broken')
                          : tr('Last broke on {{date}}: {{names}}', {
                              'date': formatDayHeadingShort(
                                dateKeyToMs(broke.date),
                              ),
                              'names': brokeNames,
                            }),
                      key: const ValueKey('routine-broke'),
                      style: TextStyle(color: c.faint, fontSize: 13),
                    ),
                  ),
                if (members.isNotEmpty) ...[
                  heading(tr('How each habit is doing')),
                  for (final s in standing)
                    InkWell(
                      onTap: () => openHabit(context, s.habit),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 130,
                              child: Text(
                                s.habit.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: s.rate,
                                  minHeight: 8,
                                  color: hex(s.habit.color),
                                  backgroundColor: c.divider,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 48,
                              child: Text(
                                '${(s.rate * 100).round()}%',
                                textAlign: TextAlign.right,
                                style: TextStyle(color: c.muted),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
                heading(tr('Habits in this routine')),
                if (members.isEmpty)
                  Text(tr('No habits yet.'), style: TextStyle(color: c.faint)),
                for (final m in members)
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    decoration: BoxDecoration(
                      border: Border.all(color: c.border),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          // HV-1: the hover keeps to the row's rounded left end.
                          child: InkWell(
                            borderRadius: const BorderRadius.horizontal(
                              left: Radius.circular(9),
                            ),
                            onTap: () => openHabit(context, m.habit),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                              child: Row(
                                children: [
                                  Icon(
                                    iconFor(m.habit.icon),
                                    size: 17,
                                    color: hex(m.habit.color),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      m.habit.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Text(
                                    days(
                                      currentStreak(
                                        m.habit,
                                        m.states,
                                        now,
                                        wso,
                                      ),
                                    ),
                                    style: TextStyle(
                                      color: c.muted,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        IconBtn(
                          icon: Icons.close,
                          tooltip: tr('Take {{name}} out of the routine', {
                            'name': m.habit.name,
                          }),
                          onTap: () => store.moveHabit(m.habit, null),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 6),
                DashedAddButton(
                  label: tr('Add a habit to the routine'),
                  onTap: () => showHabitEditor(context, groupId: g.id),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
