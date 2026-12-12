import 'lrc_line.dart';

/// Result returned by [parseLrc].
class LrcParseResult {
  const LrcParseResult({
    required this.lines,
    required this.metadata,
    required this.warnings,
  });

  /// Parsed lyric rows sorted stably by [LrcLine.timeMs].
  final List<LrcLine> lines;

  /// Known LRC metadata tags keyed by lowercase tag name (`ti`, `ar`, `al`,
  /// `au`, `by`, `length`).
  final Map<String, String> metadata;

  /// Non-fatal warnings encountered while parsing.
  final List<String> warnings;
}

const Set<String> _knownMetadataTags = {
  'ti',
  'ar',
  'al',
  'au',
  'by',
  'length',
};

final RegExp _leadingTagRegex = RegExp(r'\[([^\]]*)\]');
final RegExp _timestampContentRegex = RegExp(r'^(\d+):(\d{2})(?:[.:](\d{1,3}))?$');
final RegExp _alphaTagRegex = RegExp(r'^([a-zA-Z]+):(.*)$');
final RegExp _wordTagWithSpacesRegex = RegExp(r' +<\d+:\d{2}(?:[.:]\d{1,3})?> +');
final RegExp _wordTagRegex = RegExp(r'<\d+:\d{2}(?:[.:]\d{1,3})?>');

/// Parses standard (and enhanced) LRC text into [LrcParseResult].
///
/// Never throws on malformed input; skips malformed lines/tags and records
/// warnings instead.
LrcParseResult parseLrc(String raw) {
  final metadata = <String, String>{};
  final warnings = <String>[];
  final rawEntries = <_RawEntry>[];
  var offsetMs = 0;
  var hasWordTimingWarning = false;

  final normalized = _stripBom(raw);
  final rawLines = normalized.split(RegExp(r'\r\n|\r|\n'));

  for (var i = 0; i < rawLines.length; i++) {
    final lineNumber = i + 1;
    final line = rawLines[i].trim();
    if (line.isEmpty) continue;

    // Lines without any leading '[' are plain non-timestamped text: ignored.
    if (!line.startsWith('[')) {
      continue;
    }

    var cursor = 0;
    final lineTimestamps = <int>[];
    var handledAsTag = false;
    var malformed = false;

    while (cursor < line.length && line[cursor] == '[') {
      final match = _leadingTagRegex.matchAsPrefix(line, cursor);
      if (match == null) {
        warnings.add('Line $lineNumber: unclosed bracket skipped.');
        malformed = true;
        break;
      }

      final content = match.group(1)!;
      final parsedTime = _tryParseTimestamp(content);
      if (parsedTime != null) {
        lineTimestamps.add(parsedTime);
        cursor = match.end;
        // Skip optional spaces between consecutive timestamp tags.
        while (cursor < line.length && line[cursor] == ' ') {
          if (cursor + 1 < line.length && line[cursor + 1] == '[') {
            cursor++;
          } else {
            break;
          }
        }
        continue;
      }

      // Check for metadata / offset / unknown tag when no timestamps yet.
      if (lineTimestamps.isEmpty) {
        final alphaMatch = _alphaTagRegex.firstMatch(content);
        if (alphaMatch != null) {
          final tag = alphaMatch.group(1)!.toLowerCase();
          final value = alphaMatch.group(2)!.trim();
          if (tag == 'offset') {
            final parsedOffset = int.tryParse(value);
            if (parsedOffset == null) {
              warnings.add('Line $lineNumber: invalid offset value "$value".');
            } else {
              offsetMs = parsedOffset;
            }
            handledAsTag = true;
            break;
          } else if (_knownMetadataTags.contains(tag)) {
            if (value.isNotEmpty) {
              metadata[tag] = value;
            }
            handledAsTag = true;
            break;
          } else {
            // Unknown tag: ignored per spec 5.3.
            handledAsTag = true;
            break;
          }
        }
      }

      // Neither valid timestamp nor valid alpha tag -> malformed timestamp.
      warnings.add('Line $lineNumber: malformed tag "[$content]" skipped.');
      malformed = true;
      break;
    }

    if (malformed || handledAsTag || lineTimestamps.isEmpty) {
      continue;
    }

    var text = line.substring(cursor);
    if (_wordTagRegex.hasMatch(text)) {
      if (!hasWordTimingWarning) {
        warnings.add('word-level timing ignored');
        hasWordTimingWarning = true;
      }
      text = text
          .replaceAll(_wordTagWithSpacesRegex, ' ')
          .replaceAll(_wordTagRegex, '');
    }
    text = text.trim();

    for (final ts in lineTimestamps) {
      rawEntries.add(_RawEntry(rawTimeMs: ts, text: text, order: rawEntries.length));
    }
  }

  final lines = rawEntries.map((entry) {
    final effective = entry.rawTimeMs - offsetMs;
    return LrcLine(
      text: entry.text,
      timeMs: effective < 0 ? 0 : effective,
    );
  }).toList();

  // Stable sort by effective timeMs using original index as tie-breaker.
  final indexed = List.generate(lines.length, (idx) => (idx, lines[idx]));
  indexed.sort((a, b) {
    final cmp = a.$2.timeMs!.compareTo(b.$2.timeMs!);
    return cmp != 0 ? cmp : a.$1.compareTo(b.$1);
  });

  return LrcParseResult(
    lines: indexed.map((e) => e.$2).toList(),
    metadata: metadata,
    warnings: warnings,
  );
}

/// Parses plain multi-line lyrics into unsynced [LrcLine] items.
///
/// Each non-empty trimmed line becomes one row with `timeMs == null`.
/// Blank lines are skipped.
List<LrcLine> parsePlainLyrics(String raw) {
  final normalized = _stripBom(raw);
  final rawLines = normalized.split(RegExp(r'\r\n|\r|\n'));
  final result = <LrcLine>[];
  for (final line in rawLines) {
    final trimmed = line.trim();
    if (trimmed.isNotEmpty) {
      result.add(LrcLine(text: trimmed));
    }
  }
  return result;
}

String _stripBom(String input) {
  if (input.startsWith('\uFEFF')) {
    return input.substring(1);
  }
  return input;
}

int? _tryParseTimestamp(String content) {
  final match = _timestampContentRegex.firstMatch(content.trim());
  if (match == null) return null;

  final minutes = int.tryParse(match.group(1)!);
  final seconds = int.tryParse(match.group(2)!);
  if (minutes == null || seconds == null || seconds >= 60) {
    return null;
  }

  var millis = 0;
  final fraction = match.group(3);
  if (fraction != null) {
    final parsedFraction = int.tryParse(fraction);
    if (parsedFraction == null) return null;
    if (fraction.length == 1) {
      millis = parsedFraction * 100;
    } else if (fraction.length == 2) {
      millis = parsedFraction * 10;
    } else {
      millis = parsedFraction;
    }
  }

  return (minutes * 60 + seconds) * 1000 + millis;
}

class _RawEntry {
  const _RawEntry({
    required this.rawTimeMs,
    required this.text,
    required this.order,
  });

  final int rawTimeMs;
  final String text;
  final int order;
}
