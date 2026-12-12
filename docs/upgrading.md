# Upgrading

What a user of the previous minor version has to do, beyond installing the new one. A release that
moves to a new minor version opens its notes with the matching section here (see
[releasing.md](./releasing.md)). The server's side is core's
[docs/upgrading.md](https://github.com/atlastodo/atlas/blob/main/docs/upgrading.md).

## From 0.1

Atlas Todo 0.2 is a new app (Flutter, for Android, the web and the Linux desktop). It does not
read what 0.1 kept on the device, so:

- **Synced to an account:** your data comes back when you sign in to the new app. If you have not
  signed in with 0.1 for a long time, sign in with 0.1 once before updating: 0.2 refuses the older
  password scheme, and that sign-in upgrades the account.
- **Kept only on this device:** before updating, export it from 0.1 (Settings → Data → Export),
  then in 0.2 use Settings → Data → Import. 0.2 reads 0.1's export file.
- **Android** updates in place from the Play Store or the APK; the steps above still apply.
- **Linux desktop:** the Electron tarball (`atlas-desktop-*.tar.gz`) is replaced by the release
  page's `atlas-todo-X.Y.Z-linux-x86_64.tar.gz`; remove the old one after moving your data. With
  Nix, the flake's `atlas-desktop` package now builds the new app.
- **Web:** the server serves the new app at the same address once it is updated.
- **Shared projects:** a commenter on 0.1 can no longer comment once the server runs 0.2; updating
  the app fixes it.
