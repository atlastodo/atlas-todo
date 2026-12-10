import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// The browser's `navigator.onLine`.
Future<bool> deviceHasNetwork() async {
  final nav = globalContext.getProperty<JSObject?>('navigator'.toJS);
  final online = nav?.getProperty<JSAny?>('onLine'.toJS);
  return online.isA<JSBoolean>() ? (online as JSBoolean).toDart : true;
}
