## v0.2.0-rc.2

v0.2.0-rc.1 was tagged but never published (its Android build failed), so this release carries its
changes too.

### Features
- The Flutter app replaces the React Native, Electron and TypeScript apps
- Rebuild the landing site in Dart

### Fixes
- The Linux app no longer freezes under Wayland, and a tiled window stays a desktop window
- The web app loads under the server's Content-Security-Policy
- Android release builds no longer fail on lint in third-party plugins
