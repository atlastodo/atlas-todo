// AppStore data ↔ synced entities (spec/sync.md SY-M-*): the port's models as the field bags
// atlas-todo writes (todo-core's taskMapper, projectMapper, sectionMapper, habits; the mobile app's
// label, saved filter and check-in hooks), so both apps can share one account.

import 'package:atlas_client/crypto/bytes.dart';
import 'package:atlas_client/crypto/hash.dart';
import 'package:atlas_client/entity.dart';

export 'package:atlas_client/entity.dart';

/// The kinds the port reads and writes.
const syncedKinds = [
  'project',
  'section',
  'task',
  'label',
  'saved_filter',
  'habit',
  'habit_checkin',
  'focus_session',
  'activity',
  'comment',
  'reminder',
  'attachment',
  'preference',
];

/// SY-M-6: the one `preference` entity (todo-core's `PREFERENCES_ID`).
const preferencesId = '00000000-0000-4000-8000-000000000001';

/// The settings both apps share, by the port's name; device-local ones (the last view, the
/// sidebar, hidden navigation) stay off the wire.
const syncedPrefKeys = [
  'theme',
  'accent',
  'week_starts_on',
  'time_format',
  'date_format',
  'region',
  'language',
  'default_view',
  'show_week_numbers',
  'habits_enabled',
  'stats_enabled',
  'countdowns_enabled',
  'reminders_enabled',
  'focus_enabled',
  'focus_sound_enabled',
  'haptics_enabled',
  'onboarding_completed',
  'timezone',
  'last_seen_timezone',
  'project_show_done',
  'pomodoro_work_min',
  'pomodoro_short_break_min',
  'pomodoro_long_break_min',
  'pomodoro_long_break_every',
  'swipe_right',
  'swipe_left',
  'smart_dates',
  'toast_seconds',
  'activity_retention_days',
  'project_pinned',
  'favorites',
  'default_countdowns',
];

/// Where the port's name differs from atlas-todo's field.
const _prefWire = {
  'swipe_right': 'swipe_right_action',
  'swipe_left': 'swipe_left_action',
  'smart_dates': 'smart_dates_enabled',
  'toast_seconds': 'toast_duration',
};

Map<String, Object?> prefsToWire(Map prefs) => {
  for (final k in syncedPrefKeys)
    if (prefs.containsKey(k)) _prefWire[k] ?? k: prefs[k],
};

/// The shared settings out of a `preference` entity; an empty language (the device's) is left out.
Map<String, Object?> prefsFromWire(Map<String, Object?> fields) {
  final out = <String, Object?>{};
  for (final k in syncedPrefKeys) {
    final w = _prefWire[k] ?? k;
    if (!fields.containsKey(w) || fields[w] == null) continue;
    if (k == 'language' && fields[w] == '') continue;
    out[k] = fields[w];
  }
  return out;
}

/// A version 8 uuid derived from [namespace] and [key] (todo-core's `derivedUuidV2`), so devices
/// that create the same thing independently create the same entity.
String derivedUuid(String namespace, String key) {
  final b = sha256(utf8Bytes('$namespace\u0000$key')).sublist(0, 16);
  b[6] = (b[6] & 0x0f) | 0x80;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = bytesToHex(b);
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// A habit check-in's entity id: one per habit and day (`useHabitCheckins`).
String checkinId(String habitId, String date) =>
    derivedUuid('habit_checkin', '$habitId\u0000$date');

Map<String, Object?> _without(Map j, Iterable<String> keys) => {
  for (final e in j.entries)
    if (!keys.contains(e.key)) e.key as String: e.value,
};

/// The entities an AppStore data document ([AppStore.dataJson]) holds, by id.
Map<String, MappedEntity> entitiesOfData(Map<String, dynamic> data) {
  final out = <String, MappedEntity>{};
  List<Map> list(String k) => ((data[k] as List?) ?? const []).cast<Map>();
  for (final p in list('projects')) {
    out[p['id'] as String] = MappedEntity('project', _without(p, ['id']));
  }
  for (final s in list('sections')) {
    out[s['id'] as String] = MappedEntity('section', _without(s, ['id']));
  }
  for (final t in list('tasks')) {
    out[t['id'] as String] = MappedEntity('task', _without(t, ['id']));
  }
  for (final l in list('labels')) {
    out[l['id'] as String] = MappedEntity('label', _without(l, ['id']));
  }
  for (final f in list('filters')) {
    // atlas-todo calls a sidebar filter `pinned`.
    out[f['id'] as String] = MappedEntity('saved_filter', {
      ..._without(f, ['id', 'is_favorite']),
      'pinned': f['is_favorite'] ?? false,
    });
  }
  for (final h in list('habits')) {
    out[h['id'] as String] = MappedEntity('habit', _without(h, ['id']));
  }
  for (final f in list('focus_sessions')) {
    out[f['id'] as String] = MappedEntity('focus_session', _without(f, ['id']));
  }
  for (final a in list('activities')) {
    out[a['id'] as String] = MappedEntity('activity', _without(a, ['id']));
  }
  for (final c in list('comments')) {
    out[c['id'] as String] = MappedEntity('comment', _without(c, ['id']));
  }
  for (final a in list('attachments')) {
    // AT-2: only once released; the file key never leaves the device.
    if (a['wrapped_key'] == null) continue;
    out[a['id'] as String] = MappedEntity(
      'attachment',
      _without(a, ['id', 'local_key']),
    );
  }
  final prefs = data['prefs'];
  if (prefs is Map) {
    out[preferencesId] = MappedEntity('preference', prefsToWire(prefs));
  }
  for (final r in list('reminders')) {
    out[r['id'] as String] = MappedEntity('reminder', _without(r, ['id']));
  }
  for (final c in list('checkins')) {
    out[checkinId(c['habit_id'] as String, c['date'] as String)] = MappedEntity(
      'habit_checkin',
      {..._without(c, const []), 'value': 1},
    );
  }
  return out;
}

/// Fields atlas-todo writes when creating an entity that the port does not model, written once
/// with the create so other clients read it as they expect.
Map<String, Object?> createDefaults(String kind) => switch (kind) {
  'project' => {'kind': 'project', 'parent_id': null},
  _ => const {},
};

bool _trashed(Map<String, Object?> f) => f['deleted_at'] is num;

/// Whether the port shows an entity of [kind] with [fields] (SY-M-3). Folders are shown (PF-1),
/// and trashed projects, sections, labels, filters and habits are in its trash (L-6); anything else
/// trashed is kept as it is: the port never writes or deletes it.
bool isMappable(String kind, Map<String, Object?> fields) => switch (kind) {
  'task' => true, // a trashed task is in the port's Trash
  'project_member' => true, // SH: shown, never written back
  'project' => true,
  'habit_checkin' => fields['habit_id'] is String && fields['date'] is String,
  'section' => fields['project_id'] is String,
  'label' || 'saved_filter' || 'habit' => true,
  _ => syncedKinds.contains(kind) && !_trashed(fields),
};

/// An AppStore data document from entities (id → kind and visible fields); entities the port
/// does not show are left out.
Map<String, dynamic> dataOfEntities(
  Iterable<MapEntry<String, MappedEntity>> entities,
) {
  Map<String, Object?>? prefs;
  final lists = {
    for (final k in [
      'tasks',
      'projects',
      'sections',
      'labels',
      'filters',
      'habits',
      'checkins',
      'focus_sessions',
      'activities',
      'comments',
      'reminders',
      'attachments',
      'members',
    ])
      k: <Map<String, dynamic>>[],
  };
  for (final e in entities) {
    final f = e.value.fields;
    // SH: the server's membership rows, shown but never written back.
    if (e.value.kind == 'project_member') {
      if (f['project_id'] is String && f['user_id'] is String) {
        lists['members']!.add(f);
      }
      continue;
    }
    if (!isMappable(e.value.kind, f)) continue;
    final j = <String, dynamic>{...f, 'id': e.key};
    switch (e.value.kind) {
      case 'task':
        lists['tasks']!.add(j);
      case 'project':
        lists['projects']!.add(j);
      case 'section':
        lists['sections']!.add(j);
      case 'label':
        lists['labels']!.add(j);
      case 'saved_filter':
        lists['filters']!.add({...j, 'is_favorite': f['pinned'] == true});
      case 'habit':
        lists['habits']!.add(j);
      case 'habit_checkin':
        lists['checkins']!.add(j);
      case 'focus_session':
        lists['focus_sessions']!.add(j);
      case 'activity':
        lists['activities']!.add(j);
      case 'comment':
        lists['comments']!.add(j);
      case 'reminder':
        lists['reminders']!.add(j);
      case 'attachment':
        lists['attachments']!.add(j);
      case 'preference':
        // Only the settings entity: the key-trust state (`…e2ee`) is a preference too.
        if (e.key == preferencesId) prefs = prefsFromWire(f);
    }
  }
  int byCreated(Map a, Map b) => ((a['created_at'] as num?) ?? 0).compareTo(
    (b['created_at'] as num?) ?? 0,
  );
  lists['tasks']!.sort(byCreated);
  lists['checkins']!.sort((a, b) => '${a['date']}'.compareTo('${b['date']}'));
  return {'version': 1, ...lists, 'prefs': ?prefs};
}
