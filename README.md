# Kivren 1 Ember
A browser chat app running Qwen3.5-0.8B (Apache-2.0, by the Qwen team) on your own device.
The website runs the stock Qwen weights with a Kivren prompt. It is not a newly trained model yet.

## Setup
1. Create `.github/workflows/setup.yml` in your repo and paste in the contents of `GitHub/workflows/setup.yml`.
   GitHub only runs workflows from `.github`; the `GitHub` folder is a visible copy.
2. In Settings > Pages, set Source to "GitHub Actions".
3. Upload `kivren.zip` to the main page of the repo and wait for the Action to finish.

The Action saves the model (about 570 MB) in the `Model` folder.

## Use the model
1. Download these from onnx-community/Qwen3.5-0.8B-Text-ONNX on Hugging Face: config.json, generation_config.json,
   tokenizer.json, tokenizer_config.json, chat_template.jinja, onnx/model_q4.onnx, onnx/model_q4.onnx_data.
2. Open your site, tap Import model and select all 7 files. It loads automatically.
The browser keeps a copy. Clearing site data removes it.

## Train
Open training/train_kivren.ipynb in Google Colab, pick a T4 GPU and run all cells.
It produces a LoRA adapter. Using it on the website needs a further ONNX conversion, not included.
Check the dataset licenses before publishing.
