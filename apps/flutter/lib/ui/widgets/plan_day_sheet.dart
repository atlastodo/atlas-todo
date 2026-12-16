// "Plan your day" (spec/lists.md L-PD-1…4), after apps/mobile/src/ui/PlanDaySheet.tsx.
// The decisions are local; Apply writes only the changed due dates, as one undoable step.

import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/plan_day.dart';
import '../../core/zoned_time.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../theme.dart';
import 'common.dart';
import '../../core/strings.dart';
import 'sheet.dart';

Future<void> showPlanDay(BuildContext context) =>
    openOnce(context, 'plan-day', () {
      final wide = !isPhone(context);
      if (wide) {
        return showDialog(
          context: context,
          builder: (_) => Dialog(
            insetPadding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640, maxHeight: 720),
              child: const _PlanDay(),
            ),
          ),
        );
      }
      return showSheet(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) =>
            const FractionallySizedBox(heightFactor: 0.9, child: _PlanDay()),
      );
    });

class _PlanDay extends StatefulWidget {
  const _PlanDay();
  @override
  State<_PlanDay> createState() => _PlanDayState();
}

class _PlanDayState extends State<_PlanDay> {
  final _decisions = <String, PlanDayDecision>{};
  final _pulledIn = <Task>[];
  bool _showUpcoming = false;
  late final int _now = context.readStore.now;
  late final List<PlanDayItem> _base = planDayItems(
    context.readStore.liveTasks.where((t) => t.parentId == null),
    _now,
  );

  List<PlanDayItem> get _items => [
    ..._base,
    for (final t in _pulledIn) (task: t, bucket: PlanDayBucket.upcoming),
  ];

  void _apply() {
    final store = context.readStore;
    final writes = planDayWrites(_items, _decisions, endOfDay(_now));
    Navigator.pop(context);
    if (writes.isEmpty) return;
    final undo = store.changedSince(store.applyPlanDay(writes));
    toast(
      context,
      trn('Planned {{count}} task', 'Planned {{count}} tasks', writes.length),
      action: tr('Undo'),
      onAction: () => store.restoreSnapshots(undo),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final items = _items;
    final upcoming = planDayUpcoming(
      store.liveTasks.where((t) => t.parentId == null),
      _now,
    ).where((t) => !_pulledIn.contains(t)).toList();
    final changes = planDayWrites(items, _decisions, endOfDay(_now)).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Plan your day'),
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      trn(
                        '{{count}} task to review',
                        '{{count}} tasks to review',
                        items.length,
                      ),
                      style: TextStyle(color: c.muted),
                    ),
                  ],
                ),
              ),
              IconBtn(
                icon: Icons.close,
                tooltip: tr('Close'),
                onTap: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            children: [
              if (items.isEmpty)
                EmptyState(
                  icon: Icons.wb_sunny_outlined,
                  title: tr('Nothing to plan'),
                  message: tr(
                    'Nothing is overdue or due today. You can still pull something in from the next 7 days.',
                  ),
                ),
              for (final item in items)
                _PlanRow(
                  item: item,
                  now: _now,
                  decision: _decisions[item.task.id],
                  onDecide: (d) => setState(() => _decisions[item.task.id] = d),
                ),
              const SizedBox(height: 12),
              if (!_showUpcoming)
                DashedAddButton(
                  label: tr('Add from upcoming'),
                  onTap: () => setState(() => _showUpcoming = true),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
                  child: Caps(tr('Next 7 days'), color: c.faint),
                ),
                if (upcoming.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      tr('Nothing due in the next 7 days'),
                      style: TextStyle(color: c.faint),
                    ),
                  ),
                for (final t in upcoming)
                  ListTile(
                    dense: true,
                    title: Text(t.title),
                    subtitle: Text(
                      formatDueRelative(t.dueAt!, _now),
                      style: TextStyle(color: c.faint),
                    ),
                    trailing: TextButton.icon(
                      onPressed: () => setState(() {
                        _pulledIn.add(t);
                        _decisions[t.id] = const Keep();
                      }),
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(tr('Add')),
                    ),
                  ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: FilledButton(
            onPressed: changes == 0 ? null : _apply,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            child: Text(
              changes == 0
                  ? tr('Apply changes')
                  : tr('Apply changes ({{count}})', {'count': changes}),
            ),
          ),
        ),
      ],
    );
  }
}

class _PlanRow extends StatelessWidget {
  const _PlanRow({
    required this.item,
    required this.now,
    required this.decision,
    required this.onDecide,
  });
  final PlanDayItem item;
  final int now;
  final PlanDayDecision? decision;
  final ValueChanged<PlanDayDecision> onDecide;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = item.task;
    final overdue = item.bucket == PlanDayBucket.overdue;
    final changed =
        decision is Postpone ||
        (decision is Keep && item.bucket == PlanDayBucket.upcoming);
    final String status = switch (decision) {
      Postpone(:final dueAt) => tr('Moves to {{date}}', {
        'date': formatDueRelative(dueAt, now),
      }),
      Keep() when item.bucket == PlanDayBucket.upcoming => tr(
        'Added from upcoming',
      ),
      _ => formatDueRelative(t.dueAt!, now),
    };

    Widget choice(String label, bool on, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(left: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: on,
        onSelected: (_) => onTap(),
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
      ),
    );

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 6,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 200, maxWidth: 320),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.title, style: const TextStyle(fontSize: 15)),
                Text(
                  status,
                  // L-PD-2b: a decided change stands out; an undecided overdue date stays red.
                  style: TextStyle(
                    fontSize: 12.5,
                    color: changed
                        ? c.accentText
                        : overdue
                        ? c.danger
                        : c.faint,
                  ),
                ),
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              choice(
                tr('Keep'),
                decision is Keep,
                () => onDecide(const Keep()),
              ),
              // HV-1: the chip itself opens the days under it; no box of its own around it.
              Builder(
                builder: (ctx) =>
                    choice(tr('Postpone'), decision is Postpone, () async {
                      final ms = await showMenuBelow<int>(ctx, [
                        for (final o in planDayPostponeOptions(now))
                          PopupMenuItem(
                            value: o.dueAt,
                            child: Text(formatDueRelative(o.dueAt, now)),
                          ),
                      ]);
                      if (ms != null) onDecide(Postpone(ms));
                    }),
              ),
              choice(
                tr('Later'),
                decision is Later,
                () => onDecide(const Later()),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
