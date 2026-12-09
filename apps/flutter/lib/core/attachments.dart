// AT-1…4: task attachments, the `attachment` entity kind, after the mobile app's useAttachments.ts
// and client-core's attachments.ts (Atlas, AGPL-3.0-only).
//
// A file is sealed under its own key (the AEK) in the chunked blob format and addressed by the
// ciphertext's sha256. The descriptive fields (filename, mime, the plaintext's sha) live in `meta`,
// encrypted under the AEK (`{"__aenc": 1, iv, ct}`). `task_id`, `blob_sha` and `blob_size` stay
// readable. `wrapped_key` is the AEK under the scope's key; until sync has uploaded the blob and
// wrapped the key it is empty, and the attachment stays on this device (its AEK in `local_key`,
// which never leaves it).

/// The server's default blob cap (`MAX_BLOB_BYTES`).
const defaultMaxBlobBytes = 25 * 1024 * 1024;

class Attachment {
  Attachment({
    required this.id,
    required this.taskId,
    required this.blobSha,
    required this.blobSize,
    required this.meta,
    this.thumbSha,
    this.wrappedKey,
    this.sortOrder = 0,
    required this.createdAt,
    this.deletedAt,
    this.localKey,
  });

  final String id, taskId, blobSha;
  final int blobSize;
  final Map<String, Object?> meta;
  final String? thumbSha;
  Map<String, Object?>? wrappedKey;
  int sortOrder;
  final int createdAt;
  int? deletedAt;

  /// The AEK, base64, for an attachment made on this device; never synced.
  String? localKey;

  /// Whether its metadata goes out with sync (its blob is up and its key wrapped).
  bool get released => wrappedKey != null;

  Map<String, Object?> toJson() => {
    'id': id,
    'task_id': taskId,
    'blob_sha': blobSha,
    'thumb_sha': thumbSha,
    'blob_size': blobSize,
    'wrapped_key': wrappedKey,
    'meta': meta,
    'sort_order': sortOrder,
    'created_at': createdAt,
    'deleted_at': ?deletedAt,
    'local_key': ?localKey,
  };

  static Attachment? fromJson(Map<String, dynamic> j) {
    final meta = j['meta'], sha = j['blob_sha'];
    if (meta is! Map || sha is! String) return null;
    final wrapped = j['wrapped_key'];
    return Attachment(
      id: j['id'] as String,
      taskId: j['task_id'] is String ? j['task_id'] as String : '',
      blobSha: sha,
      blobSize: (j['blob_size'] as num?)?.toInt() ?? 0,
      meta: meta.cast<String, Object?>(),
      thumbSha: j['thumb_sha'] as String?,
      wrappedKey: wrapped is Map ? wrapped.cast<String, Object?>() : null,
      sortOrder: (j['sort_order'] as num?)?.toInt() ?? 0,
      createdAt: (j['created_at'] as num?)?.toInt() ?? 0,
      deletedAt: (j['deleted_at'] as num?)?.toInt(),
      localKey: j['local_key'] as String?,
    );
  }
}

/// What `meta` holds once opened.
class AttachmentMeta {
  const AttachmentMeta({
    required this.filename,
    required this.mime,
    required this.plainSha,
    this.width,
    this.height,
  });
  final String filename, mime, plainSha;
  final int? width, height;

  bool get isImage => mime.startsWith('image/');

  Map<String, Object?> toJson() => {
    'filename': filename,
    'mime': mime,
    'plain_sha': plainSha,
    if (width != null && height != null)
      'dims': {'width': width, 'height': height},
  };

  static AttachmentMeta fromJson(Map j) {
    final dims = j['dims'];
    return AttachmentMeta(
      filename: j['filename'] is String ? j['filename'] as String : '',
      mime: j['mime'] is String ? j['mime'] as String : '',
      plainSha: j['plain_sha'] is String ? j['plain_sha'] as String : '',
      width: dims is Map ? (dims['width'] as num?)?.toInt() : null,
      height: dims is Map ? (dims['height'] as num?)?.toInt() : null,
    );
  }
}

/// The task's live attachments in order; none when the task is trashed or gone (the read-time
/// cascade: no device tombstones them separately).
List<Attachment> attachmentsOfTask(
  Iterable<Attachment> all,
  String taskId, {
  required bool taskLive,
}) {
  if (!taskLive) return const [];
  return [
    for (final a in all)
      if (a.taskId == taskId && a.deletedAt == null) a,
  ]..sort(
    (a, b) => a.sortOrder != b.sortOrder
        ? a.sortOrder - b.sortOrder
        : a.createdAt - b.createdAt,
  );
}

const _mimes = {
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'heic': 'image/heic',
  'svg': 'image/svg+xml',
  'pdf': 'application/pdf',
  'txt': 'text/plain',
  'md': 'text/markdown',
  'csv': 'text/csv',
  'json': 'application/json',
  'zip': 'application/zip',
  'doc': 'application/msword',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xls': 'application/vnd.ms-excel',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'mp3': 'audio/mpeg',
  'mp4': 'video/mp4',
  'mov': 'video/quicktime',
};

/// A file's MIME type from its name; `application/octet-stream` when unknown.
String mimeOfName(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0
      ? 'application/octet-stream'
      : _mimes[name.substring(dot + 1).toLowerCase()] ??
            'application/octet-stream';
}

/// "12 KB", "3.4 MB".
String formatBytes(int n) {
  if (n < 1024) return '$n B';
  if (n < 1024 * 1024) return '${(n / 1024).round()} KB';
  final mb = n / (1024 * 1024);
  return '${mb < 10 ? mb.toStringAsFixed(1) : mb.round()} MB';
}
