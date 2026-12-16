// DT-6: a save that fails on this device shows a banner until a save succeeds.

import 'package:atlas/ui/storage_explainer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'support/app.dart';

/// A store that refuses every write while [full], as a browser's full localStorage does.
class _FullStore extends InMemorySharedPreferencesStore {
  _FullStore() : super.empty();
  bool full = true;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      !full && await super.setValue(valueType, key, value);
}

void main() {
  testWidgets('DT-6: a failed save says so; the next good save clears it', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    final full = _FullStore();
    SharedPreferencesStorePlatform.instance = full;
    expect(find.byType(StorageFullBanner), findsOneWidget);
    expect(find.byKey(const Key('storage-full-banner')), findsNothing);

    store.addTask(title: 'Written while full');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await settle(tester);
    expect(find.text('Changes can’t be saved on this device'), findsOneWidget);

    full.full = false;
    store.addTask(title: 'Written after space was freed');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await settle(tester);
    expect(find.byKey(const Key('storage-full-banner')), findsNothing);
  });
}
