# Paper

A personal, native iPhone reader that reads your books aloud, entirely on the device. SwiftUI navigation, system tabs and Liquid Glass on iOS 26, with a quiet fullscreen reading surface. No bookstore tab, account or speech subscription.

**Current version 0.9.1 (21).** Paper was previously called Still. The existing installation keeps its bundle identifier and storage locations so an update preserves the library.

<p><img src="App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="120" alt="Paper: a folded sheet with a highlighted line on charcoal"></p>

## Reading and listening

- 20 bundled American English Kokoro-82M voices, including Bella, Heart, Nicole and Michael. Bella is the default.
- Speech runs on the Neural Engine, with a version of Kokoro-82M that is split into stages shaped for it. The CPU keeps the recurrent layers and the harmonic source, which the Neural Engine cannot run; the GPU is never used. A stage that cannot load or run there falls back to the CPU, and the simulator always uses the CPU. Models load only for uncached speech and unload after three minutes without synthesis or on an iOS memory warning, independently of scheduled audio.
- The first launch of an installed version prepares the models for the device's Neural Engine once, and the paused reader says so. A sentence you are waiting for takes its turn between the steps.
- One prediction covers up to 128 tokens and ten seconds of speech, in a model of 3, 7 or 10 seconds. A longer sentence is predicted in parts, cut at punctuation or a space; its audio and word timings stay on one playback timeline. Boundary-only token inputs are omitted before prediction; unpronounceable segments advance without submitting an invalid two-token shape.
- Speech is prepared in bursts. Playback keeps up to 45 seconds of listening ready and refills it only when half is left, so the processors and memory rest in between. Pausing also stops the audio hardware.
- Playback from 0.5× to 5.0× in 0.1 steps. Sonic performs pitch-synchronous speech tempo processing off the UI thread; 1× bypasses processing, and speed changes reuse cached original audio while retaining the source position. Word highlighting follows model timing; it is an estimate, rather than a separate forced-alignment pass.
- While paused, tap a word to begin reading from it. While listening, a page tap only pauses. Play resumes the saved source-audio position, including within a sentence after reopening the app. Swipe right from the left half of the reading area during playback to replay the current paragraph. Two such swipes within 0.8 seconds go to the previous paragraph. The replay gesture does nothing while paused. Reader paragraphs have no long-press selection/context menu; add a bookmark from the Chapters sheet. While paused, scrolling away from the current line reveals a glass Back to reading button with an up/down arrow. It returns to that line above the player without seeking or starting narration, then disappears when the line is visible.
- Continuous scroll paces steadily across each spoken line. Every few seconds Paper works out the next ten seconds of the page's movement and the words to mark from the audio clock, and Core Animation plays them, so the app itself can sleep while it reads. Paragraph changes use a finite 220 ms ease, rather than continuously trailing a moving target. The line position remains adjustable. Focus & gestures offers 60 Hz and 120 Hz preferences (60 Hz by default, to save power), clamped to the screen capability. iOS controls the actual rate for power, thermal and accessibility policies. Each paragraph draws itself, and only near the screen. Word highlighting is drawn natively without changing source text storage or publishing each word through SwiftUI; hidden estimates refresh when paused. Manual scrolling is locked during playback and restored when paused. Playback hides the app controls, pace, time and progress; entering the reader hides the system status bar.
- **Ultra battery saver** (in the Reading settings, also from the reader) shows dim text on black and keeps the page still. The page turns by itself when the voice nears its end and keeps the last lines in view. Your theme returns when you turn it off.
- **Background listening** is off by default: narration belongs to the open page. The screen stays on while Paper reads to you. Locking the phone or leaving Paper stops narration at the exact place and releases the speech models. Turn it on in the Listening settings to keep playing with the screen off.
- **Keep screen awake while listening** is a choice once background listening is on. It applies only during visible, active narration. Pausing, preparation, menus, alerts and leaving the reader stop the page and restore normal Auto-Lock. With this setting off, scrolling still follows speech until iOS turns off the display.
- During narration only a small file records the reading place, at most every ten seconds. The library, which holds the text of every book, is saved when narration pauses. A library file that cannot be read is set aside under another name and never overwritten.
- Sleep-timer expiry saves your place inside the sentence, stops preloading and releases queued audio and speech models. Play rebuilds the queue from your saved place. An ordinary pause keeps audio ready for a quick resume. The sentence cache keeps only the two most recently used chapters and resets on book changes.
- Shared reader/settings navigation groups Text & layout, Appearance, Focus & gestures and Listening. Tap the book title to open Chapters and bookmarks. Reader settings open from the player’s settings button; the duplicate overflow menu and player contents shortcut are removed. Playback controls live inside the reader; there is no library/tab mini-player. The paused reader uses larger transport buttons; its background cannot start playback through gaps in the panel.
- Font sizes from 10–42 pt, built-in fonts or imported TTF/OTF/TTC files, justification, alignment, margins, line/paragraph/letter spacing, indent and hyphenation, with a live preview. The default paragraph gap is 8 pt, with no extra hidden paragraph padding. Existing untouched 18 pt defaults migrate once; custom spacing is retained.
- System, light, sepia, dark, black and custom reading themes, a neutral interface accent and an independent highlight color.
- Offline, procedural Fireplace, Rain, Storm, Winter Wind and Coast ambience. No sample downloads; one short loop is held in memory. Ambience keeps its own speed when narration changes.
- Speech audio uses a disposable 16-bit cache capped at 256 MiB, evicting least recently used audio/timing pairs down to 192 MiB when needed. Startup/write maintenance repairs incomplete entries and can free more cached audio under disk pressure. Corrupt entries are regenerated; failed disk writes do not abort ready narration. Scheduled PCM stays in memory, so automatic eviction and manual cache clearing do not stop playback.
- Listening hours and finished-book count in Settings. Time counts audible playback, including replays, excluding preparation and pauses.
- **Settings → Activity → Usage** shows time in menus, on an open page without narration, and in focus mode. Choose Today, 7 days or 30 days. Locking the phone or leaving Paper stops screen-time tracking even when audio continues. Pull down to refresh.
- **Focus details** shows time by selected refresh rate and in the ultra battery saver, Paper CPU time and the highest sampled RAM footprint, plus phone-wide heat and approximate unplugged battery change. Samples are event-based and can miss brief peaks. The report records the selected rate even if iOS reduces the actual frame rate.
- Daily totals live on this device for up to 30 days. **Share usage report** exports the selected period, excluding book information and session timestamps. **Clear usage history** leaves the library and lifetime listening time alone.

Pace is calibrated from at least 40 rendered words, or the end of a shorter book, then saved per book and voice. `WPM = 60 × sample words ÷ source audio seconds × playback speed`. After calibration it stays stable until you change speed or voice. Remaining time uses all remaining words through the end of the book, divided by that saved pace. Until calibration completes, the UI says **Measuring pace**. Estimates do not render the entire book ahead of time.

## Import and online sources

EPUB (with inline illustrations and covers), text PDF, TXT, Markdown, HTML, RTF and DOCX. Import from Files, Open In, or write/paste text. Long-press a library book to edit its displayed title and author without changing its text or original file.

**Import → Online library** offers editable sources:

- **OPDS 1 / 2 catalogs:** native lists, covers, feed navigation, advertised search, pagination and direct EPUB/PDF/text acquisition links.
- **Websites:** an embedded WebKit browser with normal site search and supported file downloads. Anna’s Archive is configured with `.pk` as the primary address and editable `.gl` / `.gd` backup mirrors. Failed host connections try configured mirrors in order. A website may still require its normal browser/download flow; Paper does not scrape its catalog or bypass login, waiting pages or CAPTCHA.

Only opening online sources needs a connection. Imported books, all voices and ambience work offline. No book text is sent to a speech service. Sources can be changed or removed as addresses move.

## Build

Requires macOS, full Xcode with the iOS SDK, Swift 6.2+, and an iPhone running iOS 18+. Liquid Glass requires iOS 26+. The Mac executable is a development harness; the product is the iPhone app.

```sh
# Once per checkout: download the pinned speech models (426 MB) and voices
# (103 MB), join and compile the models, and verify the result.
python3 Tools/setup-models.py
# Or reuse a downloaded voice archive:
python3 Tools/setup-models.py --archive /path/to/kokoro-models.tar.gz

cp LocalSigning.xcconfig.example LocalSigning.xcconfig
# Edit this ignored file with your Personal Team ID and a unique bundle ID.
open StillReader.xcworkspace
```

In Xcode, choose the **StillReader** scheme and your iPhone. Sign in through Xcode's Apple Accounts settings, enable Developer Mode on the phone if asked, then Run. The scheme runs a Release build, because Debug code needs several times the CPU energy during playback; choose Debug under Edit Scheme when you need breakpoints. A free Personal Team profile normally needs refreshing weekly: Run the same project with the same bundle identifier and account, keeping the installed app and its library.

The technical project/scheme names remain StillReader for continuity. Personal signing settings, build output, user books and the large model files are excluded from Git. The model setup is a developer step; the installed app bundles everything for offline speech.

To regenerate the included project after editing `project.yml`, install [XcodeGen](https://github.com/yonaskolb/XcodeGen) and run `xcodegen generate`. The post-generation script repairs the explicit local-package links.

## Checks

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
swift run ReaderChecks .
# Real model test; writes Bella-sample.wav (ignored by Git).
swift run ReaderSmoke .
# Compare warm speech throughput with fresh engines in alternating order:
swift run ReaderSmoke . --compare-compute
# Unsigned device build, without installing anything:
./Tools/build-iphone.sh
```

Generate local voice samples for listening comparison with `python3 Tools/compare-speech.py Bella-sample.wav /path/to/audio-review` after the speech smoke check. These files stay outside Git.

Run the **ReaderAudioTests** scheme on **My Mac** with Product → Test for native offline audio-unit checks. A restricted command-line host can skip audio-unit cases when Apple's audio units are unavailable. No iPhone simulator is required. Tests cover import/persistence, Unicode word hit-testing, actual line layout, persisted intra-sentence resume, finite follow transitions, line pacing, paired cache eviction/recovery, minimum model input size, long-sentence splitting, background listening, playback joins at 0.5×/1×/1.3×/5×, independent ambience pitch, pace formulas, catalog parsing and settings round-trips.

For a physical-device playback regression, choose **PlaybackSmoke** and your iPhone, then Run. This debug-only scheme copies the last-opened book into a separate test library and starts narration at its saved voice, speed and position. It reports memory samples and a result in Xcode's console. It does not persist test progress or listening time to the original library; the normal audio cache is shared. Return to **StillReader** for normal use.

See [validation notes](Docs/VALIDATION.md), [release notes](CHANGELOG.md) and the energy work: [0.9.0](Docs/ENERGY-0.9.0.md) covers the reading screen, [0.8.0](Docs/ENERGY-0.8.0.md) the speech pipeline, playback and saving. The startup crash regression passed on iPhone 14 Pro; the feel of scrolling and extended lock-screen sessions still needs device review.

Planning for the next working session is in [the session backlog](Docs/NEXT-SESSION.md), with a separate [ambience listening shortlist](Docs/AMBIENCE-SHORTLIST.md). These are plans and research; they do not change the installed app.

For lightweight on-device memory checks, launch a Debug build with `--memory-profile` (set the scheme's Run configuration to Debug). It uses generated text, an isolated library and a dedicated cache cleared at startup. The run samples physical footprint, tries both display modes and changes speed. A short sleep timer then exercises the regular stop path. On iOS the run checks whether the reader held the display awake and restored the idle timer. It leaves the user's refresh and keep-awake preferences unchanged. `--speech-cpu-only` selects the comparison policy. `--compute-plan` reports anticipated operation assignments for the bundled models. See [validation](Docs/VALIDATION.md) for measurements and remaining device checks.

## Screenshot

<details><summary>Library on iPhone — 0.3.0, before the Paper rename</summary>

<img src="Docs/screenshots/library-v0.3.0.png" width="280" alt="Earlier iPhone library screenshot showing the bundled welcome book">

This is a real, older device capture. It also shows the former overlapping mini-player, corrected in 0.3.1. Updated 0.4.0 device screenshots will replace it after the next phone review.
</details>

## Limits

English speech only. Text PDFs are reflowed; scanned PDFs require OCR that is not included. No DRM removal or share-sheet extension. EPUB spine documents form chapters; advanced intra-document navigation anchors are not implemented. Catalog authentication and complex indirect acquisitions can use the website fallback. Long books, custom font rendering, online source behavior, gesture feel and extended background playback need continued device testing.

## Source and licenses

Original Paper code and vector-drawn icon are [MIT licensed](LICENSE). Vendored dependencies retain their own licenses. Kokoro weights/voices, the Core ML conversions, Misaki-derived phonemizer and BART fallback use Apache 2.0; Sonic also uses Apache 2.0, and ZIPFoundation uses MIT. Versions, local modifications and full license locations are recorded in [THIRD-PARTY-NOTICES.txt](THIRD-PARTY-NOTICES.txt). User-imported books and fonts are not part of this source distribution.

The speech models come from [mattmireles/kokoro-coreml](https://huggingface.co/mattmireles/kokoro-coreml), pinned by revision; the voices come from [Jud/kokoro-coreml, models-2026-03-23](https://github.com/Jud/kokoro-coreml/releases/tag/models-2026-03-23). `MODEL-SOURCES-SHA256.txt` lists the checksums of the downloads and `MODEL-SHA256.txt` those of the bundled weights and voices. Paper is independent of Sandbook, Apple Books and book-download websites.
