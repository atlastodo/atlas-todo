import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import 'session_vault.dart';

SessionVault createPlatformVault() => _WebCryptoVault();

/// SY-A-17: nothing to lock on the web.
Future<void> lockAppFolder() async {}

/// SY-A-17: values sealed with AES-GCM under a WebCrypto key the page cannot export, kept in
/// IndexedDB; the sealed values sit in localStorage. Someone who copies the browser profile's
/// storage gets ciphertext and a key no script can read out. Without IndexedDB or WebCrypto
/// (some private windows) values are held only while the page is open.
class _WebCryptoVault implements SessionVault {
  static const _dbName = 'atlas-vault';
  static const _storeName = 'keys';
  static const _keyId = 'session-key';
  static const _prefix = 'atlas.vault.';

  final _memory = <String, String>{};
  Future<JSObject?>? _key;

  JSObject? get _subtle => globalContext
      .getProperty<JSObject?>('crypto'.toJS)
      ?.getProperty<JSObject?>('subtle'.toJS);

  Future<JSAny?> _await(JSAny? p) => (p as JSPromise<JSAny?>).toDart;

  /// A request's result, or null when it fails.
  Future<JSAny?> _request(JSObject req) {
    final done = Completer<JSAny?>();
    req.setProperty(
      'onsuccess'.toJS,
      ((JSObject _) => done.complete(
        req.getProperty<JSAny?>('result'.toJS),
      )).toJS,
    );
    req.setProperty('onerror'.toJS, ((JSObject _) => done.complete()).toJS);
    return done.future;
  }

  Future<JSObject?> _db() async {
    final idb = globalContext.getProperty<JSObject?>('indexedDB'.toJS);
    if (idb == null) return null;
    final req = idb.callMethod<JSObject>('open'.toJS, _dbName.toJS, 1.toJS);
    req.setProperty(
      'onupgradeneeded'.toJS,
      ((JSObject _) {
        req
            .getProperty<JSObject>('result'.toJS)
            .callMethod<JSAny?>('createObjectStore'.toJS, _storeName.toJS);
      }).toJS,
    );
    return await _request(req) as JSObject?;
  }

  JSObject _store(JSObject db, String mode) => db
      .callMethod<JSObject>('transaction'.toJS, _storeName.toJS, mode.toJS)
      .callMethod<JSObject>('objectStore'.toJS, _storeName.toJS);

  /// Whether values outlive the page (the key could be read or made in time).
  @override
  Future<bool> get durable async => await _cryptoKey() != null;

  /// The vault's key: read from IndexedDB, or made (not extractable) and kept there. A browser
  /// whose IndexedDB does not answer within seconds gets none, so the app still starts.
  Future<JSObject?> _cryptoKey() {
    final cached = _key;
    if (cached != null) return cached;
    late final Future<JSObject?> pending;
    pending = _makeKey()
        .timeout(const Duration(seconds: 3), onTimeout: () => null)
        .then((k) {
          if (k == null && identical(_key, pending)) _key = null;
          return k;
        });
    return _key = pending;
  }

  Future<JSObject?> _makeKey() async {
    try {
      final subtle = _subtle, db = await _db();
      if (subtle == null || db == null) return null;
      final kept = await _request(
        _store(db, 'readonly').callMethod<JSObject>('get'.toJS, _keyId.toJS),
      );
      if (kept != null && kept.isA<JSObject>()) return kept as JSObject;
      final algo = JSObject()
        ..setProperty('name'.toJS, 'AES-GCM'.toJS)
        ..setProperty('length'.toJS, 256.toJS);
      final key = await _await(
        subtle.callMethod<JSAny?>(
          'generateKey'.toJS,
          algo,
          false.toJS,
          ['encrypt'.toJS, 'decrypt'.toJS].toJS,
        ),
      ) as JSObject;
      await _request(
        _store(
          db,
          'readwrite',
        ).callMethod<JSObject>('put'.toJS, key, _keyId.toJS),
      );
      return key;
    } catch (_) {
      return null;
    }
  }

  JSObject _gcm(Uint8List iv) => JSObject()
    ..setProperty('name'.toJS, 'AES-GCM'.toJS)
    ..setProperty('iv'.toJS, iv.toJS);

  @override
  Future<String?> read(String name) async {
    final key = await _cryptoKey();
    if (key == null) return _memory[name];
    final sealed = (await SharedPreferences.getInstance()).getString(
      '$_prefix$name',
    );
    if (sealed == null) return null;
    try {
      final bytes = base64.decode(sealed);
      final iv = Uint8List.sublistView(bytes, 0, 12);
      final ct = Uint8List.sublistView(bytes, 12);
      final plain = await _await(
        _subtle!.callMethod<JSAny?>('decrypt'.toJS, _gcm(iv), key, ct.toJS),
      ) as JSArrayBuffer;
      return utf8.decode(plain.toDart.asUint8List());
    } catch (_) {
      return null; // sealed under a key this browser no longer has
    }
  }

  @override
  Future<void> write(String name, String value) async {
    final key = await _cryptoKey();
    if (key == null) {
      _memory[name] = value;
      return;
    }
    // Filled in JS and read back: under dart2wasm `toJS` copies.
    final ivJs = Uint8List(12).toJS;
    globalContext
        .getProperty<JSObject>('crypto'.toJS)
        .callMethod<JSAny?>('getRandomValues'.toJS, ivJs);
    final iv = ivJs.toDart;
    final ct = await _await(
      _subtle!.callMethod<JSAny?>(
        'encrypt'.toJS,
        _gcm(iv),
        key,
        utf8.encode(value).toJS,
      ),
    ) as JSArrayBuffer;
    final sealed = Uint8List(12 + ct.toDart.lengthInBytes)
      ..setAll(0, iv)
      ..setAll(12, ct.toDart.asUint8List());
    await (await SharedPreferences.getInstance()).setString(
      '$_prefix$name',
      base64.encode(sealed),
    );
  }

  @override
  Future<void> delete(String name) async {
    _memory.remove(name);
    await (await SharedPreferences.getInstance()).remove('$_prefix$name');
  }
}
