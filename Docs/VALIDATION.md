# Validation — 0.4.3 (9)

Double-swipe update: two qualifying left-half swipes within 0.8 seconds request the previous paragraph; one swipe replays the current paragraph. The signed iPhone build, version 0.4.3 (9), built successfully, passed signature verification, and was installed and launched through Xcode. Physical gesture review is pending.

## Focus controls — 0.4.2 (8)

The 0.4.2 gesture update limits paragraph replay to swipes beginning in the left half of the viewport, disables user scrolling during playback, and keeps narration following active while the scroll view is locked. The signed Debug arm64 build, version 0.4.2 (8), built successfully and was installed and launched on the connected iPhone through Xcode. Code-signature verification passed. Physical gesture review is pending.

## Playback crash regression — 0.4.1 (7)

Checked on 2026-12-12 with Xcode 27.2 and a physical iPhone 14 Pro running iOS 26.3.1. No simulator runtime was downloaded.

- **Original failure reproduced:** the debugger stopped in Kokoro's backend prediction with `EXC_RESOURCE (RESOURCE_TYPE_MEMORY: high watermark memory limit exceeded)`, limit 3072 MB. The saved book used Nicole at 2.5×. The pending prediction contained 268 text characters.
- **Fixed case:** iOS loaded with a 96-token prediction budget. The same 268-character passage rendered 24.525 seconds of source audio successfully. The physical-device harness ran the actual reader and audio player for 15 seconds of playback, advancing from segment 58 to 63 without termination. It logged `PAPER_SMOKE_PASS`.
- **Memory:** the 500 ms process-footprint samples peaked at 1590 MiB during that run; a render-start sample recorded 1593 MiB. These are sampled observations, not a guarantee of absolute peak memory or every book/voice combination.
- **Library isolation:** the harness used a copy of the saved book and assets. Test progress and listening time were not written to the user's original library. The normal audio cache was shared.
- **Swift package suite:** 23 cases, 21 passed, 2 audio-unit cases skipped by the restricted CLI host, no failures. The new checks cover the phone token budget and preservation of a long phoneme passage.
- **Device build:** Debug arm64 build, version 0.4.1 (7), and PlaybackSmoke installation/launch succeeded on the connected iPhone. The ordinary StillReader scheme was then installed and launched successfully with the original library and no automatic test playback. The local signed IPA passed code-signature verification and remains outside the public source repository.

This verifies the reported startup failure and a short continuation through the affected passage. Extended listening, every voice and the broader visual/gesture review remain pending. A model shape-inference diagnostic and an idle-worker priority warning were still logged; neither prevented the successful playback check.

## Previous baseline — 0.4.0 (6)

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
