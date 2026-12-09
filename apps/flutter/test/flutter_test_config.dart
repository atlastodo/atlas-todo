// Runs before every test file: Atlas Todo's definition registered with the sync client's field
// policy, as main() does.

import 'dart:async';

import 'package:atlas/sync/todo_sync.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  registerTodoApp();
  await testMain();
}
