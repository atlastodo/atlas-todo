import 'dart:io';

/// The machine's host name ("ideapad").
String? hostName() {
  try {
    return Platform.localHostname;
  } on Object {
    return null;
  }
}
