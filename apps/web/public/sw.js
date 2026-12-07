/*
 * The app's service worker (slice (j), the offline app): the app opens with no signal.
 *
 * Only the app's own files are kept (same origin as the page): the page, its scripts, styles,
 * fonts and icons. Nothing from the database, the directory or file storage is ever cached here:
 * those addresses are another origin and pass straight through. The tablet's jobs and work live
 * in IndexedDB (src/lib/offline), not here.
 *
 * Network first: with a signal you always get the newest app; with none, the last copy. Every
 * address in the app (/m/jobs/...) is the same single page, so with no signal a page address
 * falls back to the saved "/".
 *
 * The page also sends the list of files it loaded before this worker took over
 * ({type: "keep", urls}), so the first visit is enough to open offline afterwards.
 */
const CACHE = "hbs-app-v2";
const SHELL = "/";

self.addEventListener("install", (event) => {
  event.waitUntil(
    caches
      .open(CACHE)
      .then((cache) => cache.addAll([SHELL, "/manifest.webmanifest", "/icon.svg"]))
      .then(() => self.skipWaiting()),
  );
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim()),
  );
});

function sameOrigin(url) {
  return new URL(url, self.location.href).origin === self.location.origin;
}

async function keep(urls) {
  const cache = await caches.open(CACHE);
  await Promise.all(
    urls.filter(sameOrigin).map(async (u) => {
      if (await cache.match(u, { ignoreVary: true })) return;
      try {
        const res = await fetch(u, { credentials: "same-origin" });
        if (res.ok) await cache.put(u, res);
      } catch {
        // no signal right now: kept on the next visit
      }
    }),
  );
}

self.addEventListener("message", (event) => {
  const data = event.data;
  if (data && data.type === "keep" && Array.isArray(data.urls)) {
    event.waitUntil(keep(data.urls.filter((u) => typeof u === "string")));
  }
});

self.addEventListener("fetch", (event) => {
  const req = event.request;
  if (req.method !== "GET" || !sameOrigin(req.url)) return;
  const url = new URL(req.url);
  // Vite's live-reload pings: never cached.
  if (url.pathname.startsWith("/__vite")) return;
  const page = req.mode === "navigate";
  event.respondWith(
    (async () => {
      const cache = await caches.open(CACHE);
      try {
        const res = await fetch(req);
        if (res.ok && res.type === "basic") {
          await cache.put(page ? SHELL : req, res.clone());
        }
        return res;
      } catch (e) {
        // ignoreVary: the dev server answers "Vary: Origin", and the files kept for the first visit
        // were fetched here without the Origin header a page's script request carries.
        const saved = await cache.match(page ? SHELL : req, { ignoreVary: true });
        if (saved) return saved;
        throw e;
      }
    })(),
  );
});
