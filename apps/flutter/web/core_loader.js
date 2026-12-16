// The Rust client core (tool/build_core.sh web): window.atlasCore once window.atlasCoreReady
// settles. A file, not an inline script: the server's Content-Security-Policy allows scripts from
// this origin only (spec/navigation.md N-14). Loaded as a module, before flutter_bootstrap.js.
window.atlasCoreReady = new Promise((resolve, reject) => {
  import("./core/atlas_bridge.js")
    .then(({ default: init, call }) =>
      init({ module_or_path: new URL("./core/atlas_bridge_bg.wasm", import.meta.url) }).then(() => {
        window.atlasCore = { call };
        resolve();
      }),
    )
    .catch(reject);
});
