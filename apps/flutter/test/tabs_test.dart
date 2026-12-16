// N-25: one copy at a time: the waiting tab's screen, and everything saved before a hand-over.

import 'package:atlas/sync/account_controller.dart';
import 'package:atlas/ui/other_tab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sync_engine_test.dart' show emptyStore;

void main() {
  testWidgets(
    'N-25: a waiting tab says the app is open elsewhere; Use here takes it over once',
    (tester) async {
      var asked = 0;
      await tester.pumpWidget(OtherTabScreen(onUseHere: () async => asked++));
      expect(find.text('Atlas Todo is open in another tab'), findsOneWidget);
      await tester.tap(find.text('Use here'));
      await tester.pump();
      await tester.tap(find.text('Use here'), warnIfMissed: false);
      await tester.pump();
      expect(asked, 1);
    },
  );

  test('N-25: before a hand-over the latest change is saved', () async {
    SharedPreferences.setMockInitialValues({});
    final store = emptyStore();
    await store.load();
    final account = AccountController(store);
    store.addTask(title: 'Written just now');
    await account.saveForHandOver();
    final sp = await SharedPreferences.getInstance();
    expect(sp.getString('atlas.v1'), contains('Written just now'));
    account.dispose();
  });
}
