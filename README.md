# Maraky Sync Editor

A developer tool built with Flutter to create and fix `.lrc` lyric files for songs on **Android** and **Windows**.

## Features

- **Audio Transport**: Load `.mp3`, `.m4a`, `.wav`, `.ogg`, or `.flac` files with play/pause, seek bar (`mm:ss.xx`), `-3s` / `+3s` skip buttons, and playback speed (`0.5x`, `0.75x`, `1.0x`, always starting at `1.0x`).
- **Create Workflow**: Paste plain multi-line lyrics (including Amharic, Oromo, and full UTF-8 Unicode), then tap the large **MARK** button (triggers on pointer-down for minimal latency) or press `Space` as each line is sung.
- **Fix Workflow**: Load an existing `.lrc` file (supporting `[mm:ss]`, `[mm:ss.x]`, `[mm:ss.xx]`, `[mm:ss.xxx]`, `[mm:ss:xx]`, 3-digit minutes, multi-timestamp lines, metadata tags, `[offset:+/-ms]`, and stripping enhanced `<mm:ss.xx>` word tags with warnings), then refine timestamps.
- **Fix Tools & Per-Row Editing**: Select any row without interrupting playback, nudge (`-100 ms`, `-10 ms`, `+10 ms`, `+100 ms`), **Re-mark**, **Jump** (seeks to `rowTime - 2000 ms` and plays), **Clear time**, **Set next-to-sync here**, edit text, insert rows or empty instrumental gap rows, delete rows, or apply a **Global offset** in a single undoable step.
- **Undo / Redo**: Up to 200 steps across all text, timestamp, and row structure changes (`Ctrl+Z`, `Ctrl+Shift+Z` / `Ctrl+Y`).
- **Preview Mode**: Full-screen synced lyric preview with binary-search line tracking, smooth centered auto-scroll, animated size/opacity highlights, and tap-to-seek.
- **Export**: Validates synced rows, reports exported count, skipped unsynced count, and out-of-order warnings, defaults to `<audio_name>.lrc`, and supports saving via the native file dialog or copying to clipboard.
- **Settings & Autosave**: Persists tap latency compensation (`0–500 ms`, default `120 ms`) via `shared_preferences`. Autosaves JSON sessions per audio file (`fileName + fileSize`) in the app documents directory and offers to restore previous work on reopen or audio reload.

## Project Structure

- `lib/main.dart`: App entry point; initializes `JustAudioMediaKit` on Windows/Linux and configures Material 3 dark theme.
- `lib/lrc/lrc_line.dart`: `LrcLine` model (integer millisecond timestamps).
- `lib/lrc/lrc_parser.dart`: Standard/enhanced LRC parser and `parsePlainLyrics`.
- `lib/lrc/lrc_exporter.dart`: Rounded centisecond `[mm:ss.xx]` LRC exporter.
- `lib/services/audio_service.dart`: `just_audio` wrapper and transport state.
- `lib/services/settings_service.dart`: Persisted tap latency compensation settings.
- `lib/services/autosave_service.dart`: Debounced and lifecycle-triggered JSON session persistence.
- `lib/state/editor_controller.dart`: `ChangeNotifier` holding all rows, selection, next-to-sync, and 200-step undo/redo state.
- `lib/ui/editor_screen.dart` & `lib/ui/widgets/`: Responsive phone and wide-desktop UI.

## Setup & Running

### Prerequisites

- Flutter SDK (`>= 3.44.1` / Dart `>= 3.12.1`)
- Android Studio / Android SDK (for Android builds)
- Visual Studio with "Desktop development with C++" (for Windows builds; `just_audio_media_kit` + `media_kit_libs_windows_audio` provide desktop playback)

### Install Dependencies

```bash
flutter pub get
```

### Run the App

On Windows:
```bash
flutter run -d windows
```

On Android (with an attached device or emulator):
```bash
flutter run -d android
```

## Usage

### Workflow A: Create a New `.lrc`
1. Tap **Pick Audio** and choose an audio file.
2. Tap **Paste lyrics** (from the empty state or top menu `⋮`), paste your lyrics, and tap **Confirm**.
3. Start playback and tap **MARK** (or press `Space` on desktop) on each line as it is sung.
4. Switch to **Preview** to verify timing by eye and ear; tap any preview line to seek to it.
5. Open the top menu `⋮` → **Export** to save `<song>.lrc` or copy to clipboard.

### Workflow B: Fix an Existing `.lrc`
1. Load the audio file via **Pick Audio** / **Open Audio**.
2. Open the top menu `⋮` → **Load .lrc** and choose the `.lrc` file.
3. Tap any row to select it, then use `-100 ms`, `-10 ms`, `+10 ms`, `+100 ms`, **Re-mark**, **Jump**, **Clear time**, **Set next-to-sync here**, or **Global offset**.
4. Export the corrected `.lrc`.

## Desktop Keyboard Shortcuts

Disabled automatically while any text field has focus:

| Key | Action |
| --- | --- |
| `Space` | MARK next-to-sync row |
| `P` | Play / Pause |
| `J` | Skip back 3 s |
| `Up` / `Down` | Move selected row |
| `[` / `]` | Nudge selected row `-100 ms` / `+100 ms` |
| `Shift+[` / `Shift+]` | Nudge selected row `-10 ms` / `+10 ms` |
| `Ctrl+Z` | Undo |
| `Ctrl+Shift+Z` / `Ctrl+Y` | Redo |

## Verification

Run static analysis and the test suite:

```bash
flutter analyze
flutter test
```
