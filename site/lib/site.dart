// The atlastodo.dev site: every page, and the build that writes it out.

import 'dart:io';

import 'layout.dart';
import 'pages/delete_account.dart';
import 'pages/home.dart';
import 'pages/privacy.dart';

final pages = <Page>[home, privacy, deleteAccount];

/// Writes every page and the static files (`static/`, from [siteRoot]) into [out].
void build(Directory siteRoot, Directory out) {
  out.createSync(recursive: true);
  for (final page in pages) {
    File('${out.path}/${page.file}').writeAsStringSync(render(page));
  }
  for (final f in Directory(
    '${siteRoot.path}/static',
  ).listSync().whereType<File>()) {
    f.copySync('${out.path}/${f.uri.pathSegments.last}');
  }
}
