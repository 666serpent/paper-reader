# Validation — 0.4.0 (6)

Checked locally on 2026-12-11 with Xcode 27.2 and macOS 27.2.1. The iPhone target is arm64, minimum iOS 18. No simulator runtime was downloaded and this update was not installed on a phone.

- **iPhone build:** Xcode, StillReader scheme, Any iOS Device (arm64), Debug — succeeded. Display name Paper, version 0.4.0 build 6; existing local bundle identifier preserved. The app contains all 28 English voices and both Core ML model components.
- **Swift package suite:** 21 cases, 19 passed, 2 audio-unit cases skipped by the restricted CLI host, no failures.
- **Native ReaderAudioTests scheme:** 15 cases passed, no skips or failures. Includes both CLI-skipped audio checks: scheduled sentence joins at 0.5×, 1×, 1.3× and 5×, and continuously looping ambience at unchanged pitch while speech speed changes to 5×.
- **Model setup:** all 38 expected files matched SHA-256. A fresh extraction of the pinned local release archive passed verification, then a second verification passed. The script does not use unrestricted tar extraction.
- **Icon:** original Core Graphics vector drawing, rendered as an opaque 1024 × 1024 PNG and visually inspected.
- **Source packaging:** personal signing, credentials, imported content, model blobs and build output excluded. Vendored license notices retained.

Previous development checks exercised real Kokoro synthesis with Bella, Heart and Michael, Unicode word timing and cold initialization on the dedicated synthesis thread. The user confirmed that speech worked on the iPhone before this update.

## Next device review

Check the feel of continuous following at different focus heights/speeds, custom font imports and justification, fullscreen status-bar behavior, tap/swipe gestures, ambience volume and interruptions, source/download flows, and extended screen-locked narration. These are pending device checks, not claims of completed iPhone validation. The included library screenshot predates 0.4.0 and is labeled accordingly.

GitHub Actions runs independently after publication. Local results do not imply that a remote run has completed.
