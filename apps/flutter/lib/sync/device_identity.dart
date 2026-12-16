// SY-A-10b: what a sign-in says about this install: its key, so signing in again replaces its own
// session, and a name for the account's device list.

import 'dart:convert';
import 'dart:math';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';

import 'host_name.dart';

const _installKeyPref = 'atlas.install_key';

/// This install's key: made once, kept across sign-outs (on the web, per site).
Future<String> installKey() async {
  final sp = await SharedPreferences.getInstance();
  final kept = sp.getString(_installKeyPref);
  if (kept != null && kept.isNotEmpty) return kept;
  final r = Random.secure();
  final key = base64UrlEncode([for (var i = 0; i < 32; i++) r.nextInt(256)]);
  await sp.setString(_installKeyPref, key);
  return key;
}

/// What the device calls itself: the phone's model, the computer's host name, or the browser and
/// system. Null when it cannot tell.
Future<String?> deviceName() async {
  try {
    final info = DeviceInfoPlugin();
    if (kIsWeb) return webDeviceName(await info.webBrowserInfo);
    final android = await _maybe(() => info.androidInfo);
    if (android != null) {
      final model = android.model.trim();
      return model.isEmpty ? null : model;
    }
    final host = hostName();
    if (host != null && host.isNotEmpty && host != 'localhost') return host;
    final linux = await _maybe(() => info.linuxInfo);
    return linux?.prettyName;
  } on Object {
    return null;
  }
}

Future<T?> _maybe<T>(Future<T> Function() f) async {
  try {
    return await f();
  } on Object {
    return null;
  }
}

/// "Firefox on Linux": the browser, and the system from its platform string.
String webDeviceName(WebBrowserInfo b) {
  final browser = switch (b.browserName) {
    BrowserName.firefox => 'Firefox',
    BrowserName.chrome => 'Chrome',
    BrowserName.edge => 'Edge',
    BrowserName.safari => 'Safari',
    BrowserName.opera => 'Opera',
    BrowserName.samsungInternet => 'Samsung Internet',
    _ => 'A browser',
  };
  final p = '${b.platform ?? ''} ${b.userAgent ?? ''}'.toLowerCase();
  final system = p.contains('android')
      ? 'Android'
      : p.contains('iphone') || p.contains('ipad')
      ? 'iOS'
      : p.contains('mac')
      ? 'macOS'
      : p.contains('win')
      ? 'Windows'
      : p.contains('cros')
      ? 'ChromeOS'
      : p.contains('linux')
      ? 'Linux'
      : null;
  return system == null ? browser : '$browser on $system';
}
