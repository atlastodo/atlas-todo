// SY-A-17: the session lives in the vault, never in plain storage; a plain copy from an earlier
// build moves in at launch; on Linux, values are base64-encoded for plaintext keyrings and fall
// back to a user-only file if the keyring drops or mangles a write.

import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:atlas/sync/account_controller.dart';
import 'package:atlas/sync/state_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sidebar_polish_test.dart' show fakeSession;
import 'sync_engine_test.dart' show emptyStore;

/// A mock keyring backing map that silently drops every write (returns null on read).
class _DroppingMap extends MapBase<String, String> {
  @override
  String? operator [](Object? key) => null;
  @override
  void operator []=(String key, String value) {}
  @override
  void clear() {}
  @override
  Iterable<String> get keys => const [];
  @override
  String? remove(Object? key) => null;
}

/// A mock keyring backing map that keeps a stale value instead of updating it, while still
/// honouring deletes.
class _StaleMap extends MapBase<String, String> {
  _StaleMap(this._inner);
  final Map<String, String> _inner;

  @override
  String? operator [](Object? key) => _inner[key];
  @override
  void operator []=(String key, String value) {
    // Ignores writes, leaving any existing stale value in place.
  }
  @override
  void clear() => _inner.clear();
  @override
  Iterable<String> get keys => _inner.keys;
  @override
  String? remove(Object? key) => _inner.remove(key);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const key = 'atlas.account.v1';
  const vault = FlutterSecureStorage();
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');

  test('SY-A-17: a session in plain storage moves into the vault at launch; signing out removes it', () async {
    final session = jsonEncode(fakeSession().toJson());
    SharedPreferences.setMockInitialValues({key: session});
    FlutterSecureStorage.setMockInitialValues({});
    final account = AccountController(emptyStore())
      ..stateStore = const PrefsStateStore();
    await account.load();
    expect(account.signedIn, isTrue);
    expect(
      (await SharedPreferences.getInstance()).getString(key),
      isNull,
      reason: 'the plain copy is gone',
    );
    final stored = await vault.read(key: key);
    expect(stored, isNotNull);
    if (Platform.isLinux) {
      expect(stored, startsWith('b64:'));
      expect(stored, isNot(contains('"')));
      expect(stored, isNot(contains(r'\')));
      expect(stored, isNot(contains('\n')));
      expect(utf8.decode(base64.decode(stored!.substring(4))), session);
    } else {
      expect(stored, session);
    }

    await account.signOut(serverToo: false);
    expect(await vault.read(key: key), isNull);
    account.dispose();
  });

  test('SY-A-17: an unencoded session already in the vault still opens the app signed in', () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      key: jsonEncode(fakeSession().toJson()),
    });
    final account = AccountController(emptyStore())
      ..stateStore = const PrefsStateStore();
    await account.load();
    expect(account.signedIn, isTrue);
    expect(
      (await SharedPreferences.getInstance()).getKeys(),
      isNot(contains(key)),
    );
    account.dispose();
  });

  test('SY-A-17: on Linux, a keyring that silently drops writes falls back to the 0600 vault file', () async {
    final dir = await Directory.systemTemp.createTemp('atlas-vault-test-');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathChannel, (call) async {
      if (call.method == 'getApplicationSupportDirectory') return dir.path;
      return null;
    });
    addTearDown(() async {
      messenger.setMockMethodCallHandler(pathChannel, null);
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    final session = jsonEncode(fakeSession().toJson());
    SharedPreferences.setMockInitialValues({key: session});
    FlutterSecureStorage.setMockInitialValues(_DroppingMap());

    final first = AccountController(emptyStore())
      ..stateStore = const PrefsStateStore();
    await first.load();
    expect(first.signedIn, isTrue);
    first.dispose();

    final fallback = File('${dir.path}/vault-$key');
    expect(await fallback.exists(), isTrue);
    expect((await fallback.stat()).mode & 0x1ff, 0x180); // 0600

    // A later launch against the same broken keyring reads the fallback file and stays signed in.
    final second = AccountController(emptyStore())
      ..stateStore = const PrefsStateStore();
    await second.load();
    expect(second.signedIn, isTrue);
    expect(second.session!.userId, fakeSession().userId);

    await second.signOut(serverToo: false);
    expect(await fallback.exists(), isFalse);
    second.dispose();
  }, skip: !Platform.isLinux);

  test('SY-A-17: on Linux, a stale keyring entry is cleared when write verification falls back to file', () async {
    final dir = await Directory.systemTemp.createTemp('atlas-vault-test-');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathChannel, (call) async {
      if (call.method == 'getApplicationSupportDirectory') return dir.path;
      return null;
    });
    addTearDown(() async {
      messenger.setMockMethodCallHandler(pathChannel, null);
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    final stale = Map<String, String>.from({key: 'stale-entry'});
    FlutterSecureStorage.setMockInitialValues(_StaleMap(stale));
    SharedPreferences.setMockInitialValues({});

    final fresh = AccountController(emptyStore())
      ..stateStore = const PrefsStateStore();
    final session = jsonEncode(fakeSession().toJson());
    await fresh.vault.write(key, session);
    expect(stale.containsKey(key), isFalse);
    fresh.dispose();

    final later = AccountController(emptyStore())
      ..stateStore = const PrefsStateStore();
    await later.load();
    expect(later.signedIn, isTrue);
    expect(later.session!.userId, fakeSession().userId);
    later.dispose();
  }, skip: !Platform.isLinux);
}
