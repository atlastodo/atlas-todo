// SY-P: this platform's passkey authenticator: the browser's WebAuthn on the web, Android's
// Credential Manager on Android, none elsewhere (null).

import 'passkey_platform_stub.dart'
    if (dart.library.io) 'passkey_platform_io.dart'
    if (dart.library.js_interop) 'passkey_platform_web.dart';

import 'package:atlas_client/passkeys.dart';

PasskeyAuthenticator? platformPasskeyAuthenticator() =>
    createPlatformPasskeyAuthenticator();
