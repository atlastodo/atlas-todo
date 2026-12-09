// N-12: the platform icons are the Atlas Todo globe, not a framework's default.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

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

  test('the web page links the SVG favicon', () {
    final html = File('web/index.html').readAsStringSync();
    expect(html, contains('href="favicon.svg"'));
    expect(File('web/favicon.svg').readAsStringSync(), contains('Atlas Todo'));
  });
}
