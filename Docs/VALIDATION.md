# Validation — 0.5.3 (13)

Checked locally on 2026-12-12 with Xcode 27.2 and macOS 27.2.1. No simulator runtime was downloaded. The signed update was installed on the connected iPhone 14 Pro through Device Hub; its app list confirmed Paper 0.5.3 (13).

- **iPhone build:** signed Debug arm64 version 0.5.3 (13), generic iPhone destination in native Xcode, succeeded. Code-signature verification passed.
- **Reader navigation:** the book-title button is the sole chapter/bookmark entry point. The duplicate overflow menu and player contents button were removed; settings remains on the player's settings button. The title has a 44-point minimum height and an explicit accessibility label. The chapter sheet retains bookmark navigation/deletion and marks the active chapter with a checkmark.
- **Scope/checks:** this change only adjusts reader controls and labels; playback/following code is unchanged. Source review confirmed one action opening chapters and one action opening reader settings. No new unit tests were added for this UI-only change. The previous 0.5.2 package/native results are recorded below.
- **Device review pending:** the title's touch target and the compact player layout on iPhone, including long titles and larger text sizes. No new physical-device visual result is claimed.

## Maximum-refresh following — 0.5.2 (12)

Checked locally on 2026-12-12 with Xcode 27.2 and macOS 27.2.1. No simulator runtime was downloaded. The signed update was installed on the connected iPhone 14 Pro through Device Hub; its app list confirmed Paper 0.5.2 (12).

- **iPhone build:** signed Debug arm64 version 0.5.2 (12), generic iPhone destination in native Xcode, succeeded. Code-signature verification passed and the ProMotion opt-in remains present.
- **Swift package suite:** 30 cases, 26 passed, 4 restricted audio-host skips, no failures.
- **Native ReaderAudioTests:** 22 passed, no skips or failures. Includes frame-rate-independent motion, maximum-rate selection, glyph hit-testing, persisted resume, audio excerpts and the existing audio timing/tempo checks.
- **Main menu:** removed the tab accessory mini-player and legacy safe-area fallback. Library/Continue reading opens the book; in-reader transport remains available.
- **Refresh policy:** every active display callback requests the screen maximum with equal minimum, maximum and preferred values, including steady movement. The previous app-imposed 60 fps and Low Power Mode policies are gone. Actual availability remains controlled by iOS, per [Apple's display-link documentation](https://developer.apple.com/documentation/quartzcore/cadisplaylink/preferredframeraterange).
- **Playback UI work:** spoken-word range and character position are no longer published to the whole SwiftUI reader on iPhone. The existing display link samples both from one audio-clock snapshot, updates a native highlight layer without mutating text storage, and reuses the current line geometry. Hidden buffer counts are not published; visible estimates refresh when paused. The earlier iOS line-report callback no longer changes SwiftUI state during following.
- **Device review pending:** actual display cadence/frame stalls and visual highlight placement on the iPhone. The debug playback scheme records observed callback rate, longest callback interval and callback work time, but no new physical-device measurements were collected for this build. Compilation/tests are not a subjective smoothness result.

## Word taps and resume — 0.5.1 (11)

Checked locally on 2026-12-12 with Xcode 27.2 and macOS 27.2.1. No simulator runtime was downloaded. The signed update was installed on the connected iPhone 14 Pro through Device Hub; its app list confirmed Paper 0.5.1 (11).

- **iPhone build:** signed Debug arm64 version 0.5.1 (11), generic device destination in native Xcode, succeeded. Code-signature verification passed. The built Info.plist contains the iPhone ProMotion opt-in.
- **Swift package suite:** 30 cases, 26 passed, 4 restricted audio-host skips, no failures.
- **Native ReaderAudioTests:** 22 passed, no skips or failures. New checks cover Unicode/repeated-word glyph hit-testing, whitespace rejection, 60/120 Hz equivalent motion timing, Low Power Mode refresh preference, original PCM excerpt offsets and legacy/new resume persistence. Existing pitch/tempo, audio joins, speed-change and ambience regressions also passed.
- **Word navigation:** a paused word tap resolves the source UTF-16 word range using the rendered TextKit layout, locates its sentence and model timestamp, and schedules a copy of the remaining cached PCM. Missing alignment falls back to synthesis of the exact source suffix. While playing, the same handler only pauses. Play resumes the paused player; library persistence now includes the source-audio offset within the sentence.
- **Following:** the previous scroll path consumed character targets published at 30 Hz and capped its display link at 60 Hz. The new path samples the audio clock on each display callback, with frame-rate-independent easing and no per-frame SwiftUI publications. Steady motion requests 60 fps; larger catch-up movements can request the display maximum. Low Power Mode caps the request at 60 fps. iOS determines actual rates, as described in [Apple's ProMotion guidance](https://developer.apple.com/documentation/quartzcore/optimizing-iphone-and-ipad-apps-to-support-promotion-displays).
- **Device review pending:** the physical feel of word taps, touch-versus-swipe recognition, resume at different speeds and actual display cadence/thermal behavior. No device FPS measurement or subjective smoothness result is claimed. The debug playback scheme logs observed display callbacks once per second while following.

## Player/settings update — 0.5.0 (10)

Checked locally on 2026-12-12 with Xcode 27.2 and macOS 27.2.1. The source checks below preceded installation; no simulator runtime was downloaded.

- **iPhone build:** signed Debug arm64 build 0.5.0 (10), generic device destination in native Xcode, succeeded. Code-signature verification passed, and the linked binary contains Sonic. This version was subsequently installed through Device Hub; its app list confirmed Paper 0.5.0 (10). Physical touch and subjective audio review remain pending.
- **Settings and controls:** shared native destinations for text/layout, appearance, focus/gestures and listening; reader transport and voice controls have larger rectangular hit regions and pressed feedback. Player-panel background taps are consumed, and the page gesture excludes the paused panel area. Physical hit testing, Dynamic Type and visual review on iPhone remain pending.
- **Swift package suite:** 26 cases, 22 passed, 4 audio-host skips, no failures.
- **Native ReaderAudioTests:** 18 passed, no skips or failures. Includes Sonic duration/pitch checks at 0.5×, 1×, 1.3×, 2×, 3× and 5×; exact original PCM at 1×; gap checks at sentence joins; independent ambience; a live 1×→3× change preserving source position; rapid background speed changes, stale-work cancellation and completion at EOF. These are signal/timing checks, not a subjective intelligibility score.
- **Startup timing regression:** rapid changes before the first prepared buffer exposed an invalid AVAudioPlayerNode timestamp. The source-clock accessor now checks timestamp validity before asking the node to convert it. A speed change at EOF also explicitly completes heard requests before cancelling their old callbacks.
- **Real Kokoro smoke:** cold concurrent Bella/Heart/Michael requests, voice-error propagation, repeated/Unicode word timestamps and finite output checks passed. The reference Bella sentence contains 4.705 seconds of source audio.
- **Local listening samples:** the comparison tool produced 2× (2.348 s), 3× (1.561 s) and 5× (0.931 s) versions from that reference using the pinned Sonic source. Audio is kept outside Git. Sonic uses pitch-synchronous tempo processing; matching another app's subjective sound has not been established.
- **Licenses:** Sonic is pinned to source commit b93885dcb70aae50c6f76b0fe4e0868f029a077e, its source headers are unchanged, and Apache 2.0 notices are included.

## Gesture update — 0.4.3 (9)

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

Check paused word taps and Play resume, touch-versus-swipe recognition, actual display cadence, the feel of continuous following at different focus heights/speeds, custom font imports and justification, fullscreen status-bar behavior, tap/swipe gestures, ambience volume and interruptions, source/download flows, and extended screen-locked narration. These are pending device checks, not claims of completed iPhone validation. The included library screenshot predates 0.4.0 and is labeled accordingly.

GitHub Actions runs independently after publication. Local results do not imply that a remote run has completed.
