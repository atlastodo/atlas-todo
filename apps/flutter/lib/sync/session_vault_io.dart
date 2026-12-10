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
/// keyring can't be used (a desktop without one), a file in the app's folder that only this user
/// can read.
class _SecureVault implements SessionVault {
  static const _storage = FlutterSecureStorage();
  bool _keyringFailed = false;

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
        if (v != null) return v;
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
  Future<void> write(String name, String value) async {
    if (!_keyringFailed) {
      try {
        await _storage.write(key: name, value: value);
        if (Platform.isLinux) await _deleteFile(name);
        return;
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
  }

  Future<void> _deleteFile(String name) async {
    try {
      final f = await _file(name);
      if (await f.exists()) await f.delete();
    } on Object {
      // No folder, so no file (tests).
    }
  }

  @override
  Future<void> delete(String name) async {
    if (!_keyringFailed) {
      try {
        await _storage.delete(key: name);
      } on Object {
        _keyringFailed = true;
      }
    }
    if (Platform.isLinux) await _deleteFile(name);
  }
}
