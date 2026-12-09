// Quick reschedule targets for the swipe-left sheet and the task menu, ported from
// packages/todo-core/src/quickSchedule.ts. Tests: test/quick_schedule_test.dart.
// Each lands on 23:59 of its day, so the task is all-day.

import 'strings.dart';
import 'zoned_time.dart';

enum QuickScheduleKey { today, tomorrow, weekend, nextWeek }

typedef QuickScheduleOption = ({QuickScheduleKey key, int dueAt});

Map<QuickScheduleKey, String> get quickScheduleLabels => {
  QuickScheduleKey.today: tr('Today'),
  QuickScheduleKey.tomorrow: tr('Tomorrow'),
  QuickScheduleKey.weekend: tr('This weekend'),
  QuickScheduleKey.nextWeek: tr('Next week'),
};

/// Days to "this weekend": the coming Saturday, or today once the weekend has started.
int _daysToWeekend(int now, TimeZoneRules? zone) {
  final weekday = zonedParts(now, zone).weekday; // Sunday = 0
  if (weekday == 6 || weekday == 0) return 0;
  return 6 - weekday;
}

List<QuickScheduleOption> quickScheduleOptions(
  int now, [
  TimeZoneRules? zone,
]) => [
  (key: QuickScheduleKey.today, dueAt: endOfDay(now, zone)),
  (
    key: QuickScheduleKey.tomorrow,
    dueAt: endOfDay(addDays(now, 1, zone), zone),
  ),
  (
    key: QuickScheduleKey.weekend,
    dueAt: endOfDay(addDays(now, _daysToWeekend(now, zone), zone), zone),
  ),
  (
    key: QuickScheduleKey.nextWeek,
    dueAt: endOfDay(addDays(now, 7, zone), zone),
  ),
];
