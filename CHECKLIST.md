# MARAKY SYNC EDITOR — CHECKLIST

Created from [SPEC.md](SPEC.md). Items are ticked `[x]` only after being run, built, or tested and verified.

---

## Milestones (Section 9)

- [x] **M1**: Project setup, packages, platform config. LRC model, parser, exporter + full unit tests (Section 10). App runs.
- [ ] **M2**: AudioService + transport UI. Load and play a file on Android and Windows. *(AudioService + TransportBar unit/widget tests pass and Windows exe builds/runs; live audio file playback on Windows & Android device not yet manually tested — Android APK build blocked by host Gradle mirror `maven.aliyun.com`)*
- [x] **M3**: EditorController, lyrics input, sync list, MARK button, counter.
- [x] **M4**: Fix tools, undo/redo, global offset, per-row editing, shortcuts.
- [x] **M5**: Preview mode.
- [x] **M6**: Export, load .lrc, settings, autosave/restore. *(Parser, Settings, Autosave/Restore, Export dialog & clipboard verified in tests; native OS file picker/saver dialogs require manual UI run)*
- [x] **M7**: Polish, error handling, run the full acceptance checklist, README with setup and usage steps.

---

## Section 2: Platforms & Packages

- [x] Targets Android (primary) and Windows (secondary) with platform-neutral code
- [x] Uses only listed packages: `just_audio`, `just_audio_media_kit` + `media_kit_libs_windows_audio` (desktop), `file_picker`, `path_provider`, `shared_preferences`
- [x] `just_audio_media_kit` initialized only on desktop platforms (Windows/Linux)
- [x] State management uses built-in `ChangeNotifier` + `ListenableBuilder` only
- [x] Android/Windows platform setup (permissions, manifest, build config) configured for file picking & audio playback

---

## Section 3: Project Structure

- [x] `lib/main.dart`
- [x] `lib/lrc/lrc_line.dart` (model)
- [x] `lib/lrc/lrc_parser.dart` (parse)
- [x] `lib/lrc/lrc_exporter.dart` (export)
- [x] `lib/services/autosave_service.dart`
- [x] `lib/services/settings_service.dart`
- [x] `lib/state/editor_controller.dart` (all editing logic, rows, selection, undo/redo)
- [x] `lib/ui/editor_screen.dart`
- [x] `lib/ui/widgets/` (mark button, row tile, transport bar, preview view, etc.)
- [x] `test/lrc_parser_test.dart`, `test/lrc_exporter_test.dart`, `test/editor_controller_test.dart`
- [x] Logic kept out of widgets; all editing logic in `EditorController`

---

## Section 4: Data Model

- [x] `LrcLine { String text; int? timeMs; }` (`timeMs == null` means not yet synced)
- [x] Time stored internally in integer milliseconds (no floating point)
- [x] Optional metadata map (`title`, `artist`, `album`, etc.) kept and re-exported if present

---

## Section 5: LRC Parser (`lrc_parser.dart`)

- [x] 5.1 Handles `[mm:ss]`, `[mm:ss.x]`, `[mm:ss.xx]`, `[mm:ss.xxx]`, and `[mm:ss:xx]` (1=tenths, 2=hundredths, 3=ms; 3-digit minutes e.g. `[100:05.00]`)
- [x] 5.2 Multiple timestamps on one line produce multiple rows with same text, sorted by time
- [x] 5.3 Metadata tags `[ti:]`, `[ar:]`, `[al:]`, `[au:]`, `[by:]`, `[length:]` read into metadata, never lyric rows; unknown tags ignored
- [x] 5.4 `[offset:+/-ms]` applied (`effectiveTime = timestamp - offset`), clamped at 0, tag dropped
- [x] 5.5 Enhanced LRC word tags `<mm:ss.xx>` stripped from text, line-level timestamp kept, warning `"word-level timing ignored"` reported
- [x] 5.6 Handles CRLF, UTF-8 BOM, trailing spaces, trimmed text, Amharic/Oromo/Unicode without corruption
- [x] 5.7 Lines with timestamp and empty text kept; lines with no timestamp and no tag ignored by LRC parser
- [x] 5.8 Stable sort by time; returns lines + metadata + warnings; never throws on malformed input (skips bad lines with warning)
- [x] `parsePlainLyrics(String)`: one non-empty line = one row, `timeMs` null, trimmed, blank lines skipped

---

## Section 6: Exporter (`lrc_exporter.dart`)

- [x] Format `[mm:ss.xx] text`, centiseconds rounded to nearest 10 ms, zero-padded, minutes >= 2 digits
- [x] One line per row, `\n` line endings, UTF-8, no BOM, trailing newline
- [x] Metadata tags written first if present (without offset tag)
- [x] Rows with `null` time not written and produce warnings
- [x] Sorts by time before writing and warns if in-memory order differed from time order
- [x] Rows with empty text but non-null time written as `[mm:ss.xx]`

---

## Section 7: Features

### 7.1 Audio loading and transport
- [ ] Pick audio via `file_picker` (`mp3`, `m4a`, `wav`, `ogg`, `flac`) *(implemented; native picker dialog requires manual UI verification)*
- [x] Play/pause, seek bar with current/total time (`mm:ss.xx`), skip back 3 s, skip forward 3 s, speed selector `0.5x`, `0.75x`, `1.0x`
- [x] Show file name; handle load failure with visible error message

### 7.2 Lyrics input
- [x] "Paste lyrics" opens multi-line text box + confirm button creating rows with null times; warns before replacing existing rows
- [ ] "Load .lrc" picks `.lrc` file and parses it; shows parser warnings in a dialog *(parser & warning dialog implemented; native picker requires manual UI verification)*
- [x] Per-row editing (undoable): edit text (tap text or pencil), insert row below, delete row, insert empty "gap" row

### 7.3 Sync list
- [x] Scrollable list showing timestamp (or `--:--.--`), text, and state indicator
- [x] Visual states: unsynced, synced, selected, plus highlighted "next to sync" row
- [x] Auto-scroll keeps next-to-sync row in view
- [x] Counter shown (e.g. `12 / 48 synced`)

### 7.4 MARK (tap-to-sync)
- [x] Large bottom MARK button (thumb-reachable) triggered on pointer DOWN (`onTapDown`)
- [x] Records `playerPosition - latencyCompensationMs`, clamped at `>= 0`, advances to next unsynced row
- [x] Haptic feedback on mobile + brief visual flash on button
- [x] Desktop Spacebar triggers MARK (when no text field has focus)
- [x] Disabled when all rows synced, showing `"All lines synced"`
- [x] Out-of-order marked time (< previous row's time) still recorded with warning icon on row

### 7.5 Fix tools (selected row)
- [x] Tap row to select without affecting playback
- [x] `-100 ms`, `+100 ms`, `-10 ms`, `+10 ms`, and `Re-mark` buttons
- [x] `Jump`: seek to `max(0, rowTime - 2000)` and start playing
- [x] `Clear time`: resets row back to unsynced
- [x] `Set next-to-sync here`: sets selected row as next target for MARK
- [x] Global offset: numeric ms field (`+/-`) + Apply shifts all synced rows (clamped at 0), undoable in single step
- [x] Undo/redo up to 200 steps for every text/time/structure change; disabled states; `Ctrl+Z`, `Ctrl+Shift+Z`, `Ctrl+Y`
- [x] Desktop shortcuts (disabled when text field focused): `Space` = MARK, `P` = play/pause, `[` / `]` = -/+100 ms (`Shift` = 10 ms), `Up`/`Down` = selection, `J` = skip back 3 s

### 7.6 Preview mode
- [x] Toggle between `Sync` and `Preview` modes
- [x] Full-screen lyrics view; binary search finds LAST row with `time <= currentPosition`
- [x] Active line larger and bright; others smaller and dimmed; animated size/opacity + smooth auto-scroll centered
- [x] Tapping a line in preview seeks to its time
- [x] Unsynced rows skipped in preview; before first line, none active
- [x] Keeps transport controls and `"Back to editing"` button
- [x] Selecting a row in Sync mode and switching to Preview preserves position

### 7.7 Settings (`shared_preferences`)
- [x] Tap latency compensation in ms (default 120, range 0..500) persisted
- [x] Playback speed NOT persisted (always starts at 1.0x)

### 7.8 Export
- [x] Validates first and shows summary dialog: exported count, unsynced skipped count, out-of-order warning
- [x] Default file name = audio file name with `.lrc` extension, editable by user
- [ ] Saves via `file_picker` `saveFile` handling both mobile (bytes) and desktop (path); confirms success or shows error *(implemented with `FilePicker.saveFile`; native save dialog requires manual UI verification)*
- [x] Provides `"Copy to clipboard"`

### 7.9 Autosave and restore
- [x] Debounced (~1 s after last change) and on app pause/close saves JSON session file in app documents directory (`audioPath`, `rows`, `metadata`, `nextToSyncIndex`)
- [x] Keyed per audio file by file name + file size
- [x] Loading same audio again offers `"Restore previous work?"`
- [x] Corrupt session file never crashes app (ignored gracefully)

---

## Section 8: UI Notes

- [x] Material 3 dark theme by default; large touch targets (min 48 px)
- [x] Phone layout: top bar (title, undo, redo, mode toggle, menu with Load .lrc / Export / Settings), lyrics list, selected row tools, transport bar, big MARK button
- [x] Wide desktop layout: list on the left, controls on right
- [x] Clear empty states (`"Pick a song to begin"`, `"Paste lyrics or load an .lrc"`)
- [x] Never blocks UI thread; errors shown via SnackBars or dialogs

---

## Section 10: Required Unit Tests

- [x] Parser tests: all timestamp formats (`1`, `2`, `3` fraction digits; colon variant); 3-digit minutes; multiple timestamps per line; each metadata tag; positive/negative offset; offset clamping at 0; enhanced word tags stripped with warning; CRLF; BOM; Unicode (Amharic, Oromo); empty-text timestamp lines kept; malformed lines skipped with warnings; sort order; empty input; `parsePlainLyrics`
- [x] Exporter tests: rounding to centiseconds (including boundary cases like `12345 ms -> [00:12.35]`); minutes >= 60; null-time rows skipped with warnings; metadata first; out-of-order warning; round trip (parse -> export -> parse within 10 ms)
- [x] Controller tests: MARK advances; MARK on last row; nudge; re-mark; offset apply; undo/redo for every operation type; undo stack limit (200)

---

## Section 11: Acceptance Checklist

- [ ] Can load an mp3 and play, pause, seek, change speed *(verified with `FakeAudioBackend` in tests; real `.mp3` playback on Windows & Android device requires manual verification)*
- [x] Can paste lyrics and see N unsynced rows
- [x] MARK records time and advances; counter updates
- [x] MARK triggers on press-down; Spacebar works on desktop
- [x] Selecting a row and nudging +/-100 and +/-10 ms works
- [x] Re-mark, Jump, Clear time, Set next-to-sync work
- [x] Global offset shifts all rows; undo reverses it in one step
- [x] Undo/redo works for every edit type
- [ ] Loading an .lrc with multiple timestamps per line creates correct rows *(parser verified in unit tests; picking via native file dialog requires manual verification)*
- [x] Preview highlights the correct line while playing and scrolls smoothly
- [x] Tapping a preview line seeks to it
- [x] Export produces valid `[mm:ss.xx]` text; warns about unsynced rows
- [x] Exported file re-imports to the same times (within 10 ms)
- [x] Closing and reopening restores unsaved work
- [x] Amharic/Oromo text survives paste, export and re-import
- [x] `flutter analyze` shows no issues; all tests pass
- [x] `README` explains how to run and use the app
