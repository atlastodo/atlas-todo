// N-14b: the loading page takes the app's Theme setting (System, Light or Dark) before the app
// starts. The app keeps it under shared_preferences' key, JSON-encoded; anything else (a first
// visit, System) leaves the device's theme in charge.
(function () {
  try {
    var t = JSON.parse(localStorage.getItem('flutter.atlas.loadTheme') || 'null');
    if (t === 'light' || t === 'dark') document.documentElement.dataset.theme = t;
  } catch (e) {
    // No storage: the device's theme.
  }
})();
