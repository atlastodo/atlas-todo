// SY-U-8: on the web a reload fetches the app the server now serves; elsewhere the app has to be
// updated, so there is no reload.

export 'page_reload_stub.dart'
    if (dart.library.js_interop) 'page_reload_web.dart';
