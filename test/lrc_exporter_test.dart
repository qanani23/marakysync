import 'package:flutter_test/flutter_test.dart';
import 'package:maraky_sync_editor/lrc/lrc_exporter.dart';
import 'package:maraky_sync_editor/lrc/lrc_line.dart';
import 'package:maraky_sync_editor/lrc/lrc_parser.dart';

void main() {
  group('formatTimestamp', () {
    test('rounds to nearest 10 ms centiseconds including boundary cases', () {
      expect(formatTimestamp(0), '00:00.00');
      expect(formatTimestamp(12344), '00:12.34');
      expect(formatTimestamp(12345), '00:12.35');
      expect(formatTimestamp(12349), '00:12.35');
      expect(formatTimestamp(59994), '00:59.99');
      expect(formatTimestamp(59995), '01:00.00');
    });

    test('supports minutes >= 60', () {
      expect(formatTimestamp((65 * 60 + 4) * 1000 + 20), '65:04.02');
      expect(formatTimestamp((100 * 60 + 5) * 1000), '100:05.00');
    });
  });

  group('exportLrc', () {
    test('writes metadata first, uses LF, no BOM, and trailing newline', () {
      final result = exportLrc(
        const [
          LrcLine(text: 'Hello', timeMs: 1000),
          LrcLine(text: '', timeMs: 5000),
        ],
        metadata: const {
          'ar': 'Artist',
          'ti': 'Title',
          'offset': '200', // must not be written
        },
      );

      expect(result.exportedCount, 2);
      expect(result.skippedUnsyncedCount, 0);
      expect(result.wasOutOfOrder, isFalse);
      expect(result.warnings, isEmpty);
      expect(result.content.startsWith('\uFEFF'), isFalse);
      expect(result.content.contains('\r'), isFalse);
      expect(
        result.content,
        '[ti:Title]\n'
        '[ar:Artist]\n'
        '[00:01.00] Hello\n'
        '[00:05.00]\n',
      );
    });

    test('skips null-time rows with warning', () {
      final result = exportLrc(const [
        LrcLine(text: 'Synced', timeMs: 2000),
        LrcLine(text: 'Unsynced 1'),
        LrcLine(text: 'Unsynced 2'),
      ]);

      expect(result.exportedCount, 1);
      expect(result.skippedUnsyncedCount, 2);
      expect(result.warnings, isNotEmpty);
      expect(result.content, '[00:02.00] Synced\n');
    });

    test('sorts out-of-order rows and adds warning', () {
      final result = exportLrc(const [
        LrcLine(text: 'Second', timeMs: 8000),
        LrcLine(text: 'First', timeMs: 3000),
      ]);

      expect(result.wasOutOfOrder, isTrue);
      expect(result.warnings, isNotEmpty);
      expect(
        result.content,
        '[00:03.00] First\n'
        '[00:08.00] Second\n',
      );
    });

    test('round trip parse -> export -> parse preserves times within 10 ms and Unicode', () {
      const source = '[ti:መዝሙር]\n'
          '[ar:Oromo Artist]\n'
          '[00:01.234]ሰላም\n'
          '[00:12.345]Akkam jirtu\n'
          '[00:25.000]\n';

      final parsed1 = parseLrc(source);
      final exported = exportLrc(parsed1.lines, metadata: parsed1.metadata);
      final parsed2 = parseLrc(exported.content);

      expect(parsed2.metadata, parsed1.metadata);
      expect(parsed2.lines.length, parsed1.lines.length);
      for (var i = 0; i < parsed1.lines.length; i++) {
        expect(parsed2.lines[i].text, parsed1.lines[i].text);
        final diff = (parsed2.lines[i].timeMs! - parsed1.lines[i].timeMs!).abs();
        expect(diff, lessThanOrEqualTo(10));
      }
    });
  });
}
