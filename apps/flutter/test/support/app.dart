// Pumps the whole app on the demo data (or empty) at a given window size, for widget tests.

import 'dart:io';

import 'package:atlas/core/quick_add.dart';
import 'package:atlas/core/strings.dart';
import 'package:atlas/data/attachments.dart';
import 'package:atlas/data/blob_cache.dart';
import 'package:atlas/data/seed.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas/sync/state_store.dart';
import 'package:atlas/main.dart';
import 'package:atlas/sync/account_controller.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:atlas/ui/screens/account.dart';
import 'package:atlas/ui/shell.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const desktop = Size(1440, 1000);
const phone = Size(400, 860);

var _stores = 0;

Future<AppStore> pumpApp(
  WidgetTester tester, {
  Size size = desktop,
  bool empty = false,
  bool firstRun = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  final store = AppStore(
    QuickAddLexicons.fromJson(
      File('assets/quick_add_lexicons.json').readAsStringSync(),
    ),
  );
  // SE-7b: a new install is empty; the tests work on the sample data unless asked otherwise.
  // Seeded before load, which takes what is there as the history's starting point.
  // Its own key: the last test's store may still be finishing a save (outside the fake clock),
  // which would otherwise land in this test's fresh preferences.
  store.dataFile = PrefsStateStore('atlas.test.${_stores++}');
  if (!empty) seedDemo(store);
  await tester.runAsync(store.load);
  store.firstRun = firstRun; // no setup wizard over the tests, unless asked
  Strings.use('en', const {}); // English, whatever an earlier test switched to
  store.attachmentService = AttachmentService(MemoryBlobCache());

  final account = AccountController(store);
  await tester.runAsync(account.load);
  await tester.pumpWidget(
    StoreScope(
      store: store,
      child: AccountScope(account: account, child: const AtlasApp()),
    ),
  );
  await tester.pump(const Duration(milliseconds: 500));
  return store;
}

/// Two frames: the first starts an animation, the second sees it through.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// Opens a sidebar destination (desktop).
Future<void> openSidebar(WidgetTester tester, String label) async {
  final item = find.descendant(
    of: find.byType(Sidebar),
    matching: find.text(label),
  );
  if (item.hitTestable().evaluate().isEmpty) {
    final list = find
        .descendant(of: find.byType(Sidebar), matching: find.byType(Scrollable))
        .first;
    await tester.drag(list, const Offset(0, 3000)); // back to the top
    await tester.pump();
    await tester.scrollUntilVisible(item, 100, scrollable: list);
  }
  await tester.tap(item);
  await settle(tester);
}
