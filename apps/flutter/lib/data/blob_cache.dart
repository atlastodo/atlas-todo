// AT-1: where this device keeps sealed attachment blobs, by their sha: files in the app's support
// folder, or the browser's storage on the web. Tests use [MemoryBlobCache].

import 'dart:typed_data';

import 'blob_cache_stub.dart'
    if (dart.library.io) 'blob_cache_io.dart'
    if (dart.library.js_interop) 'blob_cache_web.dart';

abstract class BlobCache {
  Future<void> put(String sha, Uint8List blob);
  Future<Uint8List?> get(String sha);
  Future<void> remove(String sha);

  /// Every cached blob (SY-A-4: the account's data leaves the device).
  Future<void> clear();

  /// This platform's cache.
  factory BlobCache.platform() => createPlatformBlobCache();
}

class MemoryBlobCache implements BlobCache {
  final blobs = <String, Uint8List>{};
  @override
  Future<void> put(String sha, Uint8List blob) async => blobs[sha] = blob;
  @override
  Future<Uint8List?> get(String sha) async => blobs[sha];
  @override
  Future<void> remove(String sha) async => blobs.remove(sha);
  @override
  Future<void> clear() async => blobs.clear();
}
