// Calendar (spec/calendar.md C-1…C-7), after apps/mobile/src/screens/CalendarScreen.tsx.
// Month and week views over the open tasks with a due date. A task moves by long-press ("move
// mode", then tap a day or an hour slot) on every platform, and by dragging with a mouse on wide
// screens. Layout maths is lib/core/calendar.dart.

import '../widgets/sheet.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/calendar.dart';
import '../../core/format.dart';
import '../../core/zoned_time.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../nav.dart';
import '../palette.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../../core/strings.dart';

List<String> get _months => monthsHeading;
const _hourHeight = 48.0;

/// [task] moved onto [day] (midnight), keeping its time of day; an undated task lands at the
/// end of the day, like the original (C-4).
int movedDue(Task task, int day) {
  final d = zonedParts(day);
  if (task.dueAt == null) return makeInstant(d.year, d.month, d.day, 23, 59, 0);
  final t = zonedParts(task.dueAt!);
  return makeInstant(d.year, d.month, d.day, t.hour, t.minute, 0);
}

String _hh(int h) => h.toString().padLeft(2, '0');

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});
  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  bool _week = false;

  /// Any instant inside the month or week on screen.
  late int _anchor = DateTime.now().millisecondsSinceEpoch;
  int? _selected;
  Task? _moving;

  /// The direction of the last step, for the slide (C-9).
  int _dir = 1;

  void _step(int dir) => setState(() {
    _dir = dir;
    final p = zonedParts(_anchor);
    _anchor = _week
        ? addDays(_anchor, dir * 7)
        : makeInstant(p.year, p.month + dir, 1, 12, 0, 0);
  });

  void _moveTo(Task t, int due) {
    final store = context.readStore;
    if (!store.canEdit(t.projectId)) return;
    final before = t.dueAt;
    store.updateTask(t, (x) => x.dueAt = due);
    setState(() => _moving = null);
    toast(
      context,
      tr('Moved to {{date}}', {'date': formatDueRelative(due, store.now)}),
      action: tr('Undo'),
      onAction: () => store.updateTask(t, (x) => x.dueAt = before),
    );
  }

  void _pick(Task t) {
    if (!context.readStore.canEdit(t.projectId)) return;
    setState(() => _moving = t);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final wso = store.prefs.weekStartsOn;
    final narrow = MediaQuery.sizeOf(context).width < 700;
    // Dated subtasks show too: a due date is a due date, wherever the task sits.
    final open = store.liveTasks.where(
      (t) => !t.isCompleted && t.dueAt != null,
    );
    final byDay = tasksByDay(open);
    final p = zonedParts(_anchor);
    final week = weekDays(_anchor, wso);
    final title = _week
        ? [
            '${_months[zonedParts(week.first.date).month]} ${zonedParts(week.first.date).year}',
            if (store.prefs.showWeekNumbers)
              tr('Week {{n}}', {'n': isoWeek(week[3].date)}),
          ].join(' · ')
        : '${_months[p.month]} ${p.year}';

    final modes = Segmented<bool>(
      value: _week,
      options: [(false, tr('Month')), (true, tr('Week'))],
      onChanged: (v) => setState(() => _week = v),
    );
    final steps = Row(
      children: [
        IconBtn(
          icon: Icons.chevron_left,
          tooltip: _week ? tr('Previous week') : tr('Previous month'),
          onTap: () => _step(-1),
        ),
        IconBtn(
          icon: Icons.chevron_right,
          tooltip: _week ? tr('Next week') : tr('Next month'),
          onTap: () => _step(1),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
        ),
        TextButton(
          onPressed: () => setState(() {
            _anchor = store.now;
            _selected = null;
          }),
          child: Text(tr('Today')),
        ),
        if (!narrow) ...[const SizedBox(width: 6), modes],
      ],
    );
    // N-15: on a phone Month/Week get a row of their own, so longer words and larger text fit.
    final toolbar = narrow
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              steps,
              const SizedBox(height: 6),
              Align(alignment: Alignment.centerRight, child: modes),
            ],
          )
        : steps;

    final banner = _moving == null
        ? null
        : Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            decoration: BoxDecoration(
              color: c.accentSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(Icons.open_with, size: 18, color: c.accentText),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _week
                        ? tr('Moving “{{title}}”: tap a time slot', {
                            'title': _moving!.title,
                          })
                        : tr('Moving “{{title}}”: tap a day', {
                            'title': _moving!.title,
                          }),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.accentText),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _moving = null),
                  child: Text(tr('Cancel')),
                ),
              ],
            ),
          );

    final grid = _week
        ? _WeekView(
            days: week,
            byDay: byDay,
            moving: _moving,
            onPick: _pick,
            onMove: _moveTo,
            narrow: narrow,
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _MonthGrid(
                grid: monthGrid(p.year, p.month, wso),
                byDay: byDay,
                selected: _selected,
                moving: _moving,
                narrow: narrow,
                onTapDay: (day) {
                  if (_moving != null) {
                    _moveTo(_moving!, movedDue(_moving!, day));
                  } else {
                    setState(() => _selected = day);
                  }
                },
                onPick: _pick,
                onDrop: (t, day) => _moveTo(t, movedDue(t, day)),
              ),
            ],
          );

    // C-9: a horizontal swipe steps to the previous or next month or week, sliding that way.
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          key: const ValueKey('calendar-swipe'),
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v.abs() > 250) _step(v < 0 ? 1 : -1);
          },
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            transitionBuilder: (child, anim) {
              final incoming = child.key == ValueKey(_anchor);
              final from = Offset((incoming ? 0.25 : -0.25) * _dir, 0);
              return FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween(begin: from, end: Offset.zero).animate(anim),
                  child: child,
                ),
              );
            },
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topCenter,
              children: [...previous, ?current],
            ),
            child: KeyedSubtree(key: ValueKey(_anchor), child: grid),
          ),
        ),
        if (!_week) ...[
          const SizedBox(height: 20),
          _Agenda(day: _selected, byDay: byDay),
        ],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(title: tr('Calendar')),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              narrow ? 10 : 24,
              0,
              narrow ? 10 : 24,
              96,
            ),
            children: [
              toolbar,
              ?banner,
              // C-10: with nothing dated, the grid says what would fill it.
              if (open.isEmpty)
                InlineHint(
                  tr('Tasks with a due date show up here.'),
                  icon: Icons.event_outlined,
                ),
              const SizedBox(height: 12),
              body,
            ],
          ),
        ),
      ],
    );
  }
}

// ─── Month (C-2…C-4, C-7) ───────────────────────────────────────────────────

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.grid,
    required this.byDay,
    required this.selected,
    required this.moving,
    required this.narrow,
    required this.onTapDay,
    required this.onPick,
    required this.onDrop,
  });
  final List<List<DayCell>> grid;
  final Map<int, List<Task>> byDay;
  final int? selected;
  final Task? moving;
  final bool narrow;
  final ValueChanged<int> onTapDay;
  final ValueChanged<Task> onPick;
  final void Function(Task, int) onDrop;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final weekNumbers = store.prefs.showWeekNumbers;
    final today = startOfDay(store.now);
    final cellHeight = narrow ? 54.0 : 118.0;

    Widget cell(DayCell d) {
      final tasks = byDay[d.date] ?? const <Task>[];
      final isToday = d.date == today;
      final isSelected = d.date == selected;
      final number = ExcludeSemantics(
        child: Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isToday ? c.accent : null,
            shape: BoxShape.circle,
          ),
          child: Text(
            '${d.day}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
              color: isToday
                  ? Colors.white
                  : d.inMonth
                  ? c.text
                  : c.faint,
            ),
          ),
        ),
      );
      final content = narrow
          ? Column(
              children: [
                number,
                const SizedBox(height: 3),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final t in tasks.take(3))
                      Container(
                        width: 5,
                        height: 5,
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        decoration: BoxDecoration(
                          color: priorityDot(context, t),
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(alignment: Alignment.topRight, child: number),
                const SizedBox(height: 2),
                for (final t in tasks.take(3))
                  _Chip(task: t, onPick: onPick, draggable: true),
                if (tasks.length > 3)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Text(
                      '+${tasks.length - 3}',
                      style: TextStyle(fontSize: 11.5, color: c.muted),
                    ),
                  ),
              ],
            );
      final count = trn('{{count}} task', '{{count}} tasks', tasks.length);
      return Expanded(
        child: DragTarget<Task>(
          onAcceptWithDetails: (det) => onDrop(det.data, d.date),
          // N-22: a button Tab reaches. The day number alone where chips name the tasks; on
          // phones the count stands in for them.
          builder: (context, candidates, _) => TapTarget(
            label: narrow && tasks.isNotEmpty ? '${d.day}, $count' : '${d.day}',
            keepChildren: !narrow,
            selected: isSelected,
            onTap: () => onTapDay(d.date),
            builder: (_, focused) => AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              height: cellHeight,
              padding: EdgeInsets.all(narrow ? 3 : 5),
              decoration: BoxDecoration(
                color: candidates.isNotEmpty || (moving != null && d.inMonth)
                    ? c.accentSoft.withValues(
                        alpha: candidates.isNotEmpty ? 1 : 0.35,
                      )
                    : isSelected || focused
                    ? c.selected
                    : d.inMonth
                    ? null
                    : c.raised.withValues(alpha: 0.5),
                border: Border(
                  right: BorderSide(color: c.divider),
                  bottom: BorderSide(color: c.divider),
                ),
              ),
              child: SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                child: content,
              ),
            ),
          ),
        ),
      );
    }

    final labels = weekdayLabels(store.prefs.weekStartsOn);
    return Container(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: c.divider),
          left: BorderSide(color: c.divider),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              if (weekNumbers) _weekNumberCell(context, tr('Wk'), 28),
              for (final l in labels)
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      border: Border(
                        right: BorderSide(color: c.divider),
                        bottom: BorderSide(color: c.divider),
                      ),
                    ),
                    child: Text(
                      narrow ? l.substring(0, 1) : l,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: c.faint,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          for (final week in grid)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (weekNumbers)
                  _weekNumberCell(
                    context,
                    '${isoWeek(week[3].date)}',
                    cellHeight,
                  ),
                for (final d in week) cell(d),
              ],
            ),
        ],
      ),
    );
  }

  Widget _weekNumberCell(BuildContext context, String text, double height) {
    final c = context.c;
    return Container(
      width: 30,
      height: height,
      padding: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        border: Border(
          right: BorderSide(color: c.divider),
          bottom: BorderSide(color: c.divider),
        ),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 11, color: c.faint),
      ),
    );
  }
}

Color priorityDot(BuildContext context, Task t) =>
    priorityColors[t.priority] ?? context.c.accent;

/// A task in a day cell or the week view's all-day row: tap opens, long-press picks it up, and with
/// a mouse it drags (C-3, C-4).
class _Chip extends StatelessWidget {
  const _Chip({
    required this.task,
    required this.onPick,
    this.draggable = false,
  });
  final Task task;
  final ValueChanged<Task> onPick;
  final bool draggable;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = task;
    final editable = context.store.canEdit(t.projectId);
    Widget chip({double? width}) => Container(
      width: width,
      margin: const EdgeInsets.only(bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        t.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11.5,
          color: c.accentText,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
    final tappable = Semantics(
      container: true,
      label: t.title,
      button: true,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => Nav.of(context).openTask(t),
        onLongPress: editable ? () => onPick(t) : null,
        child: MouseRegion(cursor: SystemMouseCursors.click, child: chip()),
      ),
    );
    if (!draggable || !editable || isPhone(context)) return tappable;
    return Draggable<Task>(
      data: t,
      feedback: Material(
        color: Colors.transparent,
        child: Opacity(opacity: 0.9, child: chip(width: 160)),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: chip()),
      child: tappable,
    );
  }
}

// ─── Agenda (C-5) ───────────────────────────────────────────────────────────

class _Agenda extends StatelessWidget {
  const _Agenda({required this.day, required this.byDay});

  /// The picked day, or null for everything from today on (C-5).
  final int? day;
  final Map<int, List<Task>> byDay;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final today = startOfDay(store.now);
    final List<Task> tasks;
    if (day != null) {
      tasks = [...?byDay[day]]..sort((a, b) => a.dueAt!.compareTo(b.dueAt!));
    } else {
      final days = byDay.keys.where((d) => d >= today).toList()..sort();
      tasks = [
        for (final d in days)
          ...([...byDay[d]!]..sort((a, b) => a.dueAt!.compareTo(b.dueAt!))),
      ].take(40).toList();
    }
    String when(Task t) => isAllDayTask(t.dueAt!)
        ? formatDue(t.dueAt!, withTime: false)
        : '${formatDue(t.dueAt!, withTime: false)}, ${formatTime(t.dueAt!)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                day == null
                    ? tr('Agenda')
                    : '${tr('Agenda')} · ${formatDayHeading(day!, store.now)}',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: c.muted,
                ),
              ),
            ),
            IconBtn(
              icon: Icons.add,
              tooltip: tr('Add a task on this day'),
              onTap: () =>
                  showCompose(context, defaultDue: endOfDay(day ?? store.now)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (tasks.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(tr('Nothing due'), style: TextStyle(color: c.faint)),
          )
        else
          for (final t in tasks)
            Hover(
              cursor: SystemMouseCursors.click,
              builder: (_, h) => GestureDetector(
                onTap: () => Nav.of(context).openTask(t),
                child: Container(
                  color: h ? c.hover : null,
                  padding: const EdgeInsets.symmetric(
                    vertical: 7,
                    horizontal: 4,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 110,
                        child: Text(
                          when(t),
                          style: TextStyle(
                            color: store.isOverdue(t) ? c.danger : c.faint,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Semantics(
                          label: t.title,
                          child: Text(
                            t.title,
                            style: const TextStyle(fontSize: 15),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

// ─── Week (C-6) ─────────────────────────────────────────────────────────────

class _WeekView extends StatefulWidget {
  const _WeekView({
    required this.days,
    required this.byDay,
    required this.moving,
    required this.onPick,
    required this.onMove,
    required this.narrow,
  });
  final List<DayCell> days;
  final Map<int, List<Task>> byDay;
  final Task? moving;
  final ValueChanged<Task> onPick;
  final void Function(Task, int) onMove;
  final bool narrow;

  @override
  State<_WeekView> createState() => _WeekViewState();
}

class _WeekViewState extends State<_WeekView> {
  final _scroll = ScrollController(initialScrollOffset: 7 * _hourHeight);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final today = startOfDay(store.now);
    final gutter = widget.narrow ? 34.0 : 52.0;
    final parts = {
      for (final d in widget.days)
        d.date: partitionDayTasks(widget.byDay[d.date] ?? const []),
    };
    final labels = weekdayLabels(store.prefs.weekStartsOn);

    void slotTap(int day, int hour) {
      final d = zonedParts(day);
      final due = makeInstant(d.year, d.month, d.day, hour, 0, 0);
      if (widget.moving != null) {
        widget.onMove(widget.moving!, due);
      } else {
        showCompose(context, defaultDue: due);
      }
    }

    final header = Row(
      children: [
        SizedBox(width: gutter),
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Column(
              children: [
                Text(
                  widget.narrow ? labels[i].substring(0, 1) : labels[i],
                  style: TextStyle(fontSize: 12, color: c.faint),
                ),
                const SizedBox(height: 2),
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: widget.days[i].date == today ? c.accent : null,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${widget.days[i].day}',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: widget.days[i].date == today
                          ? Colors.white
                          : c.text,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );

    final allDay = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: gutter,
          child: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              tr('all-day'),
              style: TextStyle(fontSize: 10.5, color: c.faint),
            ),
          ),
        ),
        for (final d in widget.days)
          Expanded(
            child: DragTarget<Task>(
              onAcceptWithDetails: (det) => widget.onMove(
                det.data,
                makeInstant(
                  zonedParts(d.date).year,
                  zonedParts(d.date).month,
                  zonedParts(d.date).day,
                  23,
                  59,
                  0,
                ),
              ),
              builder: (context, cand, _) => Container(
                constraints: const BoxConstraints(minHeight: 28),
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: cand.isNotEmpty ? c.accentSoft : null,
                  border: Border(
                    left: BorderSide(color: c.divider),
                    bottom: BorderSide(color: c.divider),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final t in parts[d.date]!.allDay)
                      _Chip(task: t, onPick: widget.onPick, draggable: true),
                  ],
                ),
              ),
            ),
          ),
      ],
    );

    Widget column(DayCell d) {
      final timed = parts[d.date]!.timed;
      return Expanded(
        child: SizedBox(
          height: 24 * _hourHeight,
          child: Stack(
            children: [
              Column(
                children: [
                  for (var h = 0; h < 24; h++)
                    DragTarget<Task>(
                      onAcceptWithDetails: (det) {
                        final p = zonedParts(d.date);
                        widget.onMove(
                          det.data,
                          makeInstant(p.year, p.month, p.day, h, 0, 0),
                        );
                      },
                      builder: (context, cand, _) => Semantics(
                        container: true,
                        button: true,
                        label: '${d.day} ${_hh(h)}:00',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => slotTap(d.date, h),
                          child: Container(
                            height: _hourHeight,
                            decoration: BoxDecoration(
                              color: cand.isNotEmpty
                                  ? c.accentSoft
                                  : widget.moving != null
                                  ? c.accentSoft.withValues(alpha: 0.25)
                                  : null,
                              border: Border(
                                left: BorderSide(color: c.divider),
                                top: BorderSide(
                                  color: c.divider.withValues(alpha: 0.6),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              for (final i in timed)
                Positioned(
                  top:
                      (i.startHour * 60 + i.startMinute) / 60 * _hourHeight + 1,
                  left: 2,
                  right: 2,
                  height: math.max(20, i.durationMin / 60 * _hourHeight - 2),
                  child: _Block(info: i, onPick: widget.onPick),
                ),
              if (d.date == today) _NowLine(day: d.date),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        const SizedBox(height: 8),
        allDay,
        SizedBox(
          height: math.max(360, MediaQuery.sizeOf(context).height - 330),
          child: SingleChildScrollView(
            controller: _scroll,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: gutter,
                  child: Column(
                    children: [
                      for (var h = 0; h < 24; h++)
                        SizedBox(
                          height: _hourHeight,
                          child: Align(
                            alignment: Alignment.topRight,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 6, top: 2),
                              child: Text(
                                store.prefs.use24h
                                    ? '${_hh(h)}:00'
                                    : '${h % 12 == 0 ? 12 : h % 12}${h < 12 ? 'a' : 'p'}',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: c.faint,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                for (final d in widget.days) column(d),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({required this.info, required this.onPick});
  final TimedTaskInfo info;
  final ValueChanged<Task> onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = info.task;
    final editable = context.store.canEdit(t.projectId);
    final color = priorityDot(context, t);
    Widget block({double? width, double? height}) => Container(
      width: width,
      height: height,
      padding: const EdgeInsets.fromLTRB(6, 3, 4, 2),
      decoration: BoxDecoration(
        color: Color.alphaBlend(color.withValues(alpha: 0.16), c.bg),
        border: Border(left: BorderSide(color: color, width: 3)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        t.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11.5,
          color: c.text,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
    final tappable = Semantics(
      container: true,
      label: t.title,
      button: true,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => Nav.of(context).openTask(t),
        onLongPress: editable ? () => onPick(t) : null,
        child: MouseRegion(cursor: SystemMouseCursors.click, child: block()),
      ),
    );
    if (!editable || isPhone(context)) return tappable;
    return Draggable<Task>(
      data: t,
      feedback: Material(
        color: Colors.transparent,
        child: block(width: 140, height: 40),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: block()),
      child: tappable,
    );
  }
}

class _NowLine extends StatelessWidget {
  const _NowLine({required this.day});
  final int day;
  @override
  Widget build(BuildContext context) {
    final p = zonedParts(context.store.now);
    final c = context.c;
    return Positioned(
      top: (p.hour * 60 + p.minute) / 60 * _hourHeight,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Row(
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: c.danger,
                shape: BoxShape.circle,
              ),
            ),
            Expanded(child: Container(height: 1.5, color: c.danger)),
          ],
        ),
      ),
    );
  }
}
