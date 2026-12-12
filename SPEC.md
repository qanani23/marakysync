# MARAKY SYNC EDITOR: FULL SPECIFICATION

## 0. RULES FOR THE AI (read first)
- Implement EVERYTHING in this document. Do not skip, stub, or leave TODOs.
- First create CHECKLIST.md listing every numbered requirement and every
  acceptance criterion below. Tick an item only after you have run it or
  tested it. Re-read this spec at the start of each milestone.
- Work milestone by milestone (Section 9). After each milestone run
  `flutter analyze` and `flutter test`. Fix all errors and warnings before
  continuing.
- Do not add packages beyond those listed. If you think one is needed,
  stop and ask.
- If anything is ambiguous, ask instead of guessing.
- No placeholder text, fake data, or unused code.

## 1. PURPOSE
A developer tool (not for end users) to create and fix .lrc lyric files for
songs. Two workflows:
  A) CREATE: load song + paste lyrics, tap MARK as each line is sung.
  B) FIX: load song + an existing .lrc (e.g. from automatic alignment),
     then correct wrong timestamps.
Output must be a standard .lrc file usable by a separate Flutter player app.

## 2. PLATFORMS AND PACKAGES
- Targets: Android (primary) and Windows (secondary). Keep code
  platform-neutral.
- Packages: just_audio, file_picker, path_provider, shared_preferences
  (for settings).
- IMPORTANT: just_audio does not support Windows/Linux by default. For
  desktop add just_audio_media_kit (and its required media_kit libs) and
  initialize it only on desktop platforms. Check the packages' current
  pub.dev setup instructions before writing this.
- State management: built-in only (ChangeNotifier + ListenableBuilder).
- Do all Android/desktop setup needed so file picking and audio playback
  work (permissions, manifest, entitlements).

## 3. PROJECT STRUCTURE
lib/
  main.dart
  lrc/lrc_line.dart        (model)
  lrc/lrc_parser.dart      (parse)
  lrc/lrc_exporter.dart    (export)
  services/audio_service.dart
  services/autosave_service.dart
  services/settings_service.dart
  state/editor_controller.dart   (rows, selection, undo/redo, all logic)
  ui/editor_screen.dart
  ui/widgets/ (mark button, row tile, transport bar, preview view, etc.)
test/
  lrc_parser_test.dart, lrc_exporter_test.dart, editor_controller_test.dart
Keep logic out of widgets. All editing logic lives in EditorController.

## 4. DATA MODEL
LrcLine { String text; int? timeMs; }  // timeMs null = not yet synced
- Store time internally in integer milliseconds. Never use floating point.
- Metadata (title, artist, album) is kept as an optional map and
  re-exported if present.

## 5. LRC PARSER (lrc_parser.dart)
Must handle:
1. Timestamp formats: [mm:ss], [mm:ss.x], [mm:ss.xx], [mm:ss.xxx], and the
   colon variant [mm:ss:xx]. Fractions: 1 digit = tenths, 2 = hundredths,
   3 = milliseconds. Minutes may be 3 digits (e.g. [100:05.00]).
2. Multiple timestamps on one line: "[00:12.00][00:45.00]Chorus line" becomes
   TWO rows with the same text, then sorted by time.
3. Metadata tags [ti:], [ar:], [al:], [au:], [by:], [length:]: read into
   metadata, never treated as lyric rows. Unknown tags are ignored.
4. [offset:+/-ms] tag: per LRC convention a POSITIVE offset makes lyrics
   appear EARLIER. On import apply it (effectiveTime = timestamp - offset),
   clamp at 0, and drop the tag. Export always writes without an offset tag.
5. Enhanced LRC word tags like <00:12.50> inside lines: strip them from the
   text, keep the line-level timestamp, and report a warning
   ("word-level timing ignored").
6. Windows line endings (CRLF), a UTF-8 BOM at the start, and trailing
   spaces. Trim text. Support Amharic/Oromo/Unicode text with no corruption.
7. Lines with a timestamp and empty text are KEPT (they mark gaps and
   the end of the last line). Lines with no timestamp and no tag are ignored
   by the LRC parser (plain lyrics import is a separate function).
8. Result is sorted by time (stable sort). Returns lines + metadata +
   warnings list. Never throw on malformed input; skip bad lines and add
   a warning.
Also provide parsePlainLyrics(String): one non-empty line = one row,
timeMs null, trimmed, blank lines skipped.

## 6. EXPORTER (lrc_exporter.dart)
- Format: "[mm:ss.xx] text", with centiseconds rounded to the nearest 10 ms,
  zero-padded. Minutes at least 2 digits.
- One line per row, "\n" line endings, UTF-8, no BOM, trailing newline.
- Write metadata tags first if present.
- Rows with null time are NOT written; they produce warnings.
- Sort by time before writing and warn if the in-memory order differed
  from time order.
- Rows with empty text but a time are written as "[mm:ss.xx]".

## 7. FEATURES

### 7.1 Audio loading and transport
- Pick audio via file_picker (mp3, m4a, wav, ogg, flac).
- Controls: play/pause, seek bar with current/total time (mm:ss.xx),
  skip back 3 s, skip forward 3 s, speed selector 0.5x, 0.75x, 1.0x.
- Show the file name. Handle load failure with a visible error message.

### 7.2 Lyrics input
- "Paste lyrics" opens a multi-line text box and a confirm button, which
  creates rows with null times. Warn before replacing existing rows.
- "Load .lrc" picks a .lrc file and parses it. Show any parser warnings in
  a dialog.
- Per-row editing: edit text (tap the text, or pencil icon), insert a row
  below, delete a row, insert an empty "gap" row (for instrumental breaks or
  the end of the last line). All of these are undoable.

### 7.3 Sync list
- Scrollable list. Each row: timestamp (or "--:--.--"), text, and a state
  indicator. Three visual states: unsynced, synced, selected. Plus a clearly
  highlighted "next to sync" row.
- Auto-scroll keeps the next-to-sync row in view.
- Show a counter, e.g. "12 / 48 synced".

### 7.4 MARK (tap-to-sync)
- A very large MARK button at the bottom (thumb-reachable on phone).
- Trigger on pointer DOWN (onTapDown), not on tap release, to minimize latency.
- Action: timestamp of the next-to-sync row = player position at the moment
  of the tap minus the "tap latency compensation" setting (Section 7.7),
  clamped to at least 0. Then advance to the following unsynced row.
- Haptic feedback on mobile. Brief visual flash on the button.
- Desktop: Spacebar triggers MARK (only when no text field has focus).
- If all rows are synced, MARK is disabled and shows "All lines synced".
- If a marked time would be earlier than the previous row's time, still
  record it, but show the row with a warning icon.

### 7.5 Fix tools (apply to the selected row)
- Tap a row to select it (and keep playback unaffected).
- Buttons: -100 ms, +100 ms, -10 ms, +10 ms. Also a "Re-mark" button: sets
  the selected row to the current position (with compensation).
- "Jump": seek to (row time - 2000 ms), clamped at 0, and start playing.
- "Clear time": sets the row back to unsynced.
- "Set next-to-sync here": makes the selected row the next target for MARK.
- Global offset: numeric field in ms (positive or negative) + Apply button
  shifts ALL synced rows; clamp at 0; undoable as a single step.
- Undo/redo: unlimited within the session up to 200 steps. Every change to
  text, times, or row structure is undoable. Undo/Redo buttons show disabled
  state. Shortcuts: Ctrl+Z, Ctrl+Shift+Z (Ctrl+Y also).
- Desktop shortcuts (disabled while a text field is focused): Space = MARK,
  P = play/pause, [ and ] = -/+100 ms on the selected row (hold Shift for 10 ms),
  Up/Down = change selection, J = skip back 3 s.

### 7.6 Preview mode
- A toggle switches between "Sync" and "Preview" modes.
- Preview: full-screen lyrics view. The active line is the LAST row whose
  time <= current position (use binary search). Active line: larger and
  bright. Others: smaller and dimmed. List auto-scrolls to keep the active
  line centered with an eased animation. Animated size/opacity changes.
- Tapping a line in preview seeks to its time.
- Unsynced rows are skipped in preview. Before the first line, no line is active.
- Preview keeps the transport controls and a "Back to editing" button.
- Selecting a row in Sync mode and switching to Preview keeps the position.

### 7.7 Settings (persisted via shared_preferences)
- Tap latency compensation in ms (default 120, range 0 to 500).
- Playback speed is NOT persisted (always starts at 1.0x).

### 7.8 Export
- "Export" validates first and shows a summary dialog: count of rows
  exported, count of unsynced rows skipped, out-of-order warning.
- Default file name = audio file name with the extension replaced by .lrc
  (e.g. 0001.mp3 becomes 0001.lrc). Allow the user to change it.
- Saving: use file_picker's save dialog (mobile requires passing the bytes;
  desktop returns a path to write). Check the installed version's API and
  handle both platforms. Confirm success or show the error.
- Also provide "Copy to clipboard".

### 7.9 Autosave and restore
- Debounced (about 1 s after the last change) and also on app pause/close, save
  a JSON session file in the app documents directory: audio path, rows
  (text + timeMs), metadata, next-to-sync index.
- One session per audio file (key by file name + file size).
- When loading the same audio again, offer "Restore previous work?".
- A corrupt session file must never crash the app; ignore it.

## 8. UI NOTES
- Material 3, dark theme by default. Large touch targets (min 48 px).
- Layout (phone): top bar (title, undo, redo, mode toggle, menu with
  Load .lrc, Export, Settings), the lyrics list, a tools row for the
  selected row, the transport bar, and the big MARK button at the bottom.
- Layout (wide desktop): list on the left, controls on the right.
- Show clear empty states ("Pick a song to begin", "Paste lyrics or load
  an .lrc").
- Never block the UI thread; show errors with SnackBars or dialogs.

## 9. MILESTONES (do in order; stop and report after each)
M1: Project setup, packages, platform config. LRC model, parser, exporter
    + full unit tests (Section 10). App runs.
M2: AudioService + transport UI. Load and play a file on Android and
    Windows.
M3: EditorController, lyrics input, sync list, MARK button, counter.
M4: Fix tools, undo/redo, global offset, per-row editing, shortcuts.
M5: Preview mode.
M6: Export, load .lrc, settings, autosave/restore.
M7: Polish, error handling, run the full acceptance checklist, README with
    setup and usage steps.

## 10. REQUIRED UNIT TESTS
Parser: each timestamp format (1, 2, 3 fraction digits; colon variant);
3-digit minutes; multiple timestamps per line; each metadata tag; positive
and negative offset; offset clamping at 0; enhanced word tags stripped with
warning; CRLF; BOM; Unicode (Amharic, Oromo) text; empty-text timestamp
lines kept; malformed lines skipped with warnings; sort order; empty input.
Exporter: rounding to centiseconds (e.g. 12345 ms -> [00:12.35] boundary
cases); minutes >= 60; null-time rows skipped with warnings; metadata first;
round trip (parse then export then parse gives the same times within 10 ms).
Controller: MARK advances; MARK on last row; nudge; re-mark; offset apply;
undo/redo for every operation type; undo stack limit.

## 11. ACCEPTANCE CHECKLIST (all must pass)
[ ] Can load an mp3 and play, pause, seek, change speed
[ ] Can paste lyrics and see N unsynced rows
[ ] MARK records time and advances; counter updates
[ ] MARK triggers on press-down; Spacebar works on desktop
[ ] Selecting a row and nudging +/-100 and +/-10 ms works
[ ] Re-mark, Jump, Clear time, Set next-to-sync work
[ ] Global offset shifts all rows; undo reverses it in one step
[ ] Undo/redo works for every edit type
[ ] Loading an .lrc with multiple timestamps per line creates correct rows
[ ] Preview highlights the correct line while playing and scrolls smoothly
[ ] Tapping a preview line seeks to it
[ ] Export produces valid [mm:ss.xx] text; warns about unsynced rows
[ ] Exported file re-imports to the same times (within 10 ms)
[ ] Closing and reopening restores unsaved work
[ ] Amharic/Oromo text survives paste, export and re-import
[ ] flutter analyze shows no issues; all tests pass
[ ] README explains how to run and use the app