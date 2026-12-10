// SY-A-15: copying a secret (the recovery phrase, a new API token). On Android it is marked
// sensitive, so the system's copy preview and keyboards that honour the flag keep it out of view
// and history (`atlas/clipboard`, MainActivity.kt); on Android and the desktop it is cleared after a
// minute unless something else was copied since. Best effort: the app must still be running. The
// web leaves it: reading the clipboard there to check it asks for permission out of the blue.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('atlas/clipboard');

/// How long a copied secret may stay on the clipboard.
const secretClipboardTime = Duration(minutes: 1);

Future<void> copySecret(String text) async {
  var done = false;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      await _channel.invokeMethod<void>('setSensitive', text);
      done = true;
    } on MissingPluginException {
      // An older build without the channel: the plain copy below.
    } on PlatformException {
      // Likewise.
    }
  }
  if (!done) await Clipboard.setData(ClipboardData(text: text));
  if (kIsWeb) return;
  Timer(secretClipboardTime, () async {
    try {
      final now = await Clipboard.getData(Clipboard.kTextPlain);
      if (now?.text == text) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    } catch (_) {
      // No access now (another app has focus): nothing more to do.
    }
  });
}
