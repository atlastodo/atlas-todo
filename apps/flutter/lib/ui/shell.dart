import 'dart:async';

import 'storage_explainer.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/zoned_time.dart';
import '../data/models.dart';
import '../data/store.dart';

import '../sync/account_controller.dart' show inviteFromLink;
import 'deep_link.dart';
import 'nav.dart';
import 'palette.dart';
import 'screens/lists.dart';
import 'screens/more.dart';
import 'screens/project.dart';
import 'selection.dart';
import 'task_detail.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/habits_fab.dart';
import 'widgets/menu_sheet.dart';
import 'widgets/pickers.dart';
import 'widgets/quick_add_field.dart';
import 'widgets/selection_toolbar.dart';
import 'widgets/sync_badge.dart';
import 'widgets/sheet.dart' show isCompactSidebar, isPhone;
import 'widgets/task_row.dart';
import 'widgets/update_banner.dart';
import '../core/haptics.dart';
import 'icons.dart';
import 'screens/focus.dart';
import 'screens/account.dart' show AccountScope;
import 'screens/activity.dart';
import 'screens/sharing.dart';
import '../core/project_tree.dart';
import 'widgets/reminders.dart' show maybeShowPermissionsSheet;
import 'onboarding.dart';
import '../core/strings.dart';

/// Sidebar + content on wide screens; bottom tabs, a drawer and a + button on phones
/// (spec/navigation.md N-1…N-6).
class AppShell extends StatefulWidget {
  const AppShell({super.key});
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  /// N-2b: whether the sidebar is opened by hand in a narrow window (this session only).
  bool _narrowOpen = false;
  Destination? _current;

  /// TZ-2: the device zone is re-read when the app comes back to the foreground. SY-S-12: the
  /// data is saved at once when it goes to the background or closes.
  late final _life = AppLifecycleListener(
    onResume: () {
      if (!mounted) return;
      final store = context.readStore;
      store.refreshDeviceZone();
      store.reminderService?.check();
      final account = AccountScope.read(context);
      if (account != null && account.signedIn) {
        unawaited(account.syncInBackground());
      }
    },
    onHide: () => unawaited(context.readStore.saveNow()),
    onDetach: () => unawaited(context.readStore.saveNow()),
  );
  bool _tzPrompt = false;
  bool _remindersHooked = false;

  /// N-18: the shell's focus. Keys reach [_onKey] through it while focus is inside the shell; when
  /// focus sits above it (a fresh page, or after the focused widget went away) [_unfocusedKey]
  /// hands them over, so the shortcuts never go quiet until a click.
  final _shellFocus = FocusNode(debugLabel: 'shell');

  bool _unfocusedKey(KeyEvent e) {
    final pf = FocusManager.instance.primaryFocus;
    if (pf != null &&
        (pf == _shellFocus || pf.ancestors.contains(_shellFocus))) {
      return false; // the focus path delivers it
    }
    // Anything focused outside the shell (a dialog, a sheet, a menu) keeps its keys.
    if (pf != null &&
        pf.context != null &&
        ModalRoute.of(pf.context!)?.isCurrent == false) {
      return false;
    }
    if (pf != null && pf.context != null && _navContext != null) {
      final own = ModalRoute.of(_navContext!);
      final theirs = ModalRoute.of(pf.context!);
      if (theirs != null && theirs != own) return false;
    }
    return _onKey(_shellFocus, e) == KeyEventResult.handled;
  }

  bool _onboardingChecked = false;

  /// OB-1: a first run opens the setup wizard, until it is finished or skipped.
  void _maybeOnboard(AppStore store) {
    if (_onboardingChecked) return;
    _onboardingChecked = true;
    if (!store.firstRun || store.prefs.onboardingCompleted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _navContext ?? context;
      if (mounted && ctx.mounted) showOnboarding(ctx);
    });
  }

  /// RM-3/RM-5: reminders announced in-app show a banner; a tapped notification opens its task;
  /// the first reminder added asks for what notifications need, once per device.
  void _hookReminders(AppStore store) {
    if (_remindersHooked) return;
    _remindersHooked = true;
    final service = store.reminderService;
    service?.onAnnounce = (t) {
      final ctx = _navContext;
      if (ctx == null || !ctx.mounted) return;
      toast(
        ctx,
        tr('Reminder: {{title}}', {'title': t.title}),
        action: tr('Open'),
        onAction: () => _openTask(t),
      );
    };
    service?.onOpen = (t) {
      if (_navContext != null) _openTask(t);
    };
    if (service != null) {
      store.onReminderAdded = ({required bool implicit}) {
        if (!store.prefs.remindersEnabled) return;
        final ctx = _navContext;
        if (ctx != null && ctx.mounted) {
          maybeShowPermissionsSheet(ctx, service.notifier);
        }
      };
    }
  }

  bool _storageChecked = false;

  /// DT-5: on the web, once onboarding is done, explains and asks the browser to keep the data.
  void _maybeExplainStorage(AppStore store) {
    if (_storageChecked) return;
    if (store.firstRun && !store.prefs.onboardingCompleted) return;
    _storageChecked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _navContext ?? context;
      if (mounted && ctx.mounted) maybeExplainStorage(ctx);
    });
  }

  /// TZ-2: offers to keep task times on the clock after the device moved zone.
  void _maybePromptTimezone(AppStore store) {
    if (_tzPrompt || !store.timezoneChanged) return;
    _tzPrompt = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final from = store.prefs.lastSeenTimezone, to = store.deviceZone!;
      final reschedule = await showDialog<bool>(
        context: _navContext ?? context,
        builder: (ctx) => AlertDialog(
          key: const ValueKey('timezone-prompt'),
          title: Text(tr('Timezone changed')),
          content: Text(
            tr(
              'Your device moved from {{from}} to {{to}}. Reschedule your tasks so their times stay the same on the clock?',
              {'from': from, 'to': to},
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Keep as-is')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Reschedule')),
            ),
          ],
        ),
      );
      store.acknowledgeTimezone(reschedule: reschedule == true);
      _tzPrompt = false;
    });
  }

  final _scaffold = GlobalKey<ScaffoldState>();
  final _selection = SelectionController();

  Destination get current => _current ??= _fromUrl() ?? _startView();

  /// N-6: the default view, or with "Last visited" the view open when the app was left (if it still exists).
  Destination _startView() {
    final prefs = context.readStore.prefs;
    if (prefs.defaultView == 'last' && prefs.lastView != null) {
      final d = _parseView(prefs.lastView!);
      if (d != null) return d;
    }
    return _defaultView(prefs.defaultView);
  }

  static String _viewKey(Destination d) =>
      d.id == null ? d.kind.name : '${d.kind.name}:${d.id}';

  Destination? _parseView(String v) {
    final store = context.readStore;
    final i = v.indexOf(':');
    final kind = DestKind.values.asNameMap()[i < 0 ? v : v.substring(0, i)];
    final id = i < 0 ? null : v.substring(i + 1);
    if (kind == null) return null;
    final exists = switch (kind) {
      DestKind.project => store.activeProjects.any((p) => p.id == id),
      DestKind.label => id != null && store.label(id) != null,
      DestKind.filter => store.filters.any((f) => f.id == id),
      DestKind.habits => store.prefs.habitsEnabled,
      DestKind.stats => store.prefs.statsEnabled,
      DestKind.focus => store.prefs.focusEnabled,
      DestKind.settings =>
        id == null || SettingsSection.values.asNameMap().containsKey(id),
      _ => true,
    };
    return exists ? Destination(kind, id) : null;
  }

  /// N-20: where the URL points: `/project/<id>?task=<id>`, `/settings/appearance`, or an older
  /// link. A view that does not exist (any more) is null.
  (Destination?, String?) _fromLocation(String location) {
    final u = Uri.tryParse(location.startsWith('/') ? location : '/$location');
    if (u == null) return (null, null);
    final parts = u.pathSegments.where((p) => p.isNotEmpty).toList();
    final task = u.queryParameters['task'];
    final openTask = task != null && context.readStore.task(task) != null
        ? task
        : null;
    if (parts.isEmpty) return (null, openTask);
    final d = parts.length == 1
        ? _fromLegacy(parts.single) ?? _parseView(parts.single)
        : _parseView('${parts[0]}:${parts.sublist(1).join('/')}');
    return (d, openTask);
  }

  Destination? _fromUrl() {
    final f = Uri.base.fragment;
    // SY-A-1b: an invite link opens the sign-up form.
    if (f.isEmpty && inviteFromLink().isNotEmpty) {
      return Destination(DestKind.settings, SettingsSection.account.name);
    }
    if (f.isEmpty) return null;
    final (d, task) = _fromLocation(f);
    _urlTask = task;
    return d;
  }

  /// The task the start URL names, opened once the shell is up.
  String? _urlTask;
  bool _urlStarted = false;

  /// N-20: once up, the URL shows where the app opened, and a task the start URL names opens.
  void _startUrl() {
    if (_urlStarted) return;
    _urlStarted = true;
    current;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final t = _urlTask == null ? null : context.readStore.task(_urlTask!);
      _urlTask = null;
      if (t != null && _navContext != null) {
        _openTask(t);
      } else {
        _writeUrl(replace: true);
      }
    });
  }

  /// N-20: the tasks open in the detail, the topmost last.
  final _openTasks = <String>[];

  /// The URL of what is on screen.
  Uri get _location {
    final d = current, top = _openTasks.lastOrNull;
    return Uri(
      path: '/${[d.kind.name, ?d.id].map(Uri.encodeComponent).join('/')}',
      queryParameters: top == null ? null : {'task': top},
    );
  }

  /// N-20: a new view is a step in the browser's history; a task opened or closed, or another
  /// Settings section, replaces the step.
  void _writeUrl({required bool replace}) {
    DeepLinkScope.maybeOf(context)?.show(context, _location, replace: replace);
  }

  /// The older links: `#habits`, `#project=Home` (a project by name, case ignored).
  Destination? _fromLegacy(String f) {
    if (f.isEmpty) return null;
    final store = context.readStore;
    if (f.startsWith('project=')) {
      final p = store.activeProjects
          .where((p) => p.name.toLowerCase() == f.substring(8).toLowerCase())
          .firstOrNull;
      return p == null ? null : Destination(DestKind.project, p.id);
    }
    final kind = DestKind.values
        .where(
          (k) =>
              k.name == f &&
              k != DestKind.project &&
              k != DestKind.filter &&
              k != DestKind.label,
        )
        .firstOrNull;
    return kind == null ? null : Destination(kind);
  }

  static Destination _defaultView(String v) => homeView(v);

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_unfocusedKey);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // N-20: a fragment pushed while the app runs opens its view; one naming nothing is ignored.
    DeepLinkScope.maybeOf(context)?.onLink = _followLink;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_unfocusedKey);
    _shellFocus.dispose();
    _life.dispose();
    _selection.dispose();
    super.dispose();
  }

  void _go(Destination d) {
    // N-9: on phones Search is a sheet over the current view.
    final ctx = _navContext;
    if (d.kind == DestKind.search && ctx != null && isPhone(ctx)) {
      showSearchSheet(ctx);
      return;
    }
    final before = _location, step = !current.sameEntry(d);
    if (_scaffold.currentState?.isDrawerOpen == true) {
      _scaffold.currentState!.closeDrawer();
    }
    _selection.clear();
    setState(() => _current = d);
    context.readStore.rememberView(_viewKey(d));
    if (_location != before) _writeUrl(replace: !step);
  }

  /// N-20: Back, Forward or an edited address: the view and the open task follow the URL; one that
  /// names nothing leaves the screen as it is and the URL back on it.
  void _followLink(String location) {
    if (!mounted) return;
    final (d, task) = _fromLocation(location);
    if (d != null && d != current) {
      _selection.clear();
      setState(() => _current = d);
      context.readStore.rememberView(_viewKey(d));
    }
    if (task != _openTasks.lastOrNull) {
      final nav = _navContext;
      final own = nav == null ? null : ModalRoute.of(nav);
      if (nav != null && own != null && _openTasks.isNotEmpty) {
        Navigator.of(nav).popUntil((r) => r == own);
      }
      final t = task == null ? null : context.readStore.task(task);
      if (t != null && _navContext != null) _openTask(t);
    }
    // The address is what is on screen: a link naming nothing (or an older form) is put back.
    _writeUrl(replace: true);
  }

  Future<void> _openTask(Task t) async {
    final nav = _navContext;
    if (nav == null || !nav.mounted) return;
    _openTasks.add(t.id);
    _writeUrl(replace: true);
    try {
      await showTaskDetail(nav, t);
    } finally {
      _openTasks.remove(t.id);
      if (mounted) _writeUrl(replace: true);
    }
  }

  BuildContext? _navContext;

  /// A feature turned off leaves its view for Today: a disabled feature is gone everywhere.
  Widget _screen() {
    final prefs = context.readStore.prefs;
    final off = switch (current.kind) {
      DestKind.habits => !prefs.habitsEnabled,
      DestKind.stats => !prefs.statsEnabled,
      DestKind.focus => !prefs.focusEnabled,
      _ => false,
    };
    if (off) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _go(const Destination(DestKind.today));
      });
      return const TodayScreen();
    }
    return _screenOf();
  }

  Widget _screenOf() => switch (current.kind) {
    DestKind.today => TodayScreen(),
    DestKind.upcoming => UpcomingScreen(),
    DestKind.inbox => InboxScreen(),
    DestKind.all => AllTasksScreen(),
    DestKind.completed => CompletedScreen(),
    DestKind.trash => TrashScreen(),
    DestKind.archive => ArchiveScreen(),
    DestKind.projects => ProjectsScreen(),
    DestKind.project => ProjectScreen(
      key: ValueKey(current.id),
      projectId: current.id!,
    ),
    DestKind.filter => FilterResultScreen(
      key: ValueKey(current.id),
      filterId: current.id!,
    ),
    DestKind.label => LabelScreen(
      key: ValueKey(current.id),
      labelId: current.id!,
    ),
    DestKind.calendar => CalendarScreen(),
    DestKind.filters => FiltersScreen(),
    DestKind.habits => HabitsScreen(),
    DestKind.stats => StatsScreen(),
    DestKind.focus => FocusScreen(),
    DestKind.activity => ActivityScreen(
      key: ValueKey(current.id),
      projectId: current.id,
    ),
    DestKind.settings => SettingsScreen(),
    DestKind.search => const SearchScreen(),
    DestKind.assigned => const AssignedScreen(),
    DestKind.notifications => const NotificationsScreen(),
  };

  /// Where the + button adds: the list's own defaults (QA-4).
  void _compose(BuildContext context) {
    final store = context.readStore;
    switch (current.kind) {
      case DestKind.today:
        showCompose(context, defaultDue: endOfDay(store.now));
      case DestKind.upcoming:
        showCompose(context, defaultDue: endOfDay(addDays(store.now, 1)));
      case DestKind.label:
        showCompose(context, labelId: current.id);
      case DestKind.project:
        showCompose(context, projectId: current.id);
      default:
        showCompose(context);
    }
  }

  bool get _hasFab =>
      const {
        DestKind.today,
        DestKind.upcoming,
        DestKind.inbox,
        DestKind.all,
        DestKind.project, //
        DestKind.filter, DestKind.label, DestKind.calendar,
      }.contains(current.kind) &&
      (current.kind != DestKind.project ||
          context.readStore.canEdit(current.id));

  static bool _typing() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorStateOfType<EditableTextState>() != null;
  }

  /// Single-key shortcuts (N-5) fire only when not typing; Ctrl/Cmd+K always does.
  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final ctx = _navContext;
    if (ctx == null) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final mod = keys.isControlPressed || keys.isMetaPressed;
    if (mod && e.logicalKey == LogicalKeyboardKey.keyK) {
      showCommandPalette(ctx);
      return KeyEventResult.handled;
    }
    if (_typing() || ModalRoute.of(ctx)?.isCurrent == false) {
      return KeyEventResult
          .ignored; // N-16: an open dialog or field takes this Esc alone
    }
    // N-16: Esc closes one layer at a time: select mode, then the sidebar opened over a narrow
    // window.
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      if (_scaffold.currentState?.isDrawerOpen == true) {
        _scaffold.currentState!.closeDrawer();
        return KeyEventResult.handled;
      }
      if (_selection.active) {
        _selection.clear();
        return KeyEventResult.handled;
      }
      if (_narrowOpen && MediaQuery.sizeOf(ctx).width < 1200) {
        setState(() => _narrowOpen = false);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    // History (spec/history.md HI-5): outside text fields, which keep their own undo.
    if (mod && e.logicalKey == LogicalKeyboardKey.keyZ) {
      keys.isShiftPressed ? redoWithToast(ctx) : undoWithToast(ctx);
      return KeyEventResult.handled;
    }
    if (keys.isControlPressed && e.logicalKey == LogicalKeyboardKey.keyY) {
      redoWithToast(ctx);
      return KeyEventResult.handled;
    }
    if (mod &&
        e.logicalKey == LogicalKeyboardKey.keyA &&
        _selection.visible.isNotEmpty) {
      _selection.selectAll(_selection.visible);
      return KeyEventResult.handled;
    }
    // The task clipboard (spec/navigation.md N-5): the selection, else the cursor row.
    if (mod && !keys.isShiftPressed) {
      final store = context.readStore;
      final targets = _selection.active
          ? [for (final id in _selection.ids) ?store.task(id)]
          : [if (_selection.cursor != null) ?store.task(_selection.cursor!)];
      final k = e.logicalKey;
      if (targets.isNotEmpty &&
          (k == LogicalKeyboardKey.keyC ||
              k == LogicalKeyboardKey.keyX ||
              k == LogicalKeyboardKey.keyD)) {
        if (k == LogicalKeyboardKey.keyC) {
          copyTasks(ctx, targets);
        } else if (k == LogicalKeyboardKey.keyX) {
          final editable = [
            for (final t in targets)
              if (store.canEdit(t.projectId)) t,
          ];
          if (editable.isEmpty) return KeyEventResult.handled;
          final n = editable.length;
          copyTasks(ctx, editable).then((_) {
            final removed = [for (final t in editable) ...store.deleteTask(t)];
            _selection.clear();
            if (ctx.mounted) {
              toast(
                ctx,
                trn('Cut {{count}} task', 'Cut {{count}} tasks', n),
                action: tr('Undo'),
                onAction: () => store.restoreTasks(removed),
              );
            }
          });
        } else {
          final editable = [
            for (final t in targets)
              if (store.canEdit(t.projectId)) t,
          ];
          if (editable.isEmpty) return KeyEventResult.handled;
          final n = editable.length;
          final copies = [for (final t in editable) store.duplicateTask(t)];
          _selection.clear();
          toast(
            ctx,
            trn('Duplicated {{count}} task', 'Duplicated {{count}} tasks', n),
            action: tr('Undo'),
            onAction: () => store.removeTasks(copies),
          );
        }
        return KeyEventResult.handled;
      }
    }
    if (mod || keys.isAltPressed) return KeyEventResult.ignored;
    switch (e.character) {
      case '/':
        _go(const Destination(DestKind.search));
      case '?':
        showShortcutsHelp(ctx);
      case 'h':
        if (!context.readStore.prefs.habitsEnabled) {
          return KeyEventResult.ignored;
        }
        // H-12: habits over the current screen; on the Habits screen itself, nothing to add.
        if (current.kind != DestKind.habits) showHabitsDialog(ctx);
      case 'q' || 'a':
        if (current.kind == DestKind.project &&
            !context.readStore.canEdit(current.id)) {
          return KeyEventResult.ignored;
        }
        // N-7: on a wide window the screen's inline quick add takes the keys; else the dialog.
        if (isPhone(ctx) || !QuickAddField.focusScreenField()) {
          _compose(ctx);
        }
      case 'j':
        _selection.moveCursor(1);
      case 'k':
        _selection.moveCursor(-1);
      default:
        // Actions on the cursor row (N-5).
        final store = context.readStore;
        final t = _selection.cursor == null
            ? null
            : store.task(_selection.cursor!);
        if (t == null) return KeyEventResult.ignored;
        final key = e.logicalKey;
        if (e.character == 'o' || key == LogicalKeyboardKey.enter) {
          _openTask(t);
        } else if (!store.canEdit(t.projectId)) {
          return KeyEventResult.ignored;
        } else if (e.character == 'c' || e.character == 'x') {
          toggleWithUndo(ctx, t);
        } else if (e.character == 't') {
          showQuickReschedule(ctx, [t]);
        } else if (key == LogicalKeyboardKey.f2) {
          startRename(t); // L-R-1
        } else if (e.character == '#' ||
            key == LogicalKeyboardKey.delete ||
            key == LogicalKeyboardKey.backspace) {
          final next = _selection.visible.indexOf(t.id);
          deleteWithUndo(ctx, t);
          final rest = [..._selection.visible]..remove(t.id);
          _selection.cursor = rest.isEmpty
              ? null
              : rest[next.clamp(0, rest.length - 1)];
        } else {
          return KeyEventResult.ignored;
        }
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    _life;
    _maybePromptTimezone(store);
    _hookReminders(store);
    _maybeOnboard(store);
    _maybeExplainStorage(store);
    _startUrl();
    final wide = !isPhone(context);
    // N-2c: web/desktop under 600 px opens the sidebar as a slide-over drawer.
    final compactSidebar = isCompactSidebar(context);
    // N-2b: a narrower window (600–1199 px) starts closed for this session; >= 1200 px remembers
    // the saved open/closed preference.
    final narrow = MediaQuery.sizeOf(context).width < 1200;
    final inlineOpen =
        wide &&
        !compactSidebar &&
        (narrow ? _narrowOpen : !store.prefs.sidebarCollapsed);
    final sidebarHidden = wide && !inlineOpen;
    void openSidebar() {
      if (compactSidebar) {
        _scaffold.currentState?.openDrawer();
      } else if (narrow) {
        setState(() => _narrowOpen = true);
      } else {
        store.setPrefs((p) => p.sidebarCollapsed = false);
      }
    }

    void closeSidebar() {
      if (compactSidebar) {
        _scaffold.currentState?.closeDrawer();
      } else if (narrow) {
        setState(() => _narrowOpen = false);
      } else {
        store.setPrefs((p) => p.sidebarCollapsed = true);
      }
    }

    final c = context.c;
    final content = AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      // Another Settings section is the same page (N-20).
      child: KeyedSubtree(
        key: ValueKey(
          current.kind == DestKind.settings ? DestKind.settings : current,
        ),
        child: _screen(),
      ),
    );
    return Nav(
      current: current,
      go: _go,
      openTask: _openTask,
      sidebarHidden: sidebarHidden,
      child: SelectionScope(
        controller: _selection,
        child: Builder(
          builder: (navContext) {
            _navContext = navContext;
            return Focus(
              focusNode: _shellFocus,
              autofocus: true,
              onKeyEvent: _onKey,
              child: Scaffold(
                key: _scaffold,
                drawer: compactSidebar
                    ? Drawer(
                        width: 280,
                        backgroundColor: c.bg,
                        surfaceTintColor: Colors.transparent,
                        shape: const RoundedRectangleBorder(),
                        child: SafeArea(
                          child: Sidebar(
                            inDrawer: true,
                            onToggle: closeSidebar,
                          ),
                        ),
                      )
                    : null,
                // L-S-6: the + hides while selecting, for the selection toolbar.
                // TO-1: a toast pushes the + button (with its Habits tip/button) up above it.
                floatingActionButton: !wide && _hasFab
                    ? ListenableBuilder(
                        listenable: _selection,
                        builder: (_, _) => _selection.active
                            ? const SizedBox.shrink()
                            : ListenableBuilder(
                                listenable: toastLift,
                                child: HabitsFab(
                                  onAdd: () => _compose(navContext),
                                ),
                                builder: (_, child) => Padding(
                                  padding: EdgeInsets.only(
                                    bottom: toastLift.value,
                                  ),
                                  child: child,
                                ),
                              ),
                      )
                    : null,
                bottomNavigationBar: wide
                    ? null
                    : _BottomTabs(
                        current: current,
                        go: _go,
                        openMenu: () => showMenuSheet(navContext),
                      ),
                body: SafeArea(
                  bottom: false,
                  child: Column(
                    children: [
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (inlineOpen)
                              Container(
                                width: 280,
                                decoration: BoxDecoration(
                                  border: Border(
                                    right: BorderSide(color: c.border),
                                  ),
                                ),
                                child: ClipRect(
                                  child: Sidebar(onToggle: closeSidebar),
                                ),
                              ),
                            // FO-2: a running focus timer stays in sight off its own view.
                            Expanded(
                              child: Column(
                                children: [
                                  // SY-U-8: an update the server needs, over the content.
                                  const UpdateBanner(),
                                  // DT-6: a save on this device failed.
                                  const StorageFullBanner(),
                                  const SignedOutBanner(),
                                  Expanded(
                                    child: Stack(
                                      children: [
                                        Positioned.fill(child: content),
                                        if (sidebarHidden)
                                          Positioned(
                                            // N-2d: centred on the page's title.
                                            top:
                                                PageHeader.titleCenter -
                                                _SidebarPanelBtn.size / 2,
                                            left: 14,
                                            child: _SidebarPanelBtn(
                                              key: const ValueKey(
                                                'sidebar-overlay-toggle',
                                              ),
                                              tooltip: tr('Expand sidebar'),
                                              onTap: openSidebar,
                                            ),
                                          ),
                                        Positioned(
                                          right: 16,
                                          bottom: wide ? 16 : 88,
                                          child: ListenableBuilder(
                                            listenable: toastLift,
                                            child: const FocusBar(),
                                            builder: (_, child) => Padding(
                                              padding: EdgeInsets.only(
                                                bottom: wide
                                                    ? 0
                                                    : toastLift.value,
                                              ),
                                              child: child,
                                            ),
                                          ),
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
                      ListenableBuilder(
                        listenable: _selection,
                        builder: (_, _) => _selection.active
                            ? const SelectionToolbar()
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Phones: Inbox · Today · Upcoming · Menu (N-3).
class _BottomTabs extends StatelessWidget {
  const _BottomTabs({
    required this.current,
    required this.go,
    required this.openMenu,
  });
  final Destination current;
  final void Function(Destination) go;
  final VoidCallback openMenu;

  static const _tabs = [DestKind.inbox, DestKind.today, DestKind.upcoming];

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final i = _tabs.indexOf(current.kind);
    return NavigationBarTheme(
      data: NavigationBarThemeData(
        backgroundColor: c.bg,
        surfaceTintColor: Colors.transparent,
        // SE-1b: the chosen tab is a solid accent pill with a white icon; its label, under the
        // pill on the bar, is the accent's text shade. Colour marks it, not weight.
        indicatorColor: c.accent,
        height: 64,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: s.contains(WidgetState.selected) ? c.accentText : c.muted,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            color: s.contains(WidgetState.selected) ? Colors.white : c.muted,
            size: 25,
          ),
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: c.border)),
        ),
        child: NavigationBar(
          selectedIndex: i < 0 ? 3 : i,
          onDestinationSelected: (n) {
            n == 3 ? Haptics.impact(light: true) : Haptics.selection();
            n == 3 ? openMenu() : go(Destination(_tabs[n]));
          },
          destinations: [
            NavigationDestination(
              icon: Icon(Icons.inbox_outlined),
              label: tr('Inbox'),
            ),
            NavigationDestination(
              icon: Icon(Icons.wb_sunny_outlined),
              label: tr('Today'),
            ),
            NavigationDestination(
              icon: Icon(Icons.event_outlined),
              label: tr('Upcoming'),
            ),
            NavigationDestination(icon: Icon(Icons.menu), label: tr('Menu')),
          ],
        ),
      ),
    );
  }
}

/// The start view for the "Open on" setting [v] (SE; N-1b's home): Today unless it names another.
Destination homeView(String v) => switch (v) {
  'upcoming' => Destination(DestKind.upcoming),
  'inbox' => Destination(DestKind.inbox),
  'all' => Destination(DestKind.all),
  _ => Destination(DestKind.today),
};

/// The Atlas Todo globe (N-12), painted from `assets/brand/favicon.svg`'s shapes.
class BrandGlobe extends StatelessWidget {
  const BrandGlobe({super.key, this.size = 21});
  final double size;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const _GlobePainter());
}

class _GlobePainter extends CustomPainter {
  const _GlobePainter();
  @override
  void paint(Canvas canvas, Size size) {
    // The SVG's viewBox is 416 wide, centred on (256, 256).
    final k = size.width / 416;
    final o = Offset(size.width / 2, size.height / 2);
    canvas.drawCircle(o, 202 * k, Paint()..color = const Color(0xFF4F46E5));
    Paint line(double w) => Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w * k;
    canvas.drawCircle(o, 168 * k, line(40));
    canvas.drawOval(
      Rect.fromCenter(center: o, width: 156 * k, height: 336 * k),
      line(36),
    );
    canvas.drawLine(
      o.translate(-160 * k, 0),
      o.translate(160 * k, 0),
      line(36),
    );
  }

  @override
  bool shouldRepaint(_GlobePainter old) => false;
}

class AppTitle extends StatelessWidget {
  const AppTitle({super.key});
  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // N-1b: the sidebar items' icon column (21 px) and label gap (14 px).
        const BrandGlobe(),
        const SizedBox(width: 14),
        Flexible(
          child: Text(
            tr('Atlas Todo'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
        ),
      ],
    );
  }
}

class Sidebar extends StatelessWidget {
  const Sidebar({
    super.key,
    this.collapsed = false,
    this.inDrawer = false,
    this.onToggle,
  });
  final bool collapsed;
  final bool inDrawer;

  /// Replaces the saved collapse toggle (N-2b: in a narrow window it lasts the session).
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    // Lay out by the width actually given, so the expand animation never squeezes full labels.
    builder: (context, box) => _build(
      context,
      collapsed: !inDrawer && (collapsed || box.maxWidth < 220),
    ),
  );

  Widget _build(BuildContext context, {required bool collapsed}) {
    final store = context.store;
    final nav = Nav.of(context);
    final c = context.c;
    final todayCount = store.today.where((t) => t.parentId == null).length;
    final overdue = store.today.any(store.isOverdue);
    final hidden = store.prefs.hiddenNav;

    Widget item(
      IconData icon,
      String label,
      Destination d, {
      Color? iconColor,
      int? count,
      bool danger = false,
    }) => _NavItem(
      icon: icon,
      label: label,
      selected: nav.current.sameEntry(d),
      onTap: () => nav.go(d),
      collapsed: collapsed,
      iconColor: iconColor,
      count: count,
      danger: danger,
    );

    return Container(
      color: c.bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(collapsed ? 12 : 10, 18, 10, 12),
            child: Row(
              children: [
                // N-1b: icon and name are one button, to the start view.
                if (!collapsed)
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      // N-1b: the sidebar items' hover highlight and cursor; N-22: a button.
                      child: TapTarget(
                        key: const ValueKey('app-home'),
                        tooltip: tr('Home'),
                        onTap: () => nav.go(homeView(store.prefs.defaultView)),
                        builder: (h, f) => Container(
                          // N-1b: the items' inset (list 10 + item 12) and shape.
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: h || f ? c.hover : null,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const AppTitle(),
                        ),
                      ),
                    ),
                  ),
                // HI-7: Undo / Redo, disabled with nothing to take back or re-apply.
                if (!collapsed) ...[
                  IconBtn(
                    icon: Icons.undo,
                    size: 18,
                    tooltip: tr('Undo'),
                    color: store.canUndo
                        ? null
                        : c.faint.withValues(alpha: 0.5),
                    onTap: store.canUndo ? () => undoWithToast(context) : null,
                  ),
                  IconBtn(
                    icon: Icons.redo,
                    size: 18,
                    tooltip: tr('Redo'),
                    color: store.canRedo
                        ? null
                        : c.faint.withValues(alpha: 0.5),
                    onTap: store.canRedo ? () => redoWithToast(context) : null,
                  ),
                ],
                _SidebarPanelBtn(
                  tooltip: tr('Collapse sidebar'),
                  onTap:
                      onToggle ??
                      () => store.setPrefs((p) => p.sidebarCollapsed = true),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                item(
                  Icons.search,
                  tr('Search'),
                  const Destination(DestKind.search),
                ),
                if (!hidden.contains('today'))
                  item(
                    Icons.wb_sunny_outlined,
                    tr('Today'),
                    const Destination(DestKind.today),
                    count: todayCount,
                    danger: overdue,
                  ),
                if (!hidden.contains('upcoming'))
                  item(
                    Icons.event_outlined,
                    tr('Upcoming'),
                    const Destination(DestKind.upcoming),
                  ),
                if (!hidden.contains('inbox'))
                  item(
                    Icons.inbox_outlined,
                    tr('Inbox'),
                    const Destination(DestKind.inbox),
                    count: store.inbox.length,
                  ),
                if (!hidden.contains('all'))
                  item(
                    Icons.checklist,
                    tr('All tasks'),
                    const Destination(DestKind.all),
                  ),
                // SH-8, SH-6
                if (store.hasSharedProjects)
                  item(
                    Icons.person_outline,
                    tr('Assigned to me'),
                    const Destination(DestKind.assigned),
                    count: store.assignedToMe.length,
                  ),
                if (store.actorId != null)
                  item(
                    Icons.notifications_none,
                    tr('Notifications'),
                    const Destination(DestKind.notifications),
                  ),
                _divider(c),
                // N-1: the projects and saved filters right under the inbox views.
                if (!collapsed)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Caps(tr('My projects'), color: c.faint),
                        ),
                        IconBtn(
                          icon: Icons.add,
                          size: 17,
                          tooltip: tr('New project'),
                          onTap: () => editProjectDialog(context),
                        ),
                      ],
                    ),
                  ),
                // PF-2: the folder tree when it is short, else the favourites.
                for (final r
                    in store.activeProjects.length <= 8
                        ? store.menuProjectRows()
                        : [
                            for (final p in store.favoriteProjects)
                              FlatProjectRow(p, 0, 0),
                          ])
                  Padding(
                    key: ValueKey('nav-project-${r.project.id}'),
                    padding: EdgeInsets.only(
                      left: collapsed ? 0 : 14.0 * r.depth,
                    ),
                    child: r.project.isFolder
                        ? _NavItem(
                            icon:
                                store.prefs.folderCollapsed.containsKey(
                                  r.project.id,
                                )
                                ? Icons.folder_outlined
                                : Icons.folder_open_outlined,
                            iconColor: hex(r.project.color),
                            label: r.project.name,
                            selected: false,
                            collapsed: collapsed,
                            onTap: () => store.toggleFolder(r.project),
                          )
                        : item(
                            iconFor(r.project.icon),
                            r.project.name,
                            Destination(DestKind.project, r.project.id),
                            iconColor: hex(r.project.color),
                            count: store.liveTasks
                                .where(
                                  (t) =>
                                      t.projectId == r.project.id &&
                                      !t.isCompleted &&
                                      t.parentId == null,
                                )
                                .length,
                          ),
                  ),
                if (store.sidebarFilters.isNotEmpty && !collapsed) ...[
                  _divider(c),
                  for (final f in store.sidebarFilters)
                    item(
                      iconFor(f.icon, fallback: Icons.filter_list),
                      f.name,
                      Destination(DestKind.filter, f.id),
                      iconColor: hex(f.color),
                    ),
                ],
                _divider(c),
                item(
                  Icons.tag,
                  tr('Projects'),
                  const Destination(DestKind.projects),
                ),
                item(
                  Icons.calendar_month_outlined,
                  tr('Calendar'),
                  const Destination(DestKind.calendar),
                ),
                item(
                  Icons.filter_list,
                  tr('Filters'),
                  const Destination(DestKind.filters),
                ),
                if (store.prefs.habitsEnabled)
                  item(
                    Icons.local_fire_department_outlined,
                    tr('Habits'),
                    const Destination(DestKind.habits),
                  ),
                if (store.prefs.statsEnabled)
                  item(
                    Icons.bar_chart,
                    tr('Stats'),
                    const Destination(DestKind.stats),
                  ),
                if (store.prefs.focusEnabled)
                  item(
                    Icons.timer_outlined,
                    tr('Focus'),
                    const Destination(DestKind.focus),
                  ),
                item(
                  Icons.history,
                  tr('Activity'),
                  const Destination(DestKind.activity),
                ),
                _divider(c),
                if (!hidden.contains('completed'))
                  item(
                    Icons.check_circle_outline,
                    tr('Completed'),
                    const Destination(DestKind.completed),
                  ),
                item(
                  Icons.archive_outlined,
                  trc('Archive', 'place'),
                  const Destination(DestKind.archive),
                ),
                item(
                  Icons.delete_outline,
                  tr('Recently deleted'),
                  const Destination(DestKind.trash),
                ),
              ],
            ),
          ),
          // Pinned under the list, so they are always in sight.
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
            child: item(
              Icons.settings_outlined,
              tr('Settings'),
              const Destination(DestKind.settings),
            ),
          ),
          // SY-U-1: the sync badge, a dot alone when collapsed.
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 14),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SyncBadge(collapsed: collapsed),
            ),
          ),
        ],
      ),
    );
  }

  Widget _divider(AtlasColors c) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Divider(color: c.divider),
  );
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.collapsed,
    this.iconColor,
    this.count,
    this.danger = false,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool collapsed;
  final Color? iconColor;
  final int? count;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    // N-22: a button Tab reaches, named (with its count) and saying whether it is the view shown.
    return TapTarget(
      onTap: onTap,
      label: count != null && count! > 0 ? '$label, $count' : label,
      tooltip: collapsed ? label : null,
      selected: selected,
      builder: (h, f) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        margin: const EdgeInsets.symmetric(vertical: 1),
        padding: EdgeInsets.symmetric(
          horizontal: collapsed ? 0 : 12,
          vertical: 9,
        ),
        decoration: BoxDecoration(
          color: selected ? c.selected : (h || f ? c.hover : null),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisAlignment: collapsed
              ? MainAxisAlignment.center
              : MainAxisAlignment.start,
          children: [
            Icon(
              icon,
              size: 21,
              color: selected
                  ? (iconColor ?? c.accent)
                  : (iconColor ?? c.muted),
            ),
            if (!collapsed) ...[
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? c.accentText : c.text,
                  ),
                ),
              ),
              if (count != null && count! > 0)
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 13,
                    color: danger ? c.danger : c.faint,
                    fontWeight: danger ? FontWeight.w600 : null,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// N-2: borderless panel-left icon button used both to open the hidden sidebar (floating top-left)
/// and to close it (in the sidebar header), styled like [IconBtn].
class _SidebarPanelBtn extends StatelessWidget {
  const _SidebarPanelBtn({
    super.key,
    required this.tooltip,
    required this.onTap,
  });
  final String tooltip;
  final VoidCallback onTap;

  static const _icon = 20.0, _pad = 7.0;
  static const size = _icon + 2 * _pad;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return TapTarget(
      tooltip: tooltip,
      onTap: onTap,
      builder: (hovered, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.all(_pad),
        decoration: BoxDecoration(
          // HV-2: fades from a clear grey, never through transparent black.
          color: hovered || focused
              ? c.selected
              : c.selected.withValues(alpha: 0),
          borderRadius: BorderRadius.circular(8),
        ),
        child: CustomPaint(
          size: const Size.square(_icon),
          painter: _SidebarPanelPainter(
            color: hovered || focused ? c.text : c.muted,
          ),
        ),
      ),
    );
  }
}

/// Rounded rectangle outline with a left sidebar divider (panel-left icon).
class _SidebarPanelPainter extends CustomPainter {
  const _SidebarPanelPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final rect = Rect.fromLTWH(1.5, 2.5, size.width - 3, size.height - 5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(4)),
      paint,
    );
    final dividerX = rect.left + rect.width * 0.34;
    canvas.drawLine(
      Offset(dividerX, rect.top),
      Offset(dividerX, rect.bottom),
      paint,
    );
  }

  @override
  bool shouldRepaint(_SidebarPanelPainter oldDelegate) =>
      oldDelegate.color != color;
}
