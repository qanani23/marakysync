import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:maraky_sync_editor/lrc/lrc_line.dart';
import 'package:maraky_sync_editor/services/autosave_service.dart';
import 'package:maraky_sync_editor/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('SettingsService', () {
    test('defaults to 120 ms, clamps 0..500, and persists across loads', () async {
      SharedPreferences.setMockInitialValues({});
      final s1 = SettingsService();
      await s1.load();
      expect(s1.latencyCompensationMs, 120);

      await s1.setLatencyCompensationMs(250);
      expect(s1.latencyCompensationMs, 250);

      await s1.setLatencyCompensationMs(900);
      expect(s1.latencyCompensationMs, 500);

      await s1.setLatencyCompensationMs(-50);
      expect(s1.latencyCompensationMs, 0);

      await s1.setLatencyCompensationMs(185);
      final s2 = SettingsService();
      await s2.load();
      expect(s2.latencyCompensationMs, 185);
    });
  });

  group('AutosaveService', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('maraky_autosave_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('debounces save and restores keyed session with Unicode', () async {
      final service = AutosaveService(
        directoryProvider: () async => tempDir,
        debounceDuration: const Duration(milliseconds: 50),
      );
      addTearDown(service.dispose);

      const session = AutosaveSession(
        audioPath: 'C:\\songs\\0001.mp3',
        audioName: '0001.mp3',
        audioSize: 424242,
        rows: [
          LrcLine(text: 'ሰላም ዓለም', timeMs: 1200),
          LrcLine(text: 'Akkam jirtu'),
        ],
        metadata: {'ti': 'Test Song'},
        nextToSyncIndex: 1,
      );

      service.scheduleSave(session);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await service.flushPending();

      final loaded = await service.loadSessionForAudio('0001.mp3', 424242);
      expect(loaded, isNotNull);
      expect(loaded!.audioPath, 'C:\\songs\\0001.mp3');
      expect(loaded.rows.length, 2);
      expect(loaded.rows[0].text, 'ሰላም ዓለም');
      expect(loaded.rows[0].timeMs, 1200);
      expect(loaded.rows[1].timeMs, isNull);
      expect(loaded.metadata['ti'], 'Test Song');
      expect(loaded.nextToSyncIndex, 1);

      // Different size is treated as a separate audio file session
      final otherSize = await service.loadSessionForAudio('0001.mp3', 999999);
      expect(otherSize, isNull);

      final last = await service.loadLastSession();
      expect(last, isNotNull);
      expect(last!.audioName, '0001.mp3');
    });

    test('corrupt session file never crashes and returns null', () async {
      final service = AutosaveService(directoryProvider: () async => tempDir);
      addTearDown(service.dispose);

      final sessionsDir = Directory('${tempDir.path}${Platform.pathSeparator}maraky_sessions');
      await sessionsDir.create(recursive: true);
      final key = AutosaveService.sessionKeyForAudio('broken.mp3', 100);
      final corruptFile = File('${sessionsDir.path}${Platform.pathSeparator}session_$key.json');
      await corruptFile.writeAsString('{corrupt not json!!!');

      final loaded = await service.loadSessionForAudio('broken.mp3', 100);
      expect(loaded, isNull);
    });
  });
}
