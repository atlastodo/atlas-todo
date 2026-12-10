// N-14: the web app runs under the server's Content-Security-Policy (`script-src 'self'`): no
// inline scripts, nothing from a CDN.

import 'dart:io';

import 'package:atlas/core/quick_add.dart';
import 'package:atlas/data/store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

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

  test(
    'N-14b: the loading page takes the app\'s Theme, else the system\'s',
    () {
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
      expect(style, contains('html[data-theme="dark"]'));
      expect(style, contains('html[data-theme="light"]'));
      expect(html, contains('<script src="load_theme.js"></script>'));
      expect(
        File('web/load_theme.js').readAsStringSync(),
        contains("'flutter.${AppStore.loadThemeKey}'"),
      );
    },
  );

  testWidgets('N-14b: choosing a Theme keeps it for the loading page', (
    tester,
  ) async {
    final store = await pumpApp(tester, empty: true);
    store.setPrefs((p) => p.themeMode = ThemeMode.dark);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    final sp = await tester.runAsync(SharedPreferences.getInstance);
    expect(sp!.getString(AppStore.loadThemeKey), 'dark');
    await tester.pump(const Duration(seconds: 15));
  });

  test(
    'N-14b: a Theme chosen before is kept for the loading page at start',
    () async {
      // Saved data with Dark, from before the key existed.
      SharedPreferences.setMockInitialValues({
        'atlas.v1': '{"prefs": {"theme": "dark"}}',
      });
      final store = AppStore(
        QuickAddLexicons.fromJson(
          File('assets/quick_add_lexicons.json').readAsStringSync(),
        ),
      );
      await store.load();
      final sp = await SharedPreferences.getInstance();
      expect(sp.getString(AppStore.loadThemeKey), 'dark');
    },
  );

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
