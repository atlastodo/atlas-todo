// RP-1: the repeat presets and the structured editor (every N, weekdays, after completion), shared
// by a task's detail and the compose bar's Repeat sheet (QA-14).

import 'package:material_ui/material_ui.dart';

import '../../core/recurrence.dart';
import '../../core/strings.dart';
import '../theme.dart';
import 'common.dart';
import 'sheet.dart';

class RepeatEditor extends StatelessWidget {
  const RepeatEditor({
    super.key,
    required this.rule,
    required this.onChanged,
    this.footer,
  });

  /// The RRULE, or null for no repeat.
  final String? rule;
  final ValueChanged<String?> onChanged;

  /// Under the editor while a rule is set (a task's next date).
  final Widget? footer;

  String? _preset(Rule? rule) {
    if (rule == null) return null;
    if (rule.interval != 1 ||
        rule.bymonthday != null && rule.freq != Freq.monthly) {
      return 'custom';
    }
    if (rule.freq == Freq.weekly &&
        rule.byday.length == 5 &&
        rule.byday.every((d) => d < 5)) {
      return 'weekdays';
    }
    if (rule.freq == Freq.weekly && rule.byday.isNotEmpty) return 'custom';
    return rule.freq.name;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final rule = this.rule != null ? parseRule(this.rule!) : null;
    final preset = _preset(rule);
    Widget chip(String label, bool selected, VoidCallback onTap) =>
        _Choice(label: label, selected: selected, onTap: onTap);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            chip(tr('Does not repeat'), preset == null, () => onChanged(null)),
            chip(tr('Daily'), preset == 'daily', () => onChanged('FREQ=DAILY')),
            chip(
              'Weekdays',
              preset == 'weekdays',
              () => onChanged('FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR'),
            ),
            chip(
              tr('Weekly'),
              preset == 'weekly',
              () => onChanged('FREQ=WEEKLY'),
            ),
            chip(
              tr('Monthly'),
              preset == 'monthly',
              () => onChanged('FREQ=MONTHLY'),
            ),
            chip(
              tr('Yearly'),
              preset == 'yearly',
              () => onChanged('FREQ=YEARLY'),
            ),
            chip('Custom…', preset == 'custom', () async {
              final r = await promptText(
                context,
                title: tr('Custom repeat'),
                initial: this.rule ?? 'FREQ=WEEKLY;INTERVAL=2;BYDAY=MO',
                hint: 'RRULE, e.g. FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH',
              );
              if (r == null || r.isEmpty || !context.mounted) return;
              if (parseRule(r) == null) {
                toast(context, tr('That rule is not valid'));
              } else {
                onChanged(r);
              }
            }),
          ],
        ),
        if (rule != null) ...[
          // RP-1: every N units, and on which weekdays.
          const SizedBox(height: 12),
          Row(
            children: [
              Text(tr('Every'), style: TextStyle(color: c.muted)),
              const SizedBox(width: 6),
              IconBtn(
                key: const ValueKey('interval-minus'),
                icon: Icons.remove,
                size: 18,
                tooltip: tr('Less often'),
                onTap: rule.interval > 1
                    ? () => onChanged(
                        ruleToString(
                          rule.copyWith(interval: rule.interval - 1),
                        ),
                      )
                    : null,
              ),
              SizedBox(
                width: 32,
                child: Text(
                  '${rule.interval}',
                  key: const ValueKey('interval'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              IconBtn(
                key: const ValueKey('interval-plus'),
                icon: Icons.add,
                size: 18,
                tooltip: tr('More apart'),
                onTap: rule.interval < 99
                    ? () => onChanged(
                        ruleToString(
                          rule.copyWith(interval: rule.interval + 1),
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 6),
              Text(switch (rule.freq) {
                Freq.daily => rule.interval == 1 ? 'day' : 'days',
                Freq.weekly => rule.interval == 1 ? 'week' : 'weeks',
                Freq.monthly => rule.interval == 1 ? 'month' : 'months',
                Freq.yearly => rule.interval == 1 ? 'year' : 'years',
              }, style: TextStyle(color: c.muted)),
            ],
          ),
          if (rule.freq == Freq.weekly) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (i, d) in [
                  tr('Mon'),
                  tr('Tue'),
                  tr('Wed'),
                  tr('Thu'),
                  tr('Fri'),
                  tr('Sat'),
                  tr('Sun'),
                ].indexed)
                  FilterChip(
                    key: ValueKey('day-$i'),
                    label: Text(d),
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    selected: rule.byday.contains(i),
                    onSelected: (on) => onChanged(
                      ruleToString(
                        rule.copyWith(
                          byday: on
                              ? ([...rule.byday, i]..sort())
                              : [...rule.byday.where((x) => x != i)],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  formatRule(this.rule!) ?? '',
                  key: const ValueKey('rule-summary'),
                  style: TextStyle(color: c.muted, fontSize: 13.5),
                ),
              ),
              Text(
                tr('After completion'),
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
              Switch(
                value: rule.mode == RecurMode.afterCompletion,
                onChanged: (v) => onChanged(
                  ruleToString(
                    rule.copyWith(
                      mode: v
                          ? RecurMode.afterCompletion
                          : RecurMode.onSchedule,
                    ),
                  ),
                ),
              ),
            ],
          ),
          ?footer,
        ],
      ],
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Hover(
      cursor: SystemMouseCursors.click,
      builder: (_, h) => GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? c.accentSoft : (h ? c.hover : c.surface),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: selected ? c.accent : c.border,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontSize: 14,
              color: selected ? c.accentText : c.text,
            ),
          ),
        ),
      ),
    );
  }
}

/// QA-14: the compose bar's Repeat as a bottom sheet with the editor. Resolves to the chosen rule
/// (`rule` null: does not repeat), or null when closed without Done.
Future<({String? rule})?> pickRepeatSheet(
  BuildContext context,
  String? current,
) => openOnce(
  context,
  'pick-repeat',
  () => showSheet<({String? rule})>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _RepeatSheet(initial: current),
  ),
);

class _RepeatSheet extends StatefulWidget {
  const _RepeatSheet({this.initial});
  final String? initial;
  @override
  State<_RepeatSheet> createState() => _RepeatSheetState();
}

class _RepeatSheetState extends State<_RepeatSheet> {
  late String? _rule = widget.initial;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(
        key: const ValueKey('repeat-sheet'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('Repeat'),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              FilledButton(
                key: const ValueKey('repeat-done'),
                onPressed: () => Navigator.pop(context, (rule: _rule)),
                child: Text(tr('Done')),
              ),
            ],
          ),
          const SizedBox(height: 12),
          RepeatEditor(
            rule: _rule,
            onChanged: (r) => setState(() => _rule = r),
          ),
        ],
      ),
    ),
  );
}
