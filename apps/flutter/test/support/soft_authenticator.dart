// A software passkey for tests, after atlas-server's `auth::webauthn::soft`: P-256 (ES256) in plain
// BigInt arithmetic, "none" attestation, user verification, and a PRF (HMAC-SHA256 of the input
// under a per-credential secret, as a CTAP2 hmac-secret would give).

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:atlas_client/crypto/bytes.dart';
import 'package:atlas_client/crypto/hash.dart';
import 'package:atlas_client/crypto/passkey.dart';
import 'package:atlas_client/passkeys.dart';
import 'package:crypto/crypto.dart' as c;

final _p = BigInt.parse(
  'ffffffff00000001000000000000000000000000ffffffffffffffffffffffff',
  radix: 16,
);
final _n = BigInt.parse(
  'ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551',
  radix: 16,
);
final _a = _p - BigInt.from(3);
final _gx = BigInt.parse(
  '6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296',
  radix: 16,
);
final _gy = BigInt.parse(
  '4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5',
  radix: 16,
);

typedef _Pt = (BigInt, BigInt)?;

_Pt _add(_Pt p, _Pt q) {
  if (p == null) return q;
  if (q == null) return p;
  final (x1, y1) = p;
  final (x2, y2) = q;
  BigInt l;
  if (x1 == x2) {
    if ((y1 + y2) % _p == BigInt.zero) return null;
    l = (BigInt.from(3) * x1 * x1 + _a) * (BigInt.two * y1).modInverse(_p) % _p;
  } else {
    l = (y2 - y1) * ((x2 - x1) % _p).modInverse(_p) % _p;
  }
  final x3 = (l * l - x1 - x2) % _p;
  return (x3, (l * (x1 - x3) - y1) % _p);
}

_Pt _mul(BigInt k, _Pt p) {
  _Pt r;
  var q = p;
  while (k > BigInt.zero) {
    if (k.isOdd) r = _add(r, q);
    q = _add(q, q);
    k >>= 1;
  }
  return r;
}

BigInt _int(List<int> b) => BigInt.parse(bytesToHex(b), radix: 16);

Uint8List _bytes(BigInt v, [int len = 32]) {
  final h = v.toRadixString(16).padLeft(len * 2, '0');
  return hexToBytes(h);
}

BigInt _random() {
  final r = Random.secure();
  while (true) {
    final k = _int(List<int>.generate(32, (_) => r.nextInt(256)));
    if (k > BigInt.zero && k < _n) return k;
  }
}

List<int> _derInt(BigInt v) {
  var b = _bytes(v).toList();
  while (b.length > 1 && b[0] == 0 && b[1] < 0x80) {
    b = b.sublist(1);
  }
  if (b[0] >= 0x80) b = [0, ...b];
  return [0x02, b.length, ...b];
}

// ─── CBOR (just what attestation needs) ──────────────────────────────────────────────────────

List<int> _head(int major, int n) {
  if (n < 24) return [major << 5 | n];
  if (n < 256) return [major << 5 | 24, n];
  if (n < 65536) return [major << 5 | 25, n >> 8, n & 255];
  return [major << 5 | 26, n >> 24 & 255, n >> 16 & 255, n >> 8 & 255, n & 255];
}

List<int> cbor(Object v) => switch (v) {
  int i when i >= 0 => _head(0, i),
  int i => _head(1, -1 - i),
  Uint8List b => [..._head(2, b.length), ...b],
  String s => [..._head(3, utf8.encode(s).length), ...utf8.encode(s)],
  List l => [..._head(4, l.length), for (final e in l) ...cbor(e as Object)],
  Map m => [
    ..._head(5, m.length),
    for (final e in m.entries) ...[
      ...cbor(e.key as Object),
      ...cbor(e.value as Object),
    ],
  ],
  _ => throw ArgumentError('cbor: $v'),
};

class SoftAuthenticator implements PasskeyAuthenticator {
  SoftAuthenticator({required this.origin, this.prf = true});
  final String origin;

  /// Whether the authenticator has a PRF (hmac-secret).
  final bool prf;
  final _creds =
      <
        String,
        ({BigInt d, Uint8List userHandle, Uint8List prfSecret, String rpId})
      >{};
  int _count = 0;

  /// The credential ids made so far.
  Iterable<String> get credentialIds => _creds.keys;

  Uint8List _authData(String rpId, {Uint8List? credId, BigInt? d}) {
    final out = BytesBuilder()
      ..add(sha256(utf8.encode(rpId)))
      ..addByte(0x01 | 0x04 | (credId != null ? 0x40 : 0)) // UP, UV, AT
      ..add([
        _count >> 24 & 255,
        _count >> 16 & 255,
        _count >> 8 & 255,
        _count & 255,
      ]);
    if (credId != null) {
      final (x, y) = _mul(d!, (_gx, _gy))!;
      out
        ..add(Uint8List(16))
        ..add([credId.length >> 8, credId.length & 255])
        ..add(credId)
        ..add(cbor({1: 2, 3: -7, -1: 1, -2: _bytes(x), -3: _bytes(y)}));
    }
    return out.takeBytes();
  }

  String _clientData(String type, String challenge) => bytesToBase64Url(
    utf8.encode(
      jsonEncode({
        'type': type,
        'challenge': challenge,
        'origin': origin,
        'crossOrigin': false,
      }),
    ),
  );

  Uint8List? _prf(Uint8List secret, Map options, String credId) {
    if (!prf) return null;
    final ext = options['extensions'] is Map
        ? (options['extensions'] as Map)['prf']
        : null;
    if (ext is! Map) return null;
    final byCred = ext['evalByCredential'];
    final eval = byCred is Map && byCred[credId] is Map
        ? byCred[credId]
        : ext['eval'];
    final first = eval is Map ? eval['first'] : null;
    if (first is! String) return null;
    return Uint8List.fromList(
      c.Hmac(c.sha256, secret).convert(decodeBase64Url(first)).bytes,
    );
  }

  @override
  Future<PasskeyResult> create(Map options) async {
    final rpId = (options['rp'] as Map)['id'] as String;
    final credId = randomBytes(16);
    final d = _random();
    final id = bytesToBase64Url(credId);
    final user = decodeBase64Url((options['user'] as Map)['id'] as String);
    _creds[id] = (
      d: d,
      userHandle: user,
      prfSecret: randomBytes(32),
      rpId: rpId,
    );
    final att = cbor({
      'fmt': 'none',
      'attStmt': <Object, Object>{},
      'authData': _authData(rpId, credId: credId, d: d),
    });
    return (
      credential: <String, Object?>{
        'id': id,
        'rawId': id,
        'type': 'public-key',
        'response': {
          'clientDataJSON': _clientData(
            'webauthn.create',
            options['challenge'] as String,
          ),
          'attestationObject': bytesToBase64Url(att),
          'transports': ['internal', 'hybrid'],
        },
        'authenticatorAttachment': 'platform',
        'clientExtensionResults': {
          'prf': {'enabled': prf},
          'credProps': {'rk': true},
        },
      },
      prfOutput: null, // as most platforms: the PRF comes from an assertion
    );
  }

  @override
  Future<PasskeyResult> get(Map options) async {
    final rpId = options['rpId'] as String;
    final allowed = [
      for (final a in (options['allowCredentials'] as List? ?? const []))
        (a as Map)['id'] as String,
    ];
    final id = _creds.keys.firstWhere(
      (k) =>
          _creds[k]!.rpId == rpId &&
          (allowed.isEmpty || allowed.map(normalizeCredentialId).contains(k)),
      orElse: () => throw const NoPasskey(),
    );
    final cred = _creds[id]!;
    _count++;
    final authData = _authData(rpId);
    final clientData = _clientData(
      'webauthn.get',
      options['challenge'] as String,
    );
    final signed = [...authData, ...sha256(decodeBase64Url(clientData))];
    final z = _int(sha256(signed));
    BigInt r, s;
    do {
      final k = _random();
      r = _mul(k, (_gx, _gy))!.$1 % _n;
      s = k.modInverse(_n) * (z + r * cred.d) % _n;
    } while (r == BigInt.zero || s == BigInt.zero);
    final body = [..._derInt(r), ..._derInt(s)];
    final sig = [0x30, body.length, ...body];
    final out = _prf(cred.prfSecret, options, id);
    return (
      credential: <String, Object?>{
        'id': id,
        'rawId': id,
        'type': 'public-key',
        'response': {
          'clientDataJSON': clientData,
          'authenticatorData': bytesToBase64Url(authData),
          'signature': bytesToBase64Url(sig),
          'userHandle': bytesToBase64Url(cred.userHandle),
        },
        'authenticatorAttachment': 'platform',
        'clientExtensionResults': {
          if (out != null)
            'prf': {
              'results': {'first': bytesToBase64Url(out)},
            },
        },
      },
      prfOutput: out,
    );
  }
}
