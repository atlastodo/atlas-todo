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

  test('N-14b: the loading page takes the system theme\'s background', () {
    final html = File('web/index.html').readAsStringSync();
    expect(html, contains('<meta name="color-scheme" content="light dark">'));
    final style = RegExp(r'<style>([\s\S]*?)</style>').firstMatch(html)![1]!;
    expect(style, contains('background: #ffffff'));
    expect(
      RegExp(
        r'prefers-color-scheme: dark\)\s*\{\s*html, body \{ background: #0a0a0a; \}',
      ).hasMatch(style),
      isTrue,
    );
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

  test('every web build serves the fallback fonts itself, not Google', () {
    expect(
      File('web/flutter_bootstrap.js').readAsStringSync(),
      contains('fontFallbackBaseUrl: "fonts/fallback/"'),
    );
    expect(
      File('tool/release.sh').readAsStringSync(),
      contains('fallback_fonts.sh" "\$sdk" build/web/fonts/fallback'),
    );
    final nix = File('../../nix/packages/flutter-app.nix').readAsStringSync();
    expect(nix, contains(r'cp -r ${fallbackFonts}/. $out/fonts/fallback/'));
    // Their licence (SIL OFL) travels with them.
    expect(
      File('web/fonts/fallback/OFL.txt').readAsStringSync(),
      contains('SIL Open Font License'),
    );
    expect(
      File('tool/fallback_fonts.sh').readAsStringSync(),
      contains('font_fallback_data.dart'),
    );
  });
}
