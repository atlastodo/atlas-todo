// AT-1…4: sealing, keeping, opening and releasing task attachments (after client-core's
// attachments.ts and the mobile app's useAttachments.ts). The pure model is core/attachments.dart.

import 'dart:convert';
import 'dart:typed_data';

import '../core/attachments.dart';

import 'package:atlas_client/api.dart' show ApiError, NetworkError;
import 'package:atlas_client/crypto/blob.dart';
import 'package:atlas_client/crypto/bytes.dart';
import 'package:atlas_client/crypto/hash.dart';
import 'package:atlas_client/crypto/primitives.dart';

import 'blob_cache.dart';
import 'models.dart';
import 'store.dart';

class AttachmentTooLarge implements Exception {
  const AttachmentTooLarge(this.maxBytes);
  final int maxBytes;
}

/// The file is not on this device and cannot be fetched (signed out, or no longer on the server).
class AttachmentUnavailable implements Exception {
  const AttachmentUnavailable(this.reason);
  final String reason;
}

/// What a signed-in account offers: the server's blob store and the scope keys.
abstract class AttachmentRemote {
  Future<void> putBlob(String sha, Uint8List blob);
  Future<Uint8List> getBlob(String sha);

  /// The key id [a] should be wrapped under for its task's current [projectId], or null when
  /// that scope's key is not held yet.
  String? targetKeyId(Attachment a, String? projectId);

  /// [aek] wrapped for [a] under the key of its task's [projectId]; null when that key is missing.
  Future<Map<String, Object?>?> wrap(
    Uint8List aek,
    Attachment a, {
    String? projectId,
  });

  /// [a]'s AEK from its `wrapped_key`; null when no held key opens it.
  Future<Uint8List?> unwrap(Attachment a);
}

Future<Map<String, Object?>> encryptAttachmentMeta(
  List<int> aek,
  AttachmentMeta meta,
) async {
  final enc = await encryptAesGcm(aek, utf8Bytes(jsonEncode(meta.toJson())));
  return {'__aenc': 1, 'iv': enc.iv, 'ct': enc.ct};
}

Future<AttachmentMeta> decryptAttachmentMeta(List<int> aek, Map meta) async {
  if (meta['__aenc'] != 1) {
    throw const BlobIntegrityError('not an attachment meta payload');
  }
  final plain = await decryptAesGcm(
    aek,
    EncryptedPayload(iv: meta['iv'] as String, ct: meta['ct'] as String),
  );
  return AttachmentMeta.fromJson(jsonDecode(utf8String(plain)) as Map);
}

class AttachmentService {
  AttachmentService(this.cache);
  final BlobCache cache;

  /// Set while signed in.
  AttachmentRemote? remote;

  /// The server's cap on one blob.
  int maxBlobBytes = defaultMaxBlobBytes;

  final _keys = <String, Uint8List>{};
  final _meta = <String, AttachmentMeta>{};
  final _refused = <String>{};

  /// Drops in-memory decrypted keys, metadata and refusal flags (sign-out / forget account data).
  void clearMemory() {
    _keys.clear();
    _meta.clear();
    _refused.clear();
  }

  /// Whether the server refused [a]'s blob (it stays on this device).
  bool refused(Attachment a) => _refused.contains(a.id);

  int get maxFileBytes => maxPlainSize(maxBlobBytes);

  /// AT-1: seals [bytes] under a fresh key, keeps the blob here and adds the attachment to [task].
  Future<Attachment> add(
    AppStore store,
    Task task,
    String filename,
    List<int> bytes, {
    String? mime,
    int? width,
    int? height,
  }) async {
    if (sealedBlobSize(bytes.length) > maxBlobBytes) {
      throw AttachmentTooLarge(maxFileBytes);
    }
    final aek = randomBytes(32);
    final blob = await sealBlob(aek, bytes);
    final sha = bytesToHex(sha256(blob));
    final meta = AttachmentMeta(
      filename: filename,
      mime: mime ?? mimeOfName(filename),
      plainSha: bytesToHex(sha256(bytes)),
      width: width,
      height: height,
    );
    await cache.put(sha, blob);
    final a = Attachment(
      id: store.newId(),
      taskId: task.id,
      blobSha: sha,
      blobSize: blob.length,
      meta: await encryptAttachmentMeta(aek, meta),
      createdAt: store.now,
      localKey: bytesToBase64(aek),
    );
    _keys[a.id] = aek;
    _meta[a.id] = meta;
    store.addAttachment(a);
    return a;
  }

  Future<Uint8List?> keyOf(Attachment a) async {
    final k = _keys[a.id];
    if (k != null) return k;
    final local = a.localKey;
    if (local != null) return _keys[a.id] = base64ToBytes(local);
    if (a.wrappedKey == null || remote == null) return null;
    try {
      final key = await remote!.unwrap(a);
      if (key != null) _keys[a.id] = key;
      return key;
    } on Object {
      return null;
    }
  }

  /// The opened metadata, when it is at hand already.
  AttachmentMeta? cachedMeta(Attachment a) => _meta[a.id];

  /// AT-2: the opened metadata; null when no held key opens it (a generic row then).
  Future<AttachmentMeta?> metaOf(Attachment a) async {
    final m = _meta[a.id];
    if (m != null) return m;
    final key = await keyOf(a);
    if (key == null) return null;
    try {
      return _meta[a.id] = await decryptAttachmentMeta(key, a.meta);
    } on Object {
      return null;
    }
  }

  /// AT-4: the file's bytes, from here or fetched (and then kept), verified against both shas.
  Future<Uint8List> load(Attachment a) async {
    final key = await keyOf(a);
    if (key == null) {
      throw const AttachmentUnavailable('no key opens this attachment');
    }
    var blob = await cache.get(a.blobSha);
    final fetched = blob == null;
    if (blob == null) {
      final r = remote;
      if (r == null) {
        throw const AttachmentUnavailable('the file is not on this device');
      }
      blob = await r.getBlob(a.blobSha);
    }
    if (bytesToHex(sha256(blob)) != a.blobSha.toLowerCase()) {
      throw BlobIntegrityError(
        'the blob does not hash to its address ${a.blobSha}',
      );
    }
    final meta = await metaOf(a);
    final plain = await openBlob(key, blob, expectedPlainSha: meta?.plainSha);
    if (fetched) {
      try {
        await cache.put(a.blobSha, blob);
      } on Object {
        // Too large to keep here (the web's storage): fetched again next time.
      }
    }
    return plain;
  }

  /// AT-2, SH-1: uploads each attachment made here that is not out yet, wraps its key under its
  /// task's current scope so its metadata syncs, and re-wraps already-released attachments whose
  /// task moved into/between/out of a shared project (or whose project key changed). Returns how
  /// many were released or re-wrapped. A network failure stops the pass (the next sync round tries
  /// again); a refused blob is left local.
  Future<int> release(AppStore store) async {
    final r = remote;
    if (r == null) return 0;
    var n = 0;
    for (final a in [...store.attachments]) {
      if (a.deletedAt != null) continue;
      final t = store.task(a.taskId);
      if (t == null || t.deletedAt != null) continue;
      final wantKid = r.targetKeyId(a, t.projectId);
      if (wantKid == null) continue;
      if (a.released) {
        final curKid = a.wrappedKey?['v'] == 2
            ? a.wrappedKey!['kid'] as String?
            : null;
        if (curKid == wantKid || !store.canEdit(t.projectId)) continue;
        final key = await keyOf(a);
        if (key == null) continue;
        final wrapped = await r.wrap(key, a, projectId: t.projectId);
        if (wrapped == null) continue;
        store.releaseAttachment(a, wrapped);
        n++;
        continue;
      }
      final key = await keyOf(a);
      final blob = await cache.get(a.blobSha);
      if (key == null || blob == null) continue;
      if (_refused.contains(a.id)) continue;
      try {
        await r.putBlob(a.blobSha, blob);
      } on NetworkError {
        rethrow;
      } on ApiError catch (e) {
        if (e.status == 401 || e.status >= 500 || e.status == 429) rethrow;
        _refused.add(
          a.id,
        ); // 400/403/409/413: no retry helps; it stays on this device
        continue;
      }
      final wrapped = await r.wrap(key, a, projectId: t.projectId);
      if (wrapped == null) continue;
      store.releaseAttachment(a, wrapped);
      n++;
    }
    return n;
  }
}
