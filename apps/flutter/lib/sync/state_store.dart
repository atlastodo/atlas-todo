// SY-S-12: where a signed-in device keeps its sync state (the merged entities, the outbox, the
// cursor): its own file in the app's support folder, written whole and swapped in, so a crash mid-
// write leaves the last good copy. The web, and anywhere that folder is not to be had, keeps it in
// shared_preferences, where it always was (and from where a native device moves it once).

import 'package:shared_preferences/shared_preferences.dart';

import 'state_store_stub.dart' if (dart.library.io) 'state_store_io.dart';

abstract class SyncStateStore {
  Future<String?> read();
  Future<void> write(String json);
  Future<void> clear();

  /// This platform's store.
  factory SyncStateStore.platform() => createPlatformStateStore();
}

/// The state under one shared_preferences key.
class PrefsStateStore implements SyncStateStore {
  const PrefsStateStore();
  static const key = 'atlas.sync.v1';

  @override
  Future<String?> read() async =>
      (await SharedPreferences.getInstance()).getString(key);

  @override
  Future<void> write(String json) async =>
      (await SharedPreferences.getInstance()).setString(key, json);

  @override
  Future<void> clear() async =>
      (await SharedPreferences.getInstance()).remove(key);
}
