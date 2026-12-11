// Stats (spec/stats.md S-1…S-5), after apps/mobile/src/screens/StatsScreen.tsx, ui/BarChart.tsx and
// ui/BreakdownRow.tsx. The aggregation is lib/core/stats.dart.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/habits.dart';
import '../../core/stats.dart';
import '../../core/zoned_time.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'habits.dart' show streakLabel;
import 'focus.dart' show formatFocused;
import '../../core/strings.dart';

const _dayMs = 86400000;

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});
  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final now = store.now;
    final wso = store.prefs.weekStartsOn;
    final tasks = store.liveTasks;
    final from = startOfDay(now - (_days - 1) * _dayMs);
    final to = endOfDay(now);

    final completed = totalCompleted(tasks, from, to);
    final streak = completedStreak(tasks, now);
    var bestHabit = 0;
    Habit? bestHabitOf;
    for (final h in store.activeHabits.where((h) => !h.isGroup)) {
      final b = bestStreak(h, store.statesOf(h), now, wso);
      if (b > bestHabit) (bestHabit, bestHabitOf) = (b, h);
    }

    // S-3: per day, or per week over 90 days.
    final List<({String label, int count})> bars = _days == 90
        ? [
            for (final w in completionsByWeek(tasks, from, to, wso))
              (
                label: tr('Week of {{date}}', {
                  'date': formatDayHeadingShort(dateKeyToMs(w.weekStart)),
                }),
                count: w.count,
              ),
          ]
        : [
            for (final d in completionsByDay(tasks, from, to))
              (
                label: formatDayHeadingShort(dateKeyToMs(d.date)),
                count: d.count,
              ),
          ];
    final peak = bars.fold(0, (m, b) => math.max(m, b.count));

    final byProject = completionsByProject(tasks, from, to);
    final projectMax = byProject.fold(0, (m, p) => math.max(m, p.count));

    final fromKey = dateKeyFromMs(from);
    final habitRows = [
      for (final h in store.activeHabits.where((h) => !h.isGroup))
        (
          habit: h,
          count: store
              .statesOf(h)
              .entries
              .where(
                (e) =>
                    e.value == CheckinState.done &&
                    e.key.compareTo(fromKey) >= 0,
              )
              .length,
        ),
    ];

    Widget section(String title, Widget child, {Widget? trailing}) => Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Caps(title, color: c.faint)),
              ?trailing,
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(title: tr('Stats')),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
            children: [
              ContentWidth(
                maxWidth: 820,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Segmented<int>(
                        value: _days,
                        expand: MediaQuery.sizeOf(context).width < 600,
                        options: [
                          (7, tr('7 days')),
                          (30, tr('30 days')),
                          (90, tr('90 days')),
                        ],
                        onChanged: (v) => setState(() => _days = v),
                      ),
                    ),
                    const SizedBox(height: 14),
                    // S-6: before the first completed task the charts are empty; say why.
                    if (store.completed.isEmpty)
                      InlineHint(
                        tr('No completed tasks yet.'),
                        icon: Icons.insights_outlined,
                      ),
                    LayoutBuilder(
                      builder: (context, box) {
                        final cols = box.maxWidth >= 560 ? 3 : 1;
                        final w = (box.maxWidth - (cols - 1) * 12) / cols;
                        return Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            SizedBox(
                              width: w,
                              child: _StatCard(
                                value: '$completed',
                                label: tr('Completed in {{count}} days', {
                                  'count': _days,
                                }),
                                icon: Icons.check_circle,
                                color: c.success,
                              ),
                            ),
                            SizedBox(
                              width: w,
                              child: _StatCard(
                                value: trn(
                                  '{{count}} day',
                                  '{{count}} days',
                                  streak,
                                ),
                                label: tr('Current streak'),
                                icon: Icons.local_fire_department,
                                color: const Color(0xFFF97316),
                              ),
                            ),
                            SizedBox(
                              width: w,
                              child: _StatCard(
                                value: bestHabitOf == null
                                    ? '—'
                                    : streakLabel(bestHabitOf, bestHabit),
                                label: bestHabitOf == null
                                    ? tr('Best habit streak')
                                    : '${tr('Best habit streak')} · ${bestHabitOf.name}',
                                icon: Icons.emoji_events_outlined,
                                color: const Color(0xFFF59E0B),
                              ),
                            ),
                            // FO-3: focused time in the period.
                            if (store.prefs.focusEnabled)
                              SizedBox(
                                width: w,
                                child: _StatCard(
                                  value: formatFocused(
                                    store.focus.focusedMs(
                                      since: startOfDay(
                                        addDays(store.now, -(_days - 1)),
                                      ),
                                    ),
                                  ),
                                  label: tr('Focused in {{count}} days', {
                                    'count': _days,
                                  }),
                                  icon: Icons.timer_outlined,
                                  color: c.accentText,
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    section(
                      _days == 90
                          ? tr('Completed per week')
                          : tr('Completed per day'),
                      trailing: Text(
                        tr('Peak {{count}}', {'count': peak}),
                        style: TextStyle(color: c.muted, fontSize: 12.5),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: 150,
                            child: _BarChart(
                              bars: bars,
                              peak: peak,
                              color: c.accent,
                              empty: c.divider,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  formatDayHeadingShort(from),
                                  style: TextStyle(
                                    color: c.faint,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              Text(
                                tr('Today'),
                                style: TextStyle(color: c.faint, fontSize: 12),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    section(
                      tr('By project'),
                      byProject.isEmpty
                          ? Text(
                              tr('Nothing completed in this range'),
                              style: TextStyle(color: c.faint),
                            )
                          : Column(
                              children: [
                                for (final p in byProject)
                                  _BreakdownRow(
                                    label:
                                        store.project(p.projectId)?.name ??
                                        tr('Inbox'),
                                    color: p.projectId == null
                                        ? c.muted
                                        : hex(
                                            store.project(p.projectId)?.color ??
                                                '#737373',
                                          ),
                                    count: p.count,
                                    fraction: p.count / math.max(1, projectMax),
                                  ),
                              ],
                            ),
                    ),
                    if (store.prefs.habitsEnabled && habitRows.isNotEmpty)
                      section(
                        tr('Habits'),
                        Column(
                          children: [
                            for (final r in habitRows)
                              _BreakdownRow(
                                label: r.habit.name,
                                color: hex(r.habit.color),
                                count: r.count,
                                fraction: r.count / _days,
                                suffix:
                                    ' ${tr('of {{count}}', {'count': _days})}',
                              ),
                          ],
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

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.value,
    required this.label,
    required this.icon,
    required this.color,
  });
  final String value;
  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      label: '$value $label',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: c.surface,
          border: Border.all(color: c.border),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.muted, fontSize: 12.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BarChart extends StatelessWidget {
  const _BarChart({
    required this.bars,
    required this.peak,
    required this.color,
    required this.empty,
  });
  final List<({String label, int count})> bars;
  final int peak;
  final Color color;
  final Color empty;

  @override
  Widget build(BuildContext context) {
    final gap = bars.length > 40 ? 1.5 : 3.0;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final b in bars)
          Expanded(
            child: Tooltip(
              message: '${b.label}: ${b.count}',
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: gap / 2),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: FractionallySizedBox(
                    heightFactor: peak == 0
                        ? 0.02
                        : math.max(0.02, b.count / peak),
                    child: Container(
                      decoration: BoxDecoration(
                        color: b.count == 0 ? empty : color,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(3),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _BreakdownRow extends StatelessWidget {
  const _BreakdownRow({
    required this.label,
    required this.color,
    required this.count,
    required this.fraction,
    this.suffix = '',
  });
  final String label;
  final Color color;
  final int count;
  final double fraction;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: fraction.clamp(0, 1),
                minHeight: 10,
                color: color,
                backgroundColor: c.divider,
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 56,
            child: Text(
              '$count$suffix',
              textAlign: TextAlign.right,
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
