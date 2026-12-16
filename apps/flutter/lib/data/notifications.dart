// RM-*: delivering reminders. [Notifier] is the platform: OS-scheduled notifications on Android,
// iOS and macOS (they fire with the app closed), shown-now notifications elsewhere. The
// [ReminderService] keeps the OS bookings in step with the reminders and habit nudges, and while
// the app runs announces what is due that the OS did not (after reminderSchedule.ts and the
// mobile app's notify.ts).

import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest_all.dart' as tzdata;

import '../core/habits.dart';
import '../core/strings.dart';
import '../core/reminders.dart';
import '../core/zoned_time.dart';
import 'models.dart';
import 'store.dart';

enum NotifyPermission { granted, undecided, denied, unsupported }

/// A notification response: which reminder, and which button (null for a plain tap).
typedef NotificationResponseHandler = void Function(String id, String? action);

abstract class Notifier {
  /// Whether bookings fire with the app closed here.
  bool get schedules;
  Future<void> init(NotificationResponseHandler onResponse);

  /// RM-3: the notification (its id and action) whose tap started the app, if one did.
  Future<(String, String?)?> launchedBy();
  Future<void> schedule(ScheduledReminder s, {required bool withActions});
  Future<void> show(
    String id,
    String title,
    String body, {
    required bool withActions,
  });
  Future<void> cancel(String id);

  /// Ids booked by an earlier launch.
  Future<List<String>> booked();
  Future<NotifyPermission> permission();
  Future<bool> requestPermission();

  /// Android 12+: whether exact alarms are allowed; null where that does not apply.
  Future<bool?> exactAlarms();
  Future<void> requestExactAlarms();
}

/// Stable 31-bit notification ids from reminder ids (the OS wants ints).
int notificationIntId(String id) {
  var h = 0x811c9dc5;
  for (final c in id.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0x7fffffff;
  }
  return h;
}

class LocalNotifier implements Notifier {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get _apple =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  bool get schedules => _android || _apple;

  @override
  Future<void> init(NotificationResponseHandler onResponse) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) return;
    tzdata.initializeTimeZones();
    final darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      notificationCategories: [
        DarwinNotificationCategory(
          'taskreminder',
          actions: [
            DarwinNotificationAction.plain(
              reminderCompleteAction,
              tr('Complete'),
              options: {DarwinNotificationActionOption.foreground},
            ),
            DarwinNotificationAction.plain(
              reminderSnoozeAction,
              tr('Snooze 1 hour'),
            ),
          ],
        ),
      ],
    );
    try {
      _ready =
          await _plugin.initialize(
            settings: InitializationSettings(
              android: const AndroidInitializationSettings(
                '@drawable/ic_notification', // N-12: the white globe
              ),
              iOS: darwin,
              macOS: darwin,
              linux: LinuxInitializationSettings(defaultActionName: tr('Open')),
            ),
            onDidReceiveNotificationResponse: (r) {
              final id = r.payload;
              if (id != null) onResponse(id, r.actionId);
            },
          ) ??
          false;
    } on Object {
      _ready = false;
    }
  }

  @override
  Future<(String, String?)?> launchedBy() async {
    if (!_ready) return null;
    try {
      final d = await _plugin.getNotificationAppLaunchDetails();
      final r = d?.notificationResponse;
      if (d?.didNotificationLaunchApp != true || r?.payload == null) {
        return null;
      }
      return (r!.payload!, r.actionId);
    } on Object {
      return null;
    }
  }

  NotificationDetails _details(bool withActions) => NotificationDetails(
    android: AndroidNotificationDetails(
      'reminders',
      tr('Reminders'),
      channelDescription: tr('Task and habit reminders'),
      color: const Color(0xFF6366F1), // N-12: the brand indigo behind the icon
      importance: Importance.high,
      priority: Priority.high,
      actions: withActions
          ? [
              AndroidNotificationAction(
                reminderCompleteAction,
                tr('Complete'),
                showsUserInterface: true,
              ),
              AndroidNotificationAction(
                reminderSnoozeAction,
                tr('Snooze 1 hour'),
                showsUserInterface: true,
              ),
            ]
          : null,
    ),
    iOS: DarwinNotificationDetails(
      categoryIdentifier: withActions ? 'taskreminder' : null,
    ),
    macOS: DarwinNotificationDetails(
      categoryIdentifier: withActions ? 'taskreminder' : null,
    ),
  );

  @override
  Future<void> schedule(
    ScheduledReminder s, {
    required bool withActions,
  }) async {
    if (!_ready || !schedules) return;
    final exact = _android ? (await exactAlarms() ?? true) : true;
    try {
      await _plugin.zonedSchedule(
        id: notificationIntId(s.reminderId),
        title: s.title,
        body: s.body,
        payload: s.reminderId,
        scheduledDate: tz.TZDateTime.fromMillisecondsSinceEpoch(
          tz.UTC,
          s.fireAt,
        ),
        notificationDetails: _details(withActions),
        androidScheduleMode: exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
      );
    } on Object catch (e) {
      debugPrint('reminder not booked: $e');
    }
  }

  @override
  Future<void> show(
    String id,
    String title,
    String body, {
    required bool withActions,
  }) async {
    if (!_ready) return;
    try {
      await _plugin.show(
        id: notificationIntId(id),
        title: title,
        body: body,
        payload: id,
        notificationDetails: _details(withActions),
      );
    } on Object catch (e) {
      debugPrint('reminder not shown: $e');
    }
  }

  @override
  Future<void> cancel(String id) async {
    if (!_ready) return;
    try {
      await _plugin.cancel(id: notificationIntId(id));
    } on Object {
      // Nothing booked under it.
    }
  }

  @override
  Future<List<String>> booked() async {
    if (!_ready || !schedules) return const [];
    try {
      return [
        for (final r in await _plugin.pendingNotificationRequests())
          if (r.payload != null) r.payload!,
      ];
    } on Object {
      return const [];
    }
  }

  @override
  Future<NotifyPermission> permission() async {
    if (!_ready) return NotifyPermission.unsupported;
    if (_android) {
      final on = await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.areNotificationsEnabled();
      return on == true ? NotifyPermission.granted : NotifyPermission.undecided;
    }
    if (_apple) {
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      final mac = _plugin
          .resolvePlatformSpecificImplementation<
            MacOSFlutterLocalNotificationsPlugin
          >();
      final opts = await (ios?.checkPermissions() ?? mac?.checkPermissions());
      if (opts == null) return NotifyPermission.undecided;
      return opts.isEnabled
          ? NotifyPermission.granted
          : NotifyPermission.undecided;
    }
    return NotifyPermission.granted;
  }

  @override
  Future<bool> requestPermission() async {
    if (!_ready) return false;
    if (_android) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission() ??
          false;
    }
    if (_apple) {
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      final mac = _plugin
          .resolvePlatformSpecificImplementation<
            MacOSFlutterLocalNotificationsPlugin
          >();
      return await (ios?.requestPermissions(alert: true, sound: true) ??
              mac?.requestPermissions(alert: true, sound: true)) ??
          false;
    }
    return true;
  }

  @override
  Future<bool?> exactAlarms() async {
    if (!_ready || !_android) return null;
    return _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.canScheduleExactNotifications();
  }

  @override
  Future<void> requestExactAlarms() async {
    if (!_ready || !_android) return;
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestExactAlarmsPermission();
  }
}

/// Keeps bookings in step with the data and announces due reminders while the app runs.
class ReminderService {
  ReminderService(this.store, this.notifier);
  final AppStore store;
  final Notifier notifier;

  /// Booked id → fire instant (null: adopted from an earlier launch, so always stale).
  /// One the OS delivered stays in here while its notification may be in the shade.
  final _scheduled = <String, int?>{};

  /// Booked id → the title and body booked.
  final _texts = <String, (String, String)>{};

  /// Where the bookings are kept, so the next launch knows what the OS delivered meanwhile.
  static const _bookingsKey = 'atlas.reminderBookings';
  String _savedBookings = '';

  /// A delivered notification is forgotten (left as it is) after this.
  static const _deliveredKeepMs = 7 * Duration.millisecondsPerDay;

  /// What this session announced (id → fire instant), so an undo that drops a fired stamp
  /// does not announce it twice.
  final _announced = <String, int>{};
  Timer? _tick, _debounce;
  bool _started = false;

  int Function() clock = () => DateTime.now().millisecondsSinceEpoch;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    await notifier.init(_onResponse);
    // RM-3: a tap that started the app (its action too) counts as one while it ran.
    final launch = await notifier.launchedBy();
    if (launch != null) _onResponse(launch.$1, launch.$2);
    final pending = await notifier.booked();
    for (final id in pending) {
      _scheduled.putIfAbsent(id, () => null);
    }
    // RM-3: booked, due and no longer pending: the OS delivered it while the app was closed.
    final now = clock();
    for (final MapEntry(key: id, value: at)
        in (await _readBookings()).entries) {
      if (at <= now) _scheduled.putIfAbsent(id, () => at);
    }
    store.addListener(_changed);
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => check());
    await reconcile();
    check();
  }

  void dispose() {
    store.removeListener(_changed);
    _tick?.cancel();
    _debounce?.cancel();
  }

  void _changed() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      reconcile();
      check();
    });
  }

  Map<String, Task> get _openTasks => {
    for (final t in store.liveTasks) t.id: t,
  };

  List<ScheduledReminder> desired() {
    if (!store.prefs.remindersEnabled) return const [];
    final now = clock();
    return [
      ...futureReminders(
        store.reminders,
        _openTasks,
        now,
        TimeZoneRules.current,
      ),
      ...habitReminders(
        store.habits,
        (id) => {
          for (final c in store.checkins.where((c) => c.habitId == id))
            c.date: c.state,
        },
        now,
        weekStartsOn: store.prefs.weekStartsOn,
      ),
    ];
  }

  Future<void>? _reconcileQueue;

  Future<void> reconcile() {
    if (!notifier.schedules) return Future.value();
    final prev = _reconcileQueue;
    final next = prev == null
        ? _doReconcile()
        : prev.then((_) => _doReconcile());
    late final Future<void> tail;
    tail = next.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (identical(_reconcileQueue, tail)) _reconcileQueue = null;
    });
    _reconcileQueue = tail;
    return next;
  }

  Future<void> _doReconcile() async {
    if (!notifier.schedules) return;
    final want = desired();
    final now = clock();
    _scheduled.removeWhere(
      (_, at) => at != null && now - at > _deliveredKeepMs,
    );
    final diff = diffSchedule(
      want,
      _scheduled,
      reworded: {
        for (final s in want)
          if (_texts[s.reminderId] != (s.title, s.body)) s.reminderId,
      },
    );
    for (final id in diff.toCancel) {
      // Cancelling would take a delivered notification out of the shade.
      if (_delivered(id, _scheduled[id], now)) continue;
      await notifier.cancel(id);
      _scheduled.remove(id);
      _texts.remove(id);
    }
    for (final s in diff.toSchedule) {
      await notifier.schedule(
        s,
        withActions: !s.reminderId.startsWith('habit:'),
      );
      _scheduled[s.reminderId] = s.fireAt;
      _texts[s.reminderId] = (s.title, s.body);
    }
    await _saveBookings();
  }

  /// RM-3: whether the OS delivered [id], booked for [at], and what it reminds of still stands:
  /// an open task's reminder at that time, or a habit day not recorded yet.
  bool _delivered(String id, int? at, int now) {
    if (at == null || at > now || !store.prefs.remindersEnabled) return false;
    if (id.startsWith('habit:')) {
      return habitReminders(
        store.habits.where((h) => id.startsWith('habit:${h.id}:')),
        (id) => {
          for (final c in store.checkins.where((c) => c.habitId == id))
            c.date: c.state,
        },
        at - 1,
        weekStartsOn: store.prefs.weekStartsOn,
        horizonDays: 1,
      ).any((s) => s.reminderId == id && s.fireAt == at);
    }
    final r = store.reminders
        .where((x) => x.id == id && x.deletedAt == null)
        .firstOrNull;
    final task = r == null ? null : _openTasks[r.taskId];
    return task != null &&
        !task.isCompleted &&
        reminderFireAt(r!, task, TimeZoneRules.current) == at;
  }

  Future<Map<String, int>> _readBookings() async {
    if (!notifier.schedules) return const {};
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = jsonDecode(sp.getString(_bookingsKey) ?? '{}') as Map;
      return {
        for (final e in raw.entries)
          if (e.value is int) '${e.key}': e.value as int,
      };
    } on Object {
      return const {};
    }
  }

  Future<void> _saveBookings() async {
    final raw = jsonEncode({
      for (final e in _scheduled.entries)
        if (e.value != null) e.key: e.value,
    });
    if (raw == _savedBookings) return;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_bookingsKey, raw);
      _savedBookings = raw;
    } on Object catch (e) {
      debugPrint('bookings not kept: $e');
    }
  }

  /// Announces task reminders and habit nudges now due (unless the OS already did) and stamps
  /// task reminders fired; old ones are only stamped.
  void check() {
    if (!store.prefs.remindersEnabled) return;
    final tasks = _openTasks;
    final now = clock();
    final due = splitDueReminders(
      store.reminders,
      tasks,
      now,
      TimeZoneRules.current,
    );
    var stamped = false;
    for (final r in due.fire) {
      final at = reminderFireAt(r, tasks[r.taskId], TimeZoneRules.current)!;
      final byOs = _scheduled[r.id] == at;
      if (!byOs && _announced[r.id] != at) {
        final t = tasks[r.taskId]!;
        notifier.show(r.id, t.title, reminderBody(t), withActions: true);
        onAnnounce?.call(t);
      }
      _announced[r.id] = at;
      r.firedAt = now;
      stamped = true;
    }
    for (final r in due.stale) {
      r.firedAt = now;
      stamped = true;
    }
    for (final s in dueHabitReminders(
      store.habits,
      (id) => {
        for (final c in store.checkins.where((c) => c.habitId == id))
          c.date: c.state,
      },
      now,
      weekStartsOn: store.prefs.weekStartsOn,
      zone: TimeZoneRules.current,
    )) {
      final byOs = _scheduled[s.reminderId] == s.fireAt;
      if (!byOs && _announced[s.reminderId] != s.fireAt) {
        notifier.show(s.reminderId, s.title, s.body, withActions: false);
      }
      _announced[s.reminderId] = s.fireAt;
    }
    if (stamped) store.changedQuietly();
  }

  /// Called for each reminder announced in-app (the shell shows a banner too).
  void Function(Task t)? onAnnounce;

  /// Called when a notification is tapped, to open its task. A tap before it is set (the one that
  /// started the app) waits for it.
  void Function(Task t)? get onOpen => _onOpen;
  set onOpen(void Function(Task t)? f) {
    _onOpen = f;
    final t = _pendingOpen;
    if (f != null && t != null) {
      _pendingOpen = null;
      f(t);
    }
  }

  void Function(Task t)? _onOpen;
  Task? _pendingOpen;

  void _onResponse(String id, String? action) {
    if (id.startsWith('habit:')) return;
    final plan = planReminderResponse(
      id,
      action ?? '',
      reminders: store.reminders,
      tasks: _openTasks,
      now: clock(),
    );
    switch (plan) {
      case CompleteTask(:final task):
        if (store.canEdit(task.projectId)) store.toggleTask(task);
      case SnoozeReminder(:final reminderId, :final at):
        final r = store.reminders.where((x) => x.id == reminderId).firstOrNull;
        final t = r == null ? null : store.task(r.taskId);
        if (t != null && store.canEdit(t.projectId)) {
          store.snoozeReminder(reminderId, at);
        }
      case IgnoreAction():
        final r = store.reminders.where((x) => x.id == id).firstOrNull;
        final t = r == null ? null : store.task(r.taskId);
        if (action == null && t != null) {
          final open = _onOpen;
          open == null ? _pendingOpen = t : open(t);
        }
    }
  }
}

/// For tests and platforms without notifications: records what it is asked to do.
class RecordingNotifier implements Notifier {
  RecordingNotifier({this.schedules = true});
  @override
  final bool schedules;
  final booking = <String, ScheduledReminder>{};
  final shown = <String>[], cancelled = <String>[];
  NotifyPermission perm = NotifyPermission.undecided;
  bool? exact;
  NotificationResponseHandler? respond;

  /// The tap that started the app, as [launchedBy] reports it.
  (String, String?)? launch;

  @override
  Future<void> init(NotificationResponseHandler onResponse) async =>
      respond = onResponse;
  @override
  Future<(String, String?)?> launchedBy() async => launch;
  @override
  Future<void> schedule(
    ScheduledReminder s, {
    required bool withActions,
  }) async => booking[s.reminderId] = s;
  @override
  Future<void> show(
    String id,
    String title,
    String body, {
    required bool withActions,
  }) async => shown.add(title);
  @override
  Future<void> cancel(String id) async {
    booking.remove(id);
    cancelled.add(id);
  }

  /// The OS shows what was booked under [id]: no longer pending.
  void deliver(String id) => booking.remove(id);

  @override
  Future<List<String>> booked() async => booking.keys.toList();
  @override
  Future<NotifyPermission> permission() async => perm;
  @override
  Future<bool> requestPermission() async {
    perm = NotifyPermission.granted;
    return true;
  }

  @override
  Future<bool?> exactAlarms() async => exact;
  @override
  Future<void> requestExactAlarms() async => exact = true;
}

/// Habit check-in states by day, as the planner wants them.
typedef StatesOf = CheckinStates Function(String habitId);
