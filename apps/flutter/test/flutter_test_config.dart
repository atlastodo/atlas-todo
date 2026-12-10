// Runs before every test file: Atlas Todo's definition registered with the sync client's field
// policy, as main() does, and an in-memory secure store for the session vault (SY-A-17), which a
// test has no keyring for.

import 'dart:async';

import 'package:atlas/sync/todo_sync.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  registerTodoApp();
  FlutterSecureStorage.setMockInitialValues({});
  await testMain();
}
