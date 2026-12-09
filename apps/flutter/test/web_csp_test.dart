// N-14: the web app runs under the server's Content-Security-Policy (`script-src 'self'`): no
// inline scripts, nothing from a CDN.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('index.html has no inline script and loads only its own files', () {
    final html = File('web/index.html').readAsStringSync();
    final scripts = RegExp(r'<script\b([^>]*)>([\s\S]*?)</script>')
        .allMatches(html)
        .toList();
    expect(scripts, isNotEmpty);
    for (final m in scripts) {
      expect(m[2]!.trim(), isEmpty, reason: 'inline script: ${m[0]}');
      final src = RegExp(r'src="([^"]+)"').firstMatch(m[1]!)![1]!;
      expect(src.contains('//'), isFalse, reason: src);
      // flutter_bootstrap.js is written by `flutter build web`.
      if (src != 'flutter_bootstrap.js') {
        expect(File('web/$src').existsSync(), isTrue, reason: src);
      }
    }
  });

  test('every web build serves CanvasKit itself', () {
    expect(
      File('web/flutter_bootstrap.js').readAsStringSync(),
      contains('canvasKitBaseUrl: "canvaskit/"'),
    );
    expect(
      File('tool/release.sh').readAsStringSync(),
      contains('--no-web-resources-cdn'),
    );
    expect(
      File('../../nix/packages/flutter-app.nix').readAsStringSync(),
      contains('--no-web-resources-cdn'),
    );
  });
}
