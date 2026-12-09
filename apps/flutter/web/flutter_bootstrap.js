{{flutter_js}}
{{flutter_build_config}}

// N-14 (spec/navigation.md): CanvasKit from this server (canvaskit/), never Google's CDN, which the
// server's Content-Security-Policy refuses: the page would stay blank. The fallback fonts (emoji,
// symbols, other scripts) from this server too (fonts/fallback/, tool/fallback_fonts.sh), so no
// text is sent to Google.
_flutter.loader.load({
  config: {
    canvasKitBaseUrl: "canvaskit/",
    fontFallbackBaseUrl: "fonts/fallback/",
  },
});
