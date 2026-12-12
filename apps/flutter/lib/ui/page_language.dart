// L10N-1: on the web the page's `lang` follows the app's language, so a screen reader reads it
// with the right pronunciation; elsewhere the platform takes the app's locale.

export 'page_language_stub.dart'
    if (dart.library.js_interop) 'page_language_web.dart';
