import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

/// Opens the browser's file dialog ([accept]: the input's `accept`) and reads the picked file in
/// the page. Null when cancelled.
Future<({String name, Uint8List bytes, String? mime})?> pickFileWeb({
  String? accept,
}) {
  final doc = globalContext.getProperty<JSObject>('document'.toJS);
  final input = doc.callMethod<JSObject>('createElement'.toJS, 'input'.toJS);
  input.setProperty('type'.toJS, 'file'.toJS);
  if (accept != null) input.setProperty('accept'.toJS, accept.toJS);
  // Attached (hidden) while the dialog is open: some browsers send no events to a detached input.
  input
      .getProperty<JSObject>('style'.toJS)
      .setProperty('display'.toJS, 'none'.toJS);
  doc
      .getProperty<JSObject>('body'.toJS)
      .callMethod<JSAny?>('appendChild'.toJS, input);
  final done = Completer<({String name, Uint8List bytes, String? mime})?>();

  Future<void> read() async {
    try {
      final files = input.getProperty<JSObject?>('files'.toJS);
      final file = files?.callMethod<JSObject?>('item'.toJS, 0.toJS);
      if (file == null) {
        if (!done.isCompleted) done.complete(null);
        return;
      }
      final buffer = await file
          .callMethod<JSPromise<JSArrayBuffer>>('arrayBuffer'.toJS)
          .toDart;
      final type = file.getProperty<JSString>('type'.toJS).toDart;
      if (!done.isCompleted) {
        done.complete((
          name: file.getProperty<JSString>('name'.toJS).toDart,
          bytes: buffer.toDart.asUint8List(),
          mime: type.isEmpty ? null : type,
        ));
      }
    } on Object catch (e, s) {
      if (!done.isCompleted) done.completeError(e, s);
    }
  }

  input.callMethod<JSAny?>(
    'addEventListener'.toJS,
    'change'.toJS,
    ((JSAny _) {
      read();
    }).toJS,
  );
  input.callMethod<JSAny?>(
    'addEventListener'.toJS,
    'cancel'.toJS,
    ((JSAny _) {
      if (!done.isCompleted) done.complete(null);
    }).toJS,
  );
  input.callMethod<JSAny?>('click'.toJS);
  return done.future.whenComplete(
    () => input.callMethod<JSAny?>('remove'.toJS),
  );
}

/// DT-1 on the web: saves [bytes] as a download named [name] (a `blob:` link the page clicks: a
/// download, which the CSP's `connect-src` does not govern).
void downloadWeb(String name, Uint8List bytes, String mime) {
  final blob = globalContext
      .getProperty<JSFunction>('Blob'.toJS)
      .callAsConstructor<JSObject>([bytes.toJS].toJS, {'type': mime}.jsify());
  final urls = globalContext.getProperty<JSObject>('URL'.toJS);
  final url = urls.callMethod<JSString>('createObjectURL'.toJS, blob);
  final doc = globalContext.getProperty<JSObject>('document'.toJS);
  final a = doc.callMethod<JSObject>('createElement'.toJS, 'a'.toJS);
  a.setProperty('href'.toJS, url);
  a.setProperty('download'.toJS, name.toJS);
  a
      .getProperty<JSObject>('style'.toJS)
      .setProperty('display'.toJS, 'none'.toJS);
  final body = doc.getProperty<JSObject>('body'.toJS);
  body.callMethod<JSAny?>('appendChild'.toJS, a);
  a.callMethod<JSAny?>('click'.toJS);
  a.callMethod<JSAny?>('remove'.toJS);
  // Revoked once the browser has taken the download.
  Timer(const Duration(minutes: 1), () {
    urls.callMethod<JSAny?>('revokeObjectURL'.toJS, url);
  });
}
