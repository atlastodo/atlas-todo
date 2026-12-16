// End to end against a running atlas-server (`devenv up`, http://127.0.0.1:8787; another with
// ATLAS_TEST_SERVER). Skipped when none answers, unless ATLAS_TEST_SERVER names it. Spec: spec/sync.md SY-A-*, SY-W-*.

import 'dart:io';

import 'package:atlas_client/account.dart';
import 'package:atlas_client/api.dart';
import 'package:atlas_client/crypto/bytes.dart';
import 'package:atlas_client/crypto/pq.dart';
import 'package:atlas_client/hlc.dart';
import 'package:atlas_client/policy.dart';
import 'package:atlas_client/wire.dart';
import 'package:atlas_client/crypto/field.dart';
import 'package:atlas_client/crypto/keys.dart';
import 'package:atlas_client/crypto/password.dart';
import 'package:flutter_test/flutter_test.dart';

final server =
    Platform.environment['ATLAS_TEST_SERVER'] ?? 'http://127.0.0.1:8787';

Future<bool> serverUp() async {
  try {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    final res = await (await c.getUrl(Uri.parse('$server/health'))).close();
    c.close();
    return res.statusCode == 200;
  } catch (_) {
    // A server that was named must be there: CI's runs must not pass by skipping.
    if (Platform.environment.containsKey('ATLAS_TEST_SERVER')) rethrow;
    return false;
  }
}

String uuid() {
  final b = randomBytes(16);
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = bytesToHex(b);
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

void main() async {
  final up = await serverUp();
  final skip = up ? null : 'no atlas-server at $server';
  final email = 'flutter-${bytesToHex(randomBytes(4))}@example.test';
  const password = 'correct horse battery staple';
  final codec = WireCodec(FieldPolicy());

  test(
    'signs up, pushes sealed ops, pulls them back, and signs in again',
    () async {
      final api = AtlasApi(server);
      final signup = await signUp(
        api,
        email: email,
        password: password,
        displayName: 'Flutter',
      );
      expect(signup.recoveryPhrase.split(' '), hasLength(24));
      final s = signup.session;
      expect(s.email, email);

      final ring = s.keyring();
      final clock = HlcClock(s.deviceId);
      final taskId = uuid();
      final personal = ScopeKey(ring.dek, dekKeyId, const KeyScope.personal());
      Operation set(String field, Object? value) => Operation.set(
        id: uuid(),
        entity: 'task',
        entityId: taskId,
        field: field,
        value: value,
        ts: clock.now(DateTime.now().millisecondsSinceEpoch),
      );
      final ops = [
        set('title', 'Buy milk'),
        set('priority', 2),
        set('created_at', 1700000000000),
      ];
      final wire = [for (final o in ops) await codec.encode(o, personal, ring)];
      expect(wire.first['entity'], 'todo.sealed');
      expect(isFieldTag(wire.first['field'] as String), isTrue);
      final pushed = await api.push(wire);
      expect(pushed['applied'], 3);

      final pulled = await api.pull(0);
      final report = DecodeReport();
      final decoded = await codec.decode(
        pulled['operations'] as List,
        ring,
        report: report,
      );
      final fields = {
        for (final o in decoded.where((o) => o.entityId == taskId))
          o.field: o.value,
      };
      expect(fields, {
        'title': 'Buy milk',
        'priority': 2,
        'created_at': 1700000000000,
      });
      expect(report.locked, isEmpty);
      expect(pulled['cursor'], isA<int>());

      // Another device signs in with the password and opens the same keys.
      final api2 = AtlasApi(server);
      final s2 = await signIn(api2, email: email, password: password);
      expect(s2.dek, s.dek);
      expect(s2.privateKey, s.privateKey);
      expect(s2.signingKey, s.signingKey);
      expect(s2.deviceId, isNot(s.deviceId));
      final snap = await api2.snapshot();
      final fromSnap = await codec.decode(
        snap['operations'] as List,
        s2.keyring(),
      );
      expect(
        fromSnap
            .where((o) => o.entityId == taskId && o.field == 'title')
            .single
            .value,
        'Buy milk',
      );

      await expectLater(
        signIn(AtlasApi(server), email: email, password: 'wrong password'),
        throwsA(isA<ApiError>()),
      );
      await api.logout();
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'SY-A-6: recovers the account with the phrase; the keys survive and the old password stops',
    () async {
      final mail = 'recover-${bytesToHex(randomBytes(4))}@example.test';
      final up = await signUp(
        AtlasApi(server),
        email: mail,
        password: 'first password',
      );
      await expectLater(
        recoverAccount(
          AtlasApi(server),
          email: mail,
          phrase: generateRecoveryPhrase(),
          newPassword: 'x' * 10,
        ),
        throwsA(isA<RecoveryPhraseMismatch>()),
      );
      final s = await recoverAccount(
        AtlasApi(server),
        email: mail,
        phrase: up.recoveryPhrase,
        newPassword: 'second password',
      );
      expect(s.dek, up.session.dek);
      expect(s.privateKey, up.session.privateKey);
      await expectLater(
        signIn(AtlasApi(server), email: mail, password: 'first password'),
        throwsA(isA<ApiError>()),
      );
      final again = await signIn(
        AtlasApi(server),
        email: mail,
        password: 'second password',
      );
      expect(again.dek, up.session.dek);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'SY-A-7: changes the password; the keys survive',
    () async {
      final mail = 'change-${bytesToHex(randomBytes(4))}@example.test';
      final api = AtlasApi(server);
      final up = await signUp(api, email: mail, password: 'old password');
      await expectLater(
        changePassword(
          api,
          up.session,
          current: 'not it',
          next: 'new password',
        ),
        throwsA(isA<ApiError>()),
      );
      await changePassword(
        api,
        up.session,
        current: 'old password',
        next: 'new password',
      );
      await expectLater(
        signIn(AtlasApi(server), email: mail, password: 'old password'),
        throwsA(isA<ApiError>()),
      );
      final s = await signIn(
        AtlasApi(server),
        email: mail,
        password: 'new password',
      );
      expect(s.dek, up.session.dek);
      expect(s.signingKey, up.session.signingKey);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'SY-Q: signup publishes the post-quantum keys and recovery answers an X-Wing challenge',
    () async {
      final mail = 'pq-${bytesToHex(randomBytes(4))}@example.test';
      final api = AtlasApi(server);
      final up = await signUp(api, email: mail, password: 'pq password');
      final pq = await derivePqIdentity(up.session.dek);
      final published = await api.getPqIdentity();
      expect(published['kem_public_key'], pq.kemPublicKey);
      expect(published['pq_signing_public_key'], pq.signingPublicKey);
      // Signing in finds them published; another key set is refused.
      expect(
        await ensurePqIdentity(api, published, up.session.dek),
        PqIdentityState.published,
      );
      final other = await derivePqIdentity(randomBytes(32));
      await expectLater(
        api.putPqIdentity(other.kemPublicKey, other.signingPublicKey),
        throwsA(isA<ApiError>()),
      );
      expect(
        await ensurePqIdentity(api, const {}, randomBytes(32)),
        PqIdentityState.mismatch,
      );
      // The phrase's X-Wing key gets a version 3 challenge, which the phrase answers.
      final rec = await AtlasApi(server).getRecoveryKeys(mail);
      expect(rec['recovery_key_version'], 3);
      final s = await recoverAccount(
        AtlasApi(server),
        email: mail,
        phrase: up.recoveryPhrase,
        newPassword: 'pq password 2',
      );
      expect(s.dek, up.session.dek);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
