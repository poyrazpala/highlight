// Keeps the whole app on the device, so that it opens without a network. The build fills in the
// two lines below; a changed file changes the version, and the app is then fetched anew.
const VERSION = "@VERSION@";
const FILES = ["@FILES@"];

const PREFIX = "highlight-app-";
const CACHE = PREFIX + VERSION;

self.addEventListener("install", (event) => {
  event.waitUntil(caches.open(CACHE).then((cache) =>
    // "reload" goes past the browser's own cache, which may still hold the version before.
    cache.addAll(FILES.map((file) => new Request(file, { cache: "reload" })))));
});

// A new version waits until the app is closed: an open one keeps the files it started with.
self.addEventListener("activate", (event) => {
  event.waitUntil((async () => {
    for (const name of await caches.keys()) {
      if (name.startsWith(PREFIX) && name !== CACHE) await caches.delete(name);
    }
    await self.clients.claim();
  })());
});

self.addEventListener("fetch", (event) => {
  const { request } = event;
  if (request.method !== "GET" || !request.url.startsWith(self.registration.scope)) return;
  event.respondWith((async () => {
    const cache = await caches.open(CACHE);
    return (await cache.match(request, { ignoreSearch: true })) || fetch(request);
  })());
});
