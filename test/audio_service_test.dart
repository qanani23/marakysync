import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:maraky_sync_editor/services/audio_service.dart';

class FakeAudioBackend implements AudioBackend {
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration?>.broadcast();
  final _playingController = StreamController<bool>.broadcast();
  final _completedController = StreamController<void>.broadcast();

  Duration _position = Duration.zero;
  static const Duration _duration = Duration(seconds: 120);
  double speed = 1.0;
  String? lastLoadedPath;
  bool shouldThrowOnLoad = false;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<Duration?> get durationStream => _durationController.stream;

  @override
  Stream<bool> get playingStream => _playingController.stream;

  @override
  Stream<void> get completedStream => _completedController.stream;

  @override
  Duration get position => _position;

  @override
  Future<Duration?> setFilePath(String path) async {
    if (shouldThrowOnLoad) {
      throw Exception('Corrupt or missing file');
    }
    lastLoadedPath = path;
    _position = Duration.zero;
    _durationController.add(_duration);
    _positionController.add(_position);
    return _duration;
  }

  @override
  Future<void> play() async {
    _playingController.add(true);
  }

  @override
  Future<void> pause() async {
    _playingController.add(false);
  }

  @override
  Future<void> seek(Duration position) async {
    _position = position;
    _positionController.add(position);
  }

  @override
  Future<void> setSpeed(double newSpeed) async {
    speed = newSpeed;
  }

  void emitPosition(Duration pos) {
    _position = pos;
    _positionController.add(pos);
  }

  void emitCompleted() {
    _completedController.add(null);
  }

  @override
  Future<void> dispose() async {
    await _positionController.close();
    await _durationController.close();
    await _playingController.close();
    await _completedController.close();
  }
}

void main() {
  test('AudioService starts at 1.0x speed and loads audio file', () async {
    final backend = FakeAudioBackend();
    final service = AudioService(backend: backend);

    expect(service.speed, 1.0);
    expect(service.isLoaded, isFalse);

    final ok = await service.loadFile(
      'C:\\music\\0001.mp3',
      fileName: '0001.mp3',
      fileSize: 1024,
    );

    expect(ok, isTrue);
    expect(service.isLoaded, isTrue);
    expect(service.fileName, '0001.mp3');
    expect(service.fileSize, 1024);
    expect(service.durationMs, 120000);
    expect(service.errorMessage, isNull);

    service.dispose();
  });

  test('AudioService play, pause, seek, skip, and speed controls work', () async {
    final backend = FakeAudioBackend();
    final service = AudioService(backend: backend);
    await service.loadFile('song.mp3');

    await service.play();
    await Future<void>.delayed(Duration.zero);
    expect(service.isPlaying, isTrue);

    await service.seekTo(10000);
    expect(service.positionMs, 10000);

    await service.skipBy(-3000);
    expect(service.positionMs, 7000);

    await service.skipBy(3000);
    expect(service.positionMs, 10000);

    await service.skipBy(-50000);
    expect(service.positionMs, 0);

    await service.setSpeed(0.75);
    expect(service.speed, 0.75);
    expect(backend.speed, 0.75);

    await service.pause();
    await Future<void>.delayed(Duration.zero);
    expect(service.isPlaying, isFalse);

    service.dispose();
  });

  test('AudioService can replay after playback completes', () async {
    final backend = FakeAudioBackend();
    final service = AudioService(backend: backend);
    await service.loadFile('song.mp3');

    await service.play();
    await Future<void>.delayed(Duration.zero);
    expect(service.isPlaying, isTrue);

    backend.emitCompleted();
    await Future<void>.delayed(Duration.zero);
    expect(service.isPlaying, isFalse);

    await service.play();
    await Future<void>.delayed(Duration.zero);
    expect(service.isPlaying, isTrue);

    service.dispose();
  });

  test('AudioService reports visible error when file fails to load', () async {
    final backend = FakeAudioBackend()..shouldThrowOnLoad = true;
    final service = AudioService(backend: backend);

    final ok = await service.loadFile('bad.mp3', fileName: 'bad.mp3');

    expect(ok, isFalse);
    expect(service.isLoaded, isFalse);
    expect(service.errorMessage, isNotNull);
    expect(service.errorMessage, contains('bad.mp3'));

    service.dispose();
  });
}
