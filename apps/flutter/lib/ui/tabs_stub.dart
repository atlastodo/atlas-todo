/// N-25: whether this copy may run the app. Outside the web there is one copy (the Linux app is
/// single-instance; Android has one activity).
Future<bool> tryActivateTab() async => true;

/// N-25: asks the tab that runs the app to step aside; done once this one may run it.
Future<void> takeOverTab() async {}

/// N-25: what this tab does (save) before it hands the app to another tab.
void onTabHandOver(Future<void> Function() save) {}
