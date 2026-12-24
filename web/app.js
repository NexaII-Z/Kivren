import { AutoProcessor, Qwen3_5ForConditionalGeneration, TextStreamer, InterruptableStoppingCriteria } from "https://cdn.jsdelivr.net/npm/@huggingface/transformers@4";

const $ = (id) => document.getElementById(id);
const SYSTEM = "You are Kivren, a friendly assistant built on Qwen, strongest at coding. Put runnable code in ```python or ```js blocks. Say when you are unsure.";
const stopper = new InterruptableStoppingCriteria();
let history = JSON.parse(localStorage.getItem("kivren") || "[]");
let loaded, busy = false;

function add(role, text) {
  const el = document.createElement("div");
  el.className = "msg " + role;
  el.textContent = text;
  $("chat").append(el);
  el.scrollIntoView({ block: "end" });
  return el;
}

async function load() {
  const size = $("model").value;
  if (loaded?.size === size) return loaded;
  if (!navigator.gpu) throw new Error("This browser has no WebGPU. Try an up to date Chrome or Safari.");
  await loaded?.model.dispose();
  loaded = null;
  const id = `onnx-community/Qwen3.5-${size}-ONNX`;
  const progress_callback = (p) => { if (p.status === "progress") $("status").textContent = `Downloading ${p.file}: ${Math.round(p.progress)}%`; };
  const processor = await AutoProcessor.from_pretrained(id, { progress_callback });
  const model = await Qwen3_5ForConditionalGeneration.from_pretrained(id, {
    device: "webgpu",
    dtype: { embed_tokens: "q4", vision_encoder: "fp16", decoder_model_merged: "q4" },
    progress_callback,
  });
  return (loaded = { size, processor, model });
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
    const { processor, model } = await load();
    $("status").textContent = "Writing";
    const messages = [{ role: "system", content: SYSTEM }, ...history.slice(-8), { role: "user", content }];
    const prompt = processor.apply_chat_template(messages, { add_generation_prompt: true, enable_thinking: $("think").checked });
    const inputs = await processor.tokenizer(prompt, { add_special_tokens: false });
    let text = "";
    stopper.reset();
    const streamer = new TextStreamer(processor.tokenizer, {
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
    $("status").textContent = "If the page runs out of memory, choose 0.8B.";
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
