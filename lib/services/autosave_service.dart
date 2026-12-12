import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../lrc/lrc_line.dart';

/// Serializable snapshot of an editing session for autosave and restore.
class AutosaveSession {
  const AutosaveSession({
    required this.audioPath,
    required this.audioName,
    required this.audioSize,
    required this.rows,
    required this.metadata,
    required this.nextToSyncIndex,
  });

  final String? audioPath;
  final String? audioName;
  final int? audioSize;
  final List<LrcLine> rows;
  final Map<String, String> metadata;
  final int? nextToSyncIndex;

  Map<String, dynamic> toJson() => {
        'audioPath': audioPath,
        'audioName': audioName,
        'audioSize': audioSize,
        'rows': rows
            .map((r) => {'text': r.text, 'timeMs': r.timeMs})
            .toList(growable: false),
        'metadata': metadata,
        'nextToSyncIndex': nextToSyncIndex,
      };

  static AutosaveSession? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final rowsRaw = raw['rows'];
    if (rowsRaw is! List) return null;

    final rows = <LrcLine>[];
    for (final item in rowsRaw) {
      if (item is! Map) return null;
      final text = item['text'];
      final timeMs = item['timeMs'];
      if (text is! String) return null;
      if (timeMs != null && timeMs is! int) return null;
      rows.add(LrcLine(text: text, timeMs: timeMs as int?));
    }

    final metadata = <String, String>{};
    final metaRaw = raw['metadata'];
    if (metaRaw is Map) {
      for (final entry in metaRaw.entries) {
        if (entry.key is String && entry.value is String) {
          metadata[entry.key as String] = entry.value as String;
        }
      }
    }

    final audioPath =
        raw['audioPath'] is String ? raw['audioPath'] as String : null;
    final audioName =
        raw['audioName'] is String ? raw['audioName'] as String : null;
    final audioSize = raw['audioSize'] is int ? raw['audioSize'] as int : null;
    final nextToSyncIndex =
        raw['nextToSyncIndex'] is int ? raw['nextToSyncIndex'] as int : null;

    return AutosaveSession(
      audioPath: audioPath,
      audioName: audioName,
      audioSize: audioSize,
      rows: rows,
      metadata: metadata,
      nextToSyncIndex: nextToSyncIndex,
    );
  }
}

/// Storage backend for [AutosaveService] (`FileAutosaveStore` in production,
/// `InMemoryAutosaveStore` in widget tests).
abstract class AutosaveStore {
  Future<void> writeString(String fileName, String content);
  Future<String?> readString(String fileName);
}

/// Persists session files in `<appDocumentsDir>/maraky_sessions`.
class FileAutosaveStore implements AutosaveStore {
  FileAutosaveStore({Future<Directory> Function()? directoryProvider})
      : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _directoryProvider;

  Future<Directory> _sessionsDir() async {
    final base = await _directoryProvider();
    final dir =
        Directory('${base.path}${Platform.pathSeparator}maraky_sessions');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  @override
  Future<void> writeString(String fileName, String content) async {
    final dir = await _sessionsDir();
    final file = File('${dir.path}${Platform.pathSeparator}$fileName');
    await file.writeAsString(content, encoding: utf8);
  }

  @override
  Future<String?> readString(String fileName) async {
    final dir = await _sessionsDir();
    final file = File('${dir.path}${Platform.pathSeparator}$fileName');
    if (!await file.exists()) return null;
    return file.readAsString(encoding: utf8);
  }
}

/// In-memory [AutosaveStore] for deterministic widget testing.
class InMemoryAutosaveStore implements AutosaveStore {
  final Map<String, String> files = <String, String>{};

  @override
  Future<void> writeString(String fileName, String content) async {
    files[fileName] = content;
  }

  @override
  Future<String?> readString(String fileName) async => files[fileName];
}

/// Manages debounced and lifecycle-triggered JSON autosave files in the
/// application documents directory.
class AutosaveService {
  AutosaveService({
    AutosaveStore? store,
    Future<Directory> Function()? directoryProvider,
    this.debounceDuration = const Duration(seconds: 1),
  }) : _store = store ?? FileAutosaveStore(directoryProvider: directoryProvider);

  final AutosaveStore _store;
  final Duration debounceDuration;

  Timer? _debounceTimer;
  AutosaveSession? _pendingSession;

  static String sessionKeyForAudio(String fileName, int? fileSize) {
    final raw = '$fileName|${fileSize ?? -1}';
    return base64Url.encode(utf8.encode(raw)).replaceAll('=', '');
  }

  /// Schedules a debounced autosave (~1 s after the last change).
  void scheduleSave(AutosaveSession session) {
    _pendingSession = session;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounceDuration, () {
      final snapshot = _pendingSession;
      _pendingSession = null;
      if (snapshot != null) {
        unawaited(_writeSession(snapshot));
      }
    });
  }

  /// Immediately flushes [session] (or any pending session) to storage.
  Future<void> saveNow(AutosaveSession session) async {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _pendingSession = null;
    await _writeSession(session);
  }

  Future<void> flushPending() async {
    final snapshot = _pendingSession;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _pendingSession = null;
    if (snapshot != null) {
      await _writeSession(snapshot);
    }
  }

  Future<AutosaveSession?> loadSessionForAudio(
    String fileName,
    int? fileSize,
  ) async {
    final key = sessionKeyForAudio(fileName, fileSize);
    return _readSessionByKey(key);
  }

  Future<AutosaveSession?> loadLastSession() async {
    try {
      final keyRaw = await _store.readString('last_session.txt');
      if (keyRaw == null) return null;
      final key = keyRaw.trim();
      if (key.isEmpty) return null;
      return _readSessionByKey(key);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeSession(AutosaveSession session) async {
    if (session.rows.isEmpty && session.audioPath == null) return;
    try {
      final key = session.audioName != null
          ? sessionKeyForAudio(session.audioName!, session.audioSize)
          : 'unsaved';
      final encoded = jsonEncode(session.toJson());
      await _store.writeString('session_$key.json', encoded);
      await _store.writeString('last_session.txt', key);
    } catch (_) {
      // Never crash app on autosave write errors.
    }
  }

  Future<AutosaveSession?> _readSessionByKey(String key) async {
    try {
      final raw = await _store.readString('session_$key.json');
      if (raw == null) return null;
      final decoded = jsonDecode(raw);
      return AutosaveSession.tryFromJson(decoded);
    } catch (_) {
      // Corrupt session file must never crash the app; ignore it.
      return null;
    }
  }

  void dispose() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
  }
}
