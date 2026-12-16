// DT-*: export and import as atlas-todo's bundle (todo-core `dataTransfer.ts`): every portable
// entity as `{id, fields}`. An import merges: each imported field wins over the device's, and
// nothing the file lacks is deleted. The port's older format (a bare data document) still imports.

import 'dart:convert';

import '../core/strings.dart';
import '../sync/mapping.dart';
import 'store.dart';

/// The kinds a bundle carries that the port can read.
const portableKinds = [
  'task',
  'project',
  'section',
  'label',
  'comment',
  'saved_filter',
  'reminder',
  'focus_session',
  'habit',
  'habit_checkin',
];

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

class BundleError implements Exception {
  const BundleError(this.code);

  /// invalid-json, invalid-bundle, not-atlas-bundle or unsupported-version.
  final String code;
  String get message => switch (code) {
    'invalid-json' => tr('The file is not JSON.'),
    'not-atlas-bundle' => tr('The file is not an Atlas export.'),
    'unsupported-version' => tr('The export is from a newer version.'),
    _ => tr('The export is damaged.'),
  };
  @override
  String toString() => 'BundleError($code)';
}

Map<String, Object?> exportBundle(AppStore store, {int? now}) {
  final entities = <String, List<Map<String, Object?>>>{};
  for (final e in entitiesOfData(store.dataJson()).entries) {
    (entities[e.value.kind] ??= []).add({
      'id': e.key,
      'fields': e.value.fields,
    });
  }
  return {
    'app': 'atlas-todo',
    'version': 1,
    'exportedAt': now ?? store.now,
    'entities': entities,
  };
}

String serializeBundle(Map<String, Object?> bundle) =>
    const JsonEncoder.withIndent('  ').convert(bundle);

/// `atlas-todo-export-2026-12-08.json` (UTC date).
String bundleFilename(int now) {
  final d = DateTime.fromMillisecondsSinceEpoch(now, isUtc: true);
  String two(int n) => n.toString().padLeft(2, '0');
  return 'atlas-todo-export-${d.year}-${two(d.month)}-${two(d.day)}.json';
}

/// A bundle from [text]; the port's older data document is converted into one.
Map<String, Object?> parseBundle(String text) {
  Object? raw;
  try {
    raw = jsonDecode(text);
  } on FormatException {
    throw const BundleError('invalid-json');
  }
  if (raw is! Map<String, dynamic>) throw const BundleError('invalid-bundle');
  if (raw['app'] == null && raw['tasks'] is List) {
    try {
      final entities = <String, List<Map<String, Object?>>>{};
      for (final e in entitiesOfData(raw).entries) {
        (entities[e.value.kind] ??= []).add({
          'id': e.key,
          'fields': e.value.fields,
        });
      }
      return {'app': 'atlas-todo', 'version': 1, 'entities': entities};
    } on TypeError {
      throw const BundleError('invalid-bundle');
    } on FormatException {
      throw const BundleError('invalid-bundle');
    }
  }
  if (raw['app'] != 'atlas-todo') throw const BundleError('not-atlas-bundle');
  if (raw['version'] != 1) throw const BundleError('unsupported-version');
  if (raw['entities'] is! Map) throw const BundleError('invalid-bundle');
  return raw;
}

/// Merges [bundle] into [store] as one undoable change. Returns how many entities it carried.
int importBundle(AppStore store, Map<String, Object?> bundle) {
  final rawEntities = bundle['entities'];
  if (rawEntities is! Map) throw const BundleError('invalid-bundle');
  final merged = entitiesOfData(store.dataJson());
  var count = 0;
  for (final MapEntry(key: kind, value: rows) in rawEntities.entries) {
    if (!portableKinds.contains(kind) || rows is! List) continue;
    for (final row in rows) {
      if (row is! Map) continue;
      final id = row['id'], fields = row['fields'];
      if (id is! String || !_uuid.hasMatch(id) || fields is! Map) continue;
      if (!fields.keys.every((k) => k is String)) continue;
      final had = merged[id];
      merged[id] = MappedEntity(kind as String, {
        if (had != null && had.kind == kind) ...had.fields,
        for (final f in fields.entries) f.key as String: f.value,
      });
      count++;
    }
  }
  if (count > 0) {
    final data = dataOfEntities(merged.entries)
      ..remove('members')
      // DT-3: no file carries attachments, and the entities leave out what only this device has
      // (its files' keys, and those not uploaded yet).
      ..['attachments'] = store.dataJson()['attachments'];
    try {
      store.replaceData(data);
    } on TypeError {
      throw const BundleError('invalid-bundle');
    } on FormatException {
      throw const BundleError('invalid-bundle');
    }
  }
  return count;
}
