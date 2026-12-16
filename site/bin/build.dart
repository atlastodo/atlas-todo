// dart bin/build.dart [OUT_DIR]: renders the site into OUT_DIR (default build/), ready to serve
// as static files.

import 'dart:io';

import '../lib/site.dart';

void main(List<String> args) {
  final root = File.fromUri(Platform.script).parent.parent;
  final out = Directory(args.isEmpty ? '${root.path}/build' : args.first);
  build(root, out);
  stdout.writeln('Wrote ${pages.length} pages to ${out.path}');
}
