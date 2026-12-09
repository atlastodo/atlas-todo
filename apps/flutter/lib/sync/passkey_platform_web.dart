import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:atlas_client/crypto/passkey.dart';
import 'package:atlas_client/passkeys.dart';

PasskeyAuthenticator? createPlatformPasskeyAuthenticator() {
  final lib = globalContext.getProperty<JSObject?>('atlasPasskeys'.toJS);
  if (lib == null || !(lib.callMethod<JSBoolean>('supported'.toJS)).toDart) {
    return null;
  }
  return _WebAuthn(lib);
}

class _WebAuthn implements PasskeyAuthenticator {
  _WebAuthn(this.lib);
  final JSObject lib;

  Future<PasskeyResult> _call(String method, Map options) async {
    final String raw;
    try {
      raw =
          (await lib
                  .callMethod<JSPromise<JSString>>(
                    method.toJS,
                    jsonEncode(options).toJS,
                  )
                  .toDart)
              .toDart;
    } on Object catch (e) {
      final s = '$e';
      if (s.contains('NotAllowedError') || s.contains('AbortError')) {
        throw const PasskeyCancelled();
      }
      rethrow;
    }
    final j = jsonDecode(raw) as Map;
    final prf = j['prfOutput'];
    return (
      credential: (j['credential'] as Map).cast<String, Object?>(),
      prfOutput: prf is String ? decodeBase64Url(prf) : null,
    );
  }

  @override
  Future<PasskeyResult> create(Map options) => _call('create', options);

  @override
  Future<PasskeyResult> get(Map options) => _call('get', options);
}
