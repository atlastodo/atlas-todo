// Run with `dart run test/site_test.dart`: no test package, so the site keeps no dependencies.

import 'dart:io';

import '../lib/html.dart';
import '../lib/site.dart';

void check(bool ok, String what) {
  if (!ok) throw StateError('site: $what');
}

void main() {
  // Text and attribute values are escaped.
  check(
    El('a', attrs: {'href': '"x"'}, children: ['<b>']).toString() ==
        '<a href="&quot;x&quot;">&lt;b&gt;</a>',
    'escaping',
  );
  final out = Directory.systemTemp.createTempSync('site');
  build(File.fromUri(Platform.script).parent.parent, out);
  for (final page in pages) {
    final html = File('${out.path}/${page.file}').readAsStringSync();
    check(html.startsWith('<!doctype html>'), '${page.file} doctype');
    check(
      html.contains('<title>${escape(page.fullTitle)}</title>'),
      '${page.file} title',
    );
    // Every local link points at a page or a static file of the site.
    for (final m in RegExp(
      r'(?:href|src|srcset)="([^"#:]+)"',
    ).allMatches(html)) {
      final target = m[1]!;
      if (target == './') continue;
      check(
        File('${out.path}/$target').existsSync(),
        '${page.file} links $target',
      );
    }
  }
  // The privacy notice and the deletion page are what the Play listing links to.
  check(File('${out.path}/privacy.html').existsSync(), 'privacy.html');
  check(
    File('${out.path}/delete-account.html').existsSync(),
    'delete-account.html',
  );
  out.deleteSync(recursive: true);
  stdout.writeln('site: ok');
}
