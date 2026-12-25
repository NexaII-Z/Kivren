# Kivren

A chat and coding assistant for iPhone and iPad that runs on your own API keys. Pick the provider and models you want, and use them all from one app.

## Features

**Bring your own models**
- Paste an API key and Kivren checks it, lists the available models and adds the ones you pick.
- Detects OpenAI, Anthropic, Google Gemini, OpenRouter, Groq, xAI, Cerebras, NVIDIA and Hugging Face keys.
- DeepSeek, Mistral and other OpenAI-compatible servers can be chosen by hand.
- Switch models from the chat screen.
- Free models are listed first for OpenRouter and Gemini.

**Chat**
- Chats are named by the model. Long messages fold with Show more.
- Sidebar with New, Search, Projects, Library and Code.
- Replies can continue in the background on iOS 26, with a notification when done.
- Compact menus for attachments and model selection.
- Streaming replies, with the model's thinking shown separately when it is provided.
- No built-in system prompt. Add your own rules and memory in Settings if you want them.
- Effort levels (Low, Normal, High) and Extra Thinking.
- Optional web search.
- Voice input and read aloud.
- Attach text files, code, PDFs or photos. Photos are read on the device and sent as text.

**Code**
- HTML and JavaScript in replies are run and checked, and errors are sent back to the model to fix.
- Build requests get a short confirmation, then the finished files and an explanation.
- Files panel: every file the AI makes, one folder per chat. HTML files run inside the app.
- Built-in workspace with a file editor, HTML preview and a small command line.
- Copy, save and share code.

## Privacy
- API keys are stored in the iOS Keychain, or in a protected file inside the app if the install can't use the Keychain.
- Chats are stored on your device. Messages are sent to the provider you choose.
- Web search sends your message to DuckDuckGo, or Wikipedia if that fails.
- Some free models log prompts, so don't send secrets through them.

## Build

The app is built by GitHub Actions, so no Mac is needed.

1. Add `setup.yml` as `.github/workflows/setup.yml`.
2. Optional: add `icon.png` to the repository root.
3. Upload `kivren.zip` to the repository root.
4. Download `Kivren.ipa` from **Releases** and install it with a sideloading tool. The IPA is unsigned.

Requires iOS 17 or later.

To update, upload a new `kivren.zip`. The workflow replaces `project/` and `README.md` with the contents of the zip.

## Effort and thinking

| Setting | Thinking (OpenRouter) | Code fix attempts |
|---|---|---|
| Low | Off where the model allows it | 1 |
| Normal | Low | 3 |
| High | High | 5 |

Greetings turn thinking off where possible. Extra Thinking asks for high thinking and adds a self-check. With other providers, the model uses its own default.
