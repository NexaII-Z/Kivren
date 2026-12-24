import { env, AutoTokenizer, AutoModelForCausalLM, TextStreamer, InterruptableStoppingCriteria } from "https://cdn.jsdelivr.net/npm/@huggingface/transformers@4";
import { prepareModel, hasModel, importZip, importFiles } from "./model-store.js";

env.allowLocalModels = false;
env.useBrowserCache = false;
env.remoteHost = new URL("./", location.href).href;
env.remotePathTemplate = "model/";

const $ = (id) => document.getElementById(id);
const SYSTEM = "You are Kivren, a friendly assistant built on Qwen, strongest at coding. Put runnable code in ```python or ```js blocks. Say when you are unsure.";
const stopper = new InterruptableStoppingCriteria();
let history = JSON.parse(localStorage.getItem("kivren") || "[]");
let loading, busy = false;

function add(role, text) {
  const el = document.createElement("div");
  el.className = "msg " + role;
  el.textContent = text;
  $("chat").append(el);
  el.scrollIntoView({ block: "end" });
  return el;
}

const status = (text) => { $("status").textContent = text; };

async function start() {
  if (!navigator.gpu) throw new Error("This browser has no WebGPU. Try an up to date Chrome or Safari.");
  await prepareModel();
  status("Starting the model");
  localStorage.setItem("kivren-starting", "1");
  try {
    const tokenizer = await AutoTokenizer.from_pretrained("kivren");
    const model = await AutoModelForCausalLM.from_pretrained("kivren", { device: "webgpu", dtype: "q4" });
    status("Warming up");
    await model.generate({ ...(await tokenizer("hi")), max_new_tokens: 1 });
    status("Ready. Answers can be wrong.");
    return { tokenizer, model };
  } finally {
    localStorage.removeItem("kivren-starting");
  }
}

function load() {
  loading ??= start().catch((e) => { loading = null; throw e; });
  return loading;
}

async function research(query) {
  const url = "https://en.wikipedia.org/w/api.php?action=query&format=json&origin=*&generator=search&gsrlimit=3&prop=extracts&exintro=1&explaintext=1&exlimit=3&gsrsearch=" + encodeURIComponent(query);
  const data = await (await fetch(url)).json();
  return Object.values(data.query?.pages || {}).map((p) => `${p.title}: ${p.extract.slice(0, 600)}`).join("\n");
}

function runButtons(el, text) {
  for (const [, lang, code] of text.matchAll(/```(python|py|javascript|js)\n([\s\S]*?)```/g)) {
    const button = document.createElement("button");
    button.textContent = `Run ${lang} and check`;
    button.onclick = () => {
      if (busy) return;
      $("status").textContent = "Running code";
      const worker = new Worker("run.js", { type: "module" });
      const finish = (output) => {
        clearTimeout(timer);
        worker.terminate();
        ask(`I ran your code. Output:\n${output.slice(0, 2000)}\nCheck it and fix any problem.`);
      };
      const timer = setTimeout(() => finish("Stopped after 60 seconds."), 60000);
      worker.onmessage = (e) => finish(e.data);
      worker.onerror = (e) => finish(e.message);
      worker.postMessage({ lang: lang.startsWith("py") ? "python" : "js", code });
    };
    el.append(document.createElement("br"), button);
  }
}

async function ask(question) {
  if (busy) return;
  busy = true;
  $("send").textContent = "Stop";
  add("user", question);
  const reply = add("assistant", "…");
  try {
    let content = question;
    if ($("research").checked) {
      $("status").textContent = "Searching Wikipedia";
      content += "\n\nWikipedia notes (may be unrelated):\n" + await research(question.slice(0, 200));
    }
    const { tokenizer, model } = await load();
    $("status").textContent = "Writing";
    const messages = [{ role: "system", content: SYSTEM }, ...history.slice(-8), { role: "user", content }];
    const prompt = tokenizer.apply_chat_template(messages, { tokenize: false, add_generation_prompt: true, enable_thinking: $("think").checked });
    const inputs = await tokenizer(prompt, { add_special_tokens: false });
    let text = "";
    stopper.reset();
    const streamer = new TextStreamer(tokenizer, {
      skip_prompt: true,
      skip_special_tokens: true,
      callback_function: (t) => { text += t; reply.textContent = text; reply.scrollIntoView({ block: "end" }); },
    });
    await model.generate({ ...inputs, max_new_tokens: 1024, do_sample: false, repetition_penalty: 1.1, streamer, stopping_criteria: stopper });
    const answer = text.split("</think>").pop().trim();
    history.push({ role: "user", content: question }, { role: "assistant", content: answer });
    localStorage.setItem("kivren", JSON.stringify(history.slice(-30)));
    runButtons(reply, answer);
    $("status").textContent = "Ready. Answers can be wrong.";
  } catch (e) {
    reply.textContent = "Could not answer: " + e.message;
    status("Close other tabs and apps, then send again. Your imported model is kept.");
  }
  busy = false;
  $("send").textContent = "Send";
}

for (const m of history) add(m.role, m.content);
$("send").onclick = () => {
  if (busy) return stopper.interrupt();
  const q = $("input").value.trim();
  if (q) { $("input").value = ""; ask(q); }
};
$("new").onclick = () => {
  if (busy) return;
  history = [];
  localStorage.removeItem("kivren");
  $("chat").replaceChildren();
};

if (localStorage.getItem("kivren-starting")) {
  localStorage.removeItem("kivren-starting");
  status("The last start did not finish. Close other tabs, then send a message to retry.");
} else {
  hasModel().then((yes) => (yes ? load() : status("Tap Import model and choose your model files."))).catch((e) => status(e.message));
}
$("zip").onchange = async () => {
  const files = [...$("zip").files];
  if (!files.length || busy) return;
  busy = true;
  try {
    await loading?.catch(() => {});
    await (await loading)?.model.dispose();
    loading = null;
    if (files.length === 1 && files[0].name.endsWith(".zip")) await importZip(files[0], status);
    else await importFiles(files, status);
    await load();
  } catch (e) {
    status(e.message);
  }
  busy = false;
  $("zip").value = "";
};
