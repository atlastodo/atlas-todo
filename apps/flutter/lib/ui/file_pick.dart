// DT-3, AT-1 on the web: a picked file is read in the browser (`File.arrayBuffer`), never fetched
// back from a `blob:` URL, which the server's CSP (`connect-src`) refuses.

export 'file_pick_stub.dart' if (dart.library.js_interop) 'file_pick_web.dart';
