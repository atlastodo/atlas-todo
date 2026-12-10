import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Whether this platform can fetch a newer app by reloading.
const canReloadPage = true;

void reloadPage() => globalContext
    .getProperty<JSObject>('location'.toJS)
    .callMethod<JSAny?>('reload'.toJS);
