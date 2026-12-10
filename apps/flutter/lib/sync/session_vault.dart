// SY-A-17: where the session (tokens and opened keys) is kept: never in plain storage.

import 'session_vault_io.dart'
    if (dart.library.js_interop) 'session_vault_web.dart';

export 'session_vault_io.dart'
    if (dart.library.js_interop) 'session_vault_web.dart'
    show lockAppFolder;

/// Small secrets by name, in this platform's protected store.
abstract class SessionVault {
  Future<String?> read(String name);
  Future<void> write(String name, String value);
  Future<void> delete(String name);

  /// Whether what is written outlives the app (false: held in memory only).
  Future<bool> get durable;

  /// This platform's vault.
  factory SessionVault.platform() => createPlatformVault();
}
