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

const manifestUrl = new URL("manifest.json", root);
const partUrl = (manifest, part) => new URL(`${part.path}?v=${manifest.revision}`, root).href;
const allParts = (manifest) => Object.values(manifest.files).flatMap((f) => f.parts);

async function zipEntries(file) {
  const tail = new DataView(await file.slice(-65557).arrayBuffer());
  let end = tail.byteLength - 22;
  while (end >= 0 && tail.getUint32(end, true) !== 0x06054b50) end--;
  if (end < 0) throw new Error("That file is not a complete ZIP.");
  const size = tail.getUint32(end + 12, true), start = tail.getUint32(end + 16, true);
  const view = new DataView(await file.slice(start, start + size).arrayBuffer());
  const entries = new Map();
  for (let at = 0; at < size; ) {
    const length = view.getUint16(at + 28, true);
    const name = new TextDecoder().decode(new Uint8Array(view.buffer, at + 46, length));
    entries.set(name, { method: view.getUint16(at + 10, true), size: view.getUint32(at + 20, true), offset: view.getUint32(at + 42, true) });
    at += 46 + length + view.getUint16(at + 30, true) + view.getUint16(at + 32, true);
  }
  return entries;
}

async function unzip(file, entry) {
  const header = new DataView(await file.slice(entry.offset, entry.offset + 30).arrayBuffer());
  const from = entry.offset + 30 + header.getUint16(26, true) + header.getUint16(28, true);
  const data = file.slice(from, from + entry.size);
  if (entry.method === 0) return data.arrayBuffer();
  return new Response(data.stream().pipeThrough(new DecompressionStream("deflate-raw"))).arrayBuffer();
}

export async function importZip(file, onProgress) {
  await navigator.storage?.persist?.();
  const entries = await zipEntries(file);
  const found = [...entries.keys()].find((n) => /(^|\/)Model\/manifest\.json$/.test(n));
  if (!found) throw new Error("No Model folder in that ZIP. Download the ZIP of your repo after the Action finishes.");
  const folder = found.slice(0, -"manifest.json".length);
  const text = new TextDecoder().decode(await unzip(file, entries.get(found)));
  const manifest = JSON.parse(text);
  const cache = await caches.open(CACHE);
  await cache.delete(manifestUrl);
  for (const request of await cache.keys()) await cache.delete(request);
  const parts = allParts(manifest);
  for (let i = 0; i < parts.length; i++) {
    onProgress(`Importing: ${i + 1} of ${parts.length}`);
    const entry = entries.get(folder + parts[i].path);
    const data = entry && (await unzip(file, entry));
    if (data?.byteLength !== parts[i].size) throw new Error("The ZIP is missing part of the model.");
    await cache.put(partUrl(manifest, parts[i]), new Response(data));
  }
  await cache.put(manifestUrl, new Response(text));
}

export async function hasModel() {
  const cache = await caches.open(CACHE);
  const saved = await cache.match(manifestUrl);
  if (!saved) return false;
  const manifest = await saved.json();
  for (const part of allParts(manifest)) if (!(await cache.match(partUrl(manifest, part)))) return false;
  return true;
}

export async function prepareModel() {
  if (!(await hasModel())) throw new Error("Tap Import model and choose your model files.");
  await startWorker();
}

const FILES = ["config.json", "generation_config.json", "tokenizer.json", "tokenizer_config.json",
  "chat_template.jinja", "onnx/model_q4.onnx", "onnx/model_q4.onnx_data"];
const PART = 20 * 1024 * 1024;

export async function importFiles(list, onProgress) {
  const picked = new Map([...list].map((f) => [f.name.replace(/ ?\(\d+\)/, ""), f]));
  const missing = FILES.map((n) => n.split("/").pop()).filter((n) => !picked.has(n));
  if (missing.length) throw new Error(`Also select: ${missing.join(", ")}`);
  for (const name of FILES.filter((n) => n.endsWith(".json"))) {
    try { JSON.parse(await picked.get(name).text()); } catch {
      throw new Error(`${name} is empty or broken (${picked.get(name).size} bytes). Download it again.`);
    }
  }
  if (picked.get("model_q4.onnx_data").size < 500e6) throw new Error("model_q4.onnx_data is incomplete. Download it again.");
  await navigator.storage?.persist?.();
  const cache = await caches.open(CACHE);
  for (const request of await cache.keys()) await cache.delete(request);
  const manifest = { revision: String(Date.now()), files: {} };
  for (const name of FILES) {
    const file = picked.get(name.split("/").pop());
    const parts = [];
    for (let at = 0; at < file.size; at += PART) {
      onProgress(`Importing ${file.name}: ${Math.floor((at / file.size) * 100)}%`);
      const chunk = file.slice(at, at + PART);
      const part = { path: `parts/${file.name}.${parts.length}`, size: chunk.size };
      await cache.put(partUrl(manifest, part), new Response(await chunk.arrayBuffer()));
      parts.push(part);
    }
    manifest.files[name] = { size: file.size, parts };
  }
  await cache.put(manifestUrl, new Response(JSON.stringify(manifest)));
}
