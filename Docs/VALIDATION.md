# Validation — 0.9.0 (20)

Checked on 2026-12-25 on an Apple M1 Mac (8 GB, macOS 27.0.1) with Xcode 27.3 and the iPhone 18 Pro simulator running iOS 27.3. Nothing was signed and no iPhone was used. Test copies were muted. Measurements, method and the remaining iPhone checks are in [ENERGY-0.9.0.md](ENERGY-0.9.0.md).

- **Tests.** All 60 package tests and all 39 cases of ReaderAudioTests passed, both with the real XCTest. `ReaderChecks` and `ReaderSmoke` passed with the installed models.
- **Builds.** `Tools/build-iphone.sh` built the unsigned Release app for a generic iPhone. Release for the arm64 simulator and Debug for both simulator architectures also succeeded.
- **Playback self-check.** A Debug build with `--memory-profile` passed in the simulator: narration at 60 Hz and 120 Hz, a change to 3× and the sleep timer, which restored Auto-Lock. The highest memory sample was 196 MiB, with speech on the CPU.
- **Following.** While Paper read aloud, a hook compared the page shown on screen with the place of the voice about 25 times a second. At 1×, 2.5× and 5×, in chapters of 300 and 1000 paragraphs, the page was 0.1 to 0.4 pt off on average and 1.7 pt at worst. In the ultra battery saver at 5× the spoken line never left the view.
- **Drawing.** Screenshots of the paused reader match 0.8.0 exactly below the toolbar, also across the seam between two drawn parts of a very long paragraph. The toolbar differs by glass reflections.
- **Theme.** With a book open, these end with the same page as opening it that way: iOS switching between light and dark, the ultra battery saver on and off, System to Black and back, and a new text size.
- **By hand.** Tapping to pause, tapping a word to read from it, scrolling away and Back to reading, leaving Paper and returning, rotation during narration, the settings sheet and its live preview, and the error message in the library.
- **Not checked.** Everything that needs a phone: battery, heat, the actual refresh rate, how the page feels at 60 Hz and 120 Hz, and the ultra battery saver on an OLED screen. The iPhone checklist of 0.8.0 is still open as well.

**0.9.1 (21)** changes only the look of switches. In the simulator, switches that are on were gray in Ultra battery saver and Appearance inside a book with the Black theme, and black with the Paper theme. The Release build for the simulator succeeded. The unit tests were not repeated.

## iPhone memory history

These are physical iPhone 14 Pro observations. The tests used different workloads and iOS versions. They document what happened in each run, so a percentage saving cannot be inferred.

| Version | Workload and metric | Observation |
| --- | --- | --- |
| 0.4.1 (7) | Previously failing passage with Nicole at 2.5×, 500 ms process-footprint samples | 1,590 MiB highest periodic sample. A separate render-start sample reached 1,593 MiB. |
| 0.5.5 (15) | 61-second Instruments Allocations recording | 738.98 MiB persistent heap and anonymous VM. This metric cannot be compared directly with process footprint. |
| 0.6.0 (16) | Final generated-text playback with a speed change and both refresh preferences, 500 ms process-footprint samples | 1,016 MiB highest sample, about 594–606 MiB before stopping, 237 MiB immediately after stopping and unloading, then 49 MiB. |
| 0.6.1 (17) to 0.9.0 (20) | Mac verification only | No iPhone RAM measurements yet. |

For a controlled comparison, replay the same passage, voice, speed and cache state on the same OS with the same sampling cadence and post-stop delay. The sparse daily samples in Usage can flag a trend but can miss short spikes. Keep them separate from the 500 ms harness and Instruments results. The full post-change Instruments analysis is still open.

## 0.8.0 (19)

Checked on 2026-12-23 on an Apple M1 Mac with macOS 27.0.1 and the Command Line Tools for Swift 6.4. Xcode was not available: the project has not been built with it, nothing was signed, and no iPhone was used. Results, method and the remaining iPhone checks are in [ENERGY-0.8.0.md](ENERGY-0.8.0.md).

- **Tests.** All 57 test cases passed. XCTest comes only with Xcode, so they ran through a small replacement that provides the assertions they use. `ReaderChecks` and `ReaderSmoke` passed with the installed models.
- **iOS code.** All app sources compiled against the iOS frameworks through Mac Catalyst. The library, reading and settings screens also ran there, muted: opening a book, listening, the word highlight, page following, pausing, and leaving and returning with background listening off behaved as described. The reader was shown in place of the library instead of covering it, because its full-screen cover fails under Catalyst on this Mac (`No ObservableObject of type SpeechPlayer found`). 0.7.0 fails there in the same way.
- **Models.** All 42 downloaded files matched their published SHA-256. The joined models returned bit-identical results to the separate packages for all twelve functions. The rewritten harmonic source matched upstream to 105 dB, and the generator to 158–161 dB at all three lengths, measured with the exact inverse transform (`FoldedGenerator.middleBins = 2`). Token durations and word timings matched the previous model except for single sentences that differ by one or two 25 ms frames.
- **Sound.** Compared with 0.7.0 on the same text (19 sentences with Bella, 8 each with Nicole and Michael): every frequency band within 1.1 dB, mean loudness within 0.4 dB. This is a measurement, not a listening test.
- **Setup.** `Tools/setup-models.py` was run from an empty target with the downloads in place, including one real download, and with `--verify` before and after.
- **Pause on real hardware.** With silent buffers on the Mac's audio output, pausing stopped the engine, kept the sample position and resumed within 0.15 s, also after a speed change.
- **Not checked.** Everything that needs a phone: battery, heat, memory limits, Auto-Lock, screen-off audio, the switch to the CPU in the background, interruptions, and the look and the savings of 60 Hz following on a 120 Hz display. Nobody has compared the voices by ear yet.

## 0.7.0 (18)

Checked on the Mac on 2026-12-22 with Xcode 27.2. The generic iPhone Debug build passed strict signature verification. The local IPA passed ZIP integrity, version, bundle identifier and all 38 model checksum checks. The last confirmed phone installation remains 0.6.0 (16).

- All 49 Swift package tests passed, including six usage tests. All 33 cases in the overlapping Xcode audio suite and 14 document and storage checks passed.
- Controlled-clock tests covered menu and reader classification, duplicate notifications, open snapshots, pause and lock transitions, background audio exclusion, unplugged readings, thermal transitions, CPU deltas and maximum sampled footprint. Other cases included midnight, a 23-hour day, wall-clock changes, storage failures, reopening, version changes, clearing and 30-day pruning.
- The log takes a sample when a mode or device state changes and when refreshed. During playback the existing listening-time save path also checks for a five-minute checkpoint. There is no separate sampling timer. Durations use a monotonic clock. CPU and battery changes spanning midnight are apportioned by elapsed time. An unexpected termination can lose the current open interval.
- The phone still needs an installation and a few days of ordinary use. No real-world battery cost, long-session memory result, actual frame cadence or processor placement has been measured for this build.

## 0.6.1 (17)

Checked on the Mac on 2026-12-22 with Xcode 27.2. The signed generic iPhone Debug build passed strict signature verification. Archive checks covered the version, bundle identity, ZIP integrity and all 38 pinned model files. The last confirmed phone installation remains 0.6.0 (16).

- **Tests.** All 43 Swift package cases passed on the native Mac host, including offline audio. All 33 cases in the overlapping Xcode audio suite passed. The separate document and storage harness passed 14 checks.
- **Sleep and resume.** A temporary library, synthetic cached PCM and manual audio rendering exercise the real player without speaker output. Cancelling a short timer kept playback active. Two expiry cycles stopped the engine, cleared the queue and preserved the cumulative intra-sentence offset through a subsequent save and reload of the library record. The screen policy tests cover active reading with either preference, pausing, loading, menus, inactive scenes and leaving the reader. These tests do not observe a physical screen turning off.
- **Memory.** The sentence cache test checks promotion, eviction and rebuilding after a purge. The Mac speech comparison used Apple’s command-line `leaks --noContent --atExit` with the ReaderSmoke process. A weak reference to each of four Kokoro engines cleared after its round. The tool reported zero leaks and zero leaked bytes at exit, a 1.3 G peak physical footprint and 425.7 M at exit in its own units. These figures apply to the speech test process on this Mac only.

### Mac speech comparison

Run `swift run ReaderSmoke . --compare-compute` after verifying the model files. Each round creates a fresh engine, warms it up, then synthesizes the same three passages twice with Bella, Nicole and Michael. Timing excludes initial load and warmup. Each measured result had finite audible samples, source-word timings and 3–96 model tokens.

| Round | Requested Core ML policy | Audio seconds | Generation seconds |
| --- | --- | ---: | ---: |
| 1 | CPU only | 22.20 | 4.747 |
| 2 | CPU + Neural Engine | 22.20 | 4.754 |
| 3 | CPU + Neural Engine | 22.20 | 4.915 |
| 4 | CPU only | 22.20 | 4.718 |

The two CPU-only rounds averaged 4.73 seconds and the two CPU + Neural Engine rounds averaged 4.83 seconds. This small sample shows no speed advantage from permitting the Neural Engine. Operation placement and iPhone performance remain unverified. The app allows both processors and keeps the GPU excluded.

### Remaining iPhone checks

Run the updated isolated workload with both compute policies. Check the transition from visible following to sleep-timer expiry, a real Auto-Lock timeout, screen-off audio, lock-screen resume and a longer book. The debug test checks the UIKit idle-timer flag, which is distinct from observing the screen lock. For Instruments, use separate short Allocations, Leaks and VM Tracker recordings with enough free space and verify that VM snapshots were collected. The previous combined capture exhausted disk space.

## 0.6.0 (16)

Checked locally on 2026-12-22 with Xcode 27.2 and macOS 27.2.1, and on iPhone 14 Pro running iOS 27.3. No simulator runtime was downloaded.

- **Build/install:** signed Debug arm64 version 0.6.0 (16), generic iPhone destination, succeeded. Strict/deep signature verification passed with normal network access for certificate-chain validation. Device installation succeeded and the iPhone app inventory confirmed Paper 0.6.0, bundle version 16. The existing bundle identity/library paths are unchanged. After the diagnostic processes were terminated, a normal relaunch was denied because the phone had locked; normal-library launch was not rechecked.
- **Compute policy:** both frontend and backend use `cpuAndNeuralEngine` in the app, allowing Core ML to place supported operations on either processor. A model-load failure retries that model with `cpuOnly`; prediction failures still surface. Simulator execution stays CPU-only, and legacy engine clients retain the `forceCPU` API. A configuration permits processors; it does not prove actual operation placement or a speedup. See [Apple's compute-unit definition](https://developer.apple.com/documentation/coreml/mlcomputeunits/cpuandneuralengine).
- **Model lifetime:** `prepare()` only maintains disk cache. Cache hits do not create models or extend their idle timer. Actual synthesis restarts a 60-second idle-unload timer. Memory-warning handling is serialized after any in-flight worker prediction and drops models plus text segment caches while retaining queued PCM and playback position. Worker requests, per-chunk predictions and loader work use autorelease scopes. The existing preload count/duration limits remain in place.
- **Display policy:** a persisted 60/120 Hz preference is independent of saved typography, so old settings decode unchanged. A 60 Hz screen cannot request 120; ProMotion uses a minimum of 60 and preferred/maximum of 120. The follower has no independent 120 Hz timer: each update comes from CADisplayLink and uses presentation timestamps. iOS may deliver fewer callbacks because of power, heat or accessibility policy, per [Apple's documentation](https://developer.apple.com/documentation/quartzcore/cadisplaylink/preferredframeraterange).
- **Auto-Lock fix:** the previous view applied only the saved keep-awake preference and did not update it when narration stopped. A single observed predicate now includes playback/preparation, reader visibility, selected book, scene activity, sheets/illustrations and errors. Only focused active narration can disable the idle timer; pause or sleep-timer expiry changes that predicate immediately. Leaving the reader also explicitly restores the timer. The new policy regression covers paused playback, menus, background audio/scenes, preparation and an off preference. Final signed build and package test passed; physical sleep-timer expiry/overnight behavior has not been rechecked.
- **Package suite:** 41 cases, 35 passed, 6 restricted audio-host skips, no failures.
- **Native ReaderAudioTests:** 31 passed with no skips/failures. The new ownership test holds source PCM while scheduled, changes speed, stops, drains queued callbacks and verifies the source buffer is released. Display-cap checks cover 60/120 Hz preferences and lower-capability screens; cadence-independent movement regressions remain passing.
- **Real model smoke on Mac:** CPU + Neural Engine configuration passed concurrent startup, voice error propagation, repeated/Unicode word alignment, finite Bella/Heart/Michael output and short/unsupported-token cases. This is a functional model check, not an iPhone performance comparison.
- **Physical-device baseline:** a 61-second Allocations/Leaks/VM Tracker recording of 0.5.5 was captured. Allocations showed 738.98 MiB persistent heap + anonymous VM (647.42 MiB heap and 91.56 MiB anonymous VM). A prediction call stack accounted for 338.34 MB of persistent Core ML allocations, including 323.34 MB through Espresso tensor allocation. These are retained allocation statistics, not peak physical footprint. VM Tracker used its manual default and no region snapshot was collected; the detailed Leaks report was not read. No claim of zero leaks follows from this recording.
- **Profiling resource limit:** the baseline raw trace was about 2 GiB. A subsequent combined recording exhausted the Mac's remaining disk space while processing and was stopped. Generated raw/archive data was removed; textual findings and logs remain local. The combined post-change Allocations/Leaks/VM analysis is incomplete. Lightweight device sampling was used afterwards, rather than downloading a simulator or continuing large captures.
- **First lightweight iPhone run:** 500 ms process-footprint samples peaked at 1,025 MiB during cold Bella generation. The app retained roughly 600 MiB before stopping/unloading and settled at 230 MiB afterwards. Speech was finite, but playback paused early; this run does not establish sustained narration or both display modes. The workload differs from the earlier 1.6 GiB measurement, so those peaks are not a controlled before/after comparison. The first debug harness printed a completion label without requiring sustained playback; the final harness now requires at least ten audible seconds in each display mode and an advancing sentence position.
- **Final lightweight iPhone run:** passed with 23 audible seconds in standard mode and 35 in ProMotion mode, including a 1×→3× speed change. The reading position advanced to segment 28. No retry after interruption was needed. Samples peaked at 1,016 MiB; before stop/unload the footprint was around 594–606 MiB, immediately afterwards 237 MiB and finally 49 MiB. Those figures include the audio engine and UI as well as models, and the final reduction follows both audio stopping and model release. This is a short generated-text workload, not long-session proof of leak freedom or an absolute memory ceiling.
- **Observed display cadence:** standard-mode steady windows were approximately 60 Hz. ProMotion steady windows were mostly 115–120 Hz. Some deadlines were missed during cold generation/layout, including a 430 ms callback interval; the setting is not a guarantee of uninterrupted 120 fps. Following advances only on actual callbacks at whichever cadence iOS delivers.
- **iPhone compute plan:** with CPU + Neural Engine enabled, the frontend reported 886 CPU-preferred operations and 1,160 unknown assignments, with 22 operations supporting Neural Engine. The backend reported 815 CPU-preferred operations and 1,014 unknown assignments, with 765 supporting Neural Engine. Neither report identified a Neural-Engine-preferred operation. This is Core ML's anticipated compute plan, not an actual-execution trace for every input shape. The configuration change removes an app restriction, but does not demonstrate a Neural Engine speedup. A model/export experiment and controlled A/B benchmark are needed before claiming one; no model conversion was attempted on this nearly full Mac.
- **Outstanding:** a completed post-change Instruments leak/VM analysis, extended real-book/cache turnover, screen-off narration with the new compute policy, thermal endurance and subjective visual review. Sampled footprint is not an absolute peak or a memory cap.

## Return to reading — 0.5.5 (15)

Checked locally on 2026-12-20 with Xcode 27.2 and macOS 27.2.1. No simulator runtime was downloaded. The signed update was installed through Device Hub on the connected iPhone 14 Pro running iOS 27.3; its app list confirmed Paper 0.5.5 (15). Physical interaction review remains pending.

- **iPhone build:** signed Debug arm64 version 0.5.5 (15), generic iPhone destination in native Xcode, succeeded. Code-signature verification passed. Existing bundle identity and library paths are retained.
- **Swift package suite:** 39 cases, 34 passed, 5 restricted audio-host skips, no failures. The new viewport regression checks upward/downward return directions, a line hidden behind the player, a visible first line, destination visibility at several viewport heights and invalid initial geometry. The 0.5.4 native suite results are recorded below; it was not rerun for this UI feature.
- **Return behavior:** paused TextKit line reporting supplies a one-point scroll anchor at the actual spoken line. A geometry transform publishes only changes to the optional up/down direction, rather than pixel offsets, and is removed while playing. The button occupies an overlay above the player and centers the destination within the remaining visible area. Its action only scrolls the viewport; it does not call seek, Play or change stored progress. Word taps still start at the selected word when paused.
- **Initial alignment:** when a saved sentence's prepared word alignment first becomes available, the player resolves its initial source character and publishes once while paused. This lets a return target reflect intra-sentence resume rather than only the sentence beginning. Per-word playback state remains unpublished.
- **Accessibility:** button has a 44-point minimum height, an explicit label/hint and respects Reduce Motion. The existing playback scroll lock and immersive UI remain in place.
- **Pending device review:** scrolling above/below a paused reading position, returning to the correct line, placement above the glass player, disappearance after returning, custom fonts/rotation and touch/VoiceOver behavior. No device visual or interaction result is claimed yet.

## Long-session fixes — 0.5.4 (14)

Checked locally on 2026-12-20 with Xcode 27.2 and macOS 27.2.1. No simulator runtime was downloaded. The signed update was installed through Device Hub on the connected iPhone 14 Pro running iOS 27.3; its app list confirmed Paper 0.5.4 (14). Launch, the reported passage and subjective scrolling review remain pending.

- **iPhone build:** signed Debug arm64 version 0.5.4 (14), generic iPhone destination in native Xcode, succeeded. Code-signature verification passed after enabling network access for certificate-chain verification. Existing bundle identity and library paths are retained.
- **Provisioning:** the last prepared 0.5.3 build's embedded Personal Team profile expired 2026-12-17 20:22:21 UTC. The rebuilt app contains a renewed profile expiring 2026-12-27 17:05:46 UTC. Expired provisioning explains a likely launch failure independently of the iOS update; the update is now installed on iOS 27.3, with launch verification still pending. Rebuild again if installation is delayed beyond the new expiry. Do not remove the existing app/library to refresh signing.
- **Reported speech failure:** the screenshot reports a sequence dimension of 2 outside the allowed 3...512 range. Unsupported-only phonemes encode as BOS/EOS without content. The tokenizer now omits those chunks before merging; prediction also guards the lower bound. The app advances a zero-content segment using 20 ms of silent PCM. It continues surfacing actual synthesis failures, rather than broadly swallowing model errors. The 96-token iPhone memory budget is unchanged.
- **Real Kokoro smoke:** actual CPU predictions passed concurrent startup, voice error propagation, Unicode/repeated-word alignment, ordinary Bella/Heart/Michael speech and new Bella/Nicole unsupported-symbol plus short-text cases. Unencodable IPA yielded zero model tokens without prediction; a lone backslash and a short letter utterance completed without the two-token exception. This checks the failure class, not the exact user book passage.
- **Swift package suite:** 38 cases, 33 passed, 5 restricted audio-host skips, no failures.
- **Native ReaderAudioTests:** 29 passed, no skips or failures. Includes audio/tempo continuity, safe pre-play presentation-clock access, paired LRU eviction and access ordering, orphan/temp repair, low-disk cleanup, nonfatal write failure, repeated clear, 60/120 Hz equivalent motion, finite nonovershooting paragraph transitions and line pacing across word gaps/wrapped words.
- **Document/storage checks:** ReaderChecks passed the existing import, Unicode text, storage and asset-path checks.
- **Cache policy:** 256 MiB high-water / 192 MiB low-water budgets. Cache hits update access timestamps; audio and timing metadata are evicted together. Startup/write maintenance repairs incomplete pairs and abandoned writes. A 256 MiB free-space reserve can cause additional eviction. Cached audio/metadata read failures cause regeneration; disk write failures leave narration in memory. Active scheduled PCM is independent of files, and explicit clearing no longer stops the audio engine. A protected newly written entry may remain while other entries are removed; the reserve is a cleanup target, not a guarantee of filesystem free space.
- **Reader interactions/layout:** removed paragraph context menus; underlying text stays nonselectable and word taps remain. Bookmarks moved into the existing Chapters sheet. Default paragraph spacing is now 8 pt, with the extra 4 pt per paragraph edge removed in reader and preview. Old untouched 18 pt defaults migrate and persist once; custom values are retained.
- **Motion changes:** steady motion is paced over the current visual line's audible span, avoiding word-by-word pauses in the vertical target. Following uses presentation timestamps and bounded extrapolation from the audio render quantum; ordinary audible progress/resume accounting still uses the original source clock. Shared 220 ms cubic transitions handle initial positioning, paragraph changes and seeks, then settle exactly instead of perpetually chasing a target. Maximum-refresh requests remain enabled. This follows [Apple's frame-pacing guidance](https://developer.apple.com/videos/play/wwdc2021/10147/) and [targetTimestamp documentation](https://developer.apple.com/documentation/quartzcore/cadisplaylink/targettimestamp).
- **Pending device review:** launch on the updated iOS version, the reported book location and voices, migrated paragraph spacing, bookmark/word-tap behavior, actual motion feel and extended narration/cache turnover. Local tests and a signed build do not establish device frame cadence or a long-session result.

## Reader navigation — 0.5.3 (13)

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
