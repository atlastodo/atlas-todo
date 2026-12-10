// SY-PK: passkeys. The slot crypto against core's vectors; then, against an atlas-server with
// passkeys on (WEBAUTHN_RP_ID=localhost; skipped otherwise), adding one with the password, signing
// in with it (its PRF opens the keys), renaming and removing it, with a software authenticator.

import 'dart:convert';
import 'dart:io';

import 'package:atlas_client/account.dart';
import 'package:atlas_client/api.dart';
import 'package:atlas_client/crypto/bytes.dart';
import 'package:atlas_client/crypto/passkey.dart';
import 'package:atlas_client/crypto/password.dart';
import 'package:atlas_client/passkeys.dart';
import 'package:atlas/sync/account_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/soft_authenticator.dart';
import 'sync_engine_test.dart' show emptyStore;
import 'sync_server_test.dart' show serverUp, server;

void main() async {
  final v = jsonDecode(
    File('test/vectors/core/passkey_vectors.json').readAsStringSync(),
  ) as Map;

  test(
    'SY-PK-1: the PRF input, slot names and slot keys match client-core',
    () async {
      expect(passkeyPrfInputBase64Url(), v['prf_input']);
      for (final c in (v['vectors'] as List).cast<Map>()) {
        final id = c['credential_id'] as String;
        expect(passkeySlot(id), c['slot'], reason: c['name'] as String);
        final key = derivePasskeySlotKey(
          hexToBytes(c['prf_output'] as String),
          id,
        );
        expect(bytesToHex(key), c['slot_key'], reason: c['name'] as String);
        final root = await unwrapRootKey(
          c['passkey_slot'] as Map,
          key,
          c['user_id'] as String,
          c['slot'] as String,
        );
        expect(bytesToHex(root), c['root_key']);
      }
      expect(
        normalizeCredentialId('Y3JlZC0xLWlkLWJ5dGVz=='),
        'Y3JlZC0xLWlkLWJ5dGVz',
      );
    },
  );

  test('SY-PK-1: a new passkey wraps the root key under its slot; the PRF output never leaves', () async {
    final auth = SoftAuthenticator(origin: 'http://localhost');
    final root = randomBytes(32);
    const userId = '01920000-0000-4000-8000-0000000000aa';
    final options = {
      'challenge': bytesToBase64Url(randomBytes(32)),
      'rp': {'id': 'localhost', 'name': 'Atlas'},
      'user': {
        'id': bytesToBase64Url(randomBytes(16)),
        'name': 'me',
        'displayName': 'me',
      },
      'extensions': {
        'prf': {
          'eval': {'first': passkeyPrfInputBase64Url()},
        },
      },
    };
    final made = await createPasskeySlot(
      auth,
      options,
      rootKey: root,
      userId: userId,
    );
    expect((made.credential['clientExtensionResults'] as Map)['prf'], {
      'enabled': true,
    });
    final got = await auth.get({
      'challenge': 'x',
      'rpId': 'localhost',
      'extensions': {
        'prf': {
          'eval': {'first': passkeyPrfInputBase64Url()},
        },
      },
    });
    final slot = {
      'credential_id': made.credential['rawId'],
      'encrypted_root_key': made.encryptedRootKey,
    };
    expect(await openPasskeySlot(slot, got.prfOutput!, userId), root);
    final sent = withoutPrfOutput(got.credential, registration: false);
    expect((sent['clientExtensionResults'] as Map).containsKey('prf'), isFalse);

    final noPrf = SoftAuthenticator(origin: 'http://localhost', prf: false);
    await expectLater(
      createPasskeySlot(noPrf, options, rootKey: root, userId: userId),
      throwsA(isA<PasskeyPrfUnsupported>()),
    );
  });

  final up = await serverUp();
  var passkeysOn = false;
  if (up) {
    try {
      await AtlasApi(server).passkeyLoginOptions();
      passkeysOn = true;
    } on ApiError {
      passkeysOn = false;
    }
  }
  final skip = !up
      ? 'no atlas-server at $server'
      : (passkeysOn
            ? null
            : 'the server at $server has passkeys off (WEBAUTHN_RP_ID)');
  const pw = 'correct horse battery staple';

  test(
    'SY-PK-1…3: add a passkey with the password, sign in with it, rename and remove it',
    () async {
      final email = 'passkey-${bytesToHex(randomBytes(4))}@example.test';
      final r = await signUp(AtlasApi(server), email: email, password: pw);
      final api = AtlasApi(server)
        ..setTokens(r.session.accessToken, r.session.refreshToken);
      final auth = SoftAuthenticator(origin: 'http://localhost');
      await expectLater(
        proveWithPassword(api, r.session, 'wrong password'),
        throwsA(isA<WrongPassword>()),
      );
      final view = await addPasskey(
        api,
        r.session,
        auth,
        await proveWithPassword(api, r.session, pw),
        name: 'Test key',
      );
      final list = await api.listPasskeys();
      expect(list, hasLength(1));
      expect(list.single['name'], 'Test key');

      // Discoverable, and by email: either way the passkey's PRF opens the same keys.
      for (final byEmail in [null, email]) {
        final s = await signInWithPasskey(
          AtlasApi(server),
          auth,
          email: byEmail,
          deviceName: 'Passkey device',
        );
        expect(s.userId, r.session.userId);
        expect(s.dek, r.session.dek);
        expect(s.privateKey, r.session.privateKey);
      }

      await api.renamePasskey(view['id'] as String, 'Renamed');
      expect((await api.listPasskeys()).single['name'], 'Renamed');
      await expectLater(
        api.removePasskey(view['id'] as String, {'current_password': 'nope'}),
        throwsA(isA<ApiError>()),
      );
      await removePasskey(
        api,
        view['id'] as String,
        await proveWithPassword(api, r.session, pw),
      );
      expect(await api.listPasskeys(), isEmpty);
      await expectLater(
        signInWithPasskey(AtlasApi(server), auth),
        throwsA(anything),
      );
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'SY-PK-1/2 through the app: add a passkey in Settings, then sign in with it on another device',
    () async {
      SharedPreferences.setMockInitialValues({});
      final auth = SoftAuthenticator(origin: 'http://localhost');
      final first = AccountController(emptyStore())..passkeys = auth;
      await first.setServer(server);
      final email = 'passkey-app-${bytesToHex(randomBytes(4))}@example.test';
      first.store.addTask(title: 'Kept in the account');
      await first.signUp(email: email, password: pw);
      await first.syncNow();
      await first.addPasskey(password: pw, name: 'Laptop');
      expect((await first.listPasskeys()).single['name'], 'Laptop');

      final second = AccountController(emptyStore())..passkeys = auth;
      await second.setServer(server);
      await second.signInWithPasskey();
      await second.syncNow();
      expect(second.session!.userId, first.session!.userId);
      expect(
        {for (final t in second.store.tasks) t.title},
        {'Kept in the account'},
      );
      await first.signOut();
      await second.signOut();
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'SY-PK-4/5: a passkey-only account: sign up, sign in elsewhere, confirm with the passkey, recover',
    () async {
      SharedPreferences.setMockInitialValues({});
      final auth = SoftAuthenticator(origin: 'http://localhost');
      final a = AccountController(emptyStore())..passkeys = auth;
      await a.setServer(server);
      final email = 'passkey-only-${bytesToHex(randomBytes(4))}@example.test';
      await a.signUpWithPasskey(email: email, passkeyName: 'Phone');
      final phrase = a.recoveryPhrase!;
      expect(await a.hasPassword(), isFalse);
      expect((await a.listPasskeys()).single['name'], 'Phone');
      await expectLater(
        signIn(AtlasApi(server), email: email, password: 'anything at all'),
        throwsA(anything),
      );

      final b = AccountController(emptyStore())..passkeys = auth;
      await b.setServer(server);
      await b.signInWithPasskey(email: email);
      expect(b.session!.dek, a.session!.dek);

      // The passkey stands in for the password: a second passkey, a new phrase.
      final other = SoftAuthenticator(origin: 'http://localhost');
      a.passkeys = auth;
      await acctAddWithPasskeyProof(a, other);
      expect(await a.listPasskeys(), hasLength(2));
      await a.replaceRecoveryPhrase();
      expect(a.recoveryPhrase, isNot(phrase));
      final dek = a.session!.dek, newPhrase = a.recoveryPhrase!;
      await a.signOut();
      await b.signOut();
      final rec = await recoverAccount(
        AtlasApi(server),
        email: email,
        phrase: newPhrase,
        newPassword: 'a password again',
      );
      expect(rec.dek, dek);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'SY-PK-5: a password account with a passkey can drop its password, and is refused without one',
    () async {
      SharedPreferences.setMockInitialValues({});
      final auth = SoftAuthenticator(origin: 'http://localhost');
      final a = AccountController(emptyStore())..passkeys = auth;
      await a.setServer(server);
      await a.signUp(
        email: 'drop-pw-${bytesToHex(randomBytes(4))}@example.test',
        password: pw,
      );
      await expectLater(
        a.removePassword(password: pw),
        throwsA(isA<ApiError>()),
        reason: 'no passkey yet: the last way in',
      );
      await a.addPasskey(password: pw, name: 'Key');
      await a.removePassword(password: pw);
      expect(await a.hasPassword(), isFalse);
      await a.deleteAccount(); // confirmed with the passkey
      expect(a.signedIn, isFalse);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

/// Adds [other] as a second passkey, the proof given by the account's first passkey.
Future<void> acctAddWithPasskeyProof(
  AccountController a,
  SoftAuthenticator other,
) async {
  final first = a.passkeys!;
  // The proof comes from the passkey already registered; the new one is created by [other].
  a.passkeys = _Split(proof: first, maker: other);
  await a.addPasskey(name: 'Second');
  a.passkeys = first;
}

class _Split implements PasskeyAuthenticator {
  _Split({required this.proof, required this.maker});
  final PasskeyAuthenticator proof;
  final SoftAuthenticator maker;
  @override
  Future<PasskeyResult> create(Map options) => maker.create(options);
  @override
  Future<PasskeyResult> get(Map options) {
    final allowed = options['allowCredentials'];
    // The PRF check of a just-created passkey names it; anything else is the proof.
    if (allowed is List &&
        allowed.length == 1 &&
        maker.credentialIds.contains(
          normalizeCredentialId((allowed.single as Map)['id'] as String),
        )) {
      return maker.get(options);
    }
    return proof.get(options);
  }
}
