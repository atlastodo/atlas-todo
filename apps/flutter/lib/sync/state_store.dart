// SY-S-12: where a signed-in device keeps its sync state (the merged entities, the outbox, the
// cursor), and every device its data: each in its own file in the app's support folder, written
// whole and swapped in, so a crash mid-write leaves the last good copy. The web keeps each in
// IndexedDB; anywhere neither is to be had keeps it in shared_preferences, where it always was
// (and from where a device moves it once).

import 'package:shared_preferences/shared_preferences.dart';

import 'state_store_web.dart' if (dart.library.io) 'state_store_io.dart';

abstract class SyncStateStore {
  Future<String?> read();
  Future<void> write(String json);
  Future<void> clear();

  /// SY-S-16: keeps [raw], a document that did not read, beside this one (`<file>.unreadable`,
  /// or the `<key>.unreadable` preference), so the next write does not lose it.
  Future<void> aside(String raw);

  /// This platform's store: the sync state's, or with [file] and [key] another document's.
  factory SyncStateStore.platform({
    String file = 'sync-state.json',
    String key = PrefsStateStore.stateKey,
  }) => createPlatformStateStore(file, key);
}

/// The document under one shared_preferences key.
class PrefsStateStore implements SyncStateStore {
  const PrefsStateStore([this.key = stateKey]);
  static const stateKey = 'atlas.sync.v1';
  final String key;

  @override
  Future<String?> read() async =>
      (await SharedPreferences.getInstance()).getString(key);

  @override
  Future<void> write(String json) async {
    final ok = await (await SharedPreferences.getInstance()).setString(
      key,
      json,
    );
    if (!ok) throw StateError('not saved');
  }

  @override
  Future<void> clear() async =>
      (await SharedPreferences.getInstance()).remove(key);

  @override
  Future<void> aside(String raw) async =>
      (await SharedPreferences.getInstance()).setString('$key.unreadable', raw);
}
