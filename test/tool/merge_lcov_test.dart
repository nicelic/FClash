import 'package:test/test.dart';

import '../../tool/merge_lcov.dart';

void main() {
  test('merges duplicate files by summing per-line hit counts', () {
    const first = '''
TN:
SF:lib/a.dart
DA:1,1
DA:2,0
LF:2
LH:1
end_of_record
''';
    const second = '''
TN:
SF:lib/a.dart
DA:2,3
DA:3,0
LF:2
LH:1
end_of_record
SF:lib/b.dart
DA:10,2
LF:1
LH:1
end_of_record
''';

    final merged = mergeLcovReports([first, second]);

    expect(
      merged,
      '''
TN:
SF:lib/a.dart
DA:1,1
DA:2,3
DA:3,0
LF:3
LH:2
end_of_record
TN:
SF:lib/b.dart
DA:10,2
LF:1
LH:1
end_of_record
''',
    );
  });

  test('sorts files and lines regardless of input order', () {
    const report = '''
SF:lib/z.dart
DA:9,1
DA:2,0
end_of_record
SF:lib/a.dart
DA:5,4
end_of_record
''';

    expect(
      mergeLcovReports([report]),
      '''
TN:
SF:lib/a.dart
DA:5,4
LF:1
LH:1
end_of_record
TN:
SF:lib/z.dart
DA:2,0
DA:9,1
LF:2
LH:1
end_of_record
''',
    );
  });

  test('handles CRLF input and optional DA checksum fields', () {
    const report =
        'SF:lib/a.dart\r\nDA:1,2,abc\r\nDA:1,1,def\r\nend_of_record\r\n';

    expect(
      mergeLcovReports([report]),
      'TN:\nSF:lib/a.dart\nDA:1,3\nLF:1\nLH:1\nend_of_record\n',
    );
  });

  test('rejects malformed DA records', () {
    const broken = 'SF:lib/a.dart\nDA:bad\nend_of_record\n';

    expect(() => mergeLcovReports([broken]), throwsFormatException);
  });
}
