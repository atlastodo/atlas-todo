import 'state_store.dart';

SyncStateStore createPlatformStateStore(String file, String key) =>
    PrefsStateStore(key);
