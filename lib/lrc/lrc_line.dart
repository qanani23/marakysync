/// Represents a single lyric line in an LRC file.
///
/// [timeMs] is stored as an integer number of milliseconds, or `null` if the
/// line has not been synced yet.
class LrcLine {
  const LrcLine({
    required this.text,
    this.timeMs,
  });

  /// Lyric text for this row (may be empty for instrumental/gap markers).
  final String text;

  /// Timestamp in integer milliseconds, or `null` if unsynced.
  final int? timeMs;

  bool get isSynced => timeMs != null;

  LrcLine copyWith({
    String? text,
    int? timeMs,
    bool clearTime = false,
  }) {
    return LrcLine(
      text: text ?? this.text,
      timeMs: clearTime ? null : (timeMs ?? this.timeMs),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LrcLine && other.text == text && other.timeMs == timeMs;
  }

  @override
  int get hashCode => Object.hash(text, timeMs);

  @override
  String toString() => 'LrcLine(timeMs: $timeMs, text: $text)';
}
