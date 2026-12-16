// ATLAS offline shell. Only static files are cached: API responses and auth
// routes always go to the network, so no school data or session is stored here.
const CACHE = "atlas-shell-v34";
const BASE = new URL("./", self.location).href;
const SHELL = [
  BASE,
  BASE + "index.html",
  BASE + "favicon-64.png",
  BASE + "manifest.json",
  BASE + "atlas-config.js",
  BASE + "atlas-standalone.js",
  BASE + "assets/atlas-sidebar-logo.jpg",
  BASE + "assets/apple-touch-icon.png",
  BASE + "assets/icon-192.png",
  BASE + "assets/icon-512.png",
  BASE + "assets/icon-512-maskable.png"
];

self.addEventListener("install", event => {
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE);
    await Promise.all(SHELL.map(async url => {
      try {
        const response = await fetch(new Request(url, { cache: "reload" }));
        if (response.ok) await cache.put(url, response);
      } catch (error) {
        // A missing optional file must not block the install.
      }
    }));
    await self.skipWaiting();
  })());
});

self.addEventListener("activate", event => {
  event.waitUntil((async () => {
    const keys = await caches.keys();
    await Promise.all(keys.filter(key => key !== CACHE).map(key => caches.delete(key)));
    await self.clients.claim();
  })());
});

self.addEventListener("fetch", event => {
  const request = event.request;
  if (request.method !== "GET") return;
  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;
  if (url.pathname.indexOf("/api/") !== -1 || url.pathname.indexOf("/auth/") !== -1) return;

  if (request.mode === "navigate") {
    event.respondWith((async () => {
      try {
        return await fetch(request);
      } catch (error) {
        const cache = await caches.open(CACHE);
        return (await cache.match(BASE + "index.html")) || (await cache.match(BASE)) || Response.error();
      }
    })());
    return;
  }

  event.respondWith((async () => {
    const cache = await caches.open(CACHE);
    const hit = await cache.match(request);
    if (hit) return hit;
    const response = await fetch(request);
    if (response.ok) cache.put(request, response.clone());
    return response;
  })());
});
