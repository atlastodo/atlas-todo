import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import 'blob_cache.dart';

/// The browser's local storage, base64: a few megabytes in all, so large files fail to keep and
/// are fetched from the server when opened instead.
BlobCache createPlatformBlobCache() => _PrefsBlobCache();

class _PrefsBlobCache implements BlobCache {
  String _key(String sha) => 'atlas.blob.$sha';

  @override
  Future<void> put(String sha, Uint8List blob) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_key(sha), base64.encode(blob));
  }

  @override
  Future<Uint8List?> get(String sha) async {
    final s = (await SharedPreferences.getInstance()).getString(_key(sha));
    return s == null ? null : base64.decode(s);
  }

  @override
  Future<void> remove(String sha) async =>
      (await SharedPreferences.getInstance()).remove(_key(sha));
}
