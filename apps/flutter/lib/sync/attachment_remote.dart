// AT-2, AT-4: the signed-in side of attachments: the server's blob store, and the scope keys that
// wrap and unwrap each file's key (after client-core's scope.ts `unwrapWithAnyKey`).

import 'dart:typed_data';

import '../core/attachments.dart';
import '../data/attachments.dart';

import 'package:atlas_client/api.dart';
import 'package:atlas_client/crypto/field.dart';
import 'package:atlas_client/crypto/keys.dart';
import 'package:atlas_client/crypto/primitives.dart';
import 'package:atlas_client/engine.dart';
import 'package:atlas_client/wire.dart';

class SyncAttachmentRemote implements AttachmentRemote {
  SyncAttachmentRemote(this.api, this.keyring, this.engine);
  final AtlasApi api;
  final Keyring keyring;
  final SyncEngine engine;

  @override
  Future<void> putBlob(String sha, Uint8List blob) => api.putBlob(sha, blob);

  @override
  Future<Uint8List> getBlob(String sha) => api.getBlob(sha);

  ScopeKey _taskKey(String taskId) =>
      engine.keyForEntity('task', taskId) ??
      ScopeKey(keyring.dek, dekKeyId, const KeyScope.personal());

  ScopeKey? _scopeKeyForProject(String? projectId) {
    if (projectId != null && engine.isShared(projectId)) {
      final k = keyring.canonicalProjectKey(projectId);
      return k == null
          ? null
          : ScopeKey(k.key, k.keyId, KeyScope.project(projectId));
    }
    return ScopeKey(keyring.dek, dekKeyId, const KeyScope.personal());
  }

  @override
  String? targetKeyId(Attachment a, String? projectId) =>
      _scopeKeyForProject(projectId)?.keyId;

  @override
  Future<Map<String, Object?>?> wrap(
    Uint8List aek,
    Attachment a, {
    String? projectId,
  }) async {
    final k = _scopeKeyForProject(projectId);
    if (k == null) return null;
    return wrapAttachmentKey(aek, k.key, k.keyId, k.scope, a.id);
  }

  @override
  Future<Uint8List?> unwrap(Attachment a) async {
    final w = a.wrappedKey;
    if (w == null) return null;
    if (w['v'] == 2 && w['kid'] is String) {
      final kid = w['kid'] as String;
      final candidates = <ScopeKey>[
        if (kid == dekKeyId)
          ScopeKey(keyring.dek, dekKeyId, const KeyScope.personal()),
        for (final (pid, id, key) in keyring.projectKeys)
          if (id == kid) ScopeKey(key, id, KeyScope.project(pid)),
      ];
      for (final k in candidates) {
        try {
          return await unwrapAttachmentKey(w, k.key, k.scope, a.id);
        } on CryptoFailure {
          continue;
        }
      }
      return null;
    }
    // An older unbound wrap ({iv, ct}): the task's key first, then every held key.
    final payload = EncryptedPayload.fromJson(w);
    for (final key in [
      _taskKey(a.taskId).key,
      keyring.dek,
      for (final (_, _, k) in keyring.projectKeys) k,
    ]) {
      try {
        return await unwrapKey(payload, key);
      } on CryptoFailure {
        continue;
      }
    }
    return null;
  }
}
