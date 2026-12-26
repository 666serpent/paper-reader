# Release notes

## 0.9.1 (21) — 2026-12-25

- Fixed: switches in the settings of an open book were still white on white on dark pages, so it was hard to see that they were on. 0.9.0 had only fixed the Settings tab. Checked in the simulator only.

## 0.9.0 (20) — 2026-12-25

- The first day on an iPhone 14 Pro drained about twice as much as expected after 0.8.0. The reading screen turned out to be costly in long chapters, which had not been measured. Its processor energy on an M1 Mac fell by 87 % at 300 paragraphs and by 96 % at 1000, and hardly depends on the length any more. The page looks and moves as before. Method and details are in [Docs/ENERGY-0.9.0.md](Docs/ENERGY-0.9.0.md).
- Added Reading → Ultra battery saver, off by default: dim text on black and a still page that turns by itself when the voice nears its end. Your theme returns when you turn it off. Usage reports count this time separately.
- The page's movement and the marked words are planned up to ten seconds ahead and played by Core Animation, so the app no longer wakes for every frame.
- Long chapters open faster and need far less memory, because only the text near the screen is drawn.
- Fixed: the controls of an open book kept the old theme's look, and switches were white on white on dark pages.
- Built with Xcode for the iPhone (unsigned) and the simulator, and all tests passed. Battery, heat and the feel of scrolling still need an iPhone.

## 0.8.0 (19) — 2026-12-23

- Speech now runs on the Neural Engine, with a version of Kokoro-82M built for it. The voices sound as before. On an M1 Mac narration needs about a quarter of the former energy at 1× and less than a third at 2.5×, and a cold Play starts in 2 seconds instead of 6 to 7. The iPhone has not been measured yet. Method and details are in [Docs/ENERGY-0.8.0.md](Docs/ENERGY-0.8.0.md).
- Added Listening → Background listening, off by default. Locking the phone or leaving Paper now stops narration at the exact place and frees the speech models, and the screen stays on while Paper reads. Turn the setting on to keep listening with the screen off.
- 60 Hz is now the default refresh rate for anyone who has not chosen one. 120 Hz stays available in Focus & gestures.
- Prepare speech in bursts on the efficiency cores, stop the audio hardware on pause, and update the page once per paragraph instead of once per sentence.
- Save the reading place in a small file during narration instead of rewriting the whole library after every sentence. Store cached speech with 16 bits, so twice as much fits.
- Fixed a data loss: a library file that could not be read was overwritten by the next save. It is now kept under another name.
- Removed the eight British voices at the owner's request; 20 American voices remain. Books that used one continue with Bella from the start of the current sentence.
- The first launch of this version prepares the voices for the device once and deletes audio cached by older versions.
- Building needs new model files: run `python3 Tools/setup-models.py` again. The app grows by about 79 MB. The StillReader scheme and `Tools/build-iphone.sh` now build Release, because Debug code needs several times the energy during playback.
- Tested on the Mac only. The Xcode build, installation and battery measurements on the iPhone are pending.

## 0.7.0 (18) — 2026-12-22

- Added Settings → Activity → Usage with Today, 7 days and 30 days views. Menus, the open page and visible narration each count separately. Locking or leaving Paper stops screen-time tracking.
- Added optional focus details with 60/120 Hz preference totals, CPU time, sampled RAM and phone-wide heat and battery indicators. The log uses state changes and existing playback saves without a new timer.
- Added local history clearing and a shareable daily summary with app versions. Book details, exact session times and raw battery levels stay out of the report.
- Documented earlier iPhone memory measurements and their limits in [Validation](Docs/VALIDATION.md#iphone-memory-history). Verified the signed package on the Mac. Device installation and everyday measurements are pending.

## 0.6.1 (17) — 2026-12-22

- Stop following the text during preparation, in menus and outside the active reader. The 60/120 Hz preference applies during visible narration even with Keep screen awake turned off.
- On sleep-timer expiry, save the source-audio offset, stop the audio engine and preloading, and release queued audio and speech models. Ordinary pause still keeps a reserve. Added an offline test for timer cancellation and repeated expiry/resume.
- Bound cached sentence lists to two chapters, clear them when switching books and prevent an older cancelled idle timer from unloading recently used models.
- Added a repeatable Mac comparison of speech configurations and engine release. The device diagnostic now exercises the sleep timer and checks the idle policy without forcing the screen awake. Built and verified on Mac. Device installation and follow-up measurements are pending.

## 0.6.0 (16) — 2026-12-22

- Allow CPU + Neural Engine for both Kokoro stages on physical devices, with CPU fallback for a model-load failure. Retain the bounded 96-token iPhone predictions and serialized synthesis; GPU execution stays excluded for continuous screen-off narration.
- Load models only when speech is absent from the audio cache. Release them after 60 seconds without synthesis and on iOS memory warnings, preserving scheduled audio and the reading position. Bound temporary Objective-C lifetimes around each worker request and model loading.
- Add a 60/120 Hz selector in Focus & gestures. ProMotion mode permits 60...120 Hz; standard mode caps requests at 60 Hz. Both follow actual display callbacks and system limits rather than a fixed software frame timer. Existing users keep 120 Hz as the default preference.
- Limit screen-awake to active narration in the visible focused reader. Paused text, sleep-timer expiry, menus, alerts and leaving the reader restore normal Auto-Lock; the preference is labeled “Keep screen awake while listening.”
- Add a native buffer-ownership regression, lightweight physical-device memory workload and compute-plan report, plus prediction signposts for future Instruments analysis. Profiling findings and limitations are recorded in Docs/VALIDATION.md.
- Installed and inventory-verified 0.6.0 (16) on iPhone 14 Pro/iOS 27.3. The final short device workload passed both refresh settings and model release. The current model's compute plan still prefers CPU; no acceleration gain or completed post-change leak analysis is claimed.

## 0.5.5 (15) — 2026-12-20

- Added a Back to reading glass button above the paused player when the current reading line is outside the visible area. Its arrow points toward the line; player occlusion is included in visibility checks.
- Returning scrolls to the actual TextKit line without changing the saved reading position or starting playback. Word taps retain their existing reading behavior. Motion follows Reduce Motion and visibility observation is inactive during narration.
- Resolve the saved intra-sentence character once prepared word alignment becomes available, including before the first Play after launch.
- Installed the signed update on iPhone 14 Pro running iOS 27.3; Device Hub confirmed Paper 0.5.5 (15). Return-button placement and physical interaction review remain pending.

## 0.5.4 (14) — 2026-12-20

- Removed paragraph long-press selection/context menus. Word taps still start speech while paused; bookmarking is available from the book title's Chapters sheet.
- Reduced default paragraph spacing from 18 to 8 pt, removed the additional 8 pt of paragraph padding, and migrated untouched old defaults once while retaining custom values.
- Replaced perpetual follow-target easing with steady line pacing and finite 220 ms paragraph/seek transitions shared across paragraph views. Display updates use target presentation timestamps and a bounded audio-clock projection; maximum-refresh requests are retained.
- Prevented boundary-only two-token inputs from reaching the Core ML model. Segments with no encodable phonemes advance safely; actual synthesis failures still surface normally.
- Replaced file-by-file 500 MB trimming with paired LRU eviction: 256 MiB high-water / 192 MiB low-water budgets, access timestamps, startup/write maintenance and disk-pressure cleanup. Incomplete/corrupt entries are repaired or regenerated; cache write failures no longer abort narration. Manual clearing preserves queued playback.
- Renewed the expired local provisioning profile while building. The prepared profile expires December 27.
- Installed the signed update on iPhone 14 Pro running iOS 27.3; Device Hub confirmed Paper 0.5.4 (14). Launch, passage playback and motion review remain pending.

## Planning — 2026-12-13

- Recorded pronunciation rules and a tidy Library folder/filter system for the next working session.
- Added a sourced ambience shortlist for user ratings and an optional feature backlog. Documentation/research only; app code, version, audio assets and installed build remain unchanged.

## 0.5.3 (13) — 2026-12-12

- The book title now opens Chapters and bookmarks, with a small chevron and an accessible button label.
- Removed the redundant three-dot menu and the player's contents shortcut. Reader settings remain on the player's settings button; its chapter name is compact, noninteractive context.
- Removed the repeated contents section heading and marked the current chapter with a checkmark.
- Installed the signed update on the personal iPhone 14 Pro; Device Hub confirmed Paper 0.5.3 (13).

## 0.5.2 (12) — 2026-12-12

- Removed the playback mini-player above the main tabs, including its legacy fallback. Continue reading opens the book; playback controls remain inside the reader.
- Autoscroll now requests the display maximum throughout playback, with minimum/maximum/preferred rates set equally. Removed the app's steady-motion 60 fps policy and Low Power Mode override; iOS still determines available rates.
- Moved spoken-word highlighting into a native Core Animation layer driven by the existing display link. Word changes no longer publish whole-reader SwiftUI updates or mutate text storage. Cached the current visual line between frame callbacks.
- Stopped publishing hidden buffer counts and playback estimates. Pausing refreshes the visible estimate, while saved pace calibration and audio timing continue normally.
- Expanded debug frame diagnostics to report observed cadence, longest callback interval and callback work time. Actual device smoothness remains pending review.
- Installed the signed update on the personal iPhone 14 Pro; Device Hub confirmed Paper 0.5.2 (12).

## 0.5.1 (11) — 2026-12-12

- Tap an actual word while paused to start narration at its model-aligned timestamp. Cached source audio is sliced without changing the saved original; if alignment is unavailable, the exact text suffix is synthesized.
- While listening, text and page taps only pause. Play resumes the paused audio, and saved positions now retain the source-audio offset within a sentence across app launches. Older libraries remain readable.
- Replaced 30 Hz published scroll targets with display-frame audio-clock sampling. Steady following requests 60 fps; larger catch-up movements can use the display maximum, with a 60 fps request ceiling in Low Power Mode. Added the iPhone ProMotion opt-in; actual refresh rate remains controlled by iOS.
- Added Unicode/glyph hit-testing, PCM excerpt, resume persistence and 60/120 Hz motion regression checks. Updated the gesture guide and new-library welcome text.
- Installed the signed update on the personal iPhone 14 Pro; Device Hub confirmed version 0.5.1 (11). Physical gesture and smoothness review remains pending.

## 0.5.0 (10) — 2026-12-12

- Replaced spectral time-pitch processing with Sonic's speech-specific tempo processor for 0.5×–5× playback. Original audio is unchanged at 1×; speed changes reprocess unplayed cached PCM off the UI thread and retain the source position.
- Added source/output timeline mapping, cancellation of stale speed conversions, and guards for an audio clock that has not started yet.
- Rebuilt settings around shared Text & layout, Appearance, Focus & gestures and Listening destinations. Moved storage and acknowledgements into separate pages; speed and sound now have consistent controls.
- Enlarged reader, mini-player and voice preview tap targets, added pressed feedback and protected the reading page from taps through player-panel gaps. Kept playback control animations separate from the page geometry.
- Added pitch/duration, live speed-change and asynchronous cancellation/completion regressions, plus a local speech comparison tool. Fixed WAV finalization in the smoke tool.

## 0.4.3 (9) — 2026-12-12

- Two rightward swipes from the left half within 0.8 seconds now go to the previous paragraph. One swipe still replays the current paragraph. Pausing resets the double-swipe window.
- Added a Previous paragraph accessibility action.

## 0.4.2 (8) — 2026-12-12

- Limited paragraph replay to rightward swipes starting in the left half of the reading area.
- Locked manual scrolling during narration and made line following mandatory. Pausing restores manual scrolling; tap to pause/resume remains available.
- Kept paragraph replay on the narration-following path instead of jumping to the top of the paragraph.

## 0.4.1 (7) — 2026-12-12

- Fixed a playback crash caused by long Kokoro predictions exceeding the iPhone's memory limit. iOS now renders at most 96 tokens per prediction and joins the resulting audio and word timings.
- Matched model-loading thread priority to the synthesis worker.
- Added a debug-only physical-device playback check that uses a copy of the last-opened book, plus tests for the mobile chunk budget and text preservation.
- Reproduced the original failure and verified the fix on iPhone 14 Pro with Nicole at 2.5×; the failing passage rendered successfully and playback continued without termination.

## 0.4.0 (6) — 2026-12-11

- Renamed the app Paper, with an original neutral folded-page icon. Existing library and signing identity are preserved.
- Added imported fonts, smaller text, justification, typography controls and a live layout preview.
- Replaced per-line scroll animations with continuous following and adjustable focus height.
- Saved a calibrated book/voice pace for stable WPM and whole-book time estimates. Removed buffer-ready seconds from the reader.
- Simplified gestures to tap pause/resume and swipe right to replay a paragraph while listening.
- Hid system time and battery whenever the reader opens. App controls disappear during playback.
- Added editable website sources/mirrors and native OPDS catalogs under Import → Online library.
- Added five procedural offline soundscapes with independent volume and playback speed.
- Added library title/author editing, custom reading themes, neutral accents and listening hours in Settings.
- Prepared public source, isolated local signing, pinned model setup, tests and documentation.
- Split the theme editor into smaller views for Xcode 26 compiler compatibility.

## 0.3.1 (5) — 2026-12-11

- Removed the playback auto-hide delay; hide controls, estimates and navigation as playback begins.
- Disabled paragraph replay actions while paused.
- Used the native tab accessory for the mini-player to prevent overlap with tabs.
- Removed finished books from Continue reading and the mini-player; added Read again.
- Built without installing on the phone.

## 0.3.0 (4) — 2026-12-11

- Added measured pace estimates, line tracking, tap-zone preferences and paragraph replay.
- Installed on the personal iPhone for review.

## 0.2.0 — 2026-12-11

- Scheduled multiple speech buffers ahead to reduce sentence gaps.
- Added 0.1-step speed control up to 5× and timed word highlighting.
- Added immersive playback controls and reading-position persistence.

## 0.1.0 — 2026-12-10

- Initial offline native reader, bundled English Kokoro voices, library, import and optional website browser.
- Fixed initial audio format / voice preview failures during the first device review.

Entries before the initial public commit document local development; they are not historical Git releases.
