// N-12: the platform icons are the Atlas Todo globe, not a framework's default.

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:atlas/ui/shell.dart' show BrandGlobe;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The colour of the icon's pixel at ([fx], [fy]) of its size.
Future<ui.Color> pixel(
  WidgetTester tester,
  String path,
  double fx,
  double fy,
) async {
  final image = (await tester.runAsync(() async {
    final codec = await ui.instantiateImageCodec(File(path).readAsBytesSync());
    return (await codec.getNextFrame()).image;
  }))!;
  final data = (await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
  ))!;
  final i =
      ((image.height * fy).toInt() * image.width + (image.width * fx).toInt()) *
      4;
  return ui.Color.fromARGB(
    data.getUint8(i + 3),
    data.getUint8(i),
    data.getUint8(i + 1),
    data.getUint8(i + 2),
  );
}

bool indigo(ui.Color c) => c.b > 0.8 && c.r < 0.45 && c.g < 0.4 && c.a > 0.9;

void main() {
  const res = 'android/app/src/main/res';
  testWidgets('the launcher, web and maskable icons are the indigo globe', (
    tester,
  ) async {
    for (final path in [
      '$res/mipmap-xxxhdpi/ic_launcher.png',
      'web/icons/Icon-192.png',
      'web/icons/Icon-512.png',
      'web/icons/Icon-maskable-512.png',
      'web/favicon.png',
    ]) {
      // Inside the meridian: the indigo fill.
      expect(indigo(await pixel(tester, path, 0.5, 0.3)), isTrue, reason: path);
    }
  });

  test('Android uses the adaptive icon and the globe for notifications', () {
    final adaptive = File('$res/mipmap-anydpi-v26/ic_launcher.xml')
        .readAsStringSync();
    expect(adaptive, contains('<monochrome'));
    expect(
      File('$res/drawable-xxxhdpi/ic_notification.png').existsSync(),
      isTrue,
    );
    expect(
      File('lib/data/notifications.dart').readAsStringSync(),
      contains("'@drawable/ic_notification'"),
    );
  });

  test('N-15: the installed web app rotates; only a phone keeps portrait', () {
    final manifest =
        jsonDecode(File('web/manifest.json').readAsStringSync()) as Map;
    expect(manifest.containsKey('orientation'), isFalse);
    // Android leaves it to the app, which locks phones alone (lockPhonePortrait).
    expect(
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
      isNot(contains('screenOrientation')),
    );
  });

  test('N-12b: the tarball\'s script adds the entry and icons to the launcher, and removes them', () async {
    // The tarball's layout (tool/release.sh), unpacked where a path needs quoting.
    final tmp = Directory.systemTemp.createTempSync('atlas-desktop');
    final dir = Directory('${tmp.path}/My Apps \$1/atlas-todo')
      ..createSync(recursive: true);
    void put(String from, String to) {
      File('${dir.path}/$to').createSync(recursive: true);
      File(from).copySync('${dir.path}/$to');
    }

    put('linux/packaging/install-desktop-entry.sh', 'install-desktop-entry.sh');
    put(
      'linux/packaging/dev.sejder.atlastodo.desktop',
      'share/applications/dev.sejder.atlastodo.desktop',
    );
    put(
      'web/icons/Icon-512.png',
      'share/icons/hicolor/512x512/apps/dev.sejder.atlastodo.png',
    );
    put(
      'web/favicon.svg',
      'share/icons/hicolor/scalable/apps/dev.sejder.atlastodo.svg',
    );
    final data = '${tmp.path}/data';
    Future<ProcessResult> run([List<String> args = const []]) => Process.run(
      'bash',
      ['${dir.path}/install-desktop-entry.sh', ...args],
      environment: {'XDG_DATA_HOME': data, 'HOME': tmp.path},
    );

    expect((await run()).exitCode, 0);
    final entry = File('$data/applications/dev.sejder.atlastodo.desktop');
    final lines = entry.readAsLinesSync();
    expect(lines, contains('Name=Atlas Todo'));
    expect(lines, contains('Icon=dev.sejder.atlastodo'));
    expect(lines, contains('StartupWMClass=dev.sejder.atlastodo'));
    // Quoted, with $ escaped as the Desktop Entry spec asks.
    expect(
      lines,
      contains('Exec="${tmp.path}/My Apps \\\\\$1/atlas-todo/atlas_todo"'),
    );
    expect(
      File('$data/icons/hicolor/512x512/apps/dev.sejder.atlastodo.png')
          .existsSync(),
      isTrue,
    );
    expect(
      File('$data/icons/hicolor/scalable/apps/dev.sejder.atlastodo.svg')
          .existsSync(),
      isTrue,
    );

    expect((await run(['--remove'])).exitCode, 0);
    expect(entry.existsSync(), isFalse);
    tmp.deleteSync(recursive: true);
  }, skip: Platform.isLinux ? false : 'Linux only');

  testWidgets('the app header\'s globe is the indigo brand globe', (
    tester,
  ) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      Center(
        child: RepaintBoundary(key: key, child: const BrandGlobe(size: 208)),
      ),
    );
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = (await tester.runAsync(() => boundary.toImage()))!;
    final data = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!;
    ui.Color at(double fx, double fy) {
      final i = ((208 * fy).toInt() * 208 + (208 * fx).toInt()) * 4;
      return ui.Color.fromARGB(
        data.getUint8(i + 3),
        data.getUint8(i),
        data.getUint8(i + 1),
        data.getUint8(i + 2),
      );
    }

    bool white(ui.Color c) => c.r > 0.9 && c.g > 0.9 && c.b > 0.9;
    expect(indigo(at(0.79, 0.33)), isTrue); // between the ring and the meridian
    expect(white(at(0.5, 0.5)), isTrue); // the equator crossing the meridian
    expect(white(at(0.5, 0.09)), isTrue); // the outer ring's top
  });

  test('the web page links the SVG favicon', () {
    final html = File('web/index.html').readAsStringSync();
    expect(html, contains('href="favicon.svg"'));
    expect(File('web/favicon.svg').readAsStringSync(), contains('Atlas Todo'));
  });
}
