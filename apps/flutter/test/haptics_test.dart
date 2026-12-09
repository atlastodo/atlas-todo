// SE-H-1: haptics fire on completing a task and stop when the setting is off.

import 'package:atlas/core/haptics.dart';
import 'package:atlas/ui/widgets/task_row.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  testWidgets('completing a task vibrates unless Haptic feedback is off', (
    tester,
  ) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          calls.add(call.arguments as String);
        }
        return null;
      },
    );
    final store = await pumpApp(tester, size: phone);
    expect(Haptics.enabled, isTrue);
    await tester.tap(find.byType(TaskCheckbox).first);
    await settle(tester);
    expect(calls, isNotEmpty);

    calls.clear();
    store.setPrefs((p) => p.hapticsEnabled = false);
    expect(Haptics.enabled, isFalse);
    await tester.tap(find.byType(TaskCheckbox).first);
    await settle(tester);
    expect(calls, isEmpty);
    store.setPrefs((p) => p.hapticsEnabled = true);
    await tester.pump(const Duration(seconds: 15));
  });
}
