const post = self.postMessage.bind(self);
self.onmessage = async ({ data: { lang, code } }) => {
  const out = [];
  const log = (...a) => out.push(a.map(String).join(" "));
  try {
    if (lang === "python") {
      const { loadPyodide } = await import("https://cdn.jsdelivr.net/pyodide/v0.27.7/full/pyodide.mjs");
      const py = await loadPyodide({ stdout: log, stderr: log });
      await py.runPythonAsync(code);
    } else {
      console.log = console.error = log;
      await new (Object.getPrototypeOf(async () => {}).constructor)(code)();
    }
  } catch (e) { log(e.message || e); }
  post(out.join("\n") || "(no output)");
};
