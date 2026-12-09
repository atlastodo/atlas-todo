import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'state_store.dart';

SyncStateStore createPlatformStateStore() => _FileStateStore();

class _FileStateStore implements SyncStateStore {
  static const _prefs = PrefsStateStore();
  Future<File?>? _file;

  /// The state's file; null where there is no support folder (tests): shared_preferences then.
  Future<File?> _path() => _file ??= () async {
    try {
      final dir = await getApplicationSupportDirectory();
      await dir.create(recursive: true);
      return File('${dir.path}/sync-state.json');
    } on Object {
      return null;
    }
  }();

  /// Writes go one after another, the last one winning.
  Future<void> _queue = Future.value();

  Future<void> _serial(Future<void> Function() job) =>
      _queue = _queue.then((_) => job(), onError: (_) => job());

  @override
  Future<String?> read() async {
    final f = await _path();
    if (f == null) return _prefs.read();
    if (await f.exists()) return f.readAsString();
    return _prefs.read(); // from before the file: moved over at the next write
  }

  @override
  Future<void> write(String json) => _serial(() async {
    final f = await _path();
    if (f == null) return _prefs.write(json);
    final tmp = File('${f.path}.part');
    await tmp.writeAsString(json, flush: true);
    await tmp.rename(f.path);
    await _prefs.clear();
  });

  @override
  Future<void> clear() => _serial(() async {
    final f = await _path();
    if (f != null && await f.exists()) await f.delete();
    await _prefs.clear();
  });
}
