// N-19: on the web the browser's context menu is off, except while a text field has focus.

import 'package:atlas/ui/browser_menu.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('off outside text fields, on inside one (N-19)', (tester) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.contextMenu,
      (call) async {
        calls.add(call.method);
        return null;
      },
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Column(children: [TextField(), Text('row')])),
      ),
    );
    browserMenuOnlyInTextFields(web: true);
    expect(calls, ['disableContextMenu']);

    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(calls.last, 'enableContextMenu');

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(calls.last, 'disableContextMenu');
  });
}
