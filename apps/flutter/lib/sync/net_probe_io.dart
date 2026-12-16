import 'dart:io';

/// Whether any network interface other than loopback has an address.
Future<bool> deviceHasNetwork() async {
  try {
    final list = await NetworkInterface.list();
    return list.any((i) => i.addresses.any((a) => !a.isLoopback));
  } catch (_) {
    return true;
  }
}
