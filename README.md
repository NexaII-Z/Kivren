# Kivren 1 Ember
A browser chat app running Qwen3.5 (Apache-2.0, by the Qwen team) on your own device.
The website runs the stock Qwen weights with a Kivren prompt. It is not a newly trained model yet.

## Train
Open training/train_kivren.ipynb in Google Colab, pick a T4 GPU and run all cells.
It produces a LoRA adapter. Using it on the website needs a further ONNX conversion, not included.
Check the dataset licenses before publishing.
