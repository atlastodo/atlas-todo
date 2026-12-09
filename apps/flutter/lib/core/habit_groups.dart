// Habit groups (routines), after packages/todo-core/src/habitGroups.ts (spec/habits.md H-10).
//
// A group is a habit with `kind: group`; its members carry `parentId`. Groups never nest, enforced on
// read: a habit is a member only when its parent resolves to a group in the set, so an orphan
// member renders at the top level.
//
// A group has no schedule. Its day is met when every member that owed a check-in that day got one;
// what a member owes comes from its own periods (`periodsBetween`, `evaluatePeriods`).

import '../data/models.dart';
import 'habits.dart';
import 'rank.dart';

// ~5 years, like the engine's own bound.
const _maxGroupScanDays = 366 * 5;

sealed class HabitListRow {
  const HabitListRow(this.key);
  final String key;
}

class GroupRow extends HabitListRow {
  GroupRow(this.group, this.memberCount, this.expanded) : super(group.id);
  final Habit group;
  final int memberCount;
  final bool expanded;
}

class HabitRow extends HabitListRow {
  HabitRow(this.habit, this.depth) : super(habit.id);
  final Habit habit;

  /// 0 at the top level, 1 inside a group.
  final int depth;
}

int _bySortOrder(Habit a, Habit b) {
  final c = a.sortOrder.compareTo(b.sortOrder);
  return c != 0 ? c : a.createdAt.compareTo(b.createdAt);
}

/// Ids hidden from the lists: archived habits, and the members of an archived group.
Set<String> hiddenHabitIds(Iterable<Habit> habits) {
  final byId = {for (final h in habits) h.id: h};
  return {
    for (final h in habits)
      if (h.archivedAt != null ||
          (h.parentId != null &&
              byId[h.parentId]?.archivedAt != null &&
              byId[h.parentId]!.isGroup))
        h.id,
  };
}

List<Habit> habitGroupMembers(Iterable<Habit> habits, String groupId) =>
    habits.where((h) => !h.isGroup && h.parentId == groupId).toList()
      ..sort(_bySortOrder);

/// The habits [habit] is ranked against: its routine's members, or the top level. Uses
/// [flattenHabitGroups]' membership test so reordering always matches what is drawn.
List<Habit> habitSiblings(List<Habit> habits, Habit habit) {
  final byId = {for (final h in habits) h.id: h};
  Habit? groupOf(Habit h) {
    if (h.isGroup || h.parentId == null) return null;
    final p = byId[h.parentId];
    return p != null && p.isGroup ? p : null;
  }

  final group = groupOf(habit);
  return group != null
      ? habitGroupMembers(habits, group.id)
      : (habits.where((h) => groupOf(h) == null).toList()..sort(_bySortOrder));
}

List<HabitListRow> flattenHabitGroups(
  List<Habit> habits, [
  bool Function(String groupId)? isExpanded,
]) {
  final byId = {for (final h in habits) h.id: h};
  final members = <String, List<Habit>>{};
  final top = <Habit>[];
  for (final h in habits) {
    final parent = h.parentId == null ? null : byId[h.parentId];
    // One-level and orphan rules: a member is a non-group whose parent is a group in this set.
    if (!h.isGroup && parent != null && parent.isGroup) {
      (members[parent.id] ??= []).add(h);
    } else {
      top.add(h);
    }
  }
  final rows = <HabitListRow>[];
  for (final item in top..sort(_bySortOrder)) {
    if (!item.isGroup) {
      rows.add(HabitRow(item, 0));
      continue;
    }
    final kids = (members[item.id] ?? [])..sort(_bySortOrder);
    final expanded = isExpanded?.call(item.id) ?? true;
    rows.add(GroupRow(item, kids.length, expanded));
    if (expanded) rows.addAll([for (final k in kids) HabitRow(k, 1)]);
  }
  return rows;
}

typedef HabitMove = ({String id, String? parentId, double sortOrder});

/// The write side of the one-level rule: a group cannot move into anything, nothing into a
/// non-group. Null when refused or a no-op.
HabitMove? moveHabitTarget(List<Habit> habits, String id, String? groupId) {
  final byId = {for (final h in habits) h.id: h};
  final moving = byId[id];
  if (moving == null || moving.isGroup) return null;
  if (groupId != null) {
    final target = byId[groupId];
    if (target == null || !target.isGroup || target.id == id) return null;
  }
  if (moving.parentId == groupId) return null;
  final siblings = groupId == null
      ? habits
            .where((h) => h.id != id && (h.isGroup || h.parentId == null))
            .toList()
      : habitGroupMembers(habits, groupId);
  siblings.sort(_bySortOrder);
  return (
    id: id,
    parentId: groupId,
    sortOrder: rankBetween(
      siblings.isEmpty ? null : siblings.last.sortOrder,
      null,
    ),
  );
}

typedef HabitGroupMember = ({Habit habit, CheckinStates states});

class HabitGroupDay {
  const HabitGroupDay({
    required this.date,
    required this.due,
    required this.done,
    required this.missing,
    required this.inProgress,
  });
  final String date;
  final int due;
  final int done;
  final List<String> missing;
  final bool inProgress;
  bool get excluded => due == 0;
  bool get met => due > 0 && done >= due;
}

String? _earliestKey(CheckinStates states) => states.keys.isEmpty
    ? null
    : states.keys.reduce((a, b) => a.compareTo(b) <= 0 ? a : b);

/// Per day of [fromKey]…[toKey]: how many members owed a check-in and how many got one. A flexible
/// member (weekly or interval) contributes on the days it acted plus its period's final day if
/// that closed unmet, so a 3×-week habit at 1 of 3 on Tuesday does not fail Tuesday.
List<HabitGroupDay> habitGroupDays(
  List<HabitGroupMember> members,
  String fromKey,
  String toKey,
  String todayKey, [
  int weekStartsOn = 0,
]) {
  if (toKey.compareTo(fromKey) < 0) return [];
  final due = <String, int>{};
  final got = <String, int>{};
  final absent = <String, List<String>>{};
  bool inWindow(String day) =>
      day.compareTo(fromKey) >= 0 && day.compareTo(toKey) <= 0;
  // Clamped to the window so Monday's check-in does not become Friday's credit.
  void bump(Map<String, int> map, String day) {
    if (inWindow(day)) map[day] = (map[day] ?? 0) + 1;
  }

  void miss(String day, String id) {
    if (inWindow(day)) (absent[day] ??= []).add(id);
  }

  for (final (:habit, :states) in members) {
    if (habit.isGroup || habit.archivedAt != null) continue;
    // A member owes nothing before it existed, or adding a habit to an established routine would
    // mark all earlier days missed. Backfilled check-ins still count.
    final born = dateKeyFromMs(habit.createdAt);
    final first = _earliestKey(states);
    final earliest = first != null && first.compareTo(born) < 0 ? first : born;
    // Clamped to today too: a clock running ahead could stamp a habit into the future.
    final floor = earliest.compareTo(todayKey) > 0 ? todayKey : earliest;
    final scanFrom = floor.compareTo(fromKey) > 0 ? floor : fromKey;
    if (scanFrom.compareTo(toKey) > 0) continue;
    for (final r in evaluatePeriods(
      states,
      periodsBetween(habit, scanFrom, toKey, weekStartsOn),
      todayKey,
    )) {
      if (r.target == 0) continue;
      final p = r.period;
      if (p.from == p.to) {
        bump(due, p.from);
        if (states[p.from] == CheckinState.done) {
          bump(got, p.from);
        } else {
          miss(p.from, habit.id);
        }
        continue;
      }
      for (final day in p.scheduled) {
        if (states[day] != CheckinState.done) continue;
        bump(due, day);
        bump(got, day);
      }
      // A flexible period that ran out unmet is a miss on its deadline day.
      if (!r.met && !r.inProgress) {
        bump(due, p.to);
        miss(p.to, habit.id);
      }
    }
  }

  return [
    for (
      var day = fromKey;
      day.compareTo(toKey) <= 0;
      day = shiftDateKey(day, 1)
    )
      HabitGroupDay(
        date: day,
        due: due[day] ?? 0,
        done: got[day] ?? 0,
        missing: absent[day] ?? const [],
        inProgress: day == todayKey,
      ),
  ];
}

// The earliest day any member recorded, clamped. Mirrors the engine's private history start.
String _groupHistoryStart(List<HabitGroupMember> members, String todayKey) {
  var earliest = todayKey;
  for (final m in members) {
    final first = _earliestKey(m.states);
    if (first != null && first.compareTo(earliest) < 0) earliest = first;
  }
  final floor = shiftDateKey(todayKey, -_maxGroupScanDays);
  return earliest.compareTo(floor) < 0 ? floor : earliest;
}

List<HabitGroupDay> _history(
  List<HabitGroupMember> members,
  int todayMs,
  int weekStartsOn,
) {
  final today = dateKeyFromMs(todayMs);
  return habitGroupDays(
    members,
    _groupHistoryStart(members, today),
    today,
    today,
    weekStartsOn,
  );
}

/// Excluded days bridge, and today gets the same grace as a habit's current period.
int habitGroupStreak(
  List<HabitGroupMember> members,
  int todayMs, [
  int weekStartsOn = 0,
]) {
  var streak = 0;
  for (final day in _history(members, todayMs, weekStartsOn).reversed) {
    if (day.excluded) continue;
    if (day.met) {
      streak++;
    } else if (!day.inProgress) {
      break;
    }
  }
  return streak;
}

int habitGroupBestStreak(
  List<HabitGroupMember> members,
  int todayMs, [
  int weekStartsOn = 0,
]) {
  var best = 0, run = 0;
  for (final day in _history(members, todayMs, weekStartsOn)) {
    if (day.excluded) continue;
    if (day.met) {
      run++;
      if (run > best) best = run;
    } else if (!day.inProgress) {
      run = 0;
    }
  }
  return best;
}

typedef HabitGroupBreak = ({String date, List<String> missing});

/// The most recent decided day the routine failed, and who failed it, to explain a streak of 0.
HabitGroupBreak? habitGroupBreak(
  List<HabitGroupMember> members,
  int todayMs, [
  int weekStartsOn = 0,
]) {
  for (final day in _history(members, todayMs, weekStartsOn).reversed) {
    if (day.excluded || day.inProgress || day.met) continue;
    return (date: day.date, missing: day.missing);
  }
  return null;
}

HabitGroupDay? habitGroupToday(
  List<HabitGroupMember> members,
  int todayMs, [
  int weekStartsOn = 0,
]) {
  final today = dateKeyFromMs(todayMs);
  return habitGroupDays(members, today, today, today, weekStartsOn).firstOrNull;
}

CompletionRate habitGroupRate(
  List<HabitGroupMember> members,
  int fromMs,
  int toMs, [
  int weekStartsOn = 0,
]) {
  final today = dateKeyFromMs(toMs);
  var counted = 0, met = 0;
  for (final day in habitGroupDays(
    members,
    dateKeyFromMs(fromMs),
    today,
    today,
    weekStartsOn,
  )) {
    if (day.excluded || (day.inProgress && !day.met)) continue;
    counted++;
    if (day.met) met++;
  }
  return (periods: counted, met: met, rate: counted == 0 ? 0 : met / counted);
}
