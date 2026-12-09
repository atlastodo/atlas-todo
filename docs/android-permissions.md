# Android permissions

Every permission the Android app declares, and why. The release build checks its merged manifest
against the table below (`scripts/check-android-permissions.mjs`), so a dependency update that
adds a permission fails the release instead of reaching users. To accept a new one, add a row
here; to drop one, remove it in `apps/flutter/android/app/src/main/AndroidManifest.xml`
(`<uses-permission … tools:node="remove"/>`) and remove its row.

Check a local build with `node scripts/check-android-permissions.mjs` after `release android`.

## Declared

| Permission                                                  | Asked for                            | What it is for                                                                                                                                                                                                                                                                                                |
| ----------------------------------------------------------- | ------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `android.permission.INTERNET`                               | No (granted at install)              | Syncing with your server.                                                                                                                                                                                                                                                                                     |
| `android.permission.POST_NOTIFICATIONS`                     | Yes, Android 13+                     | Reminders and the focus timer's phase-end alert. Asked only after the app explains why (the permissions drawer after onboarding, or when you turn reminders on or add one). Everything else works without it.                                                                                                 |
| `android.permission.SCHEDULE_EXACT_ALARM`                   | Yes, Android 12+, in system settings | Reminders firing on time. Without it Android delivers them late (Doze can hold them back about 10 minutes). Android 14+ leaves it off for new installs; the permissions drawer links to the "Alarms & reminders" page. `USE_EXACT_ALARM` is not used: Google Play reserves it for alarm clocks and calendars. |
| `android.permission.RECEIVE_BOOT_COMPLETED`                 | No (granted at install)              | Re-booking scheduled reminders after a reboot or an app update (flutter_local_notifications).                                                                                                                                                                                                                          |
| `android.permission.VIBRATE`                                | No (granted at install)              | Haptic feedback.                                                                                                                                                                                                                                                                                              |
| `${applicationId}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` | No (internal to the app)             | AndroidX's signature permission that keeps the app's runtime-registered receivers private to it.                                                                                                                                                                                                              |

## Removed

Dependencies declare these, but the app does not use what they guard, so the app's
`AndroidManifest.xml` strips them (`tools:node="remove"`):

- `USE_BIOMETRIC`, `USE_FINGERPRINT`: androidx.biometric's, pulled in by the passkeys' Credential
  Manager. The system's passkey prompt does the biometric check itself.

Up to 0.1.x (the React Native app) more were stripped: storage, audio, `SYSTEM_ALERT_WINDOW`,
`ACCESS_WIFI_STATE`, push (`c2dm.permission.RECEIVE`), Play's install referrer and the launcher
badge permissions, all declared by Expo modules the Flutter app does not use.
