#include "my_application.h"

int main(int argc, char** argv) {
  // N-13 (spec/navigation.md): Flutter's GTK embedder deadlocks under Wayland when the compositor
  // resizes the window (tiling, fractional scales: the raster thread waits in Mesa's
  // eglSwapBuffers while GTK's main thread waits on it), so run through XWayland, which also gives
  // the desktop's own title bar, and fall back to Wayland where there is no X server. This
  // overrides GDK_BACKEND, which desktop sessions set for every app (often `wayland,x11`);
  // ATLAS_DESKTOP_WAYLAND=1 keeps Wayland, to test it.
  if (g_strcmp0(g_getenv("ATLAS_DESKTOP_WAYLAND"), "1") != 0) {
    g_setenv("GDK_BACKEND", "x11,wayland", TRUE);
  }
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
