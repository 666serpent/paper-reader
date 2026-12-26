# Next working session

## Check 0.9.0 (20) on the iPhone

The reading screen was rebuilt and the ultra battery saver added after a first day of use drained more than expected. Both were checked in the simulator only. Read [ENERGY-0.9.0.md](ENERGY-0.9.0.md) and work through its iPhone checklist, then through the one in [ENERGY-0.8.0.md](ENERGY-0.8.0.md), which is still open.

Ask for the usage report of that first day (Settings → Activity → Usage → Share usage report) together with the version, reading speed, theme, brightness and book format. They are not known, and without them the drain cannot be divided between screen, speech and page.

## Review normal use after 0.7.0 (18) is installed

The 2026-12-22 Mac build is signed and packaged. The last confirmed phone installation is 0.6.0 (16). Install the new version over the existing app on request. The log begins with the update and has no historical data from older builds.

After a couple of days of use, include a short usage assessment in the next Paper session. Use Settings → Activity → Usage → Share usage report or, when working with the connected phone, read only the aggregate file at `Library/Application Support/StillReader/Usage/usage-v1.json` in the app data container. Keep private usage outside the repository. No book contents or entire container export are needed.

Compare menu, open-page and focus time. For each refresh preference with enough data, compare CPU seconds per focus minute, high-thermal time, highest RAM sample and battery points per observed unplugged hour. Flag sparse readings and mixed-version days. Battery and heat are phone-wide and the selected refresh rate can differ from delivered frames. Check for plausible trends and avoid attributing a change to the Neural Engine or declaring a leak from these numbers. See [the measurement history](VALIDATION.md#iphone-memory-history).

The original 2026-12-13 planning notes below are historical. The later development requests supersede that session’s planning-only scope.

## Mac follow-up on 2026-12-22

Paper 0.6.1 (17) is built and signed on the Mac. The last verified iPhone installation is 0.6.0 (16). Install the new build on request. The Mac test covered timer cancellation and two resume cycles. The speech comparison showed no measurable advantage for CPU + Neural Engine, and the Mac test process reported zero leaked bytes. See [validation](VALIDATION.md) for the scope of each check.

The updated debug memory run exercises the actual sleep timer. It now checks the idle-timer flag after playback stops. Confirm physical Auto-Lock separately, then repeat the isolated workload with each compute policy and collect short, separate device memory recordings when space permits. The full code review remains a separate task.

## Earlier device follow-up from 2026-12-22

Paper 0.6.0 (16) adds configurable compute units, model lifetime cleanup, 60/120 Hz preferences and focused-narration-only screen-awake behavior. The original December 13 planning request below remains a separate backlog; its no-code scope does not restrict subsequently authorized fixes.

- Actual Neural Engine acceleration remains unproven: the iPhone compute plan still prefers CPU for known operation assignments. Evaluate a suitable model/export and benchmark the same workload before claiming a speedup.
- Complete post-change Allocations, Leaks and VM Tracker analysis with sufficient Mac resource headroom. The combined run was stopped when processing exhausted disk space; lightweight device checks passed instead.
- Review long-book memory/cache turnover, screen-off narration and overnight sleep-timer/Auto-Lock behavior on the phone. The new Auto-Lock policy passed regression checks and compiled, but the overnight result remains untested.
- The user plans to request a full code review later. Only the requested compute, memory, display and Auto-Lock paths were reviewed in this session.
- Pronunciation rules, folders/filters and replacing procedural ambience remain unimplemented; audio choices await user ratings.

## Agreed additions

### Pronunciation rules

- Add one Pronunciations destination under Listening settings, rather than a new tab or reader button.
- Start with a simple written word/name → spoken replacement, a voice preview and an enabled switch. Offer whole-word matching and optional case sensitivity; keep advanced options collapsed.
- Support global rules and book-specific overrides. Prefer the longest matching phrase; prevent replacements from applying repeatedly to their own output.
- Preserve the original displayed book text. Keep a mapping between original and spoken text so highlighting, word taps, bookmarks and resume continue to point to the source words.
- Include the applied rules in audio-cache identity. A changed rule must not play stale cached pronunciation.
- The user considers this useful to have but does not currently rely on it. Keep the first version small.

### Library folders and filters

- Keep Library as the existing tab and book grid, with its current search. Do not introduce another library tab or a separate management dashboard.
- Add one native filter/sort button. Inside it: All / Unread / In progress / Finished, folder selection and sort options such as recently opened, title and author.
- Show only the active folder/filter beside the library heading, with a clear way to return to All books. Avoid a permanent row of chips or several toolbars.
- Start with flat user-created folders. Treat folder membership as organization of a book record, without copying its source/audio files. Decide whether books can belong to more than one folder during implementation; a single folder is the simpler starting point.
- Use long-press actions for Move to folder and Edit details. Keep folder creation/rename/delete in the library menu. Removing a folder must retain the books.
- Preserve each book's ID, progress, bookmarks, voice, speed and asset paths. Older libraries should open without migration loss. Persist the selected filter/sort locally.
- Series order and custom tags remain optional later work, rather than requirements for the first folder implementation.

### Better recorded ambience

- The current five soundscapes are procedural. Research real recordings for Fireplace, Rain, Storm, Winter Wind and Coast.
- The user will rate candidates before deciding which recordings to add. The initial candidates, original sources and stated licenses are in [AMBIENCE-SHORTLIST.md](AMBIENCE-SHORTLIST.md).
- Do not add a soundtrack or download all original recordings into the app. After selection, prepare only the chosen loops, compare compressed stereo encodings, audition loop boundaries behind TTS and measure the final size.
- Keep playback entirely offline after installation/import. Retain independent narration/ambience volume and pitch. Avoid adding a mixer screen with many controls.
- Preserve creator/source/license details and note any trimming, level changes or looping. Add credits only for assets actually selected and shipped. Do not assume the app's MIT license covers recordings.

## Other ideas to discuss, not yet approved for implementation

| Idea | Intended benefit | UI direction |
| --- | --- | --- |
| Search inside a book | Find a name, passage or previously heard line | Search inside the existing Chapters sheet |
| Library backup and restore | Keep books, progress, bookmarks and rules recoverable | One export/import archive in Settings, excluding models and rebuildable audio caches |
| Import personal background audio | Let the user choose a favorite recording instead of expanding a built-in catalog | A single Add sound action on the existing sound page |
| Reading cleanup rules | Skip repeated PDF headers, page numbers or citations when wanted | Per-book opt-in with a preview; keep source text and position mappings intact |
| Resume with context | Replay a little context after a long interruption | One preference, not another transport button |
| Smarter sleep timer | Stop at a sentence boundary and fade sound gently | Extend the existing timer |
| Notes attached to bookmarks | Keep a passage and a short comment together | Extend the existing bookmark section |
| Optional dialogue voice | Use a second chosen voice for dialogue | A small Listening option with a preview; revisit quotation detection before promising character recognition |

## Constraints for the session

- Keep the quiet Apple-style layout: the book title opens chapters/bookmarks; player settings stay in the bottom panel; no duplicate menus or library mini-player.
- Preserve the maximum-refresh following path that the user reported was now working well. Avoid per-word SwiftUI publications and text-storage mutations.
- Continue native iPhone/offline operation, including imported books and chosen sound assets.
- Wait for audio ratings before selecting assets. No code, build, installation or asset changes were made as part of this planning entry.
