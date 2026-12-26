# Energy work in 0.8.0 (19)

> **Later findings.** The first day on an iPhone 14 Pro drained about twice what was expected here, and [0.9.0](ENERGY-0.9.0.md) rebuilt the reading screen. What this document says about speech, the player, saving and models still holds. Passages that 0.9.0 replaced are marked.

Written for the next person or coding agent who works on Paper. It explains what changed in this update, why, what was measured, what must not be undone by accident, and what still needs an iPhone. Read it before touching the speech engine, the player, the reading place or the page follower.

The goal was the lowest possible energy use with every existing feature kept. The main use is reading along with the screen on.

## Start here

```sh
python3 Tools/setup-models.py            # new models: 426 MB + 103 MB of downloads, about 1 GB of free space
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
swift run ReaderChecks .
swift run ReaderSmoke .
./Tools/build-iphone.sh                  # now a Release build
```

The app does not build or speak without the new models: `kokoro_frontend.mlmodelc` and `kokoro_backend.mlmodelc` are gone, and the setup script removes them. It must end with `Verified 6 models and 20 voices. Ready for offline speech.`

This work was done on an Apple M1 Mac without Xcode. The app sources were compiled for macOS and, through Mac Catalyst, against the iOS frameworks. On 2026-12-25 the unchanged 0.8.0 was built with Xcode for the simulator without errors. The [iPhone checklist](#iphone-checklist) lists what to confirm on a phone.

## What a listener notices

| Before | Now |
| --- | --- |
| Narration continues with the screen locked | Off by default. Locking the phone or leaving Paper stops narration at the exact place; Play resumes there. **Listening → Background listening** brings the old behavior back. |
| The screen may turn off during narration if Keep screen awake is off | While background listening is off the screen always stays on during visible narration, because a dark screen would end it. The Keep screen awake switch is shown on and disabled. |
| 120 Hz following by default | 60 Hz by default. 120 Hz can still be chosen in Focus & gestures, and a choice saved earlier is kept. |
| First sound 6 to 7 s after a cold Play (M1) | 2 s |
| — | The first launch of an installed version prepares the models once. The paused reader says "Setting up voices for this device, just once…". |
| 28 voices, eight of them British | 20 American voices. The owner asked to drop the British ones; no British dictionary was bundled, so they mispronounced common words. `LibraryRepository.load()` and `ReaderStore` switch books and the default voice that used one to Bella (`Voice.available`). |

The voices use the same Kokoro-82M weights and keep their sound: with Bella, Nicole and Michael every frequency band stays within about 1 dB of 0.7.0, and sentences are equally loud on average. The new weights are not compressed; the former ones were stored in 8 bits. Libraries, places, bookmarks, settings and the bundle identity are untouched. Audio cached by older versions is deleted once.

## Results

Apple M1, 8 GB, macOS 27.0.1, Release builds, Bella, the same public-domain passage, output muted. CPU energy is the app process (`proc_pid_rusage`); Neural Engine and memory are whole-machine counters (IOReport) minus the idle level measured just before. Expect the direction and rough size of the savings on an iPhone, not these exact values.

### The app's own player, from Play to the end of the text

| | 0.7.0 | 0.8.0 | Change |
| --- | ---: | ---: | ---: |
| 1×, models open | 574 mW | 140 mW | −76 % |
| 2.5×, models open | 1399 mW | 396 mW | −72 % |
| 2.5×, speech already cached | 72 mW | 38 mW | −47 % |
| Paused | 0.58 % CPU, 0.39 mW | 0.03 % CPU, 0.04 mW | |
| Cold Play at 1× / 2.5×, first sound | 6.2 s / 7.3 s | 1.8 s / 2.0 s | |
| Peak process memory | 1.6–1.7 GB | 175–220 MB, plus up to 696 MB of Neural Engine buffers | |

Power is CPU plus Neural Engine, the mean of two or three runs. Single runs stayed within 7 % of the mean, except 0.7.0 with cached speech (64 and 79 mW). Memory power is given only for synthesis below: that counter covers the whole machine and varied too much between equal runs of the player.

Opening the models costs about 12 J (14 J in 0.7.0) each time, 0.03 % of an iPhone 14 Pro battery.

### Speech synthesis alone

| Per second of speech | 0.7.0 | 0.8.0 | 0.8.0 on the CPU only |
| --- | ---: | ---: | ---: |
| CPU + Neural Engine energy | 600 mJ (Neural Engine 0) | 142–150 mJ | 248 mJ |
| Memory energy | 148 mJ | 78–86 mJ | not measured |
| Speed | 5.1× real time | 19–20× | 12× |
| CPU time for 107 s of speech | 20.7 s | 0.4–0.65 s | 8.7 s |

### The reading screen

*Replaced in 0.9.0. The text used here was short. The cost grew with the length of the chapter: 300 paragraphs took about ten times as much.*

The real reading screen in a Mac Catalyst window of iPhone size, 20 s of narration with the speech prepared beforehand, so this is the page, the highlight and the audio alone:

| | 0.7.0 | 0.8.0 |
| --- | ---: | ---: |
| App at 1× | 10.7 % CPU, 14–16 mW | 8.8–9.0 % CPU, 7–8 mW |
| App at 2.5× | 16.7–17.0 % CPU, 44–48 mW | 15.2 % CPU, 16 mW |
| Wake-ups per second | 120–151 | 121 |
| GPU of the whole Mac at 1× / 2.5× | 43–46 mW / 89–93 mW | 46–47 mW / 85 mW |

The drawing itself costs the same as before. This Mac's display runs at 60 Hz, so the effect of the new 60 Hz default on a 120 Hz iPhone could not be measured.

### Smaller costs that were removed

| Work | 0.7.0 | 0.8.0 |
| --- | --- | --- |
| Saving the place after each sentence | The whole library: 0.56 MB and 4 ms with 1 book, 5.6 MB and 35 ms with 10, 16.7 MB and 105 ms with 30 | About 200 bytes, at most every 10 s |
| Storing a sentence in a full audio cache | 52–62 ms of CPU to list the directory | Counted in memory; listed once and on eviction |
| Main-thread timer during playback | 30 times a second | Once per sentence, at least every 5 s |

## What changed and why

### 1. Speech model

**Problem.** The former two-part model has a dynamic token length. Core ML ran all of it on the CPU, although the Neural Engine was allowed: its energy counter stayed at zero and an iPhone compute plan recorded in 0.6.0 already said "prefers CPU".

**Change.** The same Kokoro-82M weights in the fixed-length export by Matt Mireles ([code](https://github.com/mattmireles/kokoro-coreml), [models](https://huggingface.co/mattmireles/kokoro-coreml), both Apache 2.0, pinned to one revision). Six stages:

| Stage | Runs on | Why |
| --- | --- | --- |
| `kokoro_duration_front`, `kokoro_pitch_back`, `kokoro_decoder`, `kokoro_generator` | Neural Engine | attention and convolution |
| `kokoro_duration_back`, `kokoro_pitch_front` | CPU | recurrent layers, which the Neural Engine cannot run |
| `HarmonicSource.swift` | CPU, Accelerate | the phase needs more precision than half floats |

- `Vendor/KokoroPipeline/KokoroPipeline.swift` opens and chains the stages. The last four models hold one function each for 3, 7 and 10 seconds; the shortest that fits is used.
- `FoldedGenerator.swift` cuts time into overlapping rows, because the Neural Engine accepts no axis longer than 16,384, and turns the network's spectrum into audio.
- `UPSTREAM.txt` in that folder lists every difference from upstream.
- `KokoroEngine` keeps its public API, phonemizer, word timings, fades and trimming. It now opens models with the first synthesis instead of on a warm-up thread, and `synthesize` takes a quality of service.
- A passage longer than ten seconds of speech comes back as `.tooLong`; `KokoroEngine.halves(of:)` cuts it at the punctuation or space nearest the middle and tries again.
- The harmonic source was rewritten: nine harmonics from one sine/cosine pair and one reused noise stream. It matches the upstream signal to 105 dB.
- **Tone.** The conversion used up to 0.7.0 had a flaw: its inverse transform counted the nine middle frequency bins once instead of twice, which softens everything above about 600 Hz by roughly 3 dB. `FoldedGenerator.middleBins = 1` repeats that on purpose, so the voices sound as before.

**Keep in mind.**
- `KokoroPipeline` is not thread safe. `KokoroEngine` calls it only on `SynthesisThread`.
- Core ML pads the rows of Neural Engine outputs. Always use `strides`, never assume a packed array.
- Changing anything that alters the sound requires a new prefix in `SpeechWorker.cacheKey` (`aligned-v5-`) and a new `speechCacheVersion`.

### 2. Model setup

`Tools/setup-models.py` downloads 14 packages (426 MB), verifies them against `MODEL-SOURCES-SHA256.txt`, joins the 3, 7 and 10 second packages with `Tools/merge_models.py`, compiles the result with a few lines of Swift and verifies weights and voices against `MODEL-SHA256.txt`. Joining matters: the packages of one stage contain identical weights, so the bundle needs 162 MB instead of 426 MB. The joined models return bit-identical results for all twelve functions.

Only the weights are checksummed after compiling, because the program files differ between compiler versions. The app grows by about 79 MB compared with 0.7.0.

### 3. When speech is prepared (`App/SpeechPlayer.swift`)

- **Bursts.** During playback the reserve holds 45 seconds of listening (at most 180 s of source audio) and is refilled only when half is left. Between bursts the processors, Neural Engine and memory sleep. One burst used about 7 % less energy than the same sentences spread out.
- **While paused** only three sentences, and enough of them for a gapless start, are kept ready.
- **Quality of service.** `render(…, waiting: true)` runs at `.userInitiated` only while the listener hears nothing. Everything else is `.utility`, which uses the efficiency cores. The same holds for the tempo conversion in `NarrationAudio`.
- **Idle unload** after 180 s instead of 60 s, so slow narration does not reopen the models for each burst.
- **Neural Engine refusals.** If a prediction fails for a reason other than its input, the worker retries on the CPU and stays there until the app comes back to the front (`processorOnly`).
- **First launch.** iOS translates a model for the device when an installed app opens it for the first time; an M1 needs about 20 s for all of them. `prepareNeuralEngine()` does it once per app and iOS version, length by length, so a waiting sentence can run in between.

### 4. Background listening

`ReaderStore.backgroundListening` (UserDefaults `backgroundListening`, default off) and `SpeechPlayer.setBackground(_:)`, called from the scene phase in `StillReaderApp`. `.inactive` is ignored on purpose, because Control Center and call banners cause it too.

- Off: the player stops like at the end of the sleep timer. It keeps the exact place, clears Now Playing, deactivates the audio session and releases the models. On return the opening sentences are prepared again; narration waits for Play.
- On: as before. **From iOS 27 on, the Neural Engine is closed to apps in the background** unless they have the [Background Inference entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.background-tasks.continued-processing.inference), so the worker switches to the CPU there. That costs about 1.7 times as much energy per second of speech as the Neural Engine, still far below 0.7.0. With a paid developer account the entitlement could remove this.

### 5. Player and audio

- `NarrationAudio.pause()` also pauses `AVAudioEngine`. A paused node alone keeps the audio hardware rendering silence. `heardFrame` remembers the last audible frame, because the render clock disappears with the engine.
- The 30 Hz polling timer became a one-shot timer for the end of the current sentence. The page never needed it: it sampled the audio clock on its display link, and since 0.9.0 it plans ahead.
- `SpeechPlayer.position` publishes only when the paragraph or chapter changes, or while paused. During narration a new sentence in the same paragraph no longer rebuilds the reader. Use `place` for silent changes and `position` for visible ones.
- `ReaderStore.listeningSeconds` is no longer `@Published`.
- The audio session asks for 40 ms buffers instead of the default, which means fewer wake-ups.

### 6. Reading place and library file

`library.json` contains the text of every book and was rewritten after every sentence. Now `ReaderStore.savePlace(_:narrating:)` writes `reading-place.json` during narration and the library when narration pauses, stops or the app leaves the screen.

- `LibraryRepository.load()` applies the small file only if it is newer than the library. `save(_ books:)` deletes it, so every caller must merge the live place first; `persist()`, `flush()` and `delete(_:)` do so with `mergePlace()`.
- **A data-loss bug was fixed.** If `library.json` could not be decoded, the app started with an empty library and the next save overwrote the file. An unreadable file is now renamed to `library-unreadable-<time>.json`, and nothing is saved while an unread library is still in place (`canSave`).

### 7. Audio cache

`SpeechAudioCache` stores 16-bit WAV files instead of 32-bit floats, so the same 256 MB hold twice as much and each write is half as large. A running total replaces the directory listing before and after each write.

### 8. Page and pictures

- The default of `ReaderStore.readingRefreshRate` is `.standard`. The follower itself was replaced in 0.9.0; `ReadingLinePace` and the 220 ms transition are unchanged.
- Covers and illustrations are decoded once, at the size they are shown (`StoredPicture` in `LibraryView.swift`). Before, the original file was read and decoded whenever a view was evaluated.

### 9. Build

The StillReader scheme and `Tools/build-iphone.sh` use Release. In a Debug build the same playback needed about seven times the CPU energy, mostly in the unoptimized tempo code. PlaybackSmoke stays Debug, because its probes exist only there. For `--memory-profile` or `--compute-plan` set Run to Debug.

## iPhone checklist

1. **Build and install** over 0.7.0. Expect the same library and places, and one cache reset.
2. **First launch.** Open a book and watch the paused panel. Note how long the setup message stays. Press Play during setup: the first sentence should come before setup ends. Relaunch: no message.
3. **Neural Engine.** Run a Debug build with `--compute-plan`. Expect `neuralEngine` for nearly all operations of `kokoro_duration_front`, `kokoro_pitch_back`, `kokoro_decoder` and `kokoro_generator`.
4. **Sound.** Compare a chapter with 0.7.0: timbre, pauses, sentence endings, long sentences. A book that used a British voice must open with Bella.
5. **Highlight and scrolling** at 1× and 2.5×, first at 60 Hz and then at 120 Hz. Decide whether 60 Hz is smooth enough to stay the default.
6. **Background listening off.** Read for longer than the Auto-Lock time: the screen must stay on. Lock during narration: sound stops at once. Unlock: same place, Play resumes within the sentence. Opening Control Center must not stop narration. A call pauses it, as before.
7. **Background listening on.** Lock for ten minutes at 2.5×: no gaps, lock screen controls work.
8. **Interruptions:** call, Siri, unplugged headphones, another app's audio. Pause, wait a minute, Play.
9. **Memory.** Debug build with `--memory-profile`; compare with the table in [VALIDATION.md](VALIDATION.md#iphone-memory-history).
10. **Battery.** A few days of normal use, then Settings → Activity → Usage → Share usage report. Compare CPU seconds per focus minute with 0.7.0 first; it is less noisy than battery percent.

## If something goes wrong

Each part can be turned off alone:

| Symptom | Smallest change |
| --- | --- |
| Speech fails or sounds wrong on the Neural Engine | Return `.cpuOnly` from `SpeechWorker.computeUnits`. Still uses less than half the energy of 0.7.0. |
| Scrolling is not smooth enough | Choose 120 Hz in Focus & gestures, or default `readingRefreshRate` to `.proMotion` |
| People expect audio with the screen off | Default `backgroundListening` to true |
| Gaps between sentences | Raise `playingReserve` |
| Playback does not resume after a pause | Remove `engine.pause()` from `NarrationAudio.pause()` |

## Considered and not done

- **`MLOptimizationHints` with fast prediction** saved another 7–8 % of Neural Engine energy, but the first preparation took one to three minutes on the M1, and iOS may drop that result at any time and make a listener wait again. Worth a try on a device.
- **Packing several short sentences into one prediction** could save 15–20 % of synthesis energy, at the risk of audible changes to pauses and sentence melody.
- **A frame rate that follows the reading speed** (30, 40 or 60 frames a second) was built, measured and removed. On the M1's 60 Hz display, 30 frames a second drew 82–99 mW of GPU power against 46–47 mW at 60, for the same movement of the page, and 20 frames a second saved nothing. A 120 Hz iPhone may behave differently, so measure there before trying it again. The page moves by a pixel only about 35 times a second at 1×.
- **Kokoro's original sound.** Set `FoldedGenerator.middleBins` to 2 for the exact inverse transform. The voices become brighter. That is a matter of taste for the owner to decide by ear, and it needs a new cache version (see above). The presence boost in `KokoroEngine.applyFiltering` was added on top of the softer sound, so review the two together.
- **Smaller weights.** Quantized versions of these models were not evaluated.

## Files

| Area | Files |
| --- | --- |
| Engine | `Packages/ReadingKit/Vendor/KokoroPipeline/*` (new), `Vendor/KokoroCoreML/{KokoroEngine,ModelManager,SynthesisThread}.swift`, `MLArrayHelpers.swift` removed as unused |
| Core | `Packages/ReadingKit/ReaderCore/{Book,NarrationAudio,SpeechAudioCache,LibraryRepository,ReadingFollowMotion}.swift` |
| App | `App/{SpeechPlayer,ReaderStore,StillReaderApp,ReaderView,LibraryView,VoiceSettingsView,AppearanceEditor,PlaybackSmoke}.swift` |
| Tools and build | `Tools/{setup-models,merge_models}.py`, `Tools/build-iphone.sh`, `Tools/Smoke/CompareCompute.swift`, `MODEL-SHA256.txt`, `MODEL-SOURCES-SHA256.txt`, `project.yml`, `StillReader.xcodeproj` |
| Tests | 8 new cases in `Tests/{MobileSynthesisBudget,NarrationAudio,ReaderCore,ReadingLineLayout,SleepTimer}Tests.swift` |
