import 'package:material_ui/material_ui.dart';

/// N-20: the app's address, through a [Router] so the browser's history has a step for each view
/// (a plain Navigator app gets one entry, and Back leaves the app). The Navigator under it holds
/// only the shell's page; dialogs and sheets stack on it as before.
class AppRouter extends RouterDelegate<Uri>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<Uri> {
  AppRouter({required this.home});

  /// The shell's page.
  final Widget home;

  @override
  final navigatorKey = GlobalKey<NavigatorState>();

  Uri? _shown;

  /// The shell's handler for addresses the browser moves to while the app runs (Back, Forward, an
  /// edited address), still encoded: `/project/<id>?task=<id>`, `habits`, `project=Home`. Called
  /// at once, so what the shell then shows is what the Router reports.
  void Function(String location)? onLink;

  /// The shell says what is on screen; [replace] keeps it the same step in the history. Said
  /// again after each address the browser moves to, so one naming nothing is put back.
  void show(BuildContext context, Uri location, {required bool replace}) {
    void report() {
      _shown = location;
      notifyListeners();
    }

    replace
        ? Router.neglect(context, report)
        : Router.navigate(context, report);
  }

  @override
  Uri? get currentConfiguration => _shown;

  // The shell reads the start address itself (it decides the first view before this runs).
  @override
  Future<void> setInitialRoutePath(Uri configuration) async {}

  @override
  Future<void> setNewRoutePath(Uri configuration) async {
    final u = configuration;
    onLink?.call(u.hasQuery ? '${u.path}?${u.query}' : u.path);
  }

  @override
  Widget build(BuildContext context) => Navigator(
    key: navigatorKey,
    pages: [
      MaterialPage<void>(
        child: DeepLinkScope(router: this, child: home),
      ),
    ],
    onDidRemovePage: (_) {},
  );
}

/// Addresses are kept as they are; the shell parses them.
class AppRouteParser extends RouteInformationParser<Uri> {
  const AppRouteParser();

  @override
  Future<Uri> parseRouteInformation(RouteInformation routeInformation) async =>
      routeInformation.uri;

  @override
  RouteInformation restoreRouteInformation(Uri configuration) =>
      RouteInformation(uri: configuration);
}

/// The app's [AppRouter], for the shell under it.
class DeepLinkScope extends InheritedWidget {
  const DeepLinkScope({super.key, required this.router, required super.child});

  final AppRouter router;

  static AppRouter? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<DeepLinkScope>()?.router;

  @override
  bool updateShouldNotify(DeepLinkScope oldWidget) =>
      router != oldWidget.router;
}
