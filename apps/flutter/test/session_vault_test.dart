// SY-A-17: the session lives in the vault, never in plain storage; a plain copy from an earlier
// build moves in at launch.

import 'dart:convert';

import 'package:atlas/sync/account_controller.dart';
import 'package:atlas/sync/state_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sidebar_polish_test.dart' show fakeSession;
import 'sync_engine_test.dart' show emptyStore;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const key = 'atlas.account.v1';
  const vault = FlutterSecureStorage();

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
    expect(await vault.read(key: key), session);

    await account.signOut(serverToo: false);
    expect(await vault.read(key: key), isNull);
    account.dispose();
  });

  test('SY-A-17: a session in the vault opens the app signed in', () async {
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
}
