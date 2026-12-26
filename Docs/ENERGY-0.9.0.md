# Energy work in 0.9.0 (20)

Written for the next person or coding agent who works on Paper. It continues [ENERGY-0.8.0.md](ENERGY-0.8.0.md), which still describes speech, the player and saving. This update is about the reading screen. Read it before touching `NarratedParagraph`, `ReadingScrollFollower` or the page in `ReaderView`.

## Why

The first day of real use came back on 2026-12-25: iPhone 14 Pro, 77 % battery health, 60 Hz. iOS showed 90 % used that day, 42 % of it by Paper, which was on screen for 1 h 46 min. That is about 2 W for the whole phone, or 16–18 % of a new battery per hour. After 0.8.0 the expectation was 8–10 %. App version, reading speed, theme, brightness and book format of that day are unknown.

Two causes could be found without the phone:

1. **0.8.0 measured the reading screen with a short text.** Its cost grew with the length of the chapter. At 300 paragraphs the page took almost as much energy from the processor as speech does; at 1000 it took four times as much. Plain text, Markdown and pasted text are imported as a single chapter, so a novel in one file has thousands of paragraphs.
2. **Most of the rest is the display**, which no Mac can measure. Normal reading can't avoid it. The new ultra battery saver can.

## Results

Release builds in the iPhone 18 Pro simulator (iOS 27.3) on an Apple M1, muted, 60 Hz, light page, speech prepared beforehand, 14 s each, both versions in turn. The numbers cover the page, the highlight and the audio, not speech synthesis. "Drawing" is the simulator's render server. GPU is the whole Mac minus the 37 mW it needs with a paused page. A simulator has no Neural Engine and no phone display, so expect the direction on an iPhone, not these values.

| Narration | Version | App | Drawing | GPU | Memory |
| --- | --- | ---: | ---: | ---: | ---: |
| 10 paragraphs, 1× | 0.8.0 | 12 mW | 17 mW | 95 mW | 58 MB |
| | 0.9.0 | 1 mW | 12 mW | 96 mW | 50 MB |
| 300 paragraphs, 1× | 0.8.0 | 85 mW | 41 mW | 95 mW | 295 MB |
| | 0.9.0 | 2 mW | 14 mW | 98 mW | 66 MB |
| | Ultra saver | 4 mW | 2 mW | 5 mW | 75 MB |
| 1000 paragraphs, 1× | 0.8.0 | 422 mW | 131 mW | 93 mW | 881 MB |
| | 0.9.0 | 4 mW | 18 mW | 97 mW | 94 MB |
| 300 paragraphs, 2.5× | 0.8.0 | 166 mW | 79 mW | 178 mW | 314 MB |
| | 0.9.0 | 3 mW | 27 mW | 180 mW | 82 MB |
| | Ultra saver | 3 mW | 3 mW | 15 mW | 75 MB |
| 1000 paragraphs, 2.5× | 0.8.0 | 792 mW | 249 mW | 183 mW | 888 MB |
| | 0.9.0 | 6 mW | 31 mW | 180 mW | 102 MB |

App and drawing together, at 1×: 87 % less at 300 paragraphs and 96 % less at 1000. The GPU's share is the same as before, because the page still moves by the same number of pixels. A paused page needs 0.3 mW.

A chapter opens faster and needs less memory:

| Chapter | 0.8.0 | 0.9.0 |
| --- | ---: | ---: |
| 300 paragraphs | 1.5 s, 283 MB | 0.5 s, 55 MB |
| 1000 paragraphs | 3.6 s, 876 MB | 1.0 s, 85 MB |
| 5000 paragraphs | not measured | 5.3 s, 264 MB |

Fast scrolling through 300 paragraphs takes 2.8 ms of the main thread per frame instead of 4.4 ms, although text is now drawn on the way.

**What to expect on the iPhone 14 Pro.** This is an estimate, not a measurement. The page's share suggests 5–25 % less in normal use, depending on the length of the chapters. The ultra battery saver should need about half if the page was light before, because a black OLED page with dim text needs next to no display power.

## What a reader notices

- Nothing moves differently. The text is drawn exactly as before, pixel for pixel.
- **Reading → Ultra battery saver**, in the reader's settings and in the Settings tab. Off by default.
- The controls of an open book follow a new theme at once. In 0.8.0 they stayed light on a dark page.
- Switches can be told apart on dark pages. They were white on white. Inside an open book this works since 0.9.1, because SwiftUI does not hand a toggle style on to sheets (`readerSwitches()`).

## What changed and why

### 1. The page is planned, not driven frame by frame

**Problem.** A display link woke the app 60 times a second to ask where the voice is and move the page.

**Change.** `ReadingScrollFollower` works out up to ten seconds in one go, in a few milliseconds, and hands them to Core Animation: the page as a keyframe animation of the scroll view's `bounds.origin.y`, the words as one of the highlight layer's `path`. Then the app sleeps until half a second before the plan ends.

- `NarrationAudio.hearing()` returns a function from "seconds from now" to the source frame heard then. `SpeechPlayer.readingVoice(in:)` turns that into the character and word for one paragraph. It is `nil` beyond the prepared speech and outside the paragraph, and the plan ends there.
- `ReadingFollowPlan` (tested, no UIKit) samples the same line pacing and the same 220 ms ease as before, 240 times per second of speech, and keeps only the steps that move the page by a whole pixel, about 35 a second at 1×.
- `ReadingFollowState` belongs to the page. The paragraph being read owns it. `stop()` leaves the page where the reader sees it.

### 2. Paragraphs draw themselves

**Problem.** Each paragraph was a `UITextView`. Its canvas observes every step of the scroll view around it, visible or not, so each frame did work for the whole chapter. All of them also kept their text as bitmaps: 290 MB for 300 paragraphs.

**Change.** `NarratedTextView` is a plain view that draws the same TextKit 1 layout. The drawing sits in tiles of 512 pt, made only within one screen of the visible part. `ReadingPageWindow` decides what is near, once per half screen of scrolling. During narration `hold(from:to:)` draws the stretch of a plan before the page moves along it.

### 3. Settled paragraphs are left alone

**Problem.** Whenever the voice reached a new paragraph, SwiftUI rebuilt every paragraph of the chapter.

**Change.**

- `SettledParagraph` is an `Equatable` view around each paragraph that is not being read. It changes only with its text, appearance and color (`Look`).
- `StillReaderApp` and `RootView` no longer observe the player. They handed the reader over anew each time. The error message that needed it moved into `ProblemAlert`.

### 4. Opening a book

- Counting words and finding sentences made a new `NLTokenizer` for every sentence and paragraph, which took longer than the work itself. Both now share one. Results were identical for 30,000 texts in eight languages.
- `ReadingLineLayout` sets `allowsNonContiguousLayout`, as a text view does. Without it TextKit takes twenty times longer.

### 5. Ultra battery saver

`ReaderStore.ultraSaver` (UserDefaults `ultraSaver`, default off).

- **Dim text on black.** `selectedTheme` returns `ReaderTheme.ultraSaver` (A0A0A0 on 000000) while it is on. The chosen theme stays stored and returns afterwards.
- **A still page.** `ReadingPageTurn` moves the page only when the voice reaches a line below 90 % of the height, and puts that line at 14 % from the top, so a little of the text before it stays in view. Between turns an iPhone with ProMotion can lower its refresh rate. The spoken word is still marked. Turning off **Highlight spoken word** as well leaves nothing to redraw.
- The usage report counts this time as its own mode, `saver`.

### 6. Theme

`WindowStyle` sets the interface style of the whole window. `preferredColorScheme` missed the open reader and its sheets, and did not let go when the theme followed iOS again.

## Keep in mind

- **`contentOffset` is ahead of what the reader sees.** During narration it holds the end of the plan and the animation shows the way there. Use `ReadingFollowState.offset(of:)`.
- **A new property of a paragraph belongs in `SettledParagraph.Look`,** or paragraphs that are not being read will miss it.
- **Do not observe `SpeechPlayer` above the reader.** Give the view that needs it its own `@EnvironmentObject`.
- **`travel` in a plan and `hold(from:to:)` belong together.** A longer way needs more text drawn beforehand.
- **`hearing()` is for display only.** Accounting and resuming use `sampleTime`.
- **Measure with a long chapter,** at least 300 paragraphs, and look at `backboardd` as well as at the app.

## iPhone checklist

1. **Movement.** A chapter with several hundred paragraphs at 1× and 2.5×, at 60 Hz and 120 Hz. The page must glide evenly and the marked word must match the voice, also right after Play, a speed change and a new paragraph.
2. **Pause.** Tap during narration. The page must stop where it is. Tap a word: narration starts there.
3. **Interruptions.** Control Center, rotation, a call, leaving and returning.
4. **Ultra battery saver.** Is the text bright enough by day and dim enough at night? Does the page turn in time?
5. **Battery.** The same book, speed and brightness for at least half an hour each, unplugged, first normal, then with the saver. Then share the usage report. It lists CPU time and battery points per mode.

## Considered and not done

- **A lower frame rate for slow speech.** Asking Core Animation for 15, 30 or 60 frames made no difference in the simulator, because the page is redrawn only when it moves by a pixel.
- **Longer audio buffers** (80 ms instead of 40). The simulator ignores the wish, so neither the gain nor the safety could be checked.
- **Hiding the library under the open reader.** No measurable difference.
- **Lowering the brightness.** On a black page there is little left to gain, and it is the reader's choice.
- **`LazyVStack` for the page.** It would help chapters of thousands of paragraphs, which still take seconds to open. But it corrects its height estimates while scrolling, and the plan needs final positions ten seconds ahead. Dividing plain text into chapters on import may be the better way.

## Files

| Area | Files |
| --- | --- |
| Page | `App/{NarratedParagraph,ReadingScrollFollower,ReaderView}.swift`, `Packages/ReadingKit/ReaderCore/{ReadingFollowMotion,ReadingLineLayout}.swift` |
| Voice | `App/SpeechPlayer.swift`, `Packages/ReadingKit/ReaderCore/NarrationAudio.swift` |
| Opening | `Packages/ReadingKit/ReaderCore/{Book,ReadingMetrics}.swift` |
| Saver and theme | `App/{ReaderStore,AppearanceEditor,StillReaderApp,LibraryView,UsageLog,UsageView}.swift`, `Packages/ReadingKit/ReaderCore/ReaderAppearance.swift` |
| Tests | `Tests/{NarrationAudio,ReadingLineLayout,UsageLog}Tests.swift` |
