// SY-A-10b: the install key outlives a sign-out; a browser names itself by browser and system.

import 'package:atlas/sync/account_controller.dart';
import 'package:atlas/sync/device_identity.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sync_engine_test.dart' show emptyStore;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the install key is made once and kept across a sign-out (SY-A-10b)',
    () async {
      SharedPreferences.setMockInitialValues({});
      final key = await installKey();
      expect(key, hasLength(greaterThanOrEqualTo(40)));
      final c = AccountController(emptyStore());
      await c.signOut(serverToo: false);
      expect(await installKey(), key);
      SharedPreferences.setMockInitialValues({});
      expect(await installKey(), isNot(key), reason: 'another install');
    },
  );

  test('a browser is named by browser and system (SY-A-10b)', () {
    WebBrowserInfo b(String ua, String platform) =>
        WebBrowserInfo.fromMap({'userAgent': ua, 'platform': platform});
    expect(
      webDeviceName(
        b(
          'Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0',
          'Linux x86_64',
        ),
      ),
      'Firefox on Linux',
    );
    expect(
      webDeviceName(
        b(
          'Mozilla/5.0 (Linux; Android 16; Pixel 11 Pro) AppleWebKit/537.36 (KHTML, like Gecko) '
              'Chrome/142.0 Mobile Safari/537.36',
          'Linux armv81',
        ),
      ),
      'Chrome on Android',
    );
  });
}
