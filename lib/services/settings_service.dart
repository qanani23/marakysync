import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists app settings via `shared_preferences`.
///
/// Playback speed is intentionally NOT persisted (always starts at 1.0x).
class SettingsService extends ChangeNotifier {
  static const String _latencyKey = 'tap_latency_compensation_ms';
  static const int defaultLatencyCompensationMs = 120;
  static const int minLatencyCompensationMs = 0;
  static const int maxLatencyCompensationMs = 500;

  int _latencyCompensationMs = defaultLatencyCompensationMs;
  bool _loaded = false;

  int get latencyCompensationMs => _latencyCompensationMs;
  bool get isLoaded => _loaded;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getInt(_latencyKey);
      if (stored != null) {
        _latencyCompensationMs = stored.clamp(
          minLatencyCompensationMs,
          maxLatencyCompensationMs,
        );
      }
    } catch (_) {
      // Keep default on storage read failure.
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> setLatencyCompensationMs(int ms) async {
    final clamped = ms.clamp(
      minLatencyCompensationMs,
      maxLatencyCompensationMs,
    );
    if (clamped != _latencyCompensationMs) {
      _latencyCompensationMs = clamped;
      notifyListeners();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_latencyKey, clamped);
    } catch (_) {
      // Ignore persistence write failures without crashing UI.
    }
  }
}
