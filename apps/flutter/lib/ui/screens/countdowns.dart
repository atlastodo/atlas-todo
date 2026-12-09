// CD-1: countdowns to the weekend, the month's end and the year's end, after CountdownScreen.tsx.
// Ticks every second; the maths is core `countdown.dart`.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/countdown.dart';
import '../../core/format.dart';
import '../../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../../core/strings.dart';

class CountdownScreen extends StatefulWidget {
  const CountdownScreen({super.key});
  @override
  State<CountdownScreen> createState() => _CountdownScreenState();
}

class _CountdownScreenState extends State<CountdownScreen> {
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final now = store.now;
    final on = store.prefs.countdownPresets;
    void toggle(CountdownPreset p) {
      final id = presetId(p);
      store.setPrefs(
        (x) => x.countdownPresets = on.contains(id)
            ? [...on.where((e) => e != id)]
            : [...on, id],
      );
    }

    final enabled = [
      for (final id in on)
        ?CountdownPreset.values.where((p) => presetId(p) == id).firstOrNull,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(title: tr('Countdowns')),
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
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Caps(tr('Presets'), color: c.faint),
                        for (final p in CountdownPreset.values)
                          FilterChip(
                            label: Text(presetLabel(p)),
                            selected: on.contains(presetId(p)),
                            onSelected: (_) => toggle(p),
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    if (enabled.isEmpty)
                      EmptyState(
                        icon: Icons.hourglass_empty,
                        title: tr('No countdowns yet'),
                        message: tr(
                          'Tap a preset, such as The weekend, to see how much time is left until it.',
                        ),
                      )
                    else
                      for (final p in enabled)
                        _card(
                          context,
                          p,
                          presetTarget(p, now),
                          now,
                          () => toggle(p),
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

  Widget _card(
    BuildContext context,
    CountdownPreset p,
    int target,
    int now,
    VoidCallback remove,
  ) {
    final c = context.c;
    final cd = countdownTo(target, now);
    return Container(
      key: ValueKey('countdown-${presetId(p)}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      decoration: BoxDecoration(
        color: cd.overdue ? c.danger.withValues(alpha: 0.08) : c.raised,
        border: Border.all(color: cd.overdue ? c.danger : c.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  presetLabel(p),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  '${formatDateLong(target)}, ${formatTime(target)}',
                  style: TextStyle(color: c.faint, fontSize: 12.5),
                ),
              ],
            ),
          ),
          Text(
            cd.label,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: cd.overdue ? c.danger : c.text,
            ),
          ),
          IconBtn(
            icon: Icons.close,
            tooltip: tr('Remove preset'),
            onTap: remove,
          ),
        ],
      ),
    );
  }
}
