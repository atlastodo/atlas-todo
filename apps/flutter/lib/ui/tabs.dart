// N-25: on the web, one tab at a time runs the app (web/tabs.js); elsewhere there is one copy.

export 'tabs_stub.dart' if (dart.library.js_interop) 'tabs_web.dart';
