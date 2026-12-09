{{flutter_js}}
{{flutter_build_config}}

// N-14 (spec/navigation.md): CanvasKit from this server (canvaskit/), never Google's CDN, which the
// server's Content-Security-Policy refuses: the page would stay blank.
_flutter.loader.load({
  config: { canvasKitBaseUrl: "canvaskit/" },
});
