import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maraky_sync_editor/lrc/lrc_line.dart';
import 'package:maraky_sync_editor/lrc/lrc_parser.dart';
import 'package:maraky_sync_editor/services/audio_service.dart';
import 'package:maraky_sync_editor/services/autosave_service.dart';
import 'package:maraky_sync_editor/services/settings_service.dart';
import 'package:maraky_sync_editor/state/editor_controller.dart';
import 'package:maraky_sync_editor/ui/editor_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'audio_service_test.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  AutosaveService makeMemoryAutosave() =>
      AutosaveService(store: InMemoryAutosaveStore());

  testWidgets('EditorScreen renders title, empty states, and transport bar',
      (WidgetTester tester) async {
    final audioService = AudioService(backend: FakeAudioBackend());
    final controller = EditorController();
    final autosave = makeMemoryAutosave();
    addTearDown(() {
      audioService.dispose();
      controller.dispose();
      autosave.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        themeMode: ThemeMode.dark,
        darkTheme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
        home: EditorScreen(
          audioService: audioService,
          controller: controller,
          autosaveService: autosave,
        ),
      ),
    );

    expect(find.text('Maraky Sync Editor'), findsOneWidget);
    expect(find.text('Pick a song to begin'), findsOneWidget);
    expect(find.text('Paste lyrics or load an .lrc'), findsOneWidget);
    expect(find.text('0.5x'), findsOneWidget);
    expect(find.text('0.75x'), findsOneWidget);
    expect(find.text('1.0x'), findsOneWidget);
  });

  testWidgets('Paste lyrics, MARK on pointer down, counter, and Spacebar shortcut',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({
      'tap_latency_compensation_ms': 0,
    });
    final backend = FakeAudioBackend();
    final audioService = AudioService(backend: backend);
    final controller = EditorController();
    final autosave = makeMemoryAutosave();
    addTearDown(() {
      audioService.dispose();
      controller.dispose();
      autosave.dispose();
    });

    await audioService.loadFile('song.mp3');

    await tester.pumpWidget(
      MaterialApp(
        themeMode: ThemeMode.dark,
        darkTheme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
        home: EditorScreen(
          audioService: audioService,
          controller: controller,
          autosaveService: autosave,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open Paste Lyrics dialog and enter Amharic + Oromo lines
    await tester.tap(find.text('Paste lyrics').first);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField),
      'ሰላም ዓለም\nAkkam jirtu',
    );
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(find.text('0 / 2 synced'), findsOneWidget);
    expect(find.text('ሰላም ዓለም'), findsOneWidget);
    expect(find.text('Akkam jirtu'), findsOneWidget);
    expect(find.text('MARK'), findsOneWidget);

    // Move audio position and press MARK (triggers on pointer down)
    backend.emitPosition(const Duration(milliseconds: 1500));
    await tester.pump();
    await tester.tap(find.text('MARK'));
    await tester.pumpAndSettle();

    expect(find.text('1 / 2 synced'), findsOneWidget);
    expect(controller.lines[0].timeMs, 1500);

    // Move audio position and press Spacebar to trigger MARK on second line
    backend.emitPosition(const Duration(milliseconds: 3500));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();

    expect(find.text('2 / 2 synced'), findsOneWidget);
    expect(controller.lines[1].timeMs, 3500);
    expect(find.text('All lines synced'), findsOneWidget);
  });

  testWidgets('Fix tools: nudge, Jump, Re-mark, Clear, Set next, Undo/Redo, shortcuts',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final backend = FakeAudioBackend();
    final audioService = AudioService(backend: backend);
    final controller = EditorController();
    final autosave = makeMemoryAutosave();
    addTearDown(() {
      audioService.dispose();
      controller.dispose();
      autosave.dispose();
    });

    await audioService.loadFile('song.mp3');
    controller.loadLrcResult(
      parseLrc('[00:05.00]First line\n[00:10.00]Second line\n'),
    );

    await tester.pumpWidget(
      MaterialApp(
        themeMode: ThemeMode.dark,
        darkTheme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
        home: EditorScreen(
          audioService: audioService,
          controller: controller,
          autosaveService: autosave,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Select second row (does not affect playback)
    await tester.tap(find.text('Second line'));
    await tester.pumpAndSettle();
    expect(controller.selectedIndex, 1);
    expect(audioService.isPlaying, isFalse);

    // Nudge buttons
    await tester.tap(find.text('+100 ms'));
    await tester.pump();
    expect(controller.lines[1].timeMs, 10100);

    await tester.tap(find.text('-10 ms'));
    await tester.pump();
    expect(controller.lines[1].timeMs, 10090);

    // Jump seeks to time - 2000 ms and starts playing
    await tester.tap(find.text('Jump'));
    await tester.pumpAndSettle();
    expect(audioService.positionMs, 8090);
    expect(audioService.isPlaying, isTrue);

    // Desktop shortcut P pauses, J skips back 3 s
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyP);
    await tester.pumpAndSettle();
    expect(audioService.isPlaying, isFalse);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyJ);
    await tester.pumpAndSettle();
    expect(audioService.positionMs, 5090);

    // [ and ] shortcuts + ArrowUp selection
    await tester.sendKeyDownEvent(LogicalKeyboardKey.bracketLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.bracketLeft);
    await tester.pump();
    expect(controller.lines[1].timeMs, 9990);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(controller.selectedIndex, 0);

    // Ctrl+Z undoes nudge (restoring row 1 selection & time)
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.lines[1].timeMs, 10090);

    // Ctrl+Y redoes nudge, then Ctrl+Z undoes again
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyY);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyY);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.lines[1].timeMs, 9990);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.lines[1].timeMs, 10090);

    // Select row 0, Clear time, and Set next-to-sync here
    await tester.tap(find.text('First line'));
    await tester.pump();
    expect(controller.selectedIndex, 0);

    await tester.tap(find.text('Clear time'));
    await tester.pump();
    expect(controller.lines[0].timeMs, isNull);

    await tester.tap(find.text('Set next-to-sync here'));
    await tester.pump();
    expect(controller.nextToSyncIndex, 0);

    // Global offset Apply shifts all synced rows and undoes in one step
    await tester.enterText(find.byType(TextField), '+250');
    // Shortcuts must NOT fire while TextField is focused
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyP);
    await tester.pump();
    expect(audioService.isPlaying, isFalse);

    await tester.tap(find.text('Apply'));
    await tester.pump();
    expect(controller.lines[1].timeMs, 10340);

    await tester.tap(find.byIcon(Icons.undo));
    await tester.pumpAndSettle();
    expect(controller.lines[1].timeMs, 10090);
  });

  testWidgets('Preview mode highlights active line, skips unsynced, taps seek, preserves position',
      (WidgetTester tester) async {
    final backend = FakeAudioBackend();
    final audioService = AudioService(backend: backend);
    final controller = EditorController();
    final autosave = makeMemoryAutosave();
    addTearDown(() {
      audioService.dispose();
      controller.dispose();
      autosave.dispose();
    });

    await audioService.loadFile('song.mp3');
    controller.loadLrcResult(
      parseLrc('[00:02.00]First line\n[00:06.00]Second line\n'),
    );
    controller.insertRowBelow(0, text: 'Unsynced middle');

    await audioService.seekTo(2500);
    controller.selectRow(2);

    await tester.pumpWidget(
      MaterialApp(
        themeMode: ThemeMode.dark,
        darkTheme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
        home: EditorScreen(
          audioService: audioService,
          controller: controller,
          autosaveService: autosave,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Switch to Preview mode
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();

    // Playback position preserved and unsynced row skipped
    expect(audioService.positionMs, 2500);
    expect(find.text('First line'), findsOneWidget);
    expect(find.text('Second line'), findsOneWidget);
    expect(find.text('Unsynced middle'), findsNothing);
    expect(find.text('Back to editing'), findsOneWidget);

    // Tapping a preview line seeks to its timestamp
    await tester.tap(find.text('Second line'));
    await tester.pumpAndSettle();
    expect(audioService.positionMs, 6000);

    // Back to editing returns to Sync mode
    await tester.tap(find.text('Back to editing'));
    await tester.pumpAndSettle();
    expect(find.text('MARK'), findsOneWidget);
    expect(audioService.positionMs, 6000);
  });

  testWidgets('Export dialog summary, default .lrc filename, and Settings dialog',
      (WidgetTester tester) async {
    final backend = FakeAudioBackend();
    final audioService = AudioService(backend: backend);
    final controller = EditorController();
    final settings = SettingsService();
    final autosave = makeMemoryAutosave();
    addTearDown(() {
      audioService.dispose();
      controller.dispose();
      settings.dispose();
      autosave.dispose();
    });

    await audioService.loadFile('0001.mp3', fileName: '0001.mp3', fileSize: 500);
    controller.loadLrcResult(
      parseLrc('[00:05.00]Line two\n[00:02.00]Line one\n'),
    );
    controller.insertRowBelow(0, text: 'Unsynced');
    controller.selectRow(0);
    controller.nudgeSelected(9000); // row 0 (11000) > row 2 (5000)

    await tester.pumpWidget(
      MaterialApp(
        themeMode: ThemeMode.dark,
        darkTheme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
        home: EditorScreen(
          audioService: audioService,
          controller: controller,
          settingsService: settings,
          autosaveService: autosave,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open menu -> Export
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export'));
    await tester.pumpAndSettle();

    expect(find.text('Export .lrc'), findsOneWidget);
    expect(find.text('Rows to export: 2'), findsOneWidget);
    expect(find.text('Unsynced rows skipped: 1'), findsOneWidget);
    expect(find.text('0001.lrc'), findsOneWidget);
    expect(
      find.text('Rows were out of time order and will be sorted on export.'),
      findsOneWidget,
    );

    String? copiedText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    await tester.tap(find.text('Copy to clipboard'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(copiedText, '[00:05.00] Line two\n[00:11.00] Line one\n');
    expect(find.text('LRC copied to clipboard.'), findsOneWidget);

    // Open menu -> Settings
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Tap latency compensation: 120 ms'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
  });

  testWidgets('Startup restore prompts "Restore previous work?" and restores session',
      (WidgetTester tester) async {
    final backend = FakeAudioBackend();
    final audioService = AudioService(backend: backend);
    final controller = EditorController();
    final settings = SettingsService();
    final autosave = makeMemoryAutosave();
    addTearDown(() {
      audioService.dispose();
      controller.dispose();
      settings.dispose();
      autosave.dispose();
    });

    await autosave.saveNow(
      const AutosaveSession(
        audioPath: null,
        audioName: 'song.mp3',
        audioSize: 123,
        rows: [
          LrcLine(text: 'Restored line', timeMs: 1230),
        ],
        metadata: {'ti': 'Restored'},
        nextToSyncIndex: null,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        themeMode: ThemeMode.dark,
        darkTheme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
        home: EditorScreen(
          audioService: audioService,
          controller: controller,
          settingsService: settings,
          autosaveService: autosave,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Restore previous work?'), findsOneWidget);
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();

    expect(find.text('Restored line'), findsOneWidget);
    expect(controller.metadata['ti'], 'Restored');
  });

  testWidgets('Phone layout (360x640) has no overflow and TransportBar controls work',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final backend = FakeAudioBackend();
    final audioService = AudioService(backend: backend);
    final controller = EditorController();
    final autosave = makeMemoryAutosave();
    addTearDown(() {
      audioService.dispose();
      controller.dispose();
      autosave.dispose();
    });

    await audioService.loadFile('track.mp3', fileName: 'track.mp3');
    controller.loadPlainLyrics('ሰላም ዓለም\nAkkam jirtu');

    await tester.pumpWidget(
      MaterialApp(
        themeMode: ThemeMode.dark,
        darkTheme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
        home: EditorScreen(
          audioService: audioService,
          controller: controller,
          autosaveService: autosave,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('track.mp3'), findsOneWidget);
    expect(find.text('0 / 2 synced'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    expect(audioService.isPlaying, isTrue);

    await tester.tap(find.text('+3s'));
    await tester.pump();
    expect(audioService.positionMs, 3000);

    await tester.tap(find.text('-3s'));
    await tester.pump();
    expect(audioService.positionMs, 0);

    await tester.tap(find.text('0.75x'));
    await tester.pump();
    expect(audioService.speed, 0.75);

    await tester.tap(find.byIcon(Icons.pause));
    await tester.pump();
    expect(audioService.isPlaying, isFalse);
  });
}
