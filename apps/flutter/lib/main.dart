// Atlas Todo, ported to Flutter. A local-first port of https://github.com/atlastodo/atlas-todo
// (AGPL-3.0-only): the task rules, recurrence, quick add and filters are ported from
// packages/todo-core and checked against its test vectors (test/vectors_test.dart).

import 'dart:async';

import 'package:flutter/foundation.dart'
    show
        LicenseEntryWithLineBreaks,
        LicenseRegistry,
        TargetPlatform,
        defaultTargetPlatform,
        kDebugMode,
        kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'core/quick_add.dart';
import 'core/strings.dart';

import 'package:atlas_client/crypto/bytes.dart';
import 'package:atlas_client/crypto/primitives.dart';
import 'package:atlas_client/listeners.dart';
import 'package:atlas_client/atlas_client.dart' show coreReady;

import 'data/attachments.dart';
import 'data/blob_cache.dart';
import 'data/chime.dart';
import 'data/store.dart';
import 'sync/session_vault.dart' show lockAppFolder;
import 'sync/account_controller.dart';
import 'sync/todo_sync.dart';
import 'ui/browser_menu.dart';
import 'ui/errors.dart';
import 'ui/widgets/announcer.dart';
import 'ui/other_tab.dart';
import 'ui/page_language.dart';
import 'ui/tabs.dart';
import 'ui/deep_link.dart';
import 'ui/screens/account.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';
import 'data/notifications.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // N-24: an unexpected error is logged and shown as a short message, and a start that fails
  // says so instead of leaving a blank window.
  installErrorHandlers();
  try {
    await _start();
  } on Object catch (e, st) {
    debugPrint('could not start: $e\n$st');
    runApp(StartupFailure(error: e));
  }
}

Future<void> _start() async {
  // N-25: on the web, a tab opened while another runs the app waits until it is used here.
  if (!await tryActivateTab()) await waitForThisTab();
  lockPhonePortrait();
  browserMenuOnlyInTextFields(web: kIsWeb);
  await coreReady(); // the Rust client core (WebAssembly on the web)
  registerTodoApp();
  // The bundled Inter font's licence, next to the packages' in the licences page.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Inter',
    ], await rootBundle.loadString('assets/fonts/inter/OFL.txt'));
  });
  atlasLog = debugPrint;
  final lexicons = QuickAddLexicons.fromJson(
    await rootBundle.loadString('assets/quick_add_lexicons.json'),
  );
  // SY-A-17: on Linux the app's folder is this user's alone.
  await lockAppFolder();
  final store = AppStore(lexicons);
  await store.refreshDeviceZone();
  // SE-7c: a dev build starts with the sample data (its storage is its own app's).
  await store.load(demo: kDebugMode);
  // A browser check of the WASM Argon2id (`--dart-define=ATLAS_SELFTEST=argon2`): the result
  // goes to the console. Never in a normal build.
  if (const String.fromEnvironment('ATLAS_SELFTEST') == 'argon2') {
    unawaited(argon2SelfTest());
  }
  store.attachmentService = AttachmentService(BlobCache.platform());
  await _loadLanguage(store.prefs.language);
  store.languageLoader = _loadLanguage;
  store.reminderService = ReminderService(store, LocalNotifier());
  store.focus.chime = () => unawaited(playChime()); // FO-4
  unawaited(store.reminderService!.start());
  final account = AccountController(store);
  await account.load();
  // L-6: what has been in the trash for 30 days goes, now and every 6 hours.
  unawaited(account.sweepTrash());
  Timer.periodic(const Duration(hours: 6), (_) => account.sweepTrash());
  // N-25: before another tab takes the app over, everything is saved.
  onTabHandOver(account.saveForHandOver);
  runApp(
    StoreScope(
      store: store,
      child: AccountScope(account: account, child: const AtlasApp()),
    ),
  );
}

/// L10N-1: the app's text in [lang], and on the web the page's `lang` with it.
Future<void> _loadLanguage(String lang) async {
  await Strings.load(lang, rootBundle.loadString);
  setPageLanguage(Strings.language);
}

class AtlasApp extends StatefulWidget {
  const AtlasApp({super.key});

  @override
  State<AtlasApp> createState() => _AtlasAppState();
}

class _AtlasAppState extends State<AtlasApp> {
  // N-20: the address follows the shell, and Back and Forward step through the views.
  final _delegate = AppRouter(home: const AppShell());
  late final _provider = PlatformRouteInformationProvider(
    initialRouteInformation: RouteInformation(
      uri: Uri.parse(
        WidgetsBinding.instance.platformDispatcher.defaultRouteName,
      ),
    ),
  );
  late final _router = RouterConfig<Uri>(
    routerDelegate: _delegate,
    routeInformationParser: const AppRouteParser(),
    routeInformationProvider: _provider,
    backButtonDispatcher: RootBackButtonDispatcher(),
  );

  @override
  void dispose() {
    _delegate.dispose();
    _provider.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return MaterialApp.router(
      title: 'Atlas Todo',
      debugShowCheckedModeBanner: false,
      themeMode: store.prefs.themeMode,
      // L10N-1: Material's own words (date pickers, dialogs) in the app's language.
      locale: Locale(Strings.language),
      supportedLocales: [for (final l in appLanguages.keys) Locale(l)],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: buildTheme(store.prefs.accent, false),
      darkTheme: buildTheme(store.prefs.accent, true),
      routerConfig: _router,
      // N-27: screen-reader announcements for what changes on its own.
      builder: (context, child) => Announcer(child: child!),
    );
  }
}

/// The core's 64 MiB vector (phc-t2-m16-p1) through [argon2id]; `argon2 ok <ms>` or `argon2 FAIL`.
Future<void> argon2SelfTest() async {
  final sw = Stopwatch()..start();
  final out = await argon2id(
    utf8Bytes('password'),
    utf8Bytes('somesalt'),
    memoryKib: 65536,
    iterations: 2,
    parallelism: 1,
  );
  final ok =
      bytesToHex(out) ==
      '09316115d5cf24ed5a15a31a3ba326e5cf32edc24702987c02b6566f61913cf7';
  debugPrint(
    'ATLAS_SELFTEST ${ok ? 'argon2 ok ${sw.elapsedMilliseconds}ms' : 'argon2 FAIL'}',
  );
}

/// N-15: a phone (shortest side under 600 logical px) stays in portrait; a tablet rotates.
/// Elsewhere (the web, the desktop) there is nothing to lock.
void lockPhonePortrait() {
  final mobile =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  if (!mobile) return;
  final views = WidgetsBinding.instance.platformDispatcher.views;
  if (views.isEmpty) return;
  final view = views.first;
  if (view.physicalSize.isEmpty || view.devicePixelRatio <= 0) return;
  final size = view.physicalSize / view.devicePixelRatio;
  if (size.shortestSide < 600) {
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  }
}
