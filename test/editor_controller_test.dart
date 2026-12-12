import 'package:flutter_test/flutter_test.dart';
import 'package:maraky_sync_editor/lrc/lrc_line.dart';
import 'package:maraky_sync_editor/lrc/lrc_parser.dart';
import 'package:maraky_sync_editor/state/editor_controller.dart';

void main() {
  group('EditorController - MARK & sync flow', () {
    test('loadPlainLyrics creates unsynced rows and sets first row nextToSync', () {
      final ctrl = EditorController();
      ctrl.loadPlainLyrics('Line 1\n\nLine 2\nLine 3');

      expect(ctrl.totalCount, 3);
      expect(ctrl.syncedCount, 0);
      expect(ctrl.nextToSyncIndex, 0);
      expect(ctrl.selectedIndex, 0);
      expect(ctrl.canMark, isTrue);
      expect(ctrl.allSynced, isFalse);
    });

    test('MARK applies latency compensation, clamps at 0, and advances', () {
      final ctrl = EditorController();
      ctrl.setLatencyCompensationMs(120);
      ctrl.loadPlainLyrics('Line 1\nLine 2\nLine 3');

      // Position < compensation clamps at 0
      ctrl.mark(50);
      expect(ctrl.lines[0].timeMs, 0);
      expect(ctrl.syncedCount, 1);
      expect(ctrl.nextToSyncIndex, 1);

      ctrl.mark(2120);
      expect(ctrl.lines[1].timeMs, 2000);
      expect(ctrl.syncedCount, 2);
      expect(ctrl.nextToSyncIndex, 2);

      // MARK on last row disables canMark and sets allSynced
      ctrl.mark(4120);
      expect(ctrl.lines[2].timeMs, 4000);
      expect(ctrl.syncedCount, 3);
      expect(ctrl.nextToSyncIndex, isNull);
      expect(ctrl.canMark, isFalse);
      expect(ctrl.allSynced, isTrue);

      // Calling mark when allSynced does nothing
      ctrl.mark(9999);
      expect(ctrl.lines[2].timeMs, 4000);
    });

    test('MARK detects out-of-order timestamps without rejecting them', () {
      final ctrl = EditorController();
      ctrl.setLatencyCompensationMs(0);
      ctrl.loadPlainLyrics('First\nSecond');

      ctrl.mark(5000);
      ctrl.mark(3000); // earlier than previous row

      expect(ctrl.lines[1].timeMs, 3000);
      expect(ctrl.isRowOutOfOrder(0), isFalse);
      expect(ctrl.isRowOutOfOrder(1), isTrue);
    });
  });

  group('EditorController - fix tools', () {
    test('nudgeSelected shifts selected time and clamps at 0', () {
      final ctrl = EditorController();
      ctrl.loadLrcResult(parseLrc('[00:00.05]A\n[00:02.00]B\n'));

      ctrl.selectRow(0);
      ctrl.nudgeSelected(100);
      expect(ctrl.lines[0].timeMs, 150);

      ctrl.nudgeSelected(-10);
      expect(ctrl.lines[0].timeMs, 140);

      ctrl.nudgeSelected(-1000);
      expect(ctrl.lines[0].timeMs, 0);
    });

    test('remarkSelected updates selected row with compensation', () {
      final ctrl = EditorController();
      ctrl.setLatencyCompensationMs(120);
      ctrl.loadLrcResult(parseLrc('[00:01.00]A\n[00:02.00]B\n'));

      ctrl.selectRow(1);
      ctrl.remarkSelected(3120);
      expect(ctrl.lines[1].timeMs, 3000);
    });

    test('clearSelectedTime resets row to unsynced and updates nextToSync', () {
      final ctrl = EditorController();
      ctrl.loadLrcResult(parseLrc('[00:01.00]A\n[00:02.00]B\n'));
      expect(ctrl.allSynced, isTrue);
      expect(ctrl.nextToSyncIndex, isNull);

      ctrl.selectRow(1);
      ctrl.clearSelectedTime();

      expect(ctrl.lines[1].timeMs, isNull);
      expect(ctrl.allSynced, isFalse);
      expect(ctrl.nextToSyncIndex, 1);
    });

    test('setNextToSyncSelected sets target for MARK', () {
      final ctrl = EditorController();
      ctrl.setLatencyCompensationMs(0);
      ctrl.loadLrcResult(parseLrc('[00:01.00]A\n[00:02.00]B\n'));

      ctrl.selectRow(0);
      ctrl.setNextToSyncSelected();
      expect(ctrl.nextToSyncIndex, 0);
      expect(ctrl.canMark, isTrue);

      ctrl.mark(1500);
      expect(ctrl.lines[0].timeMs, 1500);
      expect(ctrl.nextToSyncIndex, isNull);
    });

    test('applyGlobalOffset shifts all synced rows and clamps at 0 in one undo step', () {
      final ctrl = EditorController();
      ctrl.loadLrcResult(
        parseLrc('[00:00.50]A\n[00:02.00]B\n[00:05.00]C\n'),
      );
      ctrl.insertRowBelow(2, text: 'Unsynced');

      ctrl.applyGlobalOffset(-1000);
      expect(ctrl.lines[0].timeMs, 0);
      expect(ctrl.lines[1].timeMs, 1000);
      expect(ctrl.lines[2].timeMs, 4000);
      expect(ctrl.lines[3].timeMs, isNull);

      ctrl.undo();
      expect(ctrl.lines[0].timeMs, 500);
      expect(ctrl.lines[1].timeMs, 2000);
      expect(ctrl.lines[2].timeMs, 5000);
      expect(ctrl.lines[3].timeMs, isNull);
    });
  });

  group('EditorController - undo/redo for every operation type and stack limit', () {
    test('undo/redo works for every edit type', () {
      final ctrl = EditorController();
      ctrl.setLatencyCompensationMs(0);

      // 1. loadPlainLyrics
      ctrl.loadPlainLyrics('One\nTwo');
      expect(ctrl.totalCount, 2);
      ctrl.undo();
      expect(ctrl.totalCount, 0);
      ctrl.redo();
      expect(ctrl.totalCount, 2);

      // 2. mark
      ctrl.mark(1000);
      expect(ctrl.lines[0].timeMs, 1000);
      expect(ctrl.nextToSyncIndex, 1);
      ctrl.undo();
      expect(ctrl.lines[0].timeMs, isNull);
      expect(ctrl.nextToSyncIndex, 0);
      ctrl.redo();
      expect(ctrl.lines[0].timeMs, 1000);
      expect(ctrl.nextToSyncIndex, 1);

      // 3. nudgeSelected
      ctrl.selectRow(0);
      ctrl.nudgeSelected(100);
      expect(ctrl.lines[0].timeMs, 1100);
      ctrl.undo();
      expect(ctrl.lines[0].timeMs, 1000);
      ctrl.redo();
      expect(ctrl.lines[0].timeMs, 1100);

      // 4. remarkSelected
      ctrl.remarkSelected(2500);
      expect(ctrl.lines[0].timeMs, 2500);
      ctrl.undo();
      expect(ctrl.lines[0].timeMs, 1100);
      ctrl.redo();
      expect(ctrl.lines[0].timeMs, 2500);

      // 5. clearSelectedTime
      ctrl.clearSelectedTime();
      expect(ctrl.lines[0].timeMs, isNull);
      ctrl.undo();
      expect(ctrl.lines[0].timeMs, 2500);
      ctrl.redo();
      expect(ctrl.lines[0].timeMs, isNull);
      ctrl.undo(); // back to 2500

      // 6. editRowText
      ctrl.editRowText(0, 'Edited One');
      expect(ctrl.lines[0].text, 'Edited One');
      ctrl.undo();
      expect(ctrl.lines[0].text, 'One');
      ctrl.redo();
      expect(ctrl.lines[0].text, 'Edited One');

      // 7. insertRowBelow & insertGapRowBelow
      ctrl.insertRowBelow(0, text: 'Inserted');
      expect(ctrl.totalCount, 3);
      expect(ctrl.lines[1].text, 'Inserted');
      ctrl.undo();
      expect(ctrl.totalCount, 2);
      ctrl.redo();
      expect(ctrl.totalCount, 3);

      ctrl.insertGapRowBelow(1);
      expect(ctrl.totalCount, 4);
      expect(ctrl.lines[2].text, '');
      ctrl.undo();
      expect(ctrl.totalCount, 3);

      // 8. deleteRow
      ctrl.deleteRow(1);
      expect(ctrl.totalCount, 2);
      ctrl.undo();
      expect(ctrl.totalCount, 3);
      ctrl.redo();
      expect(ctrl.totalCount, 2);

      // 9. applyGlobalOffset
      ctrl.applyGlobalOffset(500);
      expect(ctrl.lines[0].timeMs, 3000);
      ctrl.undo();
      expect(ctrl.lines[0].timeMs, 2500);
      ctrl.redo();
      expect(ctrl.lines[0].timeMs, 3000);

      // 10. loadLrcResult
      ctrl.loadLrcResult(
        const LrcParseResult(
          lines: [LrcLine(text: 'New', timeMs: 100)],
          metadata: {'ti': 'Song'},
          warnings: [],
        ),
      );
      expect(ctrl.metadata['ti'], 'Song');
      expect(ctrl.totalCount, 1);
      ctrl.undo();
      expect(ctrl.totalCount, 2);
      expect(ctrl.metadata, isEmpty);
      ctrl.redo();
      expect(ctrl.totalCount, 1);
    });

    test('caps undo stack at 200 steps', () {
      final ctrl = EditorController();
      ctrl.loadPlainLyrics('Line');
      ctrl.selectRow(0);
      ctrl.remarkSelected(10000);

      for (var i = 0; i < 250; i++) {
        ctrl.nudgeSelected(10);
      }

      var undoCount = 0;
      while (ctrl.canUndo) {
        ctrl.undo();
        undoCount++;
      }

      expect(undoCount, EditorController.maxUndoSteps);
    });
  });

  group('EditorController - preview binary search', () {
    test('returns -1 before first synced line, skips unsynced, returns last <= pos', () {
      final ctrl = EditorController();
      ctrl.loadLrcResult(
        parseLrc('[00:02.00]Line 1\n[00:05.00]Line 2\n[00:05.00]Line 3\n[00:10.00]Line 4\n'),
      );
      ctrl.insertRowBelow(0, text: 'Unsynced'); // index 1 is unsynced

      expect(ctrl.findActiveLineIndexForPreview(1999), -1);
      expect(ctrl.findActiveLineIndexForPreview(2000), 0);
      expect(ctrl.findActiveLineIndexForPreview(4999), 0);
      // Equal timestamps 5000 -> last matching synced line (index 3)
      expect(ctrl.findActiveLineIndexForPreview(5000), 3);
      expect(ctrl.findActiveLineIndexForPreview(12000), 4);
    });
  });
}
