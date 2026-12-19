const SHELL = "studymate-shell-v5";
// The install request and module script can differ in their Origin headers.
// These same-origin assets have content-hashed URLs and never vary by profile.
const staticAsset = (url) =>
  url.origin === self.location.origin &&
  (url.pathname.startsWith("/assets/") ||
    url.pathname.startsWith("/catalog/files/"));
self.addEventListener("install", (event) => {
  event.waitUntil(
    (async () => {
      const response = await fetch("/shell-manifest.json", {
        cache: "no-store",
      });
      if (!response.ok) throw Error("Application shell manifest unavailable");
      const assets = await response.json();
      const cache = await caches.open(SHELL);
      await cache.addAll(["/", "/index.html", "/studymate.svg", ...assets]);
    })(),
  );
  self.skipWaiting();
});
self.addEventListener("activate", (event) =>
  event.waitUntil(
    Promise.all([
      self.clients.claim(),
      caches
        .keys()
        .then((keys) =>
          Promise.all(
            keys
              .filter(
                (key) => key.startsWith("studymate-shell-") && key !== SHELL,
              )
              .map((key) => caches.delete(key)),
          ),
        ),
    ]),
  ),
);
self.addEventListener("fetch", (event) => {
  const u = new URL(event.request.url);
  if (
    event.request.method !== "GET" ||
    (u.pathname.startsWith("/catalog/") &&
      !u.pathname.endsWith(".pdf") &&
      !u.pathname.endsWith(".mp3"))
  )
    return;
  event.respondWith(
    (async () => {
      // An opened PDF is a navigation too. It must never overwrite the app shell.
      if (u.pathname.startsWith("/catalog/")) {
        return (
          (await caches.match(event.request, { ignoreVary: staticAsset(u) })) ??
          fetch(event.request)
        );
      }
      if (event.request.mode === "navigate" && u.pathname === "/") {
        try {
          const r = await fetch(event.request);
          if (r.ok) (await caches.open(SHELL)).put("/index.html", r.clone());
          return r;
        } catch {
          return (await caches.match("/index.html")) ?? Response.error();
        }
      }
      const cached = await caches.match(event.request, {
        ignoreVary: staticAsset(u),
      });
      if (cached) return cached;
      const r = await fetch(event.request);
      if (
        r.ok &&
        (u.pathname.startsWith("/assets/") || u.pathname.endsWith(".mp3"))
      )
        (await caches.open(SHELL)).put(event.request, r.clone());
      return r;
    })(),
  );
});
