import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'blob_cache.dart';

BlobCache createPlatformBlobCache() => _FileBlobCache();

class _FileBlobCache implements BlobCache {
  Future<Directory>? _dir;
  final _shaRe = RegExp(r'^[0-9a-f]{64}$');

  Future<Directory> _folder() => _dir ??= () async {
    final d = Directory(
      '${(await getApplicationSupportDirectory()).path}/attachment-blobs',
    );
    await d.create(recursive: true);
    return d;
  }();

  Future<File> _file(String sha) async {
    if (!_shaRe.hasMatch(sha)) throw ArgumentError('not a blob sha: $sha');
    return File('${(await _folder()).path}/$sha');
  }

  /// Writes and deletes go one after another so parallel writes never race on `.part`.
  Future<void>? _queue;

  Future<T> _serial<T>(Future<T> Function() job) {
    final prev = _queue;
    final next = prev == null ? job() : prev.then((_) => job());
    late final Future<void> tail;
    tail = next.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (identical(_queue, tail)) _queue = null;
    });
    _queue = tail;
    return next;
  }

  @override
  Future<void> put(String sha, Uint8List blob) => _serial(() async {
    final f = await _file(sha);
    final tmp = File('${f.path}.part');
    await tmp.writeAsBytes(blob, flush: true);
    await tmp.rename(f.path);
  });

  @override
  Future<Uint8List?> get(String sha) async {
    final f = await _file(sha);
    return await f.exists() ? await f.readAsBytes() : null;
  }

  @override
  Future<void> remove(String sha) => _serial(() async {
    final f = await _file(sha);
    if (await f.exists()) await f.delete();
  });

  @override
  Future<void> clear() => _serial(() async {
    final d = await _folder();
    await for (final f in d.list()) {
      if (f is File) await f.delete();
    }
  });
}
