Run python3 Tools/setup-models.py from the repository root before an iPhone build.
The script fetches the pinned Kokoro Core ML release and verifies MODEL-SHA256.txt.
The built app bundles these files and needs no internet for speech.
Large model files are intentionally excluded from Git.
