// SY-A-13 on the web: the sign-in's email and password as a real HTML form, on the page from the
// start, so a password manager finds and fills them (Flutter's own fields exist in the page only
// while focused, and then as zero-size inputs, which password managers skip).

export 'web_login_stub.dart' if (dart.library.js_interop) 'web_login_web.dart';
