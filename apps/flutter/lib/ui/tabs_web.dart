import 'dart:js_interop';
import 'dart:js_interop_unsafe';

JSObject? get _tabs => globalContext.getProperty<JSObject?>('atlasTabs'.toJS);

/// N-25: whether this tab may run the app (no other tab does).
Future<bool> tryActivateTab() async {
  final t = _tabs;
  if (t == null) return true;
  final r = await t.callMethod<JSPromise<JSBoolean>>('tryAcquire'.toJS).toDart;
  return r.toDart;
}

/// N-25: asks the tab that runs the app to step aside; done once this one may run it.
Future<void> takeOverTab() async {
  final t = _tabs;
  if (t == null) return;
  await t.callMethod<JSPromise<JSAny?>>('takeOver'.toJS).toDart;
}

/// N-25: what this tab does (save) before it hands the app to another tab.
void onTabHandOver(Future<void> Function() save) {
  _tabs?.callMethod<JSAny?>('onHandOver'.toJS, (() => save().toJS).toJS);
}
