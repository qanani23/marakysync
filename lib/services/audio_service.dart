import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

/// Abstraction over the audio player backend so [AudioService] can be tested
/// deterministically without native platform plugins.
abstract class AudioBackend {
  Stream<Duration> get positionStream;
  Stream<Duration?> get durationStream;
  Stream<bool> get playingStream;
  Stream<void> get completedStream;
  Duration get position;

  Future<Duration?> setFilePath(String path);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setSpeed(double speed);
  Future<void> dispose();
}

/// Default [AudioBackend] backed by `package:just_audio`.
class JustAudioBackend implements AudioBackend {
  JustAudioBackend({AudioPlayer? player}) : _player = player ?? AudioPlayer();

  final AudioPlayer _player;
  String? _currentPath;
  double _currentSpeed = 1.0;
  bool _handledCompletion = false;
  Duration? _seekedPositionWhileCompleted;

  @override
  Stream<Duration> get positionStream => _player.positionStream;

  @override
  Stream<Duration?> get durationStream => _player.durationStream;

  @override
  Stream<bool> get playingStream => _player.playerStateStream.map((state) {
        if (state.processingState != ProcessingState.completed) {
          _handledCompletion = false;
        }
        return state.playing &&
            state.processingState != ProcessingState.completed;
      });

  @override
  Stream<void> get completedStream => _player.playerStateStream.where((state) {
        if (state.processingState == ProcessingState.completed &&
            state.playing &&
            !_handledCompletion) {
          _handledCompletion = true;
          return true;
        }
        return false;
      }).map((_) {});

  @override
  Duration get position => _player.position;

  @override
  Future<Duration?> setFilePath(String path) {
    _currentPath = path;
    _handledCompletion = false;
    _seekedPositionWhileCompleted = null;
    return _player.setFilePath(path);
  }

  @override
  Future<void> play() async {
    if (_player.processingState == ProcessingState.completed) {
      final resumePos = _seekedPositionWhileCompleted ?? Duration.zero;
      _seekedPositionWhileCompleted = null;
      _handledCompletion = false;
      if (_currentPath != null) {
        // Reload to reset just_audio_media_kit's sticky `completed` state.
        await _player.pause();
        await _player.setFilePath(_currentPath!);
        if (resumePos > Duration.zero) {
          await _player.seek(resumePos);
        }
        await _player.setSpeed(_currentSpeed);
      } else {
        await _player.seek(resumePos);
      }
    }
    await _player.play();
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) {
    if (_player.processingState == ProcessingState.completed) {
      _seekedPositionWhileCompleted = position;
    }
    return _player.seek(position);
  }

  @override
  Future<void> setSpeed(double speed) {
    _currentSpeed = speed;
    return _player.setSpeed(speed);
  }

  @override
  Future<void> dispose() => _player.dispose();
}

/// Manages audio loading, transport controls, and playback state.
class AudioService extends ChangeNotifier {
  AudioService({AudioBackend? backend})
      : _backend = backend ?? JustAudioBackend() {
    _subscriptions.add(
      _backend.positionStream.listen((pos) {
        final ms = pos.inMilliseconds;
        if (ms != _positionMs) {
          _positionMs = ms < 0 ? 0 : ms;
          notifyListeners();
        }
      }),
    );
    _subscriptions.add(
      _backend.durationStream.listen((dur) {
        final ms = dur?.inMilliseconds ?? 0;
        if (ms != _durationMs) {
          _durationMs = ms < 0 ? 0 : ms;
          notifyListeners();
        }
      }),
    );
    _subscriptions.add(
      _backend.playingStream.listen((playing) {
        if (playing != _isPlaying) {
          _isPlaying = playing;
          _syncPositionTimer();
          notifyListeners();
        }
      }),
    );
    _subscriptions.add(
      _backend.completedStream.listen((_) async {
        _isPlaying = false;
        _syncPositionTimer();
        await _backend.pause();
        notifyListeners();
      }),
    );
  }

  static const List<double> supportedSpeeds = [0.5, 0.75, 1.0];

  final AudioBackend _backend;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Timer? _positionTimer;

  String? _filePath;
  String? _fileName;
  int? _fileSize;
  int _positionMs = 0;
  int _durationMs = 0;
  bool _isPlaying = false;
  bool _isLoading = false;
  bool _isLoaded = false;
  double _speed = 1.0; // Always starts at 1.0x (never persisted per spec).
  String? _errorMessage;

  String? get filePath => _filePath;
  String? get fileName => _fileName;
  int? get fileSize => _fileSize;
  int get positionMs => _positionMs;
  int get durationMs => _durationMs;
  bool get isPlaying => _isPlaying;
  bool get isLoading => _isLoading;
  bool get isLoaded => _isLoaded;
  double get speed => _speed;
  String? get errorMessage => _errorMessage;

  /// Reads the most up-to-date playback position in milliseconds directly from
  /// the underlying player (used by MARK for minimal latency).
  int get livePositionMs {
    if (!_isLoaded) return 0;
    final ms = _backend.position.inMilliseconds;
    return ms < 0 ? 0 : ms;
  }

  /// Loads a local audio file from [path].
  ///
  /// Returns `true` on success or `false` if loading failed (setting
  /// [errorMessage]).
  Future<bool> loadFile(
    String path, {
    String? fileName,
    int? fileSize,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _backend.pause();
      final duration = await _backend.setFilePath(path);
      await _backend.setSpeed(_speed);

      _filePath = path;
      _fileName = fileName ?? _basename(path);
      _fileSize = fileSize;
      _durationMs = (duration?.inMilliseconds ?? 0).clamp(0, 1 << 30);
      _positionMs = 0;
      _isPlaying = false;
      _isLoaded = true;
      _isLoading = false;
      _syncPositionTimer();
      notifyListeners();
      return true;
    } catch (e) {
      _filePath = null;
      _fileName = fileName ?? _basename(path);
      _fileSize = fileSize;
      _durationMs = 0;
      _positionMs = 0;
      _isPlaying = false;
      _isLoaded = false;
      _isLoading = false;
      _errorMessage = 'Could not load audio "${_fileName ?? path}": $e';
      _syncPositionTimer();
      notifyListeners();
      return false;
    }
  }

  Future<void> play() async {
    if (!_isLoaded) return;
    try {
      await _backend.play();
    } catch (e) {
      _errorMessage = 'Playback error: $e';
      notifyListeners();
    }
  }

  Future<void> pause() async {
    if (!_isLoaded) return;
    try {
      await _backend.pause();
    } catch (e) {
      _errorMessage = 'Pause error: $e';
      notifyListeners();
    }
  }

  Future<void> togglePlayPause() async {
    if (!_isLoaded) return;
    if (_isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> seekTo(int targetMs) async {
    if (!_isLoaded) return;
    final maxMs = _durationMs > 0 ? _durationMs : targetMs;
    final clamped = targetMs.clamp(0, maxMs < 0 ? 0 : maxMs);
    _positionMs = clamped;
    notifyListeners();
    try {
      await _backend.seek(Duration(milliseconds: clamped));
    } catch (e) {
      _errorMessage = 'Seek error: $e';
      notifyListeners();
    }
  }

  Future<void> skipBy(int deltaMs) async {
    if (!_isLoaded) return;
    await seekTo(livePositionMs + deltaMs);
  }

  Future<void> setSpeed(double newSpeed) async {
    if (!supportedSpeeds.contains(newSpeed)) return;
    _speed = newSpeed;
    notifyListeners();
    if (_isLoaded) {
      try {
        await _backend.setSpeed(newSpeed);
      } catch (e) {
        _errorMessage = 'Speed error: $e';
        notifyListeners();
      }
    }
  }

  void clearError() {
    if (_errorMessage != null) {
      _errorMessage = null;
      notifyListeners();
    }
  }

  void _syncPositionTimer() {
    _positionTimer?.cancel();
    _positionTimer = null;
    if (_isPlaying) {
      _positionTimer = Timer.periodic(const Duration(milliseconds: 33), (_) {
        final ms = _backend.position.inMilliseconds;
        final clamped = ms < 0 ? 0 : ms;
        if (clamped != _positionMs) {
          _positionMs = clamped;
          notifyListeners();
        }
      });
    }
  }

  static String _basename(String path) {
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.substring(idx + 1) : normalized;
  }

  @override
  void dispose() {
    _positionTimer?.cancel();
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _backend.dispose();
    super.dispose();
  }
}
