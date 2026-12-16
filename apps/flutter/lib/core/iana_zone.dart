// IANA zones from package:timezone, for a pinned time-zone preference (TZ-1) and for tests.

import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'zoned_time.dart';

class IanaZone extends TimeZoneRules {
  IanaZone(this.name) : _loc = tz.getLocation(name);
  final String name;
  final tz.Location _loc;
  @override
  int offsetAt(int utcMs) => _loc.timeZone(utcMs).offset.inMilliseconds;
}

bool _loaded = false;
final _zones = <String, TimeZoneRules>{};

void _load() {
  if (_loaded) return;
  tzdata.initializeTimeZones();
  _loaded = true;
}

/// The zone named [name] ('UTC' is [UtcZone]); throws for an unknown name.
TimeZoneRules zoneByName(String name) {
  _load();
  return _zones.putIfAbsent(
    name,
    () => name == 'UTC' ? const UtcZone() : IanaZone(name),
  );
}

bool isValidZoneName(String name) {
  if (name == 'UTC') return true;
  _load();
  return tz.timeZoneDatabase.locations.containsKey(name);
}

/// Every IANA zone name, sorted.
List<String> allZoneNames() {
  _load();
  return tz.timeZoneDatabase.locations.keys.toList()..sort();
}

/// The wall-clock time [ms] shows in [from], as an instant in [to]
/// (todo-core `shiftWallClockToZone`).
int shiftWallClockToZone(int ms, TimeZoneRules from, TimeZoneRules to) {
  final p = zonedParts(ms, from);
  return makeInstant(p.year, p.month, p.day, p.hour, p.minute, p.second, to);
}

/// "UTC+02:00" for [zone] at [ms].
String formatOffset(TimeZoneRules zone, int ms) {
  final o = zone.offsetAt(ms) ~/ 60000;
  final sign = o < 0 ? '-' : '+';
  final a = o.abs();
  return 'UTC$sign${(a ~/ 60).toString().padLeft(2, '0')}:${(a % 60).toString().padLeft(2, '0')}';
}
