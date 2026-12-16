// The app's state: entities, preferences and the task rules (after packages/todo-core/src/taskOps.ts),
// persisted locally as JSON. There is no sync: this port is local-first only.

import 'dart:async';
import 'dart:ui' as ui;
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/derived_id.dart';
import '../core/filter_query.dart';
import '../core/format.dart' as fmt;
import '../core/duplicate.dart';
import '../core/habit_groups.dart';
import '../core/habits.dart';
import '../core/rank.dart';
import '../core/quick_add.dart';
import '../core/plan_day.dart';
import '../core/recurrence.dart';
import '../core/swipe.dart';
import '../core/task_tree.dart';
import '../core/zoned_time.dart';
import '../core/iana_zone.dart';
import '../core/activity.dart';
import '../core/collate.dart';
import '../core/fuzzy.dart' show substringScore;
import 'models.dart';
import 'seed.dart';
import '../core/haptics.dart';
import 'focus.dart';
import '../core/project_tree.dart';
import '../core/reminders.dart';
import 'notifications.dart';
import '../core/strings.dart';
import '../core/attachments.dart';
import 'attachments.dart';
import '../sync/state_store.dart';

const projectColors = [
  '#6366f1', '#3b82f6', '#06b6d4', '#10b981', '#84cc16', '#f59e0b', //
  '#f97316', '#ef4444', '#ec4899', '#8b5cf6', '#14b8a6', '#a855f7',
];

enum GroupBy { none, date, priority, label, project }

enum SortBy { manual, due, priority, alpha, created, modified }

class ViewOptions {
  const ViewOptions({
    this.groupBy = GroupBy.none,
    this.sortBy = SortBy.manual,
    this.showCompleted = false,
  });
  final GroupBy groupBy;
  final SortBy sortBy;
  final bool showCompleted;
  ViewOptions copyWith({
    GroupBy? groupBy,
    SortBy? sortBy,
    bool? showCompleted,
  }) => ViewOptions(
    groupBy: groupBy ?? this.groupBy,
    sortBy: sortBy ?? this.sortBy,
    showCompleted: showCompleted ?? this.showCompleted,
  );
  Map<String, dynamic> toJson() => {
    'group': groupBy.name,
    'sort': sortBy.name,
    'completed': showCompleted,
  };
  factory ViewOptions.fromJson(Map<String, dynamic> j) => ViewOptions(
    groupBy: GroupBy.values.asNameMap()[j['group']] ?? GroupBy.none,
    sortBy: SortBy.values.asNameMap()[j['sort']] ?? SortBy.manual,
    showCompleted: j['completed'] == true,
  );
}

class Preferences {
  ThemeMode themeMode = ThemeMode.system;
  String accent = 'indigo';
  int weekStartsOn = 1;

  /// Time format (SE-4): `24h`, `12h`, or `auto` (the device's clock, else the region's).
  String timeFormat = '24h';

  /// Date format (SE-4): `auto`, `short`, `medium`, `long`.
  String dateFormat = 'auto';

  /// Region format (SE-4): a BCP-47 tag, or '' for the app's own English format.
  String region = '';

  bool get use24h => switch (timeFormat) {
    '12h' => false,
    '24h' => true,
    _ =>
      ui.PlatformDispatcher.instance.alwaysUse24HourFormat ||
          !(region.isEmpty
                  ? ui.PlatformDispatcher.instance.locale.toLanguageTag()
                  : region)
              .startsWith('en-US'),
  };
  set use24h(bool v) => timeFormat = v ? '24h' : '12h';
  String language = 'en';
  bool sidebarCollapsed = false;
  Map<String, ViewOptions> viewOptions = {};

  /// Swipe gestures on task rows (spec/tasks.md T-SW-3).
  TaskSwipeAction swipeRight = TaskSwipeAction.indent;
  TaskSwipeAction swipeLeft = TaskSwipeAction.schedule;

  /// The view the app opens on: a smart list (today, upcoming, inbox, all) or `last` (N-6).
  String defaultView = 'today';

  /// The last view visited, as `kind` or `kind:id`, for `defaultView == 'last'`.
  String? lastView;
  bool showWeekNumbers = true;
  bool habitsEnabled = true;
  bool statsEnabled = true;

  /// OB-1: the setup wizard was finished or skipped (it opens by itself on a first run until then).
  bool onboardingCompleted = false;

  /// RM-4: reminders and habit nudges notify (the master switch; reminders stay either way).
  bool remindersEnabled = true;

  /// TZ-1: an IANA zone for day boundaries and display, or '' to follow the device; and the device
  /// zone last seen, so a change can be offered as a reschedule (TZ-2).
  String timezone = '';

  /// B-4: projects showing their completed tasks (a Done column on the board), by id.
  Map<String, bool> projectShowDone = {};

  /// PF-2: folders shown collapsed in the sidebar and Projects, by id (expanded otherwise).
  Map<String, bool> folderCollapsed = {};

  /// SE-2: projects and folders switched off in the sidebar and phone menu (id → false); every
  /// other one shows. Synced as `project_pinned`.
  Map<String, bool> projectPinned = {};
  bool inMenu(String projectId) => projectPinned[projectId] != false;

  /// P-7, F-5: the user's own favourites (`project:<id>`, `filter:<id>` → on), synced as
  /// `favorites`, the original app's map.
  Map<String, bool> favorites = {};
  String lastSeenTimezone = '';

  /// FO-*: the focus timer, its phase lengths (minutes) and long-break cadence.
  bool focusEnabled = true;

  /// FO-4: a chime when a focus phase runs out.
  bool focusSound = true;
  num pomodoroWorkMin = 25,
      pomodoroShortBreakMin = 5,
      pomodoroLongBreakMin = 15;
  int pomodoroLongBreakEvery = 4;

  /// Smart dates in quick add: phrases like "tomorrow" or "5pm" set the due date (SE-3).
  bool smartDates = true;

  /// How long an undo toast stays, in seconds.
  int toastSeconds = 4;

  /// AC-4: the user's own activity older than this many days is deleted (0: never).
  int activityRetentionDays = 0;

  /// Tactile feedback on phones (ST-H-1).
  bool hapticsEnabled = true;

  /// The add button's hold has been used (or its tip dismissed): no more tip (H-13).
  bool habitsHoldTipSeen = false;

  /// The phone hint on painting a selection has been closed or used (L-S-9).
  bool selectDragTipSeen = false;

  /// Smart lists hidden from the sidebar.
  Set<String> hiddenNav = {};

  Map<String, dynamic> toJson() => {
    'theme': themeMode.name,
    'accent': accent,
    'week_starts_on': weekStartsOn,
    'time_format': timeFormat,
    'date_format': dateFormat,
    'region': region,
    'language': language,
    'sidebar_collapsed': sidebarCollapsed,
    'view_options': viewOptions.map((k, v) => MapEntry(k, v.toJson())),
    'swipe_right': swipeRight.name,
    'swipe_left': swipeLeft.name,
    'default_view': defaultView,
    'last_view': ?lastView,
    'show_week_numbers': showWeekNumbers,
    'habits_enabled': habitsEnabled,
    'stats_enabled': statsEnabled,
    'reminders_enabled': remindersEnabled,
    'onboarding_completed': onboardingCompleted,
    'timezone': timezone,
    // Copies: the sync engine keeps what it is given, and these maps change in place.
    'project_show_done': {...projectShowDone},
    'folder_collapsed': {...folderCollapsed},
    'project_pinned': {...projectPinned},
    'favorites': {...favorites},
    'last_seen_timezone': lastSeenTimezone,
    'focus_enabled': focusEnabled,
    'focus_sound_enabled': focusSound,
    'pomodoro_work_min': pomodoroWorkMin,
    'pomodoro_short_break_min': pomodoroShortBreakMin,
    'pomodoro_long_break_min': pomodoroLongBreakMin,
    'pomodoro_long_break_every': pomodoroLongBreakEvery,
    'smart_dates': smartDates,
    'toast_seconds': toastSeconds,
    'activity_retention_days': activityRetentionDays,
    'haptics_enabled': hapticsEnabled,
    'habits_tip_seen_hold': habitsHoldTipSeen,
    'select_drag_tip_seen': selectDragTipSeen,
    'hidden_nav': hiddenNav.toList(),
  };

  void readJson(Map<String, dynamic> j) {
    themeMode = ThemeMode.values.asNameMap()[j['theme']] ?? ThemeMode.system;
    accent = j['accent'] as String? ?? 'indigo';
    weekStartsOn = (j['week_starts_on'] as num?)?.toInt() ?? 1;
    final tf = j['time_format'];
    timeFormat = tf == 'auto' || tf == '12h' || tf == '24h'
        ? tf as String
        : (j['use_24h'] == false ? '12h' : '24h');
    final df = j['date_format'];
    dateFormat = const {'auto', 'short', 'medium', 'long'}.contains(df)
        ? df as String
        : 'auto';
    region = j['region'] as String? ?? '';
    language = j['language'] as String? ?? 'en';
    sidebarCollapsed = j['sidebar_collapsed'] as bool? ?? false;
    viewOptions = ((j['view_options'] as Map?) ?? {}).map(
      (k, v) => MapEntry(k as String, ViewOptions.fromJson((v as Map).cast())),
    );
    swipeRight =
        TaskSwipeAction.values.asNameMap()[j['swipe_right']] ??
        TaskSwipeAction.indent;
    swipeLeft =
        TaskSwipeAction.values.asNameMap()[j['swipe_left']] ??
        TaskSwipeAction.schedule;
    defaultView = j['default_view'] as String? ?? 'today';
    lastView = j['last_view'] as String?;
    showWeekNumbers = j['show_week_numbers'] as bool? ?? true;
    habitsEnabled = j['habits_enabled'] as bool? ?? true;
    statsEnabled = j['stats_enabled'] as bool? ?? true;
    remindersEnabled = j['reminders_enabled'] != false;
    onboardingCompleted = j['onboarding_completed'] == true;
    timezone = j['timezone'] is String ? j['timezone'] as String : '';
    projectShowDone = {
      for (final e in ((j['project_show_done'] as Map?) ?? const {}).entries)
        if (e.key is String && e.value is bool)
          e.key as String: e.value as bool,
    };
    folderCollapsed = {
      for (final e in ((j['folder_collapsed'] as Map?) ?? const {}).entries)
        if (e.key is String && e.value == true) e.key as String: true,
    };
    projectPinned = {
      for (final e in ((j['project_pinned'] as Map?) ?? const {}).entries)
        if (e.key is String && e.value is bool)
          e.key as String: e.value as bool,
    };
    favorites = {
      for (final e in ((j['favorites'] as Map?) ?? const {}).entries)
        if (e.key is String && e.value is bool)
          e.key as String: e.value as bool,
    };
    lastSeenTimezone = j['last_seen_timezone'] is String
        ? j['last_seen_timezone'] as String
        : '';
    focusEnabled = j['focus_enabled'] as bool? ?? true;
    focusSound = j['focus_sound_enabled'] as bool? ?? true;
    num minutes(Object? v, num d) => v is num && v > 0 && v <= 600 ? v : d;
    pomodoroWorkMin = minutes(j['pomodoro_work_min'], 25);
    pomodoroShortBreakMin = minutes(j['pomodoro_short_break_min'], 5);
    pomodoroLongBreakMin = minutes(j['pomodoro_long_break_min'], 15);
    pomodoroLongBreakEvery = minutes(j['pomodoro_long_break_every'], 4).floor();
    smartDates = j['smart_dates'] as bool? ?? true;
    toastSeconds = (j['toast_seconds'] as num?)?.toInt() ?? 4;
    final keep = (j['activity_retention_days'] as num?)?.toInt() ?? 0;
    activityRetentionDays = keep > 0 && keep <= 3650 ? keep : 0;
    hapticsEnabled = j['haptics_enabled'] as bool? ?? true;
    habitsHoldTipSeen = j['habits_tip_seen_hold'] as bool? ?? false;
    selectDragTipSeen = j['select_drag_tip_seen'] as bool? ?? false;
    hiddenNav = {...((j['hidden_nav'] as List?) ?? const []).cast<String>()};
  }
}

/// L-6: what Recently deleted lists.
enum TrashKind { task, project, folder, section, label, filter, habit }

typedef TrashItem = ({TrashKind kind, String id, String name, int deletedAt});

/// T-M-3: a fixed-time reminder Skip occurrence moved.
typedef MovedReminder = ({String id, int from, int to});

class AppStore extends ChangeNotifier {
  AppStore(this.lexicons);

  static const _key = 'atlas.v1';

  /// SY-S-12: where the data is kept: its own file, written whole and swapped in (the web, and
  /// tests, keep it in shared_preferences under [_key]).
  SyncStateStore dataFile = SyncStateStore.platform(
    file: 'data.json',
    key: _key,
  );

  /// SY-S-16: no data was found at start, or what was found did not read: the sync state, if any,
  /// is ahead of it.
  bool dataMissing = false;

  final QuickAddLexicons lexicons;
  final prefs = Preferences();
  List<Task> tasks = [];

  /// What is in sight: trashed projects, sections, labels, filters and habits, and what goes with
  /// them (L-6), are kept apart in the bin lists below and written back with these.
  List<Project> projects = [];
  List<Section> sections = [];
  List<Label> labels = [];
  List<SavedFilter> filters = [];
  List<Habit> habits = [];

  // L-6: the trashed, and what is out of sight with them (a project in a trashed folder, the
  // sections of a trashed project, the members of a trashed routine).
  List<Project> _binProjects = [];
  List<Section> _binSections = [];
  List<Label> _binLabels = [];
  List<SavedFilter> _binFilters = [];
  List<Habit> _binHabits = [];
  Set<String> _goneProjects = {};
  Set<String> _goneSections = {};

  /// Each kind's order as last sorted, so an item back from the trash returns to its place.
  final Map<String, Map<String, int>> _binOrder = {};

  /// [shown] and [bin] together, in the order they had at the last sort (new ones last).
  List<T> _together<T>(
    String kind,
    List<T> shown,
    List<T> bin,
    String Function(T) id,
  ) {
    final all = [...shown, ...bin];
    final order = _binOrder[kind] ?? const {};
    final at = {for (var i = 0; i < all.length; i++) id(all[i]): i};
    int rank(T x) => order[id(x)] ?? (order.length + at[id(x)]!);
    all.sort((a, b) => rank(a).compareTo(rank(b)));
    _binOrder[kind] = {for (var i = 0; i < all.length; i++) id(all[i]): i};
    return all;
  }

  List<HabitCheckin> checkins = [];
  List<FocusSession> focusSessions = [];

  /// AC-*: activity entries and task comments (synced as `activity` and `comment`).
  List<Activity> activities = [];
  List<TaskComment> comments = [];

  /// SH: the members of shared projects, as the server lists them (read only here).
  List<ProjectMember> members = [];

  /// RM-*: task reminders (synced as `reminder`).
  List<Reminder> reminders = [];

  /// AT-*: task attachments (synced as `attachment` once released).
  List<Attachment> attachments = [];

  /// AT-*: seals, keeps and fetches attachment files; set by `main` (tests set their own).
  AttachmentService? attachmentService;

  /// L10N-1: switches the app's language (and quick add's) and redraws once its strings are in.
  Future<void> setLanguage(
    String lang,
    Future<String> Function(String path) read,
  ) async {
    setPrefs((x) => x.language = lang);
    await Strings.load(lang, read);
    notifyListeners();
  }

  /// OB-1: nothing was saved on this device before this launch.
  bool firstRun = false;

  /// Delivers reminders; started by `main` (tests start their own).
  ReminderService? reminderService;

  /// Who the activity and comments here are by: the signed-in user's id, else 'local'.
  String? actorId;
  String get actor => actorId ?? 'local';

  /// The focus timer (FO-*), here so it outlives every screen.
  late final FocusController focus = FocusController(this);
  final _rng = Random();
  Timer? _saveTimer;

  int get now => DateTime.now().millisecondsSinceEpoch;
  String get todayKey => dateKeyFromMs(now);

  String newId() {
    final b = List<int>.generate(16, (_) => _rng.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  // ─── Persistence ──────────────────────────────────────────────────────────

  /// Reads the saved data. With [demo] (SE-7c: a dev build), a first launch starts with the
  /// sample data instead of empty.
  Future<void> load({bool demo = false}) async {
    final sp = await SharedPreferences.getInstance();
    String? raw;
    try {
      raw = await dataFile.read();
    } on Object catch (e) {
      debugPrint('could not read the data: $e');
    }
    dataMissing = raw == null;
    if (raw == null && demo) {
      seedDemo(this);
      _sortBin();
      await _save();
    } else if (raw == null) {
      // SE-7b: a new install starts empty; the samples load only on request (resetDemo).
      firstRun = true;
    } else {
      try {
        _read(jsonDecode(raw) as Map<String, dynamic>);
      } on Object catch (e) {
        // SY-S-16: a damaged file is kept aside and starts empty, and sync brings the account's
        // data back.
        debugPrint('could not read the data: $e');
        try {
          await dataFile.aside(raw);
        } on Object catch (e) {
          debugPrint('could not keep the unreadable data: $e');
        }
        _read(const {'version': 1});
        dataMissing = true;
      }
    }
    _applyPrefs();
    await _keepLoadTheme(sp);
    _orphanBlobs.addAll(sp.getStringList(_orphanBlobsKey) ?? const []);
    // TZ-2: a first run seeds the last-seen zone silently, so a new install never prompts.
    if (prefs.timezone.isEmpty &&
        prefs.lastSeenTimezone.isEmpty &&
        deviceZone != null) {
      prefs.lastSeenTimezone = deviceZone!;
    }
    _resetHistory();
    await focus.load();
    notifyListeners();
  }

  void _read(Map<String, dynamic> j) {
    _readData(j);
    prefs.readJson((j['prefs'] as Map?)?.cast() ?? {});
  }

  /// The data part of a document: everything but the preferences.
  void _readData(Map<String, dynamic> j) {
    List<Map<String, dynamic>> list(String k) =>
        ((j[k] as List?) ?? const []).cast<Map<String, dynamic>>();
    final nextTasks = list('tasks').map(Task.fromJson).toList();
    final nextProjects = list('projects').map(Project.fromJson).toList();
    final nextSections = list('sections').map(Section.fromJson).toList();
    final nextLabels = list('labels').map(Label.fromJson).toList();
    final nextFilters = list('filters').map(SavedFilter.fromJson).toList();
    final nextHabits = list('habits').map(Habit.fromJson).toList();
    final nextCheckins = list('checkins').map(HabitCheckin.fromJson).toList();
    final nextFocus = list('focus_sessions')
        .map(FocusSession.fromJson)
        .toList();
    final nextActivities = [
      for (final a in list('activities')) ?Activity.fromJson(a),
    ];
    final nextComments = list('comments').map(TaskComment.fromJson).toList();
    final nextMembers = j.containsKey('members')
        ? list('members').map(ProjectMember.fromJson).toList()
        : null;
    final nextReminders = list('reminders').map(Reminder.fromJson).toList();
    final nextAttachments = [
      for (final a in list('attachments')) ?Attachment.fromJson(a),
    ];

    _indexRev++;
    tasks = nextTasks;
    projects = nextProjects;
    sections = nextSections;
    labels = nextLabels;
    filters = nextFilters;
    habits = nextHabits;
    _binProjects = [];
    _binSections = [];
    _binLabels = [];
    _binFilters = [];
    _binHabits = [];
    _binOrder.clear();
    _sortBin();
    checkins = nextCheckins;
    focusSessions = nextFocus;
    activities = nextActivities;
    comments = nextComments;
    if (nextMembers != null) members = nextMembers;
    reminders = nextReminders;
    attachments = nextAttachments;
    _snapActivity();
  }

  /// Everything as one JSON document (Settings → Data → Export).
  String exportJson() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// Replaces everything with an exported document. Throws [FormatException] when it is not one.
  void importJson(String text) {
    final j = jsonDecode(text);
    if (j is! Map<String, dynamic> || j['tasks'] is! List) {
      throw const FormatException('Not an Atlas export');
    }
    _read(j);
    _applyPrefs();
    changed();
  }

  Map<String, dynamic> toJson() => {...dataJson(), 'prefs': prefs.toJson()};

  /// What sync diffs and rebuilds: the data and the preferences (SY-M-6 picks the shared ones).
  Map<String, dynamic> syncJson() => toJson();

  /// L10N-1: loads a language's strings; set by `main` (a synced language change goes through it).
  Future<void> Function(String lang)? languageLoader;

  /// The data without the preferences: what the history (spec/history.md HI-1) records.
  Map<String, dynamic> dataJson() => {
    'version': 1,
    'tasks': tasks.map((e) => e.toJson()).toList(),
    'projects': [...projects, ..._binProjects].map((e) => e.toJson()).toList(),
    'sections': [...sections, ..._binSections].map((e) => e.toJson()).toList(),
    'labels': [...labels, ..._binLabels].map((e) => e.toJson()).toList(),
    'filters': [...filters, ..._binFilters].map((e) => e.toJson()).toList(),
    'habits': [...habits, ..._binHabits].map((e) => e.toJson()).toList(),
    'checkins': checkins.map((e) => e.toJson()).toList(),
    'focus_sessions': focusSessions.map((e) => e.toJson()).toList(),
    'activities': activities.map((e) => e.toJson()).toList(),
    'comments': comments.map((e) => e.toJson()).toList(),
    if (members.isNotEmpty) 'members': members.map((e) => e.toJson()).toList(),
    'reminders': reminders.map((e) => e.toJson()).toList(),
    'attachments': attachments.map((e) => e.toJson()).toList(),
  };

  // ─── History (spec/history.md) ───────────────────────────────────────────

  static const historyDepth = 100;

  /// Changes closer together than this join one step (HI-2). Tests set it to zero.
  Duration historyCoalesce = const Duration(milliseconds: 500);

  /// Snapshots of the data before each step, oldest first, and of the undone steps' results.
  /// PERF-2: each record is encoded on its own, and a record a step left alone shares its string
  /// with the step before, so a step costs what it changed, not the whole data.
  final List<_Snapshot> _undo = [];
  final List<_Snapshot> _redo = [];
  _Snapshot _current = const {};

  /// Per kind, each record's JSON and its encoding at the last snapshot, by id.
  final Map<String, Map<String, (Map<String, dynamic>, String)>> _encoded = {};

  /// PERF-2: the data as a snapshot; [taskMaps] are the tasks' JSON when the caller has it.
  _Snapshot _snapshot([Map<String, Map<String, dynamic>>? taskMaps]) {
    final out = <String, List<String>>{};
    void kind(String k, Iterable<Map<String, dynamic>> maps) {
      final old = _encoded[k] ?? const {};
      final next = <String, (Map<String, dynamic>, String)>{};
      final list = <String>[];
      var i = 0;
      for (final m in maps) {
        final id = '${m['id'] ?? '#${i++}'}';
        final o = old[id];
        final e = o != null && jsonEquals(o.$1, m) ? o : (m, jsonEncode(m));
        next[id] = e;
        list.add(e.$2);
      }
      _encoded[k] = next;
      out[k] = list;
    }

    kind('tasks', taskMaps?.values ?? tasks.map((e) => e.toJson()));
    kind('projects', [...projects, ..._binProjects].map((e) => e.toJson()));
    kind('sections', [...sections, ..._binSections].map((e) => e.toJson()));
    kind('labels', [...labels, ..._binLabels].map((e) => e.toJson()));
    kind('filters', [...filters, ..._binFilters].map((e) => e.toJson()));
    kind('habits', [...habits, ..._binHabits].map((e) => e.toJson()));
    kind('checkins', checkins.map((e) => e.toJson()));
    kind('focus_sessions', focusSessions.map((e) => e.toJson()));
    kind('activities', activities.map((e) => e.toJson()));
    kind('comments', comments.map((e) => e.toJson()));
    if (members.isNotEmpty) kind('members', members.map((e) => e.toJson()));
    kind('reminders', reminders.map((e) => e.toJson()));
    kind('attachments', attachments.map((e) => e.toJson()));
    return out;
  }

  static bool _sameSnapshot(_Snapshot a, _Snapshot b) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      final o = b[e.key];
      if (o == null || o.length != e.value.length) return false;
      for (var i = 0; i < o.length; i++) {
        if (!identical(o[i], e.value[i]) && o[i] != e.value[i]) return false;
      }
    }
    return true;
  }

  void _restore(_Snapshot s) => _readData({
    'version': 1,
    for (final e in s.entries) e.key: [for (final x in e.value) jsonDecode(x)],
  });
  final _sinceStep = Stopwatch();

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  void _resetHistory() {
    _snapActivity();
    _activityOn = true;
    _undo.clear();
    _redo.clear();
    _current = _snapshot();
    _sinceStep
      ..reset()
      ..stop();
    _sweepBlobs();
  }

  /// Records a step when the data changed (HI-1); changes close together join one step (HI-2).
  void _record({
    bool newStep = false,
    Map<String, Map<String, dynamic>>? taskMaps,
  }) {
    final now = _snapshot(taskMaps);
    if (_sameSnapshot(now, _current)) return;
    final joins =
        !newStep &&
        _sinceStep.isRunning &&
        _sinceStep.elapsed < historyCoalesce &&
        _undo.isNotEmpty;
    if (!joins) {
      _undo.add(_current);
      if (_undo.length > historyDepth) _undo.removeAt(0);
    }
    _current = now;
    _redo.clear();
    _sinceStep
      ..reset()
      ..start();
    _sweepBlobs();
  }

  /// Puts the data back as it was before the newest step (HI-3). False when there is none.
  bool undo() => _travel(_undo, _redo);

  /// Re-applies the newest undone step (HI-3). False when there is none.
  bool redo() => _travel(_redo, _undo);

  bool _travel(List<_Snapshot> from, List<_Snapshot> to) {
    if (from.isEmpty) return false;
    to.add(_current);
    _current = from.removeLast();
    _restore(_current);
    _sinceStep
      ..reset()
      ..stop();
    _persist();
    return true;
  }

  /// [newStep] keeps the change out of a step still coalescing (an import is undone alone).
  void changed({bool newStep = false}) {
    _indexRev++;
    // PERF-2: one pass over the tasks feeds the activity, the Last modified stamp and the history.
    final cur = {for (final t in tasks) t.id: t.toJson()};
    _recordActivity(cur);
    _stampModified(cur);
    _snapTasks = cur;
    _record(newStep: newStep, taskMaps: cur);
    _persist();
  }

  /// A change that is not a step of its own (a reminder's fired stamp): saved and synced, never
  /// offered to Undo.
  void changedQuietly() {
    _indexRev++;
    _current = _snapshot();
    _persist();
  }

  /// A task that changed since the last change gets `updatedAt` now (sort by Last modified).
  /// [cur] is every task's JSON now; the last change's is [_snapTasks].
  void _stampModified(Map<String, Map<String, dynamic>> cur) {
    final n = now;
    for (final t in tasks) {
      final was = _snapTasks[t.id];
      final m = cur[t.id]!;
      if (was != null && !jsonEquals(was, m, ignore: 'updated_at')) {
        t.updatedAt = n;
        m['updated_at'] = n;
      }
    }
  }

  // ─── Activity (AC-*) ─────────────────────────────────────────────────────

  /// Off until the first load settles, so seeding the demo records nothing.
  bool _activityOn = false;
  Map<String, Map<String, dynamic>> _snapTasks = {},
      _snapProjects = {},
      _snapSections = {};

  void _snapActivity() {
    _snapTasks = {for (final t in tasks) t.id: t.toJson()};
    _snapProjects = {
      for (final p in [...projects, ..._binProjects]) p.id: p.toJson(),
    };
    _snapSections = {
      for (final x in [...sections, ..._binSections]) x.id: x.toJson(),
    };
  }

  /// Records what changed since the last change as activity entries (taskOps' writeActivity
  /// calls, derived here from the data instead of at each operation).
  void _recordActivity(Map<String, Map<String, dynamic>> cur) {
    if (!_activityOn) return;
    final at = now;
    void put(
      String kind, {
      String taskId = '',
      String? projectId,
      String? sectionId,
      String? from,
      String? to,
    }) => recordActivity(
      activities,
      newId: newId,
      actorId: actor,
      kind: kind,
      taskId: taskId,
      projectId: projectId,
      sectionId: sectionId,
      from: from,
      to: to,
      now: at,
    );
    String? str(Object? v) => v is num ? '${v.toInt()}' : null;
    for (final t in tasks) {
      final was = _snapTasks[t.id];
      if (was == null) {
        if (t.deletedAt == null) put('created', taskId: t.id);
        continue;
      }
      final cj = cur[t.id]!;
      if ((was['deleted_at'] == null) != (cj['deleted_at'] == null)) {
        put(cj['deleted_at'] == null ? 'restored' : 'deleted', taskId: t.id);
      }
      if (was['is_completed'] != cj['is_completed']) {
        put(
          'status',
          taskId: t.id,
          to: t.isCompleted ? 'completed' : 'reopened',
        );
      }
      if (was['due_at'] != cj['due_at']) {
        put(
          'due',
          taskId: t.id,
          from: str(was['due_at']),
          to: str(cj['due_at']),
        );
      }
      if (was['start_at'] != cj['start_at']) {
        put(
          'start',
          taskId: t.id,
          from: str(was['start_at']),
          to: str(cj['start_at']),
        );
      }
      if (was['priority'] != cj['priority']) {
        put(
          'priority',
          taskId: t.id,
          from: str(was['priority']),
          to: str(cj['priority']),
        );
      }
      if (was['title'] != cj['title']) {
        put('title', taskId: t.id, from: '${was['title'] ?? ''}', to: t.title);
      }
      if (was['notes'] != cj['notes']) {
        put(
          'description',
          taskId: t.id,
          from: '${was['notes'] ?? ''}',
          to: hashText(t.notes),
        );
      }
      final lf = encodeLabels([
            for (final x in (was['label_ids'] as List? ?? const [])) '$x',
          ]),
          lt = encodeLabels(t.labelIds);
      if (lf != lt) put('labels', taskId: t.id, from: lf, to: lt);
      if (was['project_id'] != cj['project_id'] ||
          was['section_id'] != cj['section_id']) {
        put(
          'move',
          taskId: t.id,
          from: encodePlace(
            was['project_id'] as String?,
            was['section_id'] as String?,
          ),
          to: encodePlace(t.projectId, t.sectionId),
        );
      }
    }
    for (final p in [...projects, ..._binProjects]) {
      final was = _snapProjects[p.id];
      if (was == null) continue;
      // L-6: into or out of the trash; removing for good records nothing.
      if ((was['deleted_at'] == null) != (p.deletedAt == null)) {
        put(
          p.deletedAt == null ? 'project_restored' : 'project_deleted',
          projectId: p.id,
          to: p.name,
        );
      }
      if (was['name'] != p.name) {
        put(
          'project_renamed',
          projectId: p.id,
          from: '${was['name']}',
          to: p.name,
        );
      }
      if ((was['archived_at'] == null) != (p.archivedAt == null)) {
        p.archivedAt == null
            ? put(
                'project_unarchived',
                projectId: p.id,
                from: str(was['archived_at']),
                to: p.name,
              )
            : put('project_archived', projectId: p.id, to: p.name);
      }
    }
    for (final x in [...sections, ..._binSections]) {
      final was = _snapSections[x.id];
      if (was == null) continue;
      if ((was['deleted_at'] == null) != (x.deletedAt == null)) {
        put(
          x.deletedAt == null ? 'section_restored' : 'section_deleted',
          projectId: x.projectId,
          sectionId: x.id,
          to: x.name,
        );
      }
      if (was['name'] != x.name) {
        put(
          'section_renamed',
          projectId: x.projectId,
          sectionId: x.id,
          from: '${was['name']}',
          to: x.name,
        );
      }
      if ((was['archived_at'] == null) != (x.archivedAt == null)) {
        x.archivedAt == null
            ? put(
                'section_unarchived',
                projectId: x.projectId,
                sectionId: x.id,
                from: str(was['archived_at']),
                to: x.name,
              )
            : put(
                'section_archived',
                projectId: x.projectId,
                sectionId: x.id,
                to: x.name,
              );
      }
    }
    _snapProjects = {
      for (final p in [...projects, ..._binProjects]) p.id: p.toJson(),
    };
    _snapSections = {
      for (final x in [...sections, ..._binSections]) x.id: x.toJson(),
    };
  }

  // ─── Reminders (RM-*) ─────────────────────────────────────────────────────

  /// A task's reminder (the app keeps one per task), or null.
  Reminder? reminderOf(String taskId) => reminders
      .where((r) => r.taskId == taskId && r.deletedAt == null)
      .firstOrNull;

  /// Called after a reminder is added, e.g. to ask for notification permission ([implicit] for
  /// quick add's morning reminder, which nobody asked for).
  void Function({required bool implicit})? onReminderAdded;

  /// RM-1: sets [t]'s reminder to an instant ([at]) or minutes before its due date ([offsetMin]),
  /// replacing the one it had.
  Reminder setReminder(Task t, {int? at, int? offsetMin}) {
    final had = reminders
        .where((r) => r.taskId == t.id && r.deletedAt == null)
        .toList();
    for (final extra in had.skip(1)) {
      extra.deletedAt = now;
    }
    final r =
        had.firstOrNull ?? Reminder(id: newId(), taskId: t.id, createdAt: now);
    r
      ..at = at
      ..offsetMinBeforeDue = at == null ? offsetMin : null
      ..firedAt = null;
    if (had.isEmpty) reminders.add(r);
    changed();
    onReminderAdded?.call(implicit: false);
    return r;
  }

  void removeReminder(Reminder r, {bool removed = true}) {
    r = _held(r);
    r.deletedAt = removed ? now : null;
    changed();
  }

  /// RM-3: fires again at [at] (Snooze on a notification).
  void snoozeReminder(String id, int at) {
    final r = reminders.where((x) => x.id == id).firstOrNull;
    if (r == null) return;
    r
      ..at = at
      ..offsetMinBeforeDue = null
      ..firedAt = null;
    changed(newStep: true);
  }

  /// AC-2: a comment on [t] by this device's actor.
  TaskComment addComment(Task t, String body) {
    final c = TaskComment(
      id: newId(),
      taskId: t.id,
      authorId: actor,
      body: body.trim(),
      createdAt: now,
    );
    comments.add(c);
    changed();
    return c;
  }

  void deleteComment(TaskComment c, {bool deleted = true}) {
    c = _held(c);
    c.deletedAt = deleted ? now : null;
    changed();
  }

  /// AT-1: [a] made on this device; it stays here until sync releases it.
  void addAttachment(Attachment a) {
    a.sortOrder = attachments
        .where((x) => x.taskId == a.taskId)
        .fold(0, (m, x) => x.sortOrder >= m ? x.sortOrder + 1 : m);
    attachments.add(a);
    changed(newStep: true);
  }

  /// AT-3: a soft delete (the server reclaims the blob later); undone with [deleted] false.
  void deleteAttachment(Attachment a, {bool deleted = true}) {
    a = _held(a);
    a.deletedAt = deleted ? now : null;
    changed(newStep: true);
  }

  /// AT-2: its blob is up and its key wrapped: the metadata may sync.
  void releaseAttachment(Attachment a, Map<String, Object?> wrappedKey) {
    a = _held(a);
    a.wrappedKey = wrappedKey;
    changedQuietly();
  }

  /// The task's attachments, hidden with a trashed task.
  List<Attachment> attachmentsOn(String taskId) {
    final t = task(taskId);
    return attachmentsOfTask(
      attachments,
      taskId,
      taskLive: t != null && t.deletedAt == null,
    );
  }

  List<TaskComment> commentsOn(String taskId) =>
      comments.where((c) => c.taskId == taskId && c.deletedAt == null).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  /// DT-3: replaces the data as one undoable change (an import's merge).
  void replaceData(Map<String, dynamic> data) {
    _readData(data);
    changed(newStep: true);
  }

  /// Replaces the data with what sync merged (spec/sync.md SY-S-5). The history restarts: undoing
  /// past another device's change would silently revert it there too.
  void applySynced(Map<String, dynamic> data, {bool keepUnreleased = true}) {
    // AT-2: attachments not yet released stay, and this device's file keys stay with theirs.
    final local = {for (final a in attachments) a.id: a};
    _readData(data);
    for (final a in attachments) {
      a.localKey ??= local[a.id]?.localKey;
    }
    final have = {for (final a in attachments) a.id};
    if (keepUnreleased) {
      attachments.addAll(
        local.values.where((a) => !a.released && !have.contains(a.id)),
      );
    } else {
      _dropOrphanBlobs(local.values);
    }
    // SY-M-6: the shared settings another device changed.
    final synced = data['prefs'];
    if (synced is Map) {
      final lang = prefs.language;
      prefs.readJson({...prefs.toJson(), ...synced.cast<String, dynamic>()});
      _applyPrefs();
      if (prefs.language != lang) {
        languageLoader?.call(prefs.language).then((_) => notifyListeners());
      }
    }
    _resetHistory();
    _persist();
  }

  /// Remembers the view on screen (N-6): saved, but not an undoable change.
  void rememberView(String v) {
    if (prefs.lastView == v) return;
    prefs.lastView = v;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), _save);
  }

  /// DT-6: the last save on this device failed (its storage is full).
  bool saveFailed = false;

  Future<void>? _saving;

  /// SY-S-12: writes what a pending save would, and waits for it (and for one under way): before
  /// the sync state that matches it is saved, and when the app goes to the background.
  Future<void> saveNow() async {
    if (_saveTimer?.isActive ?? false) {
      _saveTimer!.cancel();
      await _save();
    } else {
      await _saving;
    }
  }

  Future<void> _save() {
    late final Future<void> f;
    f = _write().whenComplete(() {
      if (identical(_saving, f)) _saving = null;
    });
    return _saving = f;
  }

  Future<void> _write() async {
    try {
      await dataFile.write(jsonEncode(toJson()));
      final sp = await SharedPreferences.getInstance();
      await _keepLoadTheme(sp);
      if (saveFailed) {
        saveFailed = false;
        notifyListeners();
      }
    } on Object catch (e) {
      debugPrint('could not save: $e');
      if (!saveFailed) {
        saveFailed = true;
        notifyListeners();
      }
    }
  }

  /// N-14b: the Theme choice on its own, for the web page's loading background.
  Future<void> _keepLoadTheme(SharedPreferences sp) async {
    final theme = prefs.themeMode.name;
    if (sp.getString(loadThemeKey) != theme) {
      await sp.setString(loadThemeKey, theme);
    }
  }

  /// N-14b: where the Theme choice is kept for `web/load_theme.js` (`flutter.` + this on the web).
  static const loadThemeKey = 'atlas.loadTheme';

  void _persist() {
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), _save);
  }

  Future<void> resetDemo() async {
    tasks = [];
    projects = [];
    sections = [];
    labels = [];
    filters = [];
    habits = [];
    checkins = [];
    focusSessions = [];
    activities = [];
    comments = [];
    reminders = [];
    attachments = [];
    _binProjects = [];
    _binSections = [];
    _binLabels = [];
    _binFilters = [];
    _binHabits = [];
    _goneProjects = {};
    _goneSections = {};
    _binOrder.clear();
    _sortBin();
    seedDemo(this);
    changed();
  }

  /// SY-A-4, SY-A-12: removes everything of the account from this device (its data, the trash,
  /// favourites and cached attachment files); settings stay. Not a step: undo cannot bring it back.
  Future<void> forgetAccountData() async {
    _readData(const {});
    members = [];
    prefs.favorites = {};
    prefs.projectPinned = {};
    prefs.projectShowDone = {};
    prefs.folderCollapsed = {};
    attachmentService?.clearMemory();
    _resetHistory();
    _persist();
    await attachmentService?.cache.clear();
  }

  Future<void> clearAll() async {
    tasks = [];
    projects = [];
    sections = [];
    labels = [];
    filters = [];
    habits = [];
    checkins = [];
    focusSessions = [];
    activities = [];
    comments = [];
    reminders = [];
    attachments = [];
    _binProjects = [];
    _binSections = [];
    _binLabels = [];
    _binFilters = [];
    _binHabits = [];
    _goneProjects = {};
    _goneSections = {};
    _binOrder.clear();
    changed(newStep: true); // DT-4: undone alone
  }

  // ─── Lookups ──────────────────────────────────────────────────────────────

  // PERF-3: lookups by id and the live tasks with their children, built once per change. A
  // change ends in notifyListeners, which drops them; they also rebuild when a list is replaced
  // or grows or shrinks, so a lookup in the middle of a change sees what it just added.
  int _indexRev = 0;
  (int, Object, int)? _indexKey;
  Map<String, Task> _taskIndex = const {};
  Map<String, Project> _projectIndex = const {};
  Map<String, Section> _sectionIndex = const {};
  Map<String, Label> _labelIndex = const {};
  List<Task>? _live;
  Map<String, List<Task>>? _children;

  @override
  void notifyListeners() {
    _indexRev++;
    super.notifyListeners();
  }

  void _index() {
    final key = (
      _indexRev,
      Object.hash(
        identityHashCode(tasks),
        identityHashCode(projects),
        identityHashCode(sections),
        identityHashCode(labels),
      ),
      tasks.length +
          projects.length * 7 +
          sections.length * 31 +
          labels.length * 127,
    );
    if (key == _indexKey) return;
    _indexKey = key;
    _taskIndex = {for (final t in tasks) t.id: t};
    _projectIndex = {for (final p in projects) p.id: p};
    _sectionIndex = {for (final x in sections) x.id: x};
    _labelIndex = {for (final l in labels) l.id: l};
    _live = null;
    _children = null;
  }

  Project? project(String? id) {
    if (id == null) return null;
    _index();
    return _projectIndex[id];
  }

  Section? section(String? id) {
    if (id == null) return null;
    _index();
    return _sectionIndex[id];
  }

  Label? label(String id) {
    _index();
    return _labelIndex[id];
  }

  Task? task(String id) {
    _index();
    return _taskIndex[id];
  }

  /// HI-8: what the data holds now for [x]. A sync round replaces every object ([applySynced]), so
  /// one a toast's Undo or an open dialog kept may no longer be in it, and a change to it would be
  /// lost. [x] itself when it is gone.
  T _held<T extends Object>(T x) {
    final Object? held = switch (x) {
      Task(:final id) => task(id),
      Project(:final id) =>
        project(id) ?? _binProjects.where((o) => o.id == id).firstOrNull,
      Section(:final id) =>
        section(id) ?? _binSections.where((o) => o.id == id).firstOrNull,
      Label(:final id) =>
        label(id) ?? _binLabels.where((o) => o.id == id).firstOrNull,
      SavedFilter(:final id) => [
        ...filters,
        ..._binFilters,
      ].where((o) => o.id == id).firstOrNull,
      Habit(:final id) => [
        ...habits,
        ..._binHabits,
      ].where((o) => o.id == id).firstOrNull,
      Reminder(:final id) => reminders.where((o) => o.id == id).firstOrNull,
      TaskComment(:final id) => comments.where((o) => o.id == id).firstOrNull,
      Attachment(:final id) => attachments.where((o) => o.id == id).firstOrNull,
      _ => null,
    };
    return (held ?? x) as T;
  }

  Label? labelByName(String name) => labels
      .where((l) => l.name.toLowerCase() == name.toLowerCase())
      .firstOrNull;
  Project? projectByName(String name) => activeProjects
      .where((p) => p.name.toLowerCase() == name.toLowerCase())
      .firstOrNull;

  /// Task-holding projects in sight: not archived, nor under an archived folder (PF-1).
  List<Project> get activeProjects {
    final hidden = hiddenProjectIds(projects);
    return projects.where((p) => !p.isFolder && !hidden.contains(p.id)).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  }

  /// PF-1: folders in sight.
  List<Project> get activeFolders {
    final hidden = hiddenProjectIds(projects);
    return projects.where((p) => p.isFolder && !hidden.contains(p.id)).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  }

  /// PF-2: the folders and projects in sight as an indented tree; a collapsed folder's subtree is left out
  /// unless [expandAll].
  /// P-7: whether [p] is one of the user's favourites; an older project's own flag counts until
  /// the user's map says otherwise.
  bool isFavoriteProject(Project p) =>
      prefs.favorites['project:${p.id}'] ?? p.oldFavorite;

  /// F-5: as [isFavoriteProject], for a saved filter.
  bool isFavoriteFilter(SavedFilter f) =>
      prefs.favorites['filter:${f.id}'] ?? f.oldFavorite;

  void toggleFavoriteProject(Project p) {
    final on = !isFavoriteProject(p);
    setPrefs((x) => x.favorites['project:${p.id}'] = on);
  }

  void toggleFavoriteFilter(SavedFilter f) {
    final on = !isFavoriteFilter(f);
    setPrefs((x) => x.favorites['filter:${f.id}'] = on);
  }

  /// SE-2: [projectRows] without what the user switched off for the sidebar and phone menu (a
  /// folder with everything inside it).
  List<FlatProjectRow> menuProjectRows() {
    final off = {
      for (final e in prefs.projectPinned.entries)
        if (!e.value) ...{e.key, ...projectDescendantIds(projects, e.key)},
    };
    return [
      for (final r in projectRows())
        if (!off.contains(r.project.id)) r,
    ];
  }

  List<FlatProjectRow> projectRows({bool expandAll = false}) {
    final hidden = hiddenProjectIds(projects);
    return flattenProjectTree(
      projects.where((p) => !hidden.contains(p.id)).toList(),
      expandAll ? const {} : prefs.folderCollapsed.keys.toSet(),
    );
  }

  void toggleFolder(Project f) {
    setPrefs((x) {
      if (x.folderCollapsed.remove(f.id) == null) {
        x.folderCollapsed[f.id] = true;
      }
    });
  }

  /// PA-5: expands [f] and the folders above it, so Projects shows what is inside.
  void revealFolder(Project f) {
    final ids = [f.id, for (final a in projectAncestors(projects, f.id)) a.id];
    if (!ids.any(prefs.folderCollapsed.containsKey)) return;
    setPrefs((x) => ids.forEach(x.folderCollapsed.remove));
  }

  /// "Work / Clients": the folders above [p], outermost first, then its name.
  String projectPath(Project p) => [
    ...projectAncestors(projects, p.id).reversed.map((a) => a.name),
    p.name,
  ].join(' / ');
  List<Project> get favoriteProjects =>
      activeProjects.where(isFavoriteProject).toList();

  /// A project's sections, archived ones left out.
  List<Section> sectionsOf(String projectId) =>
      sections
          .where((s) => s.projectId == projectId && s.archivedAt == null)
          .toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

  /// Not deleted, not archived, and not in an archived project or section (taskOps' read cascade).
  Iterable<Task> get liveTasks {
    _index();
    return _live ??= _liveTasks().toList();
  }

  Iterable<Task> _liveTasks() {
    final archived = hiddenProjectIds(projects);
    final archivedSections = sections
        .where((s) => s.archivedAt != null)
        .map((s) => s.id)
        .toSet();
    return tasks.where(
      (t) =>
          t.deletedAt == null &&
          t.archivedAt == null &&
          !archived.contains(t.projectId) &&
          !_goneProjects.contains(t.projectId) &&
          !_goneSections.contains(t.sectionId) &&
          (t.sectionId == null || !archivedSections.contains(t.sectionId)),
    );
  }

  // ─── Archive (AR-*) ───────────────────────────────────────────────────────

  /// Archived tasks, not deleted; those hidden only by an archived project come back with it.
  List<Task> get archivedTasks =>
      tasks.where((t) => t.archivedAt != null && t.deletedAt == null).toList()
        ..sort((a, b) => b.archivedAt!.compareTo(a.archivedAt!));
  List<Project> get archivedProjects =>
      projects.where((p) => p.archivedAt != null).toList()
        ..sort((a, b) => b.archivedAt!.compareTo(a.archivedAt!));
  List<Section> get archivedSections =>
      sections.where((s) => s.archivedAt != null).toList()
        ..sort((a, b) => b.archivedAt!.compareTo(a.archivedAt!));

  void setTaskArchived(Task t, bool archived) =>
      updateTask(t, (x) => x.archivedAt = archived ? now : null);

  void setSectionArchived(Section s, bool archived) {
    s = _held(s);
    s.archivedAt = archived ? now : null;
    changed();
  }

  List<Task> subtasks(String parentId) {
    final live = liveTasks;
    final children = _children ??= () {
      final m = <String, List<Task>>{};
      for (final t in live) {
        if (t.parentId != null) (m[t.parentId!] ??= []).add(t);
      }
      for (final l in m.values) {
        l.sort(_byManual);
      }
      return m;
    }();
    return [...?children[parentId]];
  }

  static int _byManual(Task a, Task b) {
    final c = a.sortOrder.compareTo(b.sortOrder);
    return c != 0 ? c : a.createdAt.compareTo(b.createdAt);
  }

  String breadcrumb(Task t) {
    final p = project(t.projectId);
    if (p == null) return tr('Inbox');
    final s = section(t.sectionId);
    return s == null ? p.name : '${p.name} › ${s.name}';
  }

  ViewOptions viewOptions(
    String key, [
    ViewOptions fallback = const ViewOptions(),
  ]) => prefs.viewOptions[key] ?? fallback;

  void setViewOptions(String key, ViewOptions v) {
    prefs.viewOptions[key] = v;
    changed();
  }

  // ─── Smart lists (packages/todo-core/src/smartLists.ts) ──────────────────

  bool isOverdue(Task t) => !t.isCompleted && t.dueAt != null && t.dueAt! < now;

  List<Task> get inbox => liveTasks
      .where((t) => !t.isCompleted && t.projectId == null && t.parentId == null)
      .toList();
  List<Task> get today => liveTasks
      .where(
        (t) =>
            !t.isCompleted && t.dueAt != null && dayOffset(t.dueAt!, now) <= 0,
      )
      .toList();
  List<Task> get upcoming =>
      liveTasks
          .where(
            (t) =>
                !t.isCompleted &&
                t.dueAt != null &&
                dayOffset(t.dueAt!, now) > 0,
          )
          .toList()
        ..sort((a, b) => a.dueAt!.compareTo(b.dueAt!));
  List<Task> get openTasks => liveTasks.where((t) => !t.isCompleted).toList();

  // ─── SH: shared projects ────────────────────────────────────────────────────────────────────

  /// The active members of [projectId], owner first (empty when it is not shared).
  List<ProjectMember> membersOf(String? projectId) {
    if (actorId == null || projectId == null) return const [];
    final out = [
      for (final m in members)
        if (m.projectId == projectId && m.active) m,
    ];
    if (out.length < 2 && !out.any((m) => m.userId != actorId)) return const [];
    out.sort(
      (a, b) => (a.role == 'owner' ? 0 : 1) - (b.role == 'owner' ? 0 : 1),
    );
    return out;
  }

  bool isShared(String? projectId) =>
      projectId != null && membersOf(projectId).isNotEmpty;
  bool get hasSharedProjects => projects.any((p) => isShared(p.id));

  /// This account's role in [projectId] ('owner' for a project that is not shared).
  String roleIn(String? projectId) {
    if (actorId == null || !isShared(projectId)) return 'owner';
    return membersOf(projectId)
            .where((m) => m.userId == actorId)
            .firstOrNull
            ?.role ??
        'commenter';
  }

  /// SH-8: a commenter reads and comments, but changes nothing else in the project.
  bool canEdit(String? projectId) => roleIn(projectId) != 'commenter';

  /// SH-8: open tasks assigned to this account.
  List<Task> get assignedToMe => actorId == null
      ? const []
      : liveTasks
            .where((t) => !t.isCompleted && t.assigneeId == actorId)
            .toList();

  /// A member's name by user id, from any shared project.
  String? memberName(String userId) => members
      .where((m) => m.userId == userId && m.name.isNotEmpty)
      .firstOrNull
      ?.name;
  List<Task> get completed =>
      liveTasks.where((t) => t.isCompleted).toList()
        ..sort((a, b) => (b.completedAt ?? 0).compareTo(a.completedAt ?? 0));

  FilterTask filterTaskOf(Task t) => FilterTask(
    title: t.title,
    priority: t.priority,
    dueAt: t.dueAt,
    isCompleted: t.isCompleted,
    labels: [for (final id in t.labelIds) ?label(id)?.name],
    project: project(t.projectId)?.name,
  );

  List<Task> filterTasks(FilterNode ast) => liveTasks
      .where(
        (t) =>
            !t.isCompleted &&
            evaluateFilter(
              ast,
              filterTaskOf(t),
              now: now,
              weekStartsOn: prefs.weekStartsOn,
            ),
      )
      .toList();

  /// PA-4: tasks whose title or notes hold [q], in the app language's alphabet (L10N-4): open
  /// ones first, title matches before notes-only ones, then the better match; else list order.
  List<Task> search(String q) {
    final lang = Strings.language;
    final needle = searchFold(q.trim(), lang);
    if (needle.isEmpty) return [];
    final hits = <(Task, int, double)>[];
    var i = 0;
    for (final t in liveTasks) {
      final title = substringScore(searchFold(t.title, lang), needle);
      final notes = title == null
          ? substringScore(searchFold(t.notes, lang), needle)
          : null;
      // As todo-core's searchTasks: any title match ranks above any notes-only one.
      final score = title != null ? title + 1000 : notes;
      if (score != null) hits.add((t, i, score));
      i++;
    }
    hits.sort((a, b) {
      final done = (a.$1.isCompleted ? 1 : 0) - (b.$1.isCompleted ? 1 : 0);
      if (done != 0) return done;
      final c = b.$3.compareTo(a.$3);
      return c != 0 ? c : a.$2.compareTo(b.$2);
    });
    return [for (final h in hits) h.$1];
  }

  // ─── Task rules ───────────────────────────────────────────────────────────

  double _nextSortOrder(bool Function(Task) sibling) {
    final orders = liveTasks.where(sibling).map((t) => t.sortOrder);
    return orders.isEmpty ? 1 : orders.reduce(max) + 1;
  }

  Task addTask({
    String? id,
    required String title,
    String notes = '',
    String? projectId,
    String? sectionId,
    String? parentId,
    int priority = 4,
    int? dueAt,
    String? recurrence,
    List<String> labelIds = const [],
    bool notify = true,
  }) {
    final n = now;
    final t = Task(
      id: id ?? newId(),
      title: title,
      notes: notes,
      projectId: projectId,
      sectionId: sectionId,
      parentId: parentId,
      priority: priority,
      dueAt: dueAt,
      recurrence: recurrence != null && dueAt != null
          ? anchorMonthDay(recurrence, dueAt)
          : recurrence,
      labelIds: [...labelIds],
      sortOrder: _nextSortOrder(
        (x) =>
            x.projectId == projectId &&
            x.sectionId == sectionId &&
            x.parentId == parentId,
      ),
      createdAt: n,
      updatedAt: n,
    );
    tasks.add(t);
    if (notify) changed();
    return t;
  }

  /// Create from quick-add text; [defaults] fills what the text does not say.
  /// [draft] holds what the compose bar picked (QA-9); it overrides what the text says. What
  /// [unlinked] names stays as words in the title (QA-10).
  Task? addFromQuickAdd(
    String text, {
    String? projectId,
    String? sectionId,
    String? parentId,
    int? defaultDue,
    QuickAddUnlinked unlinked = QuickAddUnlinked.none,
    ComposeDraft? draft,
  }) {
    final r = parse(text, unlinked: unlinked, draft: draft);
    if (r.title.isEmpty) return null;
    final labelIds = <String>[];
    for (final name in r.labels) {
      final l = labelByName(name) ?? _createLabel(name);
      labelIds.add(l.id);
    }
    var pid = projectId;
    var sid = sectionId;
    if (r.projectName != null) {
      final p = r.projectId != null ? project(r.projectId) : null;
      if (p != null && p.id != projectId) {
        pid = p.id;
        sid = null;
      }
    }
    if (draft != null && draft.projectSet) {
      pid = draft.projectId;
      sid = draft.sectionId;
    }
    final recurrence = draft != null && draft.recurrenceSet
        ? draft.recurrence
        : r.recurrence;
    final due = draft != null && draft.dueSet
        ? draft.dueAt
        : r.dueAt ?? (recurrence == null ? defaultDue : null);
    final t = addTask(
      title: r.title,
      projectId: pid,
      sectionId: sid,
      parentId: parentId,
      priority: draft?.priority ?? r.priority ?? 4,
      dueAt: due,
      recurrence: recurrence,
      labelIds: {...labelIds, ...?draft?.labelIds}.toList(),
    );
    if (draft != null && draft.notes.trim().isNotEmpty) {
      t.notes = draft.notes.trim();
      changed();
    }
    // RM-2: an all-day task gets a reminder at 09:00 on its day.
    if (prefs.remindersEnabled &&
        morningReminderOffset(t.dueAt, now, TimeZoneRules.current) != null) {
      reminders.add(
        Reminder(
          id: newId(),
          taskId: t.id,
          offsetMinBeforeDue: 0,
          createdAt: now,
        ),
      );
      changed();
      onReminderAdded?.call(implicit: true);
    }
    return t;
  }

  QuickAddContext get quickAddContext => QuickAddContext(
    language: prefs.language,
    // SE-3: with Smart dates off, quick add takes "tomorrow 5pm" literally.
    disableDates: !prefs.smartDates,
    projectIdByName: (n) => projectByName(n)?.id,
    isKnownLabel: (_) => true,
  );

  /// Quick add's reading of [text], leaving what [unlinked] names as words (QA-10). A date picked
  /// in the compose bar's [draft] wins over the text's (QA-9).
  QuickAddResult parse(
    String text, {
    QuickAddUnlinked unlinked = QuickAddUnlinked.none,
    ComposeDraft? draft,
  }) {
    final c = quickAddContext;
    if (draft?.dueSet ?? false) unlinked = unlinked.copyWith(date: true);
    return parseQuickAdd(
      text,
      now,
      lexicons,
      QuickAddContext(
        language: c.language,
        disableDates: c.disableDates,
        unlinked: unlinked,
        projectIdByName: c.projectIdByName,
        isKnownLabel: c.isKnownLabel,
      ),
    );
  }

  void updateTask(Task t, void Function(Task) edit) {
    t = _held(t);
    edit(t);
    t.updatedAt = now;
    changed();
  }

  /// Complete or reopen. Completing a recurring task with a due date makes the next occurrence
  /// (T-R-4). Returns the one it made, for undo.
  Task? toggleTask(Task t) {
    t = _held(t);
    final completing = !t.isCompleted;
    final spawned = completing
        ? _spawnNext(t, t, nextOccurrenceId(t.id))
        : null;
    t.isCompleted = completing;
    t.completedAt = completing ? now : null;
    t.updatedAt = now;
    changed();
    return spawned;
  }

  /// T-R-4: the next occurrence of [t] with [from]'s fields, under [id], which devices completing
  /// the same task share. Null when the series ends or that occurrence is still there.
  Task? _spawnNext(Task t, Task from, String id) {
    if (from.recurrence == null || from.dueAt == null) return null;
    final had = task(id);
    if (had != null && had.deletedAt == null) return null;
    final due = from.dueAt!;
    final adv = advanceSeries(from.recurrence!, due, now);
    if (adv == null) return null;
    if (had != null) _purgeTasks({id}); // deleted since: made anew
    final next = addTask(
      id: id,
      title: from.title,
      notes: from.notes,
      projectId: from.projectId,
      sectionId: from.sectionId,
      parentId: from.parentId,
      priority: from.priority,
      dueAt: adv.next,
      recurrence: adv.rule,
      labelIds: from.labelIds,
      notify: false,
    );
    if (from.startAt != null) {
      next.startAt = shiftWithDue(from.startAt!, due, adv.next);
    }
    next
      ..estimateMin = from.estimateMin
      ..assigneeId = from.assigneeId
      ..sortOrder = from.sortOrder;
    reminders.addAll([
      for (final r in reminders)
        if (r.taskId == t.id && r.deletedAt == null)
          Reminder(
            id: nextReminderId(id, r.id),
            taskId: id,
            at: r.at == null ? null : shiftWithDue(r.at!, due, adv.next),
            offsetMinBeforeDue: r.offsetMinBeforeDue,
            createdAt: now,
          ),
    ]);
    return next;
  }

  /// T-R-4: reopens a task just completed and takes back the occurrence that made.
  void undoToggle(Task t, Task? spawned) {
    t = _held(t);
    if (spawned != null) _purgeTasks({spawned.id});
    t.isCompleted = false;
    t.completedAt = null;
    t.updatedAt = now;
    changed();
  }

  /// Soft delete, with the subtree.
  List<Task> deleteTask(Task t) {
    t = _held(t);
    final removed = <Task>[t, ..._descendants(t.id)];
    final at = now;
    for (final x in removed) {
      x.deletedAt = at;
    }
    changed();
    return removed;
  }

  void restoreTasks(List<Task> ts) {
    for (final x in ts) {
      _held(x).deletedAt = null;
    }
    changed();
  }

  /// Removes tasks and their subtrees outright (undoing a duplicate or a paste).
  void removeTasks(List<Task> ts) {
    final ids = {for (final t in ts) t.id};
    var grew = true;
    while (grew) {
      final before = ids.length;
      ids.addAll(
        tasks
            .where((x) => x.parentId != null && ids.contains(x.parentId))
            .map((x) => x.id),
      );
      grew = ids.length != before;
    }
    tasks.removeWhere((x) => ids.contains(x.id));
    changed();
  }

  List<Task> _descendants(String id, [Set<String>? seen]) {
    final visited = seen ?? <String>{id};
    final out = <Task>[];
    for (final c in tasks) {
      if (c.parentId == id && c.deletedAt == null && visited.add(c.id)) {
        out
          ..add(c)
          ..addAll(_descendants(c.id, visited));
      }
    }
    return out;
  }

  Task duplicateTask(Task t) {
    t = _held(t);
    final seen = <String>{t.id};
    Task copyOne(Task src, {required String title, required String? parentId}) {
      final copy = addTask(
        title: title,
        notes: src.notes,
        projectId: t.projectId,
        sectionId: t.sectionId,
        parentId: parentId,
        priority: src.priority,
        dueAt: src.dueAt,
        recurrence: src.recurrence,
        labelIds: src.labelIds,
        notify: false,
      );
      copy
        ..startAt = src.startAt
        ..estimateMin = src.estimateMin;
      for (final child in subtasks(src.id)) {
        if (seen.add(child.id)) {
          copyOne(child, title: child.title, parentId: copy.id);
        }
      }
      return copy;
    }

    final copy = copyOne(
      t,
      title: tr('{{title}} (copy)', {'title': t.title}),
      parentId: t.parentId,
    );
    changed();
    return copy;
  }

  void _clearInvalidAssignee(Task t) {
    final a = t.assigneeId;
    if (a == null) return;
    if (!membersOf(t.projectId).any((m) => m.userId == a)) {
      t.assigneeId = null;
    }
  }

  /// Move into a project/section (with the subtree), at the end.
  void moveTask(Task t, {String? projectId, String? sectionId}) {
    t = _held(t);
    final projectChanged = t.projectId != projectId;
    t.projectId = projectId;
    t.sectionId = sectionId;
    t.parentId = null;
    if (projectChanged) _clearInvalidAssignee(t);
    t.sortOrder = _nextSortOrder(
      (x) =>
          x.projectId == projectId &&
          x.sectionId == sectionId &&
          x.parentId == null &&
          x.id != t.id,
    );
    for (final d in _descendants(t.id)) {
      d.projectId = projectId;
      d.sectionId = sectionId;
      if (projectChanged) _clearInvalidAssignee(d);
    }
    t.updatedAt = now;
    changed();
  }

  /// Drop [t] into section [sectionId] before [before] (or at the end), among the children of
  /// [parentId] (top level when null).
  void moveToSection(
    Task t,
    String projectId,
    String? sectionId, {
    Task? before,
    String? parentId,
  }) {
    t = _held(t);
    if (before != null) before = _held(before);
    final projectChanged = t.projectId != projectId;
    final siblings =
        liveTasks
            .where(
              (x) =>
                  x.projectId == projectId &&
                  x.sectionId == sectionId &&
                  x.parentId == parentId &&
                  !x.isCompleted &&
                  x.id != t.id,
            )
            .toList()
          ..sort(_byManual);
    t.projectId = projectId;
    t.sectionId = sectionId;
    t.parentId = parentId;
    if (projectChanged) _clearInvalidAssignee(t);
    final idx = before == null ? siblings.length : siblings.indexOf(before);
    siblings.insert(idx < 0 ? siblings.length : idx, t);
    for (var i = 0; i < siblings.length; i++) {
      siblings[i].sortOrder = i + 1.0;
    }
    for (final d in _descendants(t.id)) {
      d.projectId = projectId;
      d.sectionId = sectionId;
      if (projectChanged) _clearInvalidAssignee(d);
    }
    t.updatedAt = now;
    changed();
  }

  /// Drag and drop in a project list (spec T-DD-*): [t] lands next to [target] at its level,
  /// before it or after it. Returns false when that would put a task inside its own subtree.
  bool dropNextTo(Task t, Task target, {bool after = false}) {
    t = _held(t);
    target = _held(target);
    if (t.id == target.id ||
        wouldCycle(liveTasks.toList(), t.id, target.parentId)) {
      return false;
    }
    final pid = target.projectId;
    if (pid == null) return false;
    Task? before = target;
    if (after) {
      final siblings =
          liveTasks
              .where(
                (x) =>
                    x.projectId == pid &&
                    x.sectionId == target.sectionId &&
                    x.parentId == target.parentId &&
                    !x.isCompleted &&
                    x.id != t.id,
              )
              .toList()
            ..sort(_byManual);
      final i = siblings.indexOf(target);
      before = i + 1 < siblings.length ? siblings[i + 1] : null;
    }
    moveToSection(
      t,
      pid,
      target.sectionId,
      before: before,
      parentId: target.parentId,
    );
    return true;
  }

  /// L-D-1: moves [t] just before or after [target] in manual order without changing its project:
  /// its rank falls between [target] and [target]'s neighbour among all siblings, so it lands there
  /// in any list that shows both. A subtask dropped by another parent's subtask joins that parent.
  bool reorderNextTo(Task t, Task target, {bool after = false}) {
    t = _held(t);
    target = _held(target);
    if (t.id == target.id ||
        wouldCycle(liveTasks.toList(), t.id, target.parentId)) {
      return false;
    }
    final siblings =
        liveTasks
            .where((x) => x.parentId == target.parentId && x.id != t.id)
            .toList()
          ..sort(_byManual);
    final i = siblings.indexOf(target);
    _rankAt(t, siblings, after ? i + 1 : i);
    if (t.parentId != target.parentId) {
      t.parentId = target.parentId;
      if (target.parentId != null) {
        final projectChanged = t.projectId != target.projectId;
        t.projectId = target.projectId;
        t.sectionId = target.sectionId;
        if (projectChanged) _clearInvalidAssignee(t);
        for (final d in _descendants(t.id)) {
          d.projectId = target.projectId;
          d.sectionId = target.sectionId;
          if (projectChanged) _clearInvalidAssignee(d);
        }
      }
    }
    t.updatedAt = now;
    changed();
    return true;
  }

  /// L-D-1: ranks [t] at position [at] of [siblings] (sorted, without [t]).
  void _rankAt(Task t, List<Task> siblings, int at) {
    if (at <= 0) {
      t.sortOrder = siblings.first.sortOrder - 1;
      return;
    }
    final low = siblings[at - 1].sortOrder;
    if (at == siblings.length) {
      t.sortOrder = low + 1;
      return;
    }
    // The tasks tied with the one before: they move up, spread below the next rank. A task this
    // account may not edit (SH-8) stays where it is.
    var end = at;
    while (end < siblings.length && siblings[end].sortOrder == low) {
      end++;
    }
    final run = [
      t,
      for (final x in siblings.sublist(at, end))
        if (canEdit(x.projectId)) x,
    ];
    final high = end < siblings.length ? siblings[end].sortOrder : null;
    final step = high == null ? 1.0 : (high - low) / (run.length + 1);
    final ranks = [
      low,
      for (var k = 1; k <= run.length; k++) low + step * k,
      ?high,
    ];
    final fits = [
      for (var k = 1; k < ranks.length; k++) ranks[k] > ranks[k - 1],
    ].every((ok) => ok);
    if (fits) {
      for (var k = 0; k < run.length; k++) {
        run[k].sortOrder = ranks[k + 1];
      }
      return;
    }
    // No numbers left between the two.
    final all = [...siblings]..insert(at, t);
    for (var k = 0; k < all.length; k++) {
      if (canEdit(all[k].projectId)) all[k].sortOrder = k + 1.0;
    }
  }

  /// Drops [t] onto [parent], making it [parent]'s last subtask (spec T-DD-3). False on a cycle.
  bool nestUnder(Task t, Task parent) {
    t = _held(t);
    parent = _held(parent);
    if (wouldCycle(liveTasks.toList(), t.id, parent.id)) return false;
    final projectChanged = t.projectId != parent.projectId;
    t.sortOrder = rankAfterChildren(liveTasks.toList(), parent.id, t.id);
    t.parentId = parent.id;
    t.projectId = parent.projectId;
    t.sectionId = parent.sectionId;
    if (projectChanged) _clearInvalidAssignee(t);
    for (final d in _descendants(t.id)) {
      d.projectId = parent.projectId;
      d.sectionId = parent.sectionId;
      if (projectChanged) _clearInvalidAssignee(d);
    }
    t.updatedAt = now;
    changed();
    return true;
  }

  void reorder(List<Task> ordered) {
    for (var i = 0; i < ordered.length; i++) {
      _held(ordered[i]).sortOrder = i + 1.0;
    }
    changed();
  }

  /// Open tasks a row can be nested among: the tree rules look at siblings in the same project/section.
  List<Task> get _treeTasks => liveTasks.where((t) => !t.isCompleted).toList();

  bool canIndent(Task t) =>
      indentTarget(_treeTasks, t.id, liveTasks.toList()) != null;
  bool canOutdent(Task t) => outdentTarget(_treeTasks, t.id) != null;

  /// Nests [t] under the sibling above it (spec T-ST-1). Returns false when there is none.
  bool indent(Task t) =>
      _applyReparent(t, indentTarget(_treeTasks, t.id, liveTasks.toList()));

  /// Lifts a subtask to its grandparent, after its former parent (spec T-ST-2).
  bool outdent(Task t) => _applyReparent(t, outdentTarget(_treeTasks, t.id));

  bool _applyReparent(Task t, ReparentTarget? target) {
    t = _held(t);
    if (target == null) return false;
    t.parentId = target.parentId;
    for (final w in target.writes) {
      task(w.id)?.sortOrder = w.sortOrder;
    }
    t.sortOrder = target.sortOrder;
    t.updatedAt = now;
    changed();
    return true;
  }

  /// RE-1 (taskOps.ts `updateRecurringTask`): an edit to a recurring task, for the whole series or
  /// for [thisOnly] this occurrence. A rule change is always a series edit. A due-date change to the
  /// series re-anchors its month day. "This occurrence" detaches this task as a one-off and spawns
  /// the series again from its next occurrence.
  void editRecurring(
    Task t,
    void Function(Task) edit, {
    required bool thisOnly,
  }) {
    t = _held(t);
    final before = Task.fromJson(t.toJson());
    if (!thisOnly || t.recurrence == null || t.dueAt == null) {
      edit(t);
      if (before.recurrence != null &&
          t.recurrence == before.recurrence &&
          t.dueAt != null &&
          t.dueAt != before.dueAt) {
        t.recurrence = anchorMonthDay(t.recurrence!, t.dueAt!);
      }
      t.updatedAt = now;
      changed();
      return;
    }
    edit(t);
    if (t.recurrence != before.recurrence) {
      // A rule change is a series edit: never fork.
      t.updatedAt = now;
      changed();
      return;
    }
    final forkId = seriesForkId(t.id);
    _spawnNext(t, before, task(forkId) == null ? forkId : newId());
    t.recurrence = null;
    t.updatedAt = now;
    changed();
  }

  /// Moves a recurring task to its next occurrence without completing it (spec T-M-3).
  /// Returns the fixed-time reminders it moved, for [undoSkip]; null when the series has no next.
  List<MovedReminder>? skipOccurrence(Task t) {
    t = _held(t);
    if (t.recurrence == null || t.dueAt == null) return null;
    final due = t.dueAt!;
    final adv = advanceSeries(t.recurrence!, due, now);
    if (adv == null) return null;
    t.dueAt = adv.next;
    t.recurrence = adv.rule;
    if (t.startAt != null) t.startAt = shiftWithDue(t.startAt!, due, adv.next);
    final moved = <MovedReminder>[];
    for (final r in reminders) {
      final at = r.at;
      if (r.taskId != t.id || r.deletedAt != null || at == null) continue;
      r.at = shiftWithDue(at, due, adv.next);
      moved.add((id: r.id, from: at, to: r.at!));
    }
    t.updatedAt = now;
    changed();
    return moved;
  }

  /// T-M-3: puts back what [skipOccurrence] changed: the task's fields in [before], and the
  /// reminders still where it moved them (HI-8).
  void undoSkip(List<Map<String, dynamic>> before, List<MovedReminder> moved) {
    for (final m in moved) {
      for (final r in reminders) {
        if (r.id == m.id && r.at == m.to) r.at = m.from;
      }
    }
    restoreSnapshots(before);
  }

  /// Applies one edit to several tasks as one change. Returns their JSON before, for undo.
  List<Map<String, dynamic>> bulkEdit(
    Iterable<Task> ts,
    void Function(Task) edit,
  ) {
    final held = [for (final t in ts) _held(t)];
    final before = [for (final t in held) t.toJson()];
    for (final t in held) {
      edit(t);
      t.updatedAt = now;
    }
    changed();
    return before;
  }

  /// HI-8: what Undo has to put back after an action on the tasks in [before] (their JSON from
  /// [bulkEdit]): per task its id and the old value of each field the action changed.
  List<Map<String, dynamic>> changedSince(List<Map<String, dynamic>> before) {
    bool same(Object? a, Object? b) =>
        a is List && b is List ? listEquals(a, b) : a == b;
    return [
      for (final j in before)
        if (task(j['id'] as String)?.toJson() case final after?)
          {
            for (final e in j.entries)
              if (e.key == 'id' ||
                  (e.key != 'updated_at' && !same(e.value, after[e.key])))
                e.key: e.value,
          },
    ];
  }

  /// Puts back the fields in [snapshots] ([changedSince]), removing the tasks the edit [spawned]
  /// (a recurring task's next occurrence).
  void restoreSnapshots(
    List<Map<String, dynamic>> snapshots, {
    List<Task> spawned = const [],
  }) {
    _purgeTasks({for (final s in spawned) s.id});
    for (final j in snapshots) {
      final i = tasks.indexWhere((t) => t.id == j['id']);
      if (i < 0) continue;
      tasks[i] = Task.fromJson({...tasks[i].toJson(), ...j, 'updated_at': now});
    }
    changed();
  }

  /// Due-date changes from the plan-day review (spec L-PD-4).
  List<Map<String, dynamic>> applyPlanDay(List<PlanDayWrite> writes) {
    final byId = {for (final w in writes) w.id: w.dueAt};
    return bulkEdit(
      liveTasks.where((t) => byId.containsKey(t.id)).toList(),
      (t) => t.dueAt = byId[t.id],
    );
  }

  // ─── Trash ────────────────────────────────────────────────────────────────

  /// Deleted tasks, newest first. Subtasks of a deleted parent go with it.
  List<Task> get trash =>
      tasks.where((t) => t.deletedAt != null).toList()
        ..sort((a, b) => b.deletedAt!.compareTo(a.deletedAt!));

  void restoreFromTrash(Task t) {
    t = _held(t);
    // Restoring a subtask whose parent is still deleted brings it back at top level.
    if (t.parentId != null && task(t.parentId!)?.deletedAt != null) {
      t.parentId = null;
    }
    final group = [
      t,
      ...tasks.where(
        (x) => x.deletedAt == t.deletedAt && _isDescendant(x, t.id),
      ),
    ];
    restoreTasks(group);
  }

  bool _isDescendant(Task x, String ancestorId) {
    var p = x.parentId;
    final seen = <String>{};
    while (p != null && seen.add(p)) {
      if (p == ancestorId) return true;
      p = task(p)?.parentId;
    }
    return false;
  }

  void purge(Task t) {
    _purgeTasks({
      t.id,
      for (final x in tasks)
        if (x.deletedAt != null && _isDescendant(x, t.id)) x.id,
    });
    changed();
  }

  /// L-6: removes tasks for good, with what hangs off them.
  void _purgeTasks(Set<String> ids) {
    if (ids.isEmpty) return;
    tasks.removeWhere((x) => ids.contains(x.id));
    reminders.removeWhere((x) => ids.contains(x.taskId));
    comments.removeWhere((x) => ids.contains(x.taskId));
    final gone = [
      for (final a in attachments)
        if (ids.contains(a.taskId)) a,
    ];
    attachments.removeWhere((x) => ids.contains(x.taskId));
    activities.removeWhere((x) => ids.contains(x.taskId));
    _dropOrphanBlobs(gone);
  }

  /// AT-3: blobs whose attachment was deleted for good, kept while the history can bring it back.
  /// Saved too, so what is left when the app closes goes at the next start.
  final _orphanBlobs = <String>{};
  static const _orphanBlobsKey = 'atlas.orphanBlobs';

  void _dropOrphanBlobs(Iterable<Attachment> gone) {
    if (attachmentService == null || gone.isEmpty) return;
    _orphanBlobs.addAll({for (final a in gone) a.blobSha});
    _saveOrphanBlobs();
    _sweepBlobs();
  }

  /// AT-3: deletes the orphaned blobs no step of the history holds any more.
  void _sweepBlobs() {
    final service = attachmentService;
    if (service == null || _orphanBlobs.isEmpty) return;
    final undoable = {
      for (final s in [..._undo, _current, ..._redo])
        for (final a in s['attachments'] ?? const <String>[])
          for (final sha in _orphanBlobs)
            if (a.contains(sha)) sha,
    };
    final done = _orphanBlobs.difference(undoable);
    if (done.isEmpty) return;
    final held = {for (final a in attachments) a.blobSha};
    for (final sha in done.difference(held)) {
      unawaited(service.cache.remove(sha).catchError((Object _) {}));
    }
    _orphanBlobs.removeAll(done);
    _saveOrphanBlobs();
  }

  void _saveOrphanBlobs() {
    final list = _orphanBlobs.toList();
    unawaited(() async {
      try {
        final sp = await SharedPreferences.getInstance();
        await sp.setStringList(_orphanBlobsKey, list);
      } on Object catch (e) {
        debugPrint('could not note the files to delete: $e');
      }
    }());
  }

  /// AC-4: deletes [actor]'s activity entries older than [days] days (others' are theirs);
  /// how many went. Not a step for Undo.
  int pruneOwnActivity(String actor, int days) {
    if (days <= 0) return 0;
    final cutoff = now - days * Duration.millisecondsPerDay;
    final before = activities.length;
    activities.removeWhere((a) => a.actorId == actor && a.createdAt < cutoff);
    final gone = before - activities.length;
    if (gone > 0) changedQuietly();
    return gone;
  }

  // ─── Trash (L-6) ─────────────────────────────────────────────────────────

  static const trashRetention = Duration(days: 30);

  /// Splits what is in sight from the trashed and what goes with them, in place.
  void _sortBin() {
    final allP = _together('p', projects, _binProjects, (x) => x.id);
    final gone = <String>{};
    for (final p in allP) {
      if (p.deletedAt != null) {
        gone
          ..add(p.id)
          ..addAll(projectDescendantIds(allP, p.id));
      }
    }
    projects = [
      for (final p in allP)
        if (!gone.contains(p.id)) p,
    ];
    _binProjects = [
      for (final p in allP)
        if (gone.contains(p.id)) p,
    ];
    _goneProjects = gone;

    final allS = _together('s', sections, _binSections, (x) => x.id);
    bool sGone(Section x) => x.deletedAt != null || gone.contains(x.projectId);
    sections = [
      for (final x in allS)
        if (!sGone(x)) x,
    ];
    _binSections = [
      for (final x in allS)
        if (sGone(x)) x,
    ];
    _goneSections = {for (final x in _binSections) x.id};

    final allL = _together('l', labels, _binLabels, (x) => x.id);
    labels = [
      for (final x in allL)
        if (x.deletedAt == null) x,
    ];
    _binLabels = [
      for (final x in allL)
        if (x.deletedAt != null) x,
    ];

    final allF = _together('f', filters, _binFilters, (x) => x.id);
    filters = [
      for (final x in allF)
        if (x.deletedAt == null) x,
    ];
    _binFilters = [
      for (final x in allF)
        if (x.deletedAt != null) x,
    ];

    final allH = _together('h', habits, _binHabits, (x) => x.id);
    final trashedH = {
      for (final h in allH)
        if (h.deletedAt != null) h.id,
    };
    bool hGone(Habit h) => h.deletedAt != null || trashedH.contains(h.parentId);
    habits = [
      for (final h in allH)
        if (!hGone(h)) h,
    ];
    _binHabits = [
      for (final h in allH)
        if (hGone(h)) h,
    ];
  }

  /// Whole days until [deletedAt]'s item is removed for good (a part day counts; never below 0).
  int trashDaysLeft(int deletedAt) => max(
    0,
    ((deletedAt + trashRetention.inMilliseconds - now) /
            Duration.millisecondsPerDay)
        .ceil(),
  );

  /// What Recently deleted lists: the top of each deletion, newest first. A task inside a trashed
  /// project or section comes back with it, so only that is listed.
  List<TrashItem> get trashItems {
    final items = <TrashItem>[
      for (final t in tasks)
        if (t.deletedAt != null &&
            (t.parentId == null ||
                task(t.parentId!)?.deletedAt != t.deletedAt) &&
            !_goneProjects.contains(t.projectId) &&
            !_goneSections.contains(t.sectionId))
          (
            kind: TrashKind.task,
            id: t.id,
            name: t.title,
            deletedAt: t.deletedAt!,
          ),
      for (final p in _binProjects)
        if (p.deletedAt != null && !_underTrashedFolder(p))
          (
            kind: p.isFolder ? TrashKind.folder : TrashKind.project,
            id: p.id,
            name: p.name,
            deletedAt: p.deletedAt!,
          ),
      for (final x in _binSections)
        if (x.deletedAt != null && !_goneProjects.contains(x.projectId))
          (
            kind: TrashKind.section,
            id: x.id,
            name: x.name,
            deletedAt: x.deletedAt!,
          ),
      for (final l in _binLabels)
        (
          kind: TrashKind.label,
          id: l.id,
          name: l.name,
          deletedAt: l.deletedAt!,
        ),
      for (final f in _binFilters)
        (
          kind: TrashKind.filter,
          id: f.id,
          name: f.name,
          deletedAt: f.deletedAt!,
        ),
      for (final h in _binHabits)
        if (h.deletedAt != null &&
            !_binHabits.any((g) => g.id == h.parentId && g.deletedAt != null))
          (
            kind: TrashKind.habit,
            id: h.id,
            name: h.name,
            deletedAt: h.deletedAt!,
          ),
    ];
    return items..sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
  }

  /// L-6: whether this account may restore or remove [id] from the trash: not what sits in a
  /// shared project it only comments in (SH-8).
  bool canEditTrashed(TrashKind kind, String id) => switch (kind) {
    TrashKind.task => canEdit(task(id)?.projectId),
    TrashKind.project || TrashKind.folder => canEdit(id),
    TrashKind.section => canEdit(
      _binSections.where((x) => x.id == id).firstOrNull?.projectId,
    ),
    _ => true,
  };

  bool _underTrashedFolder(Project p) {
    final all = [...projects, ..._binProjects];
    return projectAncestors(all, p.id).any((a) => a.deletedAt != null);
  }

  /// L-6: brings an item back from the trash, with what went with it.
  void restoreItem(TrashKind kind, String id) {
    switch (kind) {
      case TrashKind.task:
        final t = task(id);
        if (t != null) restoreFromTrash(t);
        return;
      case TrashKind.project || TrashKind.folder:
        _binProjects.where((x) => x.id == id).firstOrNull?.deletedAt = null;
      case TrashKind.section:
        _binSections.where((x) => x.id == id).firstOrNull?.deletedAt = null;
      case TrashKind.label:
        _binLabels.where((x) => x.id == id).firstOrNull?.deletedAt = null;
      case TrashKind.filter:
        _binFilters.where((x) => x.id == id).firstOrNull?.deletedAt = null;
      case TrashKind.habit:
        _binHabits.where((x) => x.id == id).firstOrNull?.deletedAt = null;
    }
    _sortBin();
    changed();
  }

  /// L-6: removes an item for good, with what goes with it.
  void purgeItem(TrashKind kind, String id) {
    _purgeItem(kind, id);
    _sortBin();
    changed();
  }

  void _purgeItem(TrashKind kind, String id) {
    switch (kind) {
      case TrashKind.task:
        _purgeTasks({
          id,
          for (final x in tasks)
            if (x.deletedAt != null && _isDescendant(x, id)) x.id,
        });
      case TrashKind.project || TrashKind.folder:
        final all = [...projects, ..._binProjects];
        final doomed = {
          id,
          for (final p in projectDescendantIds(all, id))
            if (canEdit(p)) p,
        };
        _purgeTasks({
          for (final t in tasks)
            if (doomed.contains(t.projectId)) t.id,
        });
        sections.removeWhere((x) => doomed.contains(x.projectId));
        _binSections.removeWhere((x) => doomed.contains(x.projectId));
        activities.removeWhere((a) => doomed.contains(a.projectId));
        projects.removeWhere((x) => doomed.contains(x.id));
        _binProjects.removeWhere((x) => doomed.contains(x.id));
      case TrashKind.section:
        _purgeTasks({
          for (final t in tasks)
            if (t.sectionId == id) t.id,
        });
        activities.removeWhere((a) => a.sectionId == id);
        sections.removeWhere((x) => x.id == id);
        _binSections.removeWhere((x) => x.id == id);
      case TrashKind.label:
        for (final t in tasks) {
          if (t.labelIds.contains(id) && canEdit(t.projectId)) {
            t.labelIds = t.labelIds.where((x) => x != id).toList();
          }
        }
        _binLabels.removeWhere((x) => x.id == id);
        labels.removeWhere((x) => x.id == id);
      case TrashKind.filter:
        _binFilters.removeWhere((x) => x.id == id);
        filters.removeWhere((x) => x.id == id);
      case TrashKind.habit:
        final doomed = {
          id,
          for (final h in [...habits, ..._binHabits])
            if (h.parentId == id) h.id,
        };
        checkins.removeWhere((c) => doomed.contains(c.habitId));
        habits.removeWhere((h) => doomed.contains(h.id));
        _binHabits.removeWhere((h) => doomed.contains(h.id));
    }
  }

  void emptyTrash() {
    for (final i in trashItems) {
      if (canEditTrashed(i.kind, i.id)) _purgeItem(i.kind, i.id);
    }
    // Tasks deleted inside what went are gone with it; any others deleted on their own too.
    _purgeTasks({
      for (final t in tasks)
        if (t.deletedAt != null && canEdit(t.projectId)) t.id,
    });
    _sortBin();
    changed();
  }

  /// L-6: removes for good what has been in the trash for [trashRetention]; how many items went.
  /// Not a step for Undo.
  int sweepTrash() {
    final cutoff = now - trashRetention.inMilliseconds;
    bool old(int? at) => at != null && at <= cutoff;
    final due = <(TrashKind, String)>[
      for (final t in tasks)
        if (old(t.deletedAt)) (TrashKind.task, t.id),
      for (final p in _binProjects)
        if (old(p.deletedAt)) (TrashKind.project, p.id),
      for (final x in _binSections)
        if (old(x.deletedAt)) (TrashKind.section, x.id),
      for (final l in _binLabels)
        if (old(l.deletedAt)) (TrashKind.label, l.id),
      for (final f in _binFilters)
        if (old(f.deletedAt)) (TrashKind.filter, f.id),
      for (final h in _binHabits)
        if (old(h.deletedAt)) (TrashKind.habit, h.id),
    ]..removeWhere((i) => !canEditTrashed(i.$1, i.$2));
    final expiredAtts = [
      for (final a in attachments)
        if (old(a.deletedAt) && canEdit(task(a.taskId)?.projectId)) a,
    ];
    if (due.isEmpty && expiredAtts.isEmpty) return 0;
    for (final (kind, id) in due) {
      _purgeItem(kind, id);
    }
    if (expiredAtts.isNotEmpty) {
      final ids = {for (final a in expiredAtts) a.id};
      attachments.removeWhere((a) => ids.contains(a.id));
      _dropOrphanBlobs(expiredAtts);
    }
    _sortBin();
    changedQuietly();
    return due.length;
  }

  // ─── Projects, sections, labels, filters ─────────────────────────────────

  Project addProject(
    String name, {
    String? color,
    ProjectView view = ProjectView.list,
    String? parentId,
    bool folder = false,
  }) {
    final p = Project(
      id: newId(),
      name: name,
      color: color ?? projectColors[projects.length % projectColors.length],
      view: view,
      sortOrder: projects.isEmpty
          ? 1
          : projects.map((p) => p.sortOrder).reduce(max) + 1,
      kind: folder ? 'folder' : 'project',
      icon: folder ? 'folder' : 'hash',
      parentId: project(parentId)?.isFolder == true ? parentId : null,
    );
    projects.add(p);
    changed();
    return p;
  }

  void updateProject(Project p, void Function(Project) edit) {
    p = _held(p);
    edit(p);
    changed();
  }

  /// Deletes [p]; a folder takes everything inside it along (PF-3).
  /// L-6: to the trash, with what is in it (a folder's projects, a project's sections and tasks).
  void deleteProject(Project p) {
    p = _held(p);
    p.deletedAt = now;
    _sortBin();
    changed();
  }

  /// PF-3: moves [p] into [folderId] (null: the top level), last among its new siblings. False when
  /// that would put a folder inside itself.
  bool moveProject(Project p, String? folderId) {
    p = _held(p);
    if (folderId != null && project(folderId)?.isFolder != true) return false;
    if (wouldCycleProject(projects, p.id, folderId)) return false;
    final siblings = projects.where(
      (x) => x.id != p.id && x.parentId == folderId,
    );
    p
      ..parentId = folderId
      ..sortOrder = siblings.isEmpty
          ? 1
          : siblings.map((x) => x.sortOrder).reduce(max) + 1;
    changed();
    return true;
  }

  /// B-5: moves [s] to position [to] among its project's sections (renumbering them).
  void reorderSection(Section s, int to) {
    s = _held(s);
    final list = sectionsOf(s.projectId)..remove(s);
    list.insert(to.clamp(0, list.length), s);
    for (var i = 0; i < list.length; i++) {
      list[i].sortOrder = i + 1.0;
    }
    changed();
  }

  Section addSection(String projectId, String name) {
    final existing = sectionsOf(projectId);
    final s = Section(
      id: newId(),
      projectId: projectId,
      name: name,
      sortOrder: existing.isEmpty ? 1 : existing.last.sortOrder + 1,
    );
    sections.add(s);
    changed();
    return s;
  }

  /// P-5: the project, its sections and open tasks, copied beside the original.
  Project duplicateProject(Project p) {
    p = _held(p);
    final plan = planProjectDuplicate(
      p,
      sectionsOf(p.id),
      tasks.where((t) => t.projectId == p.id).toList(),
      mkId: newId,
      now: now,
    );
    final ordered = [...projects]
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final after = ordered.skipWhile((x) => x != p).skip(1).firstOrNull;
    plan.project
      ..sortOrder = rankBetween(p.sortOrder, after?.sortOrder)
      ..parentId = p.parentId;
    projects.add(plan.project);
    sections.addAll(plan.sections);
    tasks.addAll(plan.tasks);
    changed();
    return plan.project;
  }

  /// P-2: a section and its open tasks, copied right below it.
  Section duplicateSection(Section s) {
    s = _held(s);
    final plan = planSectionDuplicate(s, tasks, mkId: newId, now: now);
    final list = sectionsOf(s.projectId);
    final after = list.skipWhile((x) => x != s).skip(1).firstOrNull;
    plan.section.sortOrder = rankBetween(s.sortOrder, after?.sortOrder);
    sections.add(plan.section);
    tasks.addAll(plan.tasks);
    changed();
    return plan.section;
  }

  /// P-2: moves a section, with its tasks, to the end of another project.
  void moveSection(Section s, String projectId) {
    s = _held(s);
    final projectChanged = s.projectId != projectId;
    final target = sectionsOf(projectId);
    moveSectionToProject(s, projectId, tasks, now);
    if (projectChanged) {
      for (final t in tasks) {
        if (t.sectionId == s.id && t.deletedAt == null) {
          _clearInvalidAssignee(t);
        }
      }
    }
    s.sortOrder = target.isEmpty ? 1 : target.last.sortOrder + 1;
    changed();
  }

  /// P-2: moves a section one place up (-1) or down (+1) within its project.
  void shiftSection(Section s, int delta) {
    s = _held(s);
    final list = sectionsOf(s.projectId);
    final i = list.indexOf(s);
    final j = i + delta;
    if (i < 0 || j < 0 || j >= list.length) return;
    final other = list[j];
    final tmp = s.sortOrder;
    s.sortOrder = other.sortOrder;
    other.sortOrder = tmp;
    if (s.sortOrder == other.sortOrder) s.sortOrder += delta * 0.5;
    changed();
  }

  void renameSection(Section s, String name) {
    s = _held(s);
    s.name = name;
    changed();
  }

  /// L-6: to the trash, with its tasks.
  void deleteSection(Section s) {
    s = _held(s);
    s.deletedAt = now;
    _sortBin();
    changed();
  }

  Label _createLabel(String name) {
    final l = Label(
      id: newId(),
      name: name,
      color: projectColors[(labels.length + 1) % projectColors.length],
    );
    labels.add(l);
    return l;
  }

  Label addLabel(String name) {
    final l = labelByName(name) ?? _createLabel(name);
    changed();
    return l;
  }

  /// L-6: to the trash; the tasks that wear it keep it until it is removed for good.
  void deleteLabel(Label l) {
    l = _held(l);
    l.deletedAt = now;
    _sortBin();
    changed();
  }

  SavedFilter addFilter(String name, String query, String color) {
    final f = SavedFilter(id: newId(), name: name, query: query, color: color);
    filters.add(f);
    changed();
    return f;
  }

  void updateFilter(SavedFilter f, void Function(SavedFilter) edit) {
    f = _held(f);
    edit(f);
    changed();
  }

  /// L-6: to the trash.
  void deleteFilter(SavedFilter f) {
    f = _held(f);
    f.deletedAt = now;
    _sortBin();
    changed();
  }

  /// The filters the sidebar lists: the favourites, or every filter when none is one.
  List<SavedFilter> get sidebarFilters {
    final favs = filters.where(isFavoriteFilter).toList();
    return favs.isEmpty ? filters : favs;
  }

  // ─── Habits ───────────────────────────────────────────────────────────────

  List<Habit> get activeHabits =>
      habits.where((h) => h.archivedAt == null).toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

  /// date key → state for one habit.
  CheckinStates statesOf(Habit h) => {
    for (final c in checkins)
      if (c.habitId == h.id) c.date: c.state,
  };

  Habit addHabit(
    String name,
    String color, {
    HabitGoal goal = HabitGoal.daily,
    List<int> days = const [],
    int target = 1,
    String notes = '',
    List<String> steps = const [],
    String? parentId,
    HabitKind kind = HabitKind.habit,
  }) {
    final h = Habit(
      id: newId(),
      name: name,
      color: color,
      goal: goal,
      days: days,
      target: target,
      notes: notes,
      steps: steps,
      parentId: parentId,
      kind: kind,
      createdAt: now,
      sortOrder: habits.isEmpty
          ? 1
          : habits.map((h) => h.sortOrder).reduce(max) + 1,
    );
    habits.add(h);
    changed();
    return h;
  }

  void updateHabit(Habit h, void Function(Habit) edit) {
    h = _held(h);
    edit(h);
    changed();
  }

  /// A routine (H-10): a group that records nothing itself.
  Habit addHabitGroup(String name, String color) =>
      addHabit(name, color, kind: HabitKind.group);

  /// L-6: to the trash with its check-ins (a routine with its members), all back on restore.
  void deleteHabit(Habit h) {
    h = _held(h);
    h.deletedAt = now;
    _sortBin();
    changed();
  }

  /// Into a group, or out to the top level with [groupId] null. False when refused (groups never nest).
  bool moveHabit(Habit h, String? groupId) {
    h = _held(h);
    final move = moveHabitTarget(habits, h.id, groupId);
    if (move == null) return false;
    h.parentId = move.parentId;
    h.sortOrder = move.sortOrder;
    changed();
    return true;
  }

  /// The members of [group] with their check-ins, for the routine maths.
  List<HabitGroupMember> groupMembers(Habit group) => [
    for (final h in habitGroupMembers(habits, group.id))
      if (h.archivedAt == null) (habit: h, states: statesOf(h)),
  ];

  /// Changes the goal, recording a schedule version so the past keeps its old rules.
  void setHabitGoal(Habit h, {HabitGoal? goal, List<int>? days, int? target}) {
    h = _held(h);
    final history = appendScheduleChange(
      h,
      goal: goal,
      days: days,
      target: target,
      nowMs: now,
    );
    if (history == null) return;
    h.scheduleHistory = history;
    if (goal != null) h.goal = goal;
    if (days != null) h.days = days;
    if (target != null) h.target = target;
    changed();
  }

  /// Renumbers habits in [ordered] (the "All" list after a drag).
  void reorderHabits(List<Habit> ordered) {
    for (var i = 0; i < ordered.length; i++) {
      _held(ordered[i]).sortOrder = i + 1.0;
    }
    changed();
  }

  void archiveHabit(Habit h, bool archived) {
    h = _held(h);
    h.archivedAt = archived ? now : null;
    changed();
  }

  CheckinState? checkinOn(Habit h, String date) => checkins
      .where((c) => c.habitId == h.id && c.date == date)
      .firstOrNull
      ?.state;

  /// Sets one day's state (null clears it).
  void setCheckin(Habit h, String date, CheckinState? state) {
    checkins.removeWhere((c) => c.habitId == h.id && c.date == date);
    if (state != null) {
      checkins.add(
        HabitCheckin(habitId: h.id, date: date, state: state, createdAt: now),
      );
    }
    changed();
  }

  /// Advances a day: clear → done → skip → clear, so a mis-tap can always return to "no data".
  /// Returns the new state and the previous one, for undo.
  ({CheckinState? next, CheckinState? previous}) cycleCheckin(
    Habit h,
    String date,
  ) {
    final previous = checkinOn(h, date);
    final next = previous == null
        ? CheckinState.done
        : previous == CheckinState.done
        ? CheckinState.skip
        : null;
    setCheckin(h, date, next);
    return (next: next, previous: previous);
  }

  // ─── Preferences ──────────────────────────────────────────────────────────

  /// The device's IANA zone; set at start-up (and by tests). Null when it could not be read.
  String? deviceZone;

  /// Reads the device zone (TZ-2). A platform that cannot say leaves it as it was.
  Future<void> refreshDeviceZone() async {
    try {
      final z = (await FlutterTimezone.getLocalTimezone()).identifier;
      if (z != deviceZone) {
        deviceZone = z;
        notifyListeners();
      }
    } on Object {
      // No plugin (tests) or no answer: keep what we had.
    }
  }

  /// Puts the preferences that live outside the store (formatting, the zone, haptics) into effect.
  void _applyPrefs() {
    fmt.use24h = prefs.use24h;
    fmt.region = prefs.region.isEmpty ? null : prefs.region;
    fmt.dateFormat = prefs.dateFormat;
    Haptics.enabled = prefs.hapticsEnabled;
    TimeZoneRules.current =
        prefs.timezone.isNotEmpty && isValidZoneName(prefs.timezone)
        ? zoneByName(prefs.timezone)
        : const LocalZone();
  }

  /// TZ-2: the device zone moved away from the one last seen, while following the device.
  bool get timezoneChanged =>
      prefs.timezone.isEmpty &&
      deviceZone != null &&
      prefs.lastSeenTimezone.isNotEmpty &&
      prefs.lastSeenTimezone != deviceZone;

  /// Records the device zone as seen: silently the first time, or as the answer to TZ-2. With
  /// [reschedule], every open task's due time is moved so it reads the same on the clock.
  void acknowledgeTimezone({bool reschedule = false}) {
    final to = deviceZone;
    if (to == null) return;
    final from = prefs.lastSeenTimezone;
    if (reschedule &&
        from.isNotEmpty &&
        isValidZoneName(from) &&
        isValidZoneName(to)) {
      final f = zoneByName(from), t = zoneByName(to);
      final editableOpen = <String>{};
      for (final task in tasks) {
        if (task.isCompleted ||
            task.deletedAt != null ||
            !canEdit(task.projectId)) {
          continue;
        }
        editableOpen.add(task.id);
        var touched = false;
        if (task.dueAt != null) {
          task.dueAt = shiftWallClockToZone(task.dueAt!, f, t);
          touched = true;
        }
        if (task.startAt != null) {
          task.startAt = shiftWallClockToZone(task.startAt!, f, t);
          touched = true;
        }
        if (touched) task.updatedAt = now;
      }
      for (final r in reminders) {
        if (r.deletedAt == null &&
            r.at != null &&
            editableOpen.contains(r.taskId)) {
          r.at = shiftWallClockToZone(r.at!, f, t);
        }
      }
    }
    prefs.lastSeenTimezone = to;
    changed();
  }

  void setPrefs(void Function(Preferences) edit) {
    edit(prefs);
    _applyPrefs();
    changed();
  }
}

class StoreScope extends InheritedNotifier<AppStore> {
  const StoreScope({super.key, required AppStore store, required super.child})
    : super(notifier: store);

  static AppStore of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StoreScope>()!.notifier!;
  static AppStore read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<StoreScope>()!.notifier!;
  static AppStore? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<StoreScope>()?.notifier;
}

extension StoreContext on BuildContext {
  AppStore get store => StoreScope.of(this);
  AppStore get readStore => StoreScope.read(this);
}

/// QA-9: what the compose bar under quick add has picked; each set value overrides the text.
class ComposeDraft {
  bool dueSet = false;
  int? dueAt;
  int? priority;
  bool projectSet = false;
  String? projectId, sectionId;
  Set<String> labelIds = {};
  bool recurrenceSet = false;
  String? recurrence;
  String notes = '';

  bool get isEmpty =>
      !dueSet &&
      priority == null &&
      !projectSet &&
      labelIds.isEmpty &&
      !recurrenceSet &&
      notes.trim().isEmpty;
}

/// PERF-2: the data as each kind's records, encoded one by one.
typedef _Snapshot = Map<String, List<String>>;

/// Whether two JSON values are equal, maps and lists by content; [ignore] skips one map key at the
/// top level.
bool jsonEquals(Object? a, Object? b, {String? ignore}) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    var n = 0;
    for (final e in a.entries) {
      if (e.key == ignore) continue;
      n++;
      if (!b.containsKey(e.key) || !jsonEquals(e.value, b[e.key])) return false;
    }
    final m = b.keys.where((k) => k != ignore).length;
    return n == m;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
