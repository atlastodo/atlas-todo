import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'session_vault.dart';

SessionVault createPlatformVault() => _SecureVault();

/// SY-A-17: on Linux the app's folder (its data, the sync state, cached files) is readable only
/// by this user.
Future<void> lockAppFolder() async {
  if (!Platform.isLinux) return;
  try {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    await Process.run('chmod', ['700', dir.path]);
  } on Object {
    // No folder (tests) or no chmod: nothing to lock.
  }
}

/// SY-A-17: the Android Keystore, or the desktop's keyring (Secret Service) on Linux. Where the
/// keyring can't be used (a desktop without one, or one that drops writes), a file in the app's
/// folder that only this user can read.
class _SecureVault implements SessionVault {
  static const _storage = FlutterSecureStorage();
  // SY-A-17: flutter_secure_storage_linux packs values into a JSON object, turning inner quotes
  // into `\"`. Passwordless GNOME keyrings write secrets unescaped and read them with
  // g_key_file_get_string, which rejects `\"` and drops the secret. Base64 keeps only safe ASCII.
  static const _b64Prefix = 'b64:';
  bool _keyringFailed = false;

  /// Writes and deletes go one after another so parallel writes never race on `.part`.
  Future<void>? _queue;

  Future<T> _serial<T>(Future<T> Function() job) {
    final prev = _queue;
    final next = prev == null ? job() : prev.then((_) => job());
    late final Future<void> tail;
    tail = next.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (identical(_queue, tail)) _queue = null;
    });
    _queue = tail;
    return next;
  }

  static String _encode(String value) => Platform.isLinux
      ? '$_b64Prefix${base64.encode(utf8.encode(value))}'
      : value;

  static String? _decode(String raw) {
    if (Platform.isLinux && raw.startsWith(_b64Prefix)) {
      try {
        return utf8.decode(base64.decode(raw.substring(_b64Prefix.length)));
      } on Object {
        return null;
      }
    }
    return raw;
  }

  @override
  Future<bool> get durable async => true;

  Future<File> _file(String name) async {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return File('${dir.path}/vault-$name');
  }

  @override
  Future<String?> read(String name) async {
    if (!_keyringFailed) {
      try {
        final v = await _storage.read(key: name);
        if (v != null && v.isNotEmpty) {
          final decoded = _decode(v);
          if (decoded != null) return decoded;
        }
      } on Object {
        _keyringFailed = true;
      }
    }
    if (!Platform.isLinux) return null;
    try {
      final f = await _file(name);
      return await f.exists() ? await f.readAsString() : null;
    } on Object {
      return null; // no folder to hold one (tests)
    }
  }

  @override
  Future<void> write(String name, String value) => _serial(() async {
    final encoded = _encode(value);
    if (!_keyringFailed) {
      try {
        await _storage.write(key: name, value: encoded);
        if (!Platform.isLinux) return;
        // SY-A-17: verify the keyring kept what was written; some desktop keyrings silently drop
        // or mangle values without returning an error.
        if (await _storage.read(key: name) == encoded) {
          await _deleteFile(name);
          return;
        }
        _keyringFailed = true;
        try {
          await _storage.delete(key: name);
        } on Object {
          // Best effort so a stale keyring entry cannot shadow the fallback file.
        }
      } on Object {
        _keyringFailed = true;
        if (!Platform.isLinux) rethrow;
      }
    }
    final f = await _file(name);
    final tmp = File('${f.path}.part');
    await tmp.writeAsString('');
    await Process.run('chmod', ['600', tmp.path]);
    await tmp.writeAsString(value, flush: true);
    await tmp.rename(f.path);
  });

  Future<void> _deleteFile(String name) async {
    try {
      final f = await _file(name);
      if (await f.exists()) await f.delete();
    } on Object {
      // No folder, so no file (tests).
    }
  }

  @override
  Future<void> delete(String name) => _serial(() async {
    if (!_keyringFailed) {
      try {
        await _storage.delete(key: name);
      } on Object {
        _keyringFailed = true;
      }
    }
    if (Platform.isLinux) await _deleteFile(name);
  });
}
