/// Whether this platform's storage can be evicted (and so asked to persist).
const storageEvictable = false;

/// Whether the browser promised to keep the data; null where it cannot be asked.
Future<bool?> storagePersisted() async => null;

/// Asks the browser to keep the data; whether it agreed.
Future<bool> requestStoragePersist() async => true;
