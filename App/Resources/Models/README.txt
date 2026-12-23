Run python3 Tools/setup-models.py from the repository root before an iPhone build.
The script downloads the pinned Kokoro speech models and English voices, joins and
compiles the models and verifies them against MODEL-SHA256.txt.
The built app bundles these files and needs no internet for speech.
Large model files are intentionally excluded from Git.
