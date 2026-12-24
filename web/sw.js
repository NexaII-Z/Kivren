const CACHE = "kivren-model";
const root = new URL("model/", self.registration.scope);

self.oninstall = () => self.skipWaiting();
self.onactivate = (e) => e.waitUntil(self.clients.claim());
self.onmessage = (e) => { if (e.data === "claim") e.waitUntil(self.clients.claim()); };

self.onfetch = (e) => {
  const url = new URL(e.request.url);
  if (url.origin !== root.origin || !url.pathname.startsWith(root.pathname)) return;
  const name = decodeURIComponent(url.pathname.slice(root.pathname.length));
  if (name === "manifest.json" || name.startsWith("parts/")) return;
  e.respondWith(assemble(e.request, name));
};

async function assemble(request, name) {
  const cache = await caches.open(CACHE);
  const manifest = await (await cache.match(new URL("manifest.json", root)))?.json();
  const file = manifest?.files[name];
  if (!file) return new Response("Not found", { status: 404 });

  let start = 0, end = file.size - 1, status = 200;
  const headers = { "Content-Type": name.endsWith(".json") ? "application/json" : "application/octet-stream" };
  const range = /bytes=(\d+)-(\d*)/.exec(request.headers.get("range") || "");
  if (range) {
    start = Number(range[1]);
    if (range[2]) end = Math.min(Number(range[2]), end);
    status = 206;
    headers["Content-Range"] = `bytes ${start}-${end}/${file.size}`;
  }
  headers["Content-Length"] = String(end - start + 1);
  if (request.method === "HEAD") return new Response(null, { status, headers });

  let index = 0, offset = 0;
  const body = new ReadableStream({
    async pull(controller) {
      while (index < file.parts.length) {
        const part = file.parts[index++];
        const from = offset;
        offset += part.size;
        if (offset <= start) continue;
        if (from > end) break;
        const saved = await cache.match(new URL(`${part.path}?v=${manifest.revision}`, root));
        if (!saved) return controller.error(new Error("Missing model part"));
        const bytes = new Uint8Array(await saved.arrayBuffer());
        controller.enqueue(bytes.subarray(Math.max(0, start - from), Math.min(part.size, end - from + 1)));
        return;
      }
      controller.close();
    },
  });
  return new Response(body, { status, headers });
}
