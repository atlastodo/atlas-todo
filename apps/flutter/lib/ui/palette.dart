// The command palette (spec/navigation.md N-4), the compose sheet behind the + button (QA-6) and
// the shortcuts help (N-5), after apps/mobile/src/ui/CommandPalette.tsx, FloatingAddButton.tsx and
// ShortcutsHelp.tsx.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/format.dart';
import '../core/fuzzy.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'nav.dart';
import 'screens/habits.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/quick_add_field.dart';
import 'widgets/sheet.dart' show isPhone, openOnce;
import 'icons.dart';
import '../core/strings.dart';

// ─── Compose ────────────────────────────────────────────────────────────────

/// Opens quick add in a sheet (phones) or a dialog (wide). It stays open for the next task.
Future<void> showCompose(
  BuildContext context, {
  String? projectId,
  String? sectionId,
  String? parentId,
  String? labelId,
  int? defaultDue,
}) => openOnce(context, 'compose', () {
  final wide = !isPhone(context);
  Widget body(BuildContext ctx) => Padding(
    padding: EdgeInsets.fromLTRB(
      16,
      wide ? 16 : 0,
      16,
      16 + MediaQuery.viewInsetsOf(ctx).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        QuickAddField(
          projectId: projectId,
          sectionId: sectionId,
          parentId: parentId,
          labelId: labelId,
          defaultDue: defaultDue,
          autofocus: true,
          hint: tr('e.g. Call the dentist tomorrow 9am p2 #Home'),
          onClose: () => Navigator.pop(ctx),
          onCreated: (t) => addedToast(context, t),
        ),
      ],
    ),
  );
  if (wide) {
    return showDialog(
      context: context,
      builder: (ctx) => Dialog(
        alignment: const Alignment(0, -0.5),
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: body(ctx),
        ),
      ),
    );
  }
  // QA-7: on phones the sheet rides on the keyboard, closes once a task is added, and asks before
  // throwing a draft away.
  var draft = false;
  // The sheet's own drag would close it without asking, so the handle pops through PopScope.
  // QA-16: a card with rounded top corners over a dimmed backdrop, as atlas-todo's.
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    enableDrag: false,
    backgroundColor: context.c.surface,
    barrierColor: Colors.black.withValues(alpha: 0.4),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (!draft ||
            await confirm(
              ctx,
              title: tr('Discard task?'),
              message: tr('What you typed will be lost.'),
              action: tr('Discard'),
            )) {
          if (ctx.mounted) Navigator.of(ctx).pop();
        }
      },
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          14,
          0,
          14,
          16 + MediaQuery.viewInsetsOf(ctx).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragEnd: (d) {
                if ((d.primaryVelocity ?? 0) > 200) Navigator.maybePop(ctx);
              },
              child: Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 8),
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: ctx.c.faint.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
            QuickAddField(
              key: const ValueKey('compose-sheet'),
              projectId: projectId,
              sectionId: sectionId,
              parentId: parentId,
              labelId: labelId,
              defaultDue: defaultDue,
              sheet: true,
              autofocus: true,
              hint: tr('e.g. Call the dentist tomorrow 9am p2 #Home'),
              onDraftChanged: (d) => draft = d,
              onClose: () => Navigator.maybePop(ctx),
              onCreated: (t) {
                draft = false;
                Navigator.pop(ctx);
                addedToast(context, t);
              },
            ),
          ],
        ),
      ),
    ),
  );
});

// ─── Command palette ────────────────────────────────────────────────────────

class _Command {
  const _Command(
    this.icon,
    this.label,
    this.run, {
    this.hint,
    this.color,
    this.keywords,
  });
  final IconData icon;
  final String label;

  /// Extra words it answers to (PA-2), not shown.
  final String? keywords;
  final String? hint;
  final Color? color;
  final void Function(BuildContext) run;
}

Future<void> showCommandPalette(BuildContext context) => openOnce(
  context,
  'palette',
  () => showDialog(
    context: context,
    builder: (_) => Nav(
      current: Nav.of(context).current,
      go: Nav.of(context).go,
      openTask: Nav.of(context).openTask,
      child: const _Palette(),
    ),
  ),
);

class _Palette extends StatefulWidget {
  const _Palette();
  @override
  State<_Palette> createState() => _PaletteState();
}

class _PaletteState extends State<_Palette> {
  final _ctrl = TextEditingController();
  int _index = 0;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  List<_Command> _commands(BuildContext context) {
    final phone = isPhone(context);
    final store = context.store;
    final nav = Nav.of(context);
    void go(Destination d) => nav.go(d);
    final q = _ctrl.text.trim().toLowerCase();
    String? routineOf(Habit h) => h.parentId == null
        ? null
        : store.habits.where((g) => g.id == h.parentId).firstOrNull?.name;
    final views = <_Command>[
      _Command(
        Icons.wb_sunny_outlined,
        tr('Today'),
        (_) => go(const Destination(DestKind.today)),
        hint: tr('View'),
        keywords: 'go to view',
      ),
      _Command(
        Icons.event_outlined,
        tr('Upcoming'),
        (_) => go(const Destination(DestKind.upcoming)),
        hint: tr('View'),
        keywords: 'go to view',
      ),
      _Command(
        Icons.inbox_outlined,
        tr('Inbox'),
        (_) => go(const Destination(DestKind.inbox)),
        hint: tr('View'),
        keywords: 'go to view',
      ),
      _Command(
        Icons.checklist,
        tr('All tasks'),
        (_) => go(const Destination(DestKind.all)),
        hint: tr('View'),
        keywords: 'go to view',
      ),
      _Command(
        Icons.tag,
        tr('Projects'),
        (_) => go(const Destination(DestKind.projects)),
        hint: tr('View'),
        keywords: 'go to view',
      ),
      _Command(
        Icons.calendar_month_outlined,
        tr('Calendar'),
        (_) => go(const Destination(DestKind.calendar)),
        hint: tr('View'),
        keywords: 'go to view',
      ),
      _Command(
        Icons.filter_list,
        tr('Filters'),
        (_) => go(const Destination(DestKind.filters)),
        hint: tr('View'),
        keywords: 'go to view',
      ),
      if (store.prefs.habitsEnabled)
        _Command(
          Icons.local_fire_department_outlined,
          tr('Habits'),
          (_) => go(const Destination(DestKind.habits)),
          hint: tr('View'),
          keywords: 'go to view',
        ),
      if (store.prefs.statsEnabled)
        _Command(
          Icons.bar_chart,
          tr('Stats'),
          (_) => go(const Destination(DestKind.stats)),
          hint: tr('View'),
          keywords: 'go to view',
        ),
      _Command(
        Icons.history,
        tr('Activity'),
        (_) => go(const Destination(DestKind.activity)),
        hint: tr('View'),
        keywords: 'go to view history feed log',
      ),
      if (store.prefs.focusEnabled)
        _Command(
          Icons.timer_outlined,
          tr('Focus'),
          (_) => go(const Destination(DestKind.focus)),
          hint: tr('View'),
          keywords: 'go to view pomodoro timer',
        ),
      _Command(
        Icons.check_circle_outline,
        tr('Completed'),
        (_) => go(const Destination(DestKind.completed)),
        hint: tr('View'),
        keywords: 'go to view',
      ),
      _Command(
        Icons.archive_outlined,
        trc('Archive', 'place'),
        (_) => go(const Destination(DestKind.archive)),
        hint: tr('View'),
        keywords: 'go to view',
      ),
      _Command(
        Icons.delete_outline,
        tr('Recently deleted'),
        (_) => go(const Destination(DestKind.trash)),
        hint: tr('View'),
        keywords: 'go to view',
      ),
      _Command(
        Icons.settings_outlined,
        tr('Settings'),
        (_) => go(const Destination(DestKind.settings)),
        hint: tr('View'),
        keywords: 'preferences options',
      ),
      for (final p in store.activeProjects)
        _Command(
          iconFor(p.icon),
          p.name,
          (_) => go(Destination(DestKind.project, p.id)),
          hint: tr('Project'),
          color: hex(p.color),
          keywords: '${p.name} project board',
        ),
      // PA-5: a folder is not a page; Projects opens with it expanded.
      for (final f in store.activeFolders)
        _Command(
          iconFor(f.icon, fallback: Icons.folder_outlined),
          f.name,
          (_) {
            store.revealFolder(f);
            go(const Destination(DestKind.projects));
          },
          hint: tr('Folder'),
          color: hex(f.color),
          keywords: '${f.name} folder projects',
        ),
      // PA-3: habits and routines open their page.
      if (store.prefs.habitsEnabled)
        for (final h in store.activeHabits)
          if (h.isGroup)
            _Command(
              iconFor(h.icon),
              h.name,
              (ctx) => openHabit(ctx, h),
              hint: tr('Routine'),
              color: hex(h.color),
              keywords: '${h.name} habit group routine',
            )
          else
            _Command(
              iconFor(h.icon),
              h.name,
              (ctx) => openHabit(ctx, h),
              hint: routineOf(h) ?? tr('Habit'),
              color: hex(h.color),
              keywords:
                  '${h.name} habit streak${routineOf(h) == null ? '' : ' ${routineOf(h)}'}',
            ),
      for (final f in store.filters)
        _Command(
          iconFor(f.icon, fallback: Icons.filter_list),
          f.name,
          (_) => go(Destination(DestKind.filter, f.id)),
          hint: tr('Filter'),
          color: hex(f.color),
          keywords: '${f.name} ${f.query} filter',
        ),
      for (final l in store.labels)
        _Command(
          Icons.label_outline,
          l.name,
          (_) => go(Destination(DestKind.label, l.id)),
          hint: tr('Label'),
          color: hex(l.color),
        ),
      _Command(
        Icons.add,
        tr('Add a task'),
        (ctx) => showCompose(ctx),
        hint: phone ? null : 'Q',
      ),
      _Command(Icons.dark_mode_outlined, tr('Toggle dark mode'), (_) {
        final dark = Theme.of(context).brightness == Brightness.dark;
        store.setPrefs(
          (p) => p.themeMode = dark ? ThemeMode.light : ThemeMode.dark,
        );
      }, hint: tr('Command')),
      // N-10: no keyboard hints on phones.
      if (!phone)
        _Command(
          Icons.keyboard_outlined,
          tr('Keyboard shortcuts'),
          (ctx) => showShortcutsHelp(ctx),
          hint: '?',
        ),
    ];
    // PA-2: fuzzy ranking (fuzzy.ts), on the label or the command's keywords.
    final matching = filterActions(
      q,
      views,
      label: (c) => c.label,
      keywords: (c) => c.keywords,
    ).take(q.isEmpty ? views.length : 12).toList();
    if (q.isEmpty) return matching;
    final tasks = store.search(q).take(8);
    return [
      ...matching,
      for (final t in tasks)
        _Command(
          t.isCompleted ? Icons.check_circle : Icons.radio_button_unchecked,
          t.title,
          (_) => Nav.of(context).openTask(t),
          hint: t.dueAt != null
              ? formatDueRelative(t.dueAt!, store.now)
              : store.breadcrumb(t),
        ),
    ];
  }

  void _run(BuildContext context, _Command c) {
    final outer = Navigator.of(context);
    outer.pop();
    c.run(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final items = _commands(context);
    if (_index >= items.length) _index = items.isEmpty ? 0 : items.length - 1;
    return Dialog(
      alignment: const Alignment(0, -0.6),
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 520),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowDown): () => setState(
              () => _index = (_index + 1).clamp(0, items.length - 1),
            ),
            const SingleActivator(LogicalKeyboardKey.arrowUp): () => setState(
              () => _index = (_index - 1).clamp(0, items.length - 1),
            ),
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  controller: _ctrl,
                  autofocus: true,
                  onChanged: (_) => setState(() => _index = 0),
                  onSubmitted: (_) =>
                      items.isEmpty ? null : _run(context, items[_index]),
                  style: const TextStyle(fontSize: 16),
                  decoration: InputDecoration(
                    hintText: tr('Search tasks, views, projects and commands…'),
                    prefixIcon: Icon(Icons.search, color: c.faint),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                ),
              ),
              Divider(color: c.divider, height: 1),
              Flexible(
                child: items.isEmpty
                    ? Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(tr('No matches')),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.all(6),
                        itemCount: items.length,
                        itemBuilder: (context, i) {
                          final it = items[i];
                          return Hover(
                            cursor: SystemMouseCursors.click,
                            builder: (_, h) => GestureDetector(
                              onTap: () => _run(context, it),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: i == _index
                                      ? c.selected
                                      : (h ? c.hover : null),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      it.icon,
                                      size: 18,
                                      color: it.color ?? c.muted,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        it.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 14.5),
                                      ),
                                    ),
                                    if (it.hint != null)
                                      Text(
                                        it.hint!,
                                        style: TextStyle(
                                          color: c.faint,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Shortcuts help ─────────────────────────────────────────────────────────

List<(String, List<(String, String)>)> get shortcutGroups =>
    <(String, List<(String, String)>)>[
      (
        tr('Global'),
        [
          ('Ctrl K', tr('Command palette')),
          ('/', tr('Search')),
          ('?', tr('This help')),
          ('H', tr('Habits')),
          ('Q  A', tr('Add a task')),
        ],
      ),
      (
        tr('Navigation'),
        [
          ('J  K', tr('Next / previous task')),
          ('O  Enter', tr('Open the task')),
        ],
      ),
      (
        tr('Task actions'),
        [
          ('C  X', tr('Complete')),
          ('T', tr('Reschedule')),
          ('F2', tr('Rename')),
          ('#  Del  ⌫', tr('Delete')),
        ],
      ),
      (
        tr('Clipboard'),
        [
          ('Ctrl C', tr('Copy tasks')),
          ('Ctrl X', tr('Cut tasks')),
          ('Ctrl D', tr('Duplicate tasks')),
        ],
      ),
      (
        tr('Selection'),
        [('Ctrl A', tr('Select all')), ('Esc', tr('Clear the selection'))],
      ),
      (tr('History'), [('Ctrl Z', tr('Undo')), ('Ctrl ⇧ Z', tr('Redo'))]),
    ];

// N-5b: header and Close stay put, the groups scroll; two columns from 560 px wide.
Future<void> showShortcutsHelp(BuildContext context) => openOnce(
  context,
  'shortcuts',
  () => showDialog(
    context: context,
    builder: (ctx) {
      final c = ctx.c;
      return Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 8, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr('Keyboard shortcuts'),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Close'),
                      icon: Icon(Icons.close, size: 20, color: c.muted),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: c.border),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                  child: LayoutBuilder(
                    builder: (_, box) {
                      final groups = [
                        for (final g in shortcutGroups)
                          _ShortcutGroup(g.$1, g.$2),
                      ];
                      if (box.maxWidth < 520) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: groups,
                        );
                      }
                      // Balanced by row count (a heading counts as one), in listed order.
                      final rows = [for (final g in groups) g.keys.length + 1];
                      final total = rows.fold(0, (a, b) => a + b);
                      var split = 0, left = 0;
                      while (split < groups.length - 1 &&
                          (left + rows[split] - total / 2).abs() <
                              (left - total / 2).abs()) {
                        left += rows[split++];
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: groups.sublist(0, split),
                            ),
                          ),
                          const SizedBox(width: 32),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: groups.sublist(split),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
              Divider(height: 1, color: c.border),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(tr('Close')),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  ),
);

class _ShortcutGroup extends StatelessWidget {
  const _ShortcutGroup(this.title, this.keys);
  final String title;
  final List<(String, String)> keys;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 4),
          child: Caps(title, color: c.faint),
        ),
        for (final (k, label) in keys)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Expanded(
                  child: Text(label, style: const TextStyle(fontSize: 14)),
                ),
                for (final part in k.split('  '))
                  Container(
                    margin: const EdgeInsets.only(left: 4),
                    constraints: const BoxConstraints(minWidth: 24),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: c.border),
                      borderRadius: BorderRadius.circular(5),
                      color: c.raised,
                    ),
                    child: Text(
                      part,
                      style: TextStyle(
                        fontSize: 12,
                        color: c.muted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
