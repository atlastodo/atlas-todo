import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:atlas_client/passkeys.dart';

/// Android's Credential Manager over the `atlas/passkeys` channel (MainActivity.kt).
PasskeyAuthenticator? createPlatformPasskeyAuthenticator() =>
    Platform.isAndroid ? const _CredentialManager() : null;

class _CredentialManager implements PasskeyAuthenticator {
  const _CredentialManager();
  static const _channel = MethodChannel('atlas/passkeys');

  Future<PasskeyResult> _call(String method, Map options) async {
    final String? raw;
    try {
      raw = await _channel.invokeMethod<String>(method, jsonEncode(options));
    } on PlatformException catch (e) {
      if (e.code == 'cancelled') throw const PasskeyCancelled();
      if (e.code == 'no_passkey') throw const NoPasskey();
      rethrow;
    }
    final credential = (jsonDecode(raw!) as Map).cast<String, Object?>();
    credential['clientExtensionResults'] ??= <String, Object?>{};
    return (credential: credential, prfOutput: prfOutputOf(credential));
  }

  @override
  Future<PasskeyResult> create(Map options) => _call('create', options);

  @override
  Future<PasskeyResult> get(Map options) => _call('get', options);
}
