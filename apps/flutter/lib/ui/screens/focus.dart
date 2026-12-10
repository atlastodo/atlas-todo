// FO-1: the Focus view (after FocusScreen.tsx): the pomodoro clock, its task, the controls, the
// cycle and today's focused time. FO-2: the bar that keeps a running timer in sight elsewhere.

import 'package:material_ui/material_ui.dart';

import '../../core/collate.dart';
import '../../core/pomodoro.dart';
import '../../core/zoned_time.dart';
import '../../data/store.dart';
import '../nav.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../../core/strings.dart';

String phaseLabel(Phase p) => switch (p) {
  Phase.work => tr('Focus'),
  Phase.shortBreak => tr('Short break'),
  Phase.longBreak => tr('Long break'),
};

/// "1h 5m", "25m", "40s".
String formatFocused(int ms) {
  final m = ms ~/ 60000;
  if (m >= 60) return '${m ~/ 60}h ${m % 60}m';
  if (m > 0) return '${m}m';
  return '${ms ~/ 1000}s';
}

class FocusScreen extends StatefulWidget {
  const FocusScreen({super.key, this.taskId});
  final String? taskId;
  @override
  State<FocusScreen> createState() => _FocusScreenState();
}

class _FocusScreenState extends State<FocusScreen> {
  late String? _taskId = widget.taskId;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final focus = store.focus;
    return ListenableBuilder(
      listenable: focus,
      builder: (context, _) {
        final c = context.c;
        final r = focus.run;
        final cfg = focus.config;
        final taskId = r?.taskId ?? _taskId;
        final task = taskId == null ? null : store.task(taskId);
        final phase = r?.phase ?? Phase.work;
        final remaining = r?.remainingMs ?? phaseDurationMs(Phase.work, cfg);
        final status = r == null
            ? tr('Ready')
            : r.awaitingStart
            ? '${phaseLabel(phase)} · ${tr('ready')}'
            : r.running
            ? (phase == Phase.work ? tr('Focusing…') : phaseLabel(phase))
            : tr('Paused');
        final every = cfg.longBreakEvery.floor() < 1
            ? 1
            : cfg.longBreakEvery.floor();
        final done = (r?.completedWork ?? 0) % every;
        final todayStart = startOfDay(store.now);
        final todaySessions = store.focusSessions
            .where((s) => s.endedAt >= todayStart)
            .toList();
        final open = store.liveTasks.where((t) => !t.isCompleted).toList()
          ..sort((a, b) => compareText(a.title, b.title, Strings.language));

        Widget button(
          String label,
          IconData icon,
          VoidCallback onTap, {
          bool primary = false,
        }) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: primary
              ? FilledButton.icon(
                  onPressed: onTap,
                  icon: Icon(icon),
                  label: Text(label),
                )
              : OutlinedButton.icon(
                  onPressed: onTap,
                  icon: Icon(icon),
                  label: Text(label),
                ),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(title: tr('Focus')),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                children: [
                  ContentWidth(
                    maxWidth: 560,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Caps(tr('Task'), color: c.faint),
                        const SizedBox(height: 6),
                        DropdownButton<String?>(
                          key: const ValueKey('focus-task'),
                          isExpanded: true,
                          value: open.any((t) => t.id == taskId)
                              ? taskId
                              : null,
                          hint: Text(tr('No task')),
                          onChanged: r != null
                              ? null
                              : (v) => setState(() => _taskId = v),
                          items: [
                            DropdownMenuItem<String?>(
                              value: null,
                              child: Text(tr('No task')),
                            ),
                            for (final t in open)
                              DropdownMenuItem<String?>(
                                value: t.id,
                                child: Text(
                                  t.title,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                        ),
                        if (taskId == null)
                          Text(
                            tr('Tracked, but not counted against a task'),
                            style: TextStyle(color: c.faint, fontSize: 12.5),
                          ),
                        const SizedBox(height: 28),
                        Center(
                          child: Text(
                            phaseLabel(phase),
                            style: TextStyle(
                              color: phase == Phase.work ? c.accent : c.success,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Center(
                          child: Text(
                            formatClock(remaining),
                            key: const ValueKey('focus-clock'),
                            style: const TextStyle(
                              fontSize: 72,
                              fontWeight: FontWeight.w300,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        Center(
                          child: Text(status, style: TextStyle(color: c.muted)),
                        ),
                        const SizedBox(height: 20),
                        Wrap(
                          alignment: WrapAlignment.center,
                          runSpacing: 8,
                          children: [
                            if (r == null)
                              button(
                                tr('Start focus'),
                                Icons.play_arrow,
                                () => focus.start(_taskId),
                                primary: true,
                              )
                            else ...[
                              if (r.running)
                                button(
                                  tr('Pause'),
                                  Icons.pause,
                                  focus.pause,
                                  primary: true,
                                )
                              else
                                button(
                                  r.awaitingStart
                                      ? switch (phase) {
                                          Phase.shortBreak => tr(
                                            'Start short break',
                                          ),
                                          Phase.longBreak => tr(
                                            'Start long break',
                                          ),
                                          Phase.work => tr('Start focus'),
                                        }
                                      : tr('Resume'),
                                  Icons.play_arrow,
                                  focus.resume,
                                  primary: true,
                                ),
                              button(
                                tr('Skip phase'),
                                Icons.skip_next,
                                focus.skip,
                              ),
                              button(tr('Stop focus'), Icons.stop, focus.stop),
                            ],
                          ],
                        ),
                        const SizedBox(height: 12),
                        Center(
                          child: Text(
                            tr('{{done}} of {{every}} until a long break', {
                              'done': done,
                              'every': every,
                            }),
                            style: TextStyle(color: c.faint, fontSize: 12.5),
                          ),
                        ),
                        if (task != null) ...[
                          const SizedBox(height: 24),
                          Text(
                            task.estimateMin != null
                                ? tr(
                                    'Tracked on “{{title}}”: {{time}} of {{count}} min estimated',
                                    {
                                      'title': task.title,
                                      'time': formatFocused(
                                        focus.focusedMs(taskId: task.id),
                                      ),
                                      'count': task.estimateMin,
                                    },
                                  )
                                : tr('Tracked on “{{title}}”: {{time}}', {
                                    'title': task.title,
                                    'time': formatFocused(
                                      focus.focusedMs(taskId: task.id),
                                    ),
                                  }),
                            style: TextStyle(color: c.muted),
                          ),
                        ],
                        const SizedBox(height: 24),
                        Caps(tr('Today'), color: c.faint),
                        const SizedBox(height: 4),
                        Text(
                          '${formatFocused(todaySessions.fold(0, (a, s) => a + s.durationMs))} · ${trn('{{count}} session', '{{count}} sessions', todaySessions.length)}',
                          key: const ValueKey('focus-today'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// FO-2: while a timer runs and its view is not showing, a small bar with the phase and clock: tap
/// to open Focus; pause or resume in place.
class FocusBar extends StatelessWidget {
  const FocusBar({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final focus = store.focus;
    return ListenableBuilder(
      listenable: focus,
      builder: (context, _) {
        final r = focus.run;
        final nav = Nav.maybeOf(context);
        if (r == null ||
            !store.prefs.focusEnabled ||
            nav?.current.kind == DestKind.focus) {
          return const SizedBox.shrink();
        }
        final c = context.c;
        final task = r.taskId == null ? null : store.task(r.taskId!);
        return Material(
          key: const ValueKey('focus-bar'),
          color: c.raised,
          elevation: 6,
          borderRadius: BorderRadius.circular(24),
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: () => nav?.go(const Destination(DestKind.focus)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    r.phase == Phase.work
                        ? Icons.timer_outlined
                        : Icons.coffee_outlined,
                    size: 18,
                    color: r.phase == Phase.work ? c.accent : c.success,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    formatClock(r.remainingMs),
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (task != null)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 160),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          task.title,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.muted, fontSize: 13),
                        ),
                      ),
                    ),
                  IconBtn(
                    icon: r.running ? Icons.pause : Icons.play_arrow,
                    tooltip: r.running ? tr('Pause') : tr('Resume'),
                    onTap: r.running ? focus.pause : focus.resume,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Starts focusing on [taskId] and shows the Focus view.
void focusOn(BuildContext context, String? taskId) {
  context.readStore.focus.start(taskId);
  Nav.of(context).go(const Destination(DestKind.focus));
}
