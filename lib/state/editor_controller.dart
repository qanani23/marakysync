import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../lrc/lrc_line.dart';
import '../lrc/lrc_parser.dart';

class _EditorSnapshot {
  const _EditorSnapshot({
    required this.lines,
    required this.metadata,
    required this.selectedIndex,
    required this.nextToSyncIndex,
  });

  final List<LrcLine> lines;
  final Map<String, String> metadata;
  final int? selectedIndex;
  final int? nextToSyncIndex;
}

/// Holds all lyric editing state, selection, next-to-sync tracking, and
/// undo/redo history (up to [maxUndoSteps] steps).
class EditorController extends ChangeNotifier {
  static const int maxUndoSteps = 200;

  List<LrcLine> _lines = <LrcLine>[];
  Map<String, String> _metadata = <String, String>{};
  int? _selectedIndex;
  int? _nextToSyncIndex;
  int _latencyCompensationMs = 120;

  final List<_EditorSnapshot> _undoStack = <_EditorSnapshot>[];
  final List<_EditorSnapshot> _redoStack = <_EditorSnapshot>[];

  UnmodifiableListView<LrcLine> get lines => UnmodifiableListView(_lines);
  UnmodifiableMapView<String, String> get metadata =>
      UnmodifiableMapView(_metadata);

  int? get selectedIndex => _selectedIndex;
  int? get nextToSyncIndex => _nextToSyncIndex;
  int get latencyCompensationMs => _latencyCompensationMs;

  int get totalCount => _lines.length;
  int get syncedCount => _lines.where((line) => line.timeMs != null).length;
  bool get hasLines => _lines.isNotEmpty;
  bool get allSynced => _lines.isNotEmpty && syncedCount == _lines.length;
  bool get canMark =>
      _lines.isNotEmpty &&
      _nextToSyncIndex != null &&
      _nextToSyncIndex! >= 0 &&
      _nextToSyncIndex! < _lines.length;

  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  LrcLine? get selectedLine =>
      (_selectedIndex != null &&
              _selectedIndex! >= 0 &&
              _selectedIndex! < _lines.length)
          ? _lines[_selectedIndex!]
          : null;

  void setLatencyCompensationMs(int ms) {
    final clamped = ms.clamp(0, 500);
    if (clamped != _latencyCompensationMs) {
      _latencyCompensationMs = clamped;
      notifyListeners();
    }
  }

  /// Returns `true` if row at [index] has a timestamp earlier than the
  /// nearest preceding synced row.
  bool isRowOutOfOrder(int index) {
    if (index <= 0 || index >= _lines.length) return false;
    final currentTime = _lines[index].timeMs;
    if (currentTime == null) return false;
    for (var i = index - 1; i >= 0; i--) {
      final prevTime = _lines[i].timeMs;
      if (prevTime != null) {
        return currentTime < prevTime;
      }
    }
    return false;
  }

  /// Loads plain multi-line lyrics into unsynced rows.
  void loadPlainLyrics(String rawText) {
    final parsed = parsePlainLyrics(rawText);
    _pushUndo();
    _lines = parsed;
    _metadata = <String, String>{};
    _selectedIndex = _lines.isEmpty ? null : 0;
    _nextToSyncIndex = _lines.isEmpty ? null : 0;
    notifyListeners();
  }

  /// Loads parsed LRC result (lines + metadata).
  void loadLrcResult(LrcParseResult result) {
    _pushUndo();
    _lines = List<LrcLine>.from(result.lines);
    _metadata = Map<String, String>.from(result.metadata);
    _selectedIndex = _lines.isEmpty ? null : 0;
    _nextToSyncIndex = _findNextUnsyncedFrom(0);
    notifyListeners();
  }

  /// Restores a previously autosaved session without polluting undo history.
  void restoreSession({
    required List<LrcLine> lines,
    required Map<String, String> metadata,
    int? nextToSyncIndex,
  }) {
    _undoStack.clear();
    _redoStack.clear();
    _lines = List<LrcLine>.from(lines);
    _metadata = Map<String, String>.from(metadata);
    _selectedIndex = _lines.isEmpty ? null : 0;
    if (nextToSyncIndex != null &&
        nextToSyncIndex >= 0 &&
        nextToSyncIndex < _lines.length) {
      _nextToSyncIndex = nextToSyncIndex;
    } else {
      _nextToSyncIndex = _findNextUnsyncedFrom(0);
    }
    notifyListeners();
  }

  /// Selects row [index] without affecting playback.
  void selectRow(int? index) {
    if (index == null) {
      if (_selectedIndex != null) {
        _selectedIndex = null;
        notifyListeners();
      }
      return;
    }
    if (index < 0 || index >= _lines.length) return;
    if (_selectedIndex != index) {
      _selectedIndex = index;
      notifyListeners();
    }
  }

  void moveSelection(int delta) {
    if (_lines.isEmpty) return;
    final current = _selectedIndex ?? 0;
    final next = (current + delta).clamp(0, _lines.length - 1);
    selectRow(next);
  }

  /// Records timestamp for the next-to-sync row and advances to the following
  /// unsynced row.
  void mark(int playerPositionMs) {
    if (!canMark) return;
    final targetIndex = _nextToSyncIndex!;
    final rawTime = playerPositionMs - _latencyCompensationMs;
    final recordedTime = rawTime < 0 ? 0 : rawTime;

    _pushUndo();
    _lines[targetIndex] = _lines[targetIndex].copyWith(timeMs: recordedTime);
    _selectedIndex = targetIndex;
    _nextToSyncIndex = _findNextUnsyncedAfter(targetIndex);
    notifyListeners();
  }

  /// Nudges the selected row's timestamp by [deltaMs], clamped at 0.
  void nudgeSelected(int deltaMs) {
    final idx = _selectedIndex;
    if (idx == null || idx < 0 || idx >= _lines.length) return;
    final current = _lines[idx].timeMs;
    if (current == null) return;
    final updated = current + deltaMs;
    final clamped = updated < 0 ? 0 : updated;
    if (clamped == current) return;

    _pushUndo();
    _lines[idx] = _lines[idx].copyWith(timeMs: clamped);
    notifyListeners();
  }

  /// Sets the selected row's timestamp to [playerPositionMs] minus latency
  /// compensation, clamped at 0.
  void remarkSelected(int playerPositionMs) {
    final idx = _selectedIndex;
    if (idx == null || idx < 0 || idx >= _lines.length) return;
    final rawTime = playerPositionMs - _latencyCompensationMs;
    final recordedTime = rawTime < 0 ? 0 : rawTime;

    _pushUndo();
    _lines[idx] = _lines[idx].copyWith(timeMs: recordedTime);
    if (_nextToSyncIndex == idx) {
      _nextToSyncIndex = _findNextUnsyncedAfter(idx);
    }
    notifyListeners();
  }

  /// Clears the selected row's timestamp back to unsynced.
  void clearSelectedTime() {
    final idx = _selectedIndex;
    if (idx == null || idx < 0 || idx >= _lines.length) return;
    if (_lines[idx].timeMs == null) return;

    _pushUndo();
    _lines[idx] = _lines[idx].copyWith(clearTime: true);
    _nextToSyncIndex ??= idx;
    notifyListeners();
  }

  /// Sets the selected row as the next target for MARK.
  void setNextToSyncSelected() {
    final idx = _selectedIndex;
    if (idx == null || idx < 0 || idx >= _lines.length) return;
    if (_nextToSyncIndex != idx) {
      _nextToSyncIndex = idx;
      notifyListeners();
    }
  }

  /// Applies a global [offsetMs] shift to all synced rows in a single undoable
  /// step, clamping each timestamp at 0.
  void applyGlobalOffset(int offsetMs) {
    if (offsetMs == 0) return;
    final hasSynced = _lines.any((line) => line.timeMs != null);
    if (!hasSynced) return;

    _pushUndo();
    for (var i = 0; i < _lines.length; i++) {
      final t = _lines[i].timeMs;
      if (t != null) {
        final shifted = t + offsetMs;
        _lines[i] = _lines[i].copyWith(timeMs: shifted < 0 ? 0 : shifted);
      }
    }
    notifyListeners();
  }

  /// Updates the text of row [index].
  void editRowText(int index, String newText) {
    if (index < 0 || index >= _lines.length) return;
    final trimmed = newText.trim();
    if (_lines[index].text == trimmed) return;

    _pushUndo();
    _lines[index] = _lines[index].copyWith(text: trimmed);
    notifyListeners();
  }

  /// Inserts a new unsynced row below [index] (or at index 0 if empty).
  void insertRowBelow(int index, {String text = ''}) {
    if (_lines.isEmpty) {
      _pushUndo();
      _lines.add(LrcLine(text: text.trim()));
      _selectedIndex = 0;
      _nextToSyncIndex = 0;
      notifyListeners();
      return;
    }
    if (index < 0 || index >= _lines.length) return;

    _pushUndo();
    final insertAt = index + 1;
    _lines.insert(insertAt, LrcLine(text: text.trim()));
    _selectedIndex = insertAt;
    if (_nextToSyncIndex != null && _nextToSyncIndex! >= insertAt) {
      _nextToSyncIndex = _nextToSyncIndex! + 1;
    } else {
      _nextToSyncIndex ??= insertAt;
    }
    notifyListeners();
  }

  /// Inserts an empty "gap" row below [index] for instrumental breaks or end
  /// of last line.
  void insertGapRowBelow(int index) {
    insertRowBelow(index, text: '');
  }

  /// Deletes the row at [index].
  void deleteRow(int index) {
    if (index < 0 || index >= _lines.length) return;

    _pushUndo();
    _lines.removeAt(index);

    if (_lines.isEmpty) {
      _selectedIndex = null;
      _nextToSyncIndex = null;
    } else {
      if (_selectedIndex != null) {
        if (_selectedIndex! >= _lines.length) {
          _selectedIndex = _lines.length - 1;
        } else if (_selectedIndex! > index) {
          _selectedIndex = _selectedIndex! - 1;
        }
      }

      if (_nextToSyncIndex != null) {
        if (_nextToSyncIndex == index) {
          _nextToSyncIndex = _findNextUnsyncedFrom(
            index.clamp(0, _lines.length - 1),
          );
        } else if (_nextToSyncIndex! > index) {
          _nextToSyncIndex = _nextToSyncIndex! - 1;
        }
      }
    }
    notifyListeners();
  }

  void undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_captureSnapshot());
    final snapshot = _undoStack.removeLast();
    _restoreSnapshot(snapshot);
    notifyListeners();
  }

  void redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_captureSnapshot());
    final snapshot = _redoStack.removeLast();
    _restoreSnapshot(snapshot);
    notifyListeners();
  }

  /// Binary search returning the index of the LAST synced row whose
  /// `timeMs <= positionMs`, or `-1` if [positionMs] is before the first
  /// synced line (or there are no synced lines).
  int findActiveLineIndexForPreview(int positionMs) {
    // Collect synced indices in ascending time order? Usually _lines is mostly
    // sorted; handle unsynced rows cleanly by scanning/binary-searching synced
    // entries. Build a lightweight index list or binary search if monotonic.
    final syncedIndices = <int>[];
    for (var i = 0; i < _lines.length; i++) {
      if (_lines[i].timeMs != null) {
        syncedIndices.add(i);
      }
    }
    if (syncedIndices.isEmpty) return -1;

    // Sort syncedIndices by timeMs stably in case any row is slightly out of order.
    syncedIndices.sort((a, b) {
      final cmp = _lines[a].timeMs!.compareTo(_lines[b].timeMs!);
      return cmp != 0 ? cmp : a.compareTo(b);
    });

    var low = 0;
    var high = syncedIndices.length - 1;
    var best = -1;
    while (low <= high) {
      final mid = low + ((high - low) >> 1);
      final idx = syncedIndices[mid];
      final t = _lines[idx].timeMs!;
      if (t <= positionMs) {
        best = idx;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return best;
  }

  void _pushUndo() {
    _undoStack.add(_captureSnapshot());
    if (_undoStack.length > maxUndoSteps) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  _EditorSnapshot _captureSnapshot() {
    return _EditorSnapshot(
      lines: List<LrcLine>.from(_lines),
      metadata: Map<String, String>.from(_metadata),
      selectedIndex: _selectedIndex,
      nextToSyncIndex: _nextToSyncIndex,
    );
  }

  void _restoreSnapshot(_EditorSnapshot snapshot) {
    _lines = List<LrcLine>.from(snapshot.lines);
    _metadata = Map<String, String>.from(snapshot.metadata);
    _selectedIndex = snapshot.selectedIndex;
    _nextToSyncIndex = snapshot.nextToSyncIndex;
  }

  int? _findNextUnsyncedAfter(int startIndex) {
    for (var i = startIndex + 1; i < _lines.length; i++) {
      if (_lines[i].timeMs == null) return i;
    }
    for (var i = 0; i < startIndex; i++) {
      if (_lines[i].timeMs == null) return i;
    }
    return null;
  }

  int? _findNextUnsyncedFrom(int startIndex) {
    if (_lines.isEmpty) return null;
    for (var i = startIndex; i < _lines.length; i++) {
      if (_lines[i].timeMs == null) return i;
    }
    for (var i = 0; i < startIndex; i++) {
      if (_lines[i].timeMs == null) return i;
    }
    return null;
  }
}
