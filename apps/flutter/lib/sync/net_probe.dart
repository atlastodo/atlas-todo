// SY-U-1: whether this device has a network at all, to tell "Offline" from "Unreachable" when the
// server does not answer: the browser's `navigator.onLine` on the web, any network interface up
// elsewhere.

export 'net_probe_stub.dart'
    if (dart.library.io) 'net_probe_io.dart'
    if (dart.library.js_interop) 'net_probe_web.dart';
