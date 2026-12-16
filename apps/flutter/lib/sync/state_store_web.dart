// SY-S-12 on the web: each document (the data, the sync state) in the browser's IndexedDB, which
// holds far more than localStorage (about 5 MB a site). A document still in localStorage, from
// before, is read from there and moved over at its next write. Without a working IndexedDB (some
// private windows) documents stay in localStorage.

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'state_store.dart';

SyncStateStore createPlatformStateStore(String file, String key) =>
    _IdbStateStore(key, PrefsStateStore(key));

class _IdbStateStore implements SyncStateStore {
  _IdbStateStore(this._key, this._prefs);
  final String _key;
  final PrefsStateStore _prefs;

  static const _dbName = 'atlas-state';
  static const _storeName = 'documents';
  static Future<JSObject?>? _db;

  /// The database; null where IndexedDB does not open within seconds.
  static Future<JSObject?> _database() {
    final cached = _db;
    if (cached != null) return cached;
    late final Future<JSObject?> pending;
    pending = _open()
        .timeout(const Duration(seconds: 3), onTimeout: () => null)
        .then((db) {
          if (db == null && identical(_db, pending)) _db = null;
          return db;
        });
    return _db = pending;
  }

  static Future<JSObject?> _open() {
    final idb = globalContext.getProperty<JSObject?>('indexedDB'.toJS);
    if (idb == null) return Future.value();
    final done = Completer<JSObject?>();
    try {
      final req = idb.callMethod<JSObject>('open'.toJS, _dbName.toJS, 1.toJS);
      req.setProperty(
        'onupgradeneeded'.toJS,
        ((JSObject _) {
          req
              .getProperty<JSObject>('result'.toJS)
              .callMethod<JSAny?>('createObjectStore'.toJS, _storeName.toJS);
        }).toJS,
      );
      req.setProperty(
        'onsuccess'.toJS,
        ((JSObject _) {
          if (!done.isCompleted) {
            done.complete(req.getProperty<JSObject>('result'.toJS));
          }
        }).toJS,
      );
      req.setProperty(
        'onerror'.toJS,
        ((JSObject _) {
          if (!done.isCompleted) done.complete();
        }).toJS,
      );
    } catch (_) {
      done.complete();
    }
    return done.future;
  }

  /// Runs [op] in a transaction; a write is done once the transaction has committed. Throws when
  /// the browser refuses (its storage full: DT-6).
  Future<JSAny?> _run(
    JSObject db,
    String mode,
    JSObject Function(JSObject store) op,
  ) {
    final done = Completer<JSAny?>();
    final tx = db.callMethod<JSObject>(
      'transaction'.toJS,
      _storeName.toJS,
      mode.toJS,
    );
    final req = op(
      tx.callMethod<JSObject>('objectStore'.toJS, _storeName.toJS),
    );
    JSAny? result;
    req.setProperty(
      'onsuccess'.toJS,
      ((JSObject _) => result = req.getProperty<JSAny?>('result'.toJS)).toJS,
    );
    void fail(JSObject _) {
      if (!done.isCompleted) {
        done.completeError(StateError('IndexedDB refused the $mode'));
      }
    }

    tx.setProperty(
      'oncomplete'.toJS,
      ((JSObject _) {
        if (!done.isCompleted) done.complete(result);
      }).toJS,
    );
    tx.setProperty('onerror'.toJS, fail.toJS);
    tx.setProperty('onabort'.toJS, fail.toJS);
    return done.future;
  }

  /// Writes go one after another, the last one winning.
  Future<void> _queue = Future.value();

  Future<void> _serial(Future<void> Function() job) =>
      _queue = _queue.then((_) => job(), onError: (_) => job());

  @override
  Future<String?> read() async {
    final db = await _database();
    if (db == null) return _prefs.read();
    final v = await _run(
      db,
      'readonly',
      (s) => s.callMethod<JSObject>('get'.toJS, _key.toJS),
    );
    if (v != null && v.isA<JSString>()) return (v as JSString).toDart;
    return _prefs.read(); // from before: moved over at the next write
  }

  @override
  Future<void> write(String json) => _serial(() async {
    final db = await _database();
    if (db == null) return _prefs.write(json);
    await _run(
      db,
      'readwrite',
      (s) => s.callMethod<JSObject>('put'.toJS, json.toJS, _key.toJS),
    );
    await _prefs.clear();
  });

  @override
  Future<void> clear() => _serial(() async {
    final db = await _database();
    if (db != null) {
      await _run(
        db,
        'readwrite',
        (s) => s.callMethod<JSObject>('delete'.toJS, _key.toJS),
      );
    }
    await _prefs.clear();
  });

  @override
  Future<void> aside(String raw) => _serial(() async {
    final db = await _database();
    if (db == null) return _prefs.aside(raw);
    await _run(
      db,
      'readwrite',
      (s) =>
          s.callMethod<JSObject>('put'.toJS, raw.toJS, '$_key.unreadable'.toJS),
    );
  });
}
