import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import 'blob_cache.dart';

/// AT-*, DT-6: attachment files in the browser's IndexedDB, which holds far more than
/// localStorage and keeps them out of the space the app's data needs. Without IndexedDB (some
/// private windows) nothing is cached and files are fetched from the server when opened.
BlobCache createPlatformBlobCache() => _IdbBlobCache();

class _IdbBlobCache implements BlobCache {
  static const _dbName = 'atlas-blobs';
  static const _storeName = 'blobs';

  /// Where rc builds kept blobs, base64 in localStorage; moved here once.
  static const _oldPrefix = 'atlas.blob.';

  Future<JSObject?>? _db;

  /// A browser whose IndexedDB does not answer within seconds caches nothing.
  Future<JSObject?> _database() {
    final cached = _db;
    if (cached != null) return cached;
    late final Future<JSObject?> pending;
    pending = _open()
        .timeout(const Duration(seconds: 3), onTimeout: () => null)
        .then((db) async {
          if (db == null) {
            if (identical(_db, pending)) _db = null;
            return null;
          }
          await _moveOld(db);
          return db;
        });
    return _db = pending;
  }

  Future<JSObject?> _open() {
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
      if (!done.isCompleted) done.complete();
    }
    return done.future;
  }

  Future<JSAny?> _request(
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
        done.completeError(StateError('IndexedDB request failed'));
      }
    }

    req.setProperty('onerror'.toJS, fail.toJS);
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

  Future<JSAny?> _run(String mode, JSObject Function(JSObject store) op) async {
    final db = await _database();
    return db == null ? null : _request(db, mode, op);
  }

  Future<void> _moveOld(JSObject db) async {
    final sp = await SharedPreferences.getInstance();
    for (final key in sp.getKeys().where((k) => k.startsWith(_oldPrefix))) {
      final b64 = sp.getString(key);
      try {
        if (b64 != null) {
          await _request(
            db,
            'readwrite',
            (s) => s.callMethod<JSObject>(
              'put'.toJS,
              base64.decode(b64).toJS,
              key.substring(_oldPrefix.length).toJS,
            ),
          );
        }
        await sp.remove(key);
      } catch (_) {
        // Kept where it was; tried again next launch.
      }
    }
  }

  @override
  Future<void> put(String sha, Uint8List blob) async {
    await _run(
      'readwrite',
      (s) => s.callMethod<JSObject>('put'.toJS, blob.toJS, sha.toJS),
    );
  }

  @override
  Future<Uint8List?> get(String sha) async {
    final r = await _run(
      'readonly',
      (s) => s.callMethod<JSObject>('get'.toJS, sha.toJS),
    );
    return r != null && r.isA<JSUint8Array>()
        ? (r as JSUint8Array).toDart
        : null;
  }

  @override
  Future<void> remove(String sha) async {
    await _run(
      'readwrite',
      (s) => s.callMethod<JSObject>('delete'.toJS, sha.toJS),
    );
  }

  @override
  Future<void> clear() async {
    await _run('readwrite', (s) => s.callMethod<JSObject>('clear'.toJS));
  }
}
