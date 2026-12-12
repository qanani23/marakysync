import 'lrc_line.dart';

/// Result returned by [exportLrc].
class LrcExportResult {
  const LrcExportResult({
    required this.content,
    required this.exportedCount,
    required this.skippedUnsyncedCount,
    required this.wasOutOfOrder,
    required this.warnings,
  });

  /// Exported UTF-8 LRC content (`\n` endings, no BOM, trailing newline when non-empty).
  final String content;

  /// Number of synced lyric rows written.
  final int exportedCount;

  /// Number of unsynced rows (`timeMs == null`) skipped.
  final int skippedUnsyncedCount;

  /// Whether synced rows in memory were not already sorted by time.
  final bool wasOutOfOrder;

  /// Human-readable warnings (unsynced rows skipped, out-of-order, etc.).
  final List<String> warnings;
}

const List<String> _metadataOrder = [
  'ti',
  'ar',
  'al',
  'au',
  'by',
  'length',
];

/// Formats [timeMs] (integer milliseconds) as `mm:ss.xx` (without brackets),
/// rounding centiseconds to the nearest 10 ms.
String formatTimestamp(int timeMs) {
  final clamped = timeMs < 0 ? 0 : timeMs;
  final totalCentiseconds = (clamped + 5) ~/ 10;
  final minutes = totalCentiseconds ~/ 6000;
  final remCentiseconds = totalCentiseconds % 6000;
  final seconds = remCentiseconds ~/ 100;
  final centiseconds = remCentiseconds % 100;

  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  final xx = centiseconds.toString().padLeft(2, '0');
  return '$mm:$ss.$xx';
}

/// Exports [lines] and optional [metadata] to standard LRC text.
LrcExportResult exportLrc(
  List<LrcLine> lines, {
  Map<String, String> metadata = const {},
}) {
  final warnings = <String>[];
  var skippedUnsyncedCount = 0;
  final synced = <(int, LrcLine)>[];

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.timeMs == null) {
      skippedUnsyncedCount++;
    } else {
      synced.add((i, line));
    }
  }

  if (skippedUnsyncedCount > 0) {
    warnings.add('$skippedUnsyncedCount unsynced row(s) were skipped.');
  }

  var wasOutOfOrder = false;
  for (var i = 1; i < synced.length; i++) {
    if (synced[i].$2.timeMs! < synced[i - 1].$2.timeMs!) {
      wasOutOfOrder = true;
      break;
    }
  }

  if (wasOutOfOrder) {
    warnings.add('In-memory row order differed from time order; sorted by time.');
  }

  // Stable sort by timeMs.
  synced.sort((a, b) {
    final cmp = a.$2.timeMs!.compareTo(b.$2.timeMs!);
    return cmp != 0 ? cmp : a.$1.compareTo(b.$1);
  });

  final outputLines = <String>[];

  // Write metadata tags first (never write offset).
  final writtenKeys = <String>{};
  for (final key in _metadataOrder) {
    final val = metadata[key];
    if (val != null && val.trim().isNotEmpty) {
      outputLines.add('[$key:${val.trim()}]');
      writtenKeys.add(key);
    }
  }
  for (final entry in metadata.entries) {
    final key = entry.key.toLowerCase();
    if (key == 'offset' || writtenKeys.contains(key)) continue;
    if (entry.value.trim().isNotEmpty) {
      outputLines.add('[$key:${entry.value.trim()}]');
    }
  }

  for (final item in synced) {
    final line = item.$2;
    final ts = formatTimestamp(line.timeMs!);
    final trimmedText = line.text.trim();
    if (trimmedText.isEmpty) {
      outputLines.add('[$ts]');
    } else {
      outputLines.add('[$ts] $trimmedText');
    }
  }

  final content = outputLines.isEmpty ? '' : '${outputLines.join('\n')}\n';

  return LrcExportResult(
    content: content,
    exportedCount: synced.length,
    skippedUnsyncedCount: skippedUnsyncedCount,
    wasOutOfOrder: wasOutOfOrder,
    warnings: warnings,
  );
}
