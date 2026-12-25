# Kivren
An iPhone and iPad app that runs AI models through your own API keys.

## Build
1. Put GitHub/workflows/setup.yml (from this zip) at .github/workflows/setup.yml
2. Optional: upload icon.png
3. Upload kivren.zip
4. The workflow saves project/ and this README in the repo and publishes Kivren.ipa under Releases.

Change the app by uploading a new kivren.zip. project/ is replaced from the zip each time.

## Use
Tap the model name, then "Add model". Paste an API key, pick models, tap Add.
Detected from the key: OpenAI (sk-proj-, sk-svcacct-), Anthropic, Google Gemini, OpenRouter, Groq, xAI, Cerebras, NVIDIA, Hugging Face.
For other keys (plain sk-, DeepSeek, Mistral, custom servers) choose the provider in the panel.
