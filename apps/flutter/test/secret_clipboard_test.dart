// SY-A-15: copySecret copies text to the clipboard and clears it after a minute if unchanged.

import 'dart:async';

import 'package:atlas/ui/secret_clipboard.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String? clipboard;
  bool sensitiveCalled = false;

  void mockClipboard(WidgetTester tester, {bool androidChannel = false}) {
    clipboard = null;
    sensitiveCalled = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        switch (call.method) {
          case 'Clipboard.setData':
            clipboard = (call.arguments as Map)['text'] as String?;
            return null;
          case 'Clipboard.getData':
            return clipboard == null ? null : {'text': clipboard};
        }
        return null;
      },
    );
    const atlasChannel = MethodChannel('atlas/clipboard');
    if (androidChannel) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        atlasChannel,
        (call) async {
          if (call.method == 'setSensitive') {
            sensitiveCalled = true;
            clipboard = call.arguments as String?;
          }
          return null;
        },
      );
    }
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
      if (androidChannel) {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          atlasChannel,
          null,
        );
      }
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('SY-A-15: copySecret copies text and clears it after 1 minute', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    mockClipboard(tester);
    unawaited(copySecret('top-secret-phrase'));
    await tester.pump();
    await tester.pump();
    expect(clipboard, 'top-secret-phrase');

    await tester.pump(const Duration(seconds: 59));
    expect(clipboard, 'top-secret-phrase');

    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(clipboard, '');
  });

  testWidgets(
    'SY-A-15: copySecret does not clear the clipboard if something else was copied since',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      mockClipboard(tester);
      unawaited(copySecret('secret-one'));
      await tester.pump();
      await tester.pump();
      expect(clipboard, 'secret-one');

      await tester.pump(const Duration(seconds: 30));
      unawaited(
        Clipboard.setData(const ClipboardData(text: 'user-copied-else')),
      );
      await tester.pump();
      expect(clipboard, 'user-copied-else');

      await tester.pump(const Duration(seconds: 35));
      await tester.pump();
      expect(clipboard, 'user-copied-else');
    },
  );

  testWidgets(
    'SY-A-15: on Android copySecret marks sensitive via atlas/clipboard and clears after 1 minute',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      mockClipboard(tester, androidChannel: true);
      unawaited(copySecret('android-secret'));
      await tester.pump();
      await tester.pump();
      expect(sensitiveCalled, isTrue);
      expect(clipboard, 'android-secret');

      await tester.pump(secretClipboardTime);
      await tester.pump();
      expect(clipboard, '');
    },
  );
}
