// SY-T-1: personal API tokens against a running atlas-server, when one answers. The token
// crypto is core's, held to its vectors by its own tests.

import 'package:atlas_client/account.dart';
import 'package:atlas_client/api.dart';
import 'package:atlas_client/crypto/api_token.dart';
import 'package:atlas_client/crypto/bytes.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sync_server_test.dart' show serverUp, server;

void main() async {
  final up = await serverUp();
  test('a token made here lists, opens a session that unwraps the keys, and stops working once revoked', () async {
    final api = AtlasApi(server);
    final s = (await signUp(
      api,
      email: 'pat-${bytesToHex(randomBytes(4))}@example.test',
      password: 'correct horse battery staple',
    )).session;
    api.setTokens(s.accessToken, s.refreshToken);
    final p = generateApiToken();
    await api.createApiToken({
      'id': p.id,
      'name': 'n8n at home',
      'auth': deriveApiTokenKeys(p).auth,
      ...await wrapKeysForApiToken(
        p,
        s.userId,
        dek: s.dek,
        privateKey: s.privateKey,
      ),
    });
    expect(
      (await api.listApiTokens()).map((t) => t['name']),
      contains('n8n at home'),
    );
    final session = await AtlasApi(server)
        .openApiTokenSession(p.id, deriveApiTokenKeys(p).auth);
    final keys = await unwrapApiTokenKeys(p, s.userId, session);
    expect(keys.dek, s.dek);
    await api.revokeApiToken(p.id);
    expect(
      (await api.listApiTokens()).map((t) => t['id']),
      isNot(contains(p.id)),
    );
    await expectLater(
      AtlasApi(server).openApiTokenSession(p.id, deriveApiTokenKeys(p).auth),
      throwsA(isA<ApiError>()),
    );
  }, skip: up ? null : 'no atlas-server at $server');
}
