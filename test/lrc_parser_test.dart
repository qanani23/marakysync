import 'package:flutter_test/flutter_test.dart';
import 'package:maraky_sync_editor/lrc/lrc_parser.dart';

void main() {
  group('parseLrc - timestamp formats', () {
    test('parses [mm:ss] without fractional part', () {
      final result = parseLrc('[01:05]First line');
      expect(result.warnings, isEmpty);
      expect(result.lines.length, 1);
      expect(result.lines.first.timeMs, 65000);
      expect(result.lines.first.text, 'First line');
    });

    test('parses 1-digit fraction [mm:ss.x] as tenths of a second', () {
      final result = parseLrc('[00:12.3]Tenths');
      expect(result.warnings, isEmpty);
      expect(result.lines.single.timeMs, 12300);
    });

    test('parses 2-digit fraction [mm:ss.xx] as hundredths of a second', () {
      final result = parseLrc('[00:12.34]Hundredths');
      expect(result.warnings, isEmpty);
      expect(result.lines.single.timeMs, 12340);
    });

    test('parses 3-digit fraction [mm:ss.xxx] as milliseconds', () {
      final result = parseLrc('[00:12.345]Millis');
      expect(result.warnings, isEmpty);
      expect(result.lines.single.timeMs, 12345);
    });

    test('parses colon fraction variant [mm:ss:xx]', () {
      final result = parseLrc('[02:15:45]Colon variant');
      expect(result.warnings, isEmpty);
      expect(result.lines.single.timeMs, (2 * 60 + 15) * 1000 + 450);
    });

    test('parses 3-digit minutes [100:05.00]', () {
      final result = parseLrc('[100:05.00]Long track');
      expect(result.warnings, isEmpty);
      expect(result.lines.single.timeMs, (100 * 60 + 5) * 1000);
    });
  });

  group('parseLrc - multiple timestamps, metadata, offset', () {
    test('expands multiple timestamps on one line and sorts by time', () {
      final result = parseLrc(
        '[00:30.00]Middle\n'
        '[00:12.00][00:45.00]Chorus line\n',
      );
      expect(result.warnings, isEmpty);
      expect(result.lines.length, 3);
      expect(result.lines[0].timeMs, 12000);
      expect(result.lines[0].text, 'Chorus line');
      expect(result.lines[1].timeMs, 30000);
      expect(result.lines[1].text, 'Middle');
      expect(result.lines[2].timeMs, 45000);
      expect(result.lines[2].text, 'Chorus line');
    });

    test('reads all metadata tags and ignores unknown tags', () {
      final result = parseLrc(
        '[ti:Song Title]\n'
        '[ar:Artist Name]\n'
        '[al:Album Name]\n'
        '[au:Lyricist]\n'
        '[by:Editor]\n'
        '[length:03:45]\n'
        '[re:UnknownApp]\n'
        '[ve:2.0]\n'
        '[00:05.00]Lyric\n',
      );
      expect(result.warnings, isEmpty);
      expect(result.metadata, {
        'ti': 'Song Title',
        'ar': 'Artist Name',
        'al': 'Album Name',
        'au': 'Lyricist',
        'by': 'Editor',
        'length': '03:45',
      });
      expect(result.lines.length, 1);
      expect(result.lines.single.text, 'Lyric');
    });

    test('applies positive offset (lyrics appear earlier) and clamps at 0', () {
      final result = parseLrc(
        '[offset:+500]\n'
        '[00:00.30]Clamped line\n'
        '[00:02.00]Shifted line\n',
      );
      expect(result.warnings, isEmpty);
      expect(result.metadata.containsKey('offset'), isFalse);
      expect(result.lines[0].timeMs, 0);
      expect(result.lines[1].timeMs, 1500);
    });

    test('applies negative offset (lyrics appear later)', () {
      final result = parseLrc(
        '[offset:-250]\n'
        '[00:01.00]Delayed line\n',
      );
      expect(result.warnings, isEmpty);
      expect(result.lines.single.timeMs, 1250);
    });
  });

  group('parseLrc - enhanced tags, encodings, edge cases', () {
    test('strips enhanced word tags and reports warning', () {
      final result = parseLrc(
        '[00:12.00]<00:12.00>Hello <00:12.50>world <00:13.00>again\n',
      );
      expect(result.lines.single.timeMs, 12000);
      expect(result.lines.single.text, 'Hello world again');
      expect(result.warnings, contains('word-level timing ignored'));
    });

    test('handles CRLF, UTF-8 BOM, trailing spaces, and trims text', () {
      final result = parseLrc(
        '\uFEFF[ti:Test]   \r\n'
        '[00:01.00]   Hello world   \r\n'
        '[00:02.00]\tSecond\t\r\n',
      );
      expect(result.warnings, isEmpty);
      expect(result.metadata['ti'], 'Test');
      expect(result.lines[0].text, 'Hello world');
      expect(result.lines[1].text, 'Second');
    });

    test('preserves Amharic and Oromo Unicode text', () {
      final result = parseLrc(
        '[ti:መዝሙር / Faarfannaa]\n'
        '[00:05.00]ሰላም ዓለም\n'
        '[00:10.00]Akkam jirtu, galatoomaa!\n',
      );
      expect(result.warnings, isEmpty);
      expect(result.metadata['ti'], 'መዝሙር / Faarfannaa');
      expect(result.lines[0].text, 'ሰላም ዓለም');
      expect(result.lines[1].text, 'Akkam jirtu, galatoomaa!');
    });

    test('keeps empty-text timestamp lines and ignores plain text lines', () {
      final result = parseLrc(
        'Plain text comment without tags\n'
        '[00:05.00]Line one\n'
        '[00:10.00]   \n'
        '[00:15.00]\n',
      );
      expect(result.warnings, isEmpty);
      expect(result.lines.length, 3);
      expect(result.lines[0].text, 'Line one');
      expect(result.lines[1].text, '');
      expect(result.lines[1].timeMs, 10000);
      expect(result.lines[2].text, '');
      expect(result.lines[2].timeMs, 15000);
    });

    test('skips malformed lines with warnings and never throws', () {
      final result = parseLrc(
        '[00:99.00]Bad seconds\n'
        '[00:12.abc]Bad fraction\n'
        '[00:15.00Unclosed bracket\n'
        '[offset:notanint]\n'
        '[00:20.00]Valid line\n',
      );
      expect(result.lines.length, 1);
      expect(result.lines.single.text, 'Valid line');
      expect(result.lines.single.timeMs, 20000);
      expect(result.warnings.length, 4);
    });

    test('stably sorts lines with equal timestamps', () {
      final result = parseLrc(
        '[00:10.00]First\n'
        '[00:05.00]Earlier\n'
        '[00:10.00]Second\n',
      );
      expect(result.lines.map((e) => e.text).toList(), [
        'Earlier',
        'First',
        'Second',
      ]);
    });

    test('handles empty input', () {
      final result = parseLrc('');
      expect(result.lines, isEmpty);
      expect(result.metadata, isEmpty);
      expect(result.warnings, isEmpty);
    });
  });

  group('parsePlainLyrics', () {
    test('parses trimmed non-empty lines with null timeMs and skips blanks', () {
      final lines = parsePlainLyrics(
        '\uFEFF  First line  \r\n'
        '\r\n'
        '   \n'
        '  ሰላም  \n'
        'Oromiyaa\n',
      );
      expect(lines.length, 3);
      expect(lines.every((l) => l.timeMs == null), isTrue);
      expect(lines.map((l) => l.text).toList(), [
        'First line',
        'ሰላም',
        'Oromiyaa',
      ]);
    });
  });
}
