const CACHE = "kivren-model";
const root = new URL("model/", location.href);

async function startWorker() {
  if (!("serviceWorker" in navigator)) throw new Error("This browser cannot save the model. Do not use private mode.");
  await navigator.serviceWorker.register("sw.js");
  const registration = await navigator.serviceWorker.ready;
  if (navigator.serviceWorker.controller) return;
  await new Promise((resolve) => {
    navigator.serviceWorker.addEventListener("controllerchange", resolve, { once: true });
    registration.active.postMessage("claim");
  });
}

async function fetchPart(url, size) {
  for (let attempt = 1; ; attempt++) {
    try {
      const response = await fetch(url, { cache: "no-store" });
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      const data = await response.arrayBuffer();
      if (data.byteLength !== size) throw new Error("Incomplete download");
      return data;
    } catch (e) {
      if (attempt === 4) throw e;
      await new Promise((r) => setTimeout(r, attempt * 2000));
    }
  }
}

export async function prepareModel(onProgress) {
  await startWorker();
  await navigator.storage?.persist?.();
  const cache = await caches.open(CACHE);
  const manifestUrl = new URL("manifest.json", root);
  let response;
  try { response = await fetch(manifestUrl, { cache: "no-store" }); } catch {}
  if (response?.ok) await cache.put(manifestUrl, response);
  const saved = await cache.match(manifestUrl);
  if (!saved) throw new Error("The model is not on the site yet. Check that the GitHub Action finished.");
  const manifest = await saved.json();

  const parts = Object.values(manifest.files).flatMap((f) => f.parts);
  const urls = parts.map((p) => new URL(`${p.path}?v=${manifest.revision}`, root).href);
  const wanted = new Set([manifestUrl.href, ...urls]);
  for (const request of await cache.keys()) if (!wanted.has(request.url)) await cache.delete(request);

  const total = parts.reduce((sum, p) => sum + p.size, 0);
  let done = 0;
  for (let i = 0; i < parts.length; i++) {
    if (!(await cache.match(urls[i]))) {
      onProgress(`Saving model: ${Math.floor((done / total) * 100)}% of ${Math.round(total / 1e6)} MB`);
      await cache.put(urls[i], new Response(await fetchPart(urls[i], parts[i].size)));
    }
    done += parts[i].size;
  }
}
