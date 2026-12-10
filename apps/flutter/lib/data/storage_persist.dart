// DT-5: on the web, whether the browser has promised to keep this site's data
// (`navigator.storage.persisted()`), and asking it to (`persist()`). Elsewhere storage is not
// evicted, and there is nothing to ask.

export 'storage_persist_stub.dart'
    if (dart.library.js_interop) 'storage_persist_web.dart';
