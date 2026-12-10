import 'dart:js_interop';
import 'dart:js_interop_unsafe';

const storageEvictable = true;

JSObject? get _storage => globalContext
    .getProperty<JSObject?>('navigator'.toJS)
    ?.getProperty<JSObject?>('storage'.toJS);

Future<bool?> _call(String method) async {
  final s = _storage;
  if (s == null || !s.has(method)) return null;
  try {
    final r = await s.callMethod<JSPromise<JSAny?>>(method.toJS).toDart;
    return r.isA<JSBoolean>() ? (r as JSBoolean).toDart : null;
  } catch (_) {
    return null;
  }
}

Future<bool?> storagePersisted() => _call('persisted');

Future<bool> requestStoragePersist() async => await _call('persist') ?? false;
