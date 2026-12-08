/**
 * Installs the service worker (public/sw.js) so the app opens with no signal and can be added to
 * the home screen (public/manifest.webmanifest). Then tells it every file this page already
 * loaded, so the very first visit is enough to open offline later.
 */
export function installOfflineApp(): void {
  if (typeof navigator === "undefined" || !("serviceWorker" in navigator)) return;
  void navigator.serviceWorker
    .register("/sw.js", { scope: "/" })
    .then(() => navigator.serviceWorker.ready)
    .then((reg) => {
      const urls = [
        new URL("/", window.location.href).href,
        ...performance.getEntriesByType("resource").map((e) => e.name),
      ].filter((u) => {
        try {
          return new URL(u).origin === window.location.origin;
        } catch {
          return false;
        }
      });
      reg.active?.postMessage({ type: "keep", urls });
    })
    .catch(() => {
      // No service worker (old browser, private window): the app still works online.
    });
}
