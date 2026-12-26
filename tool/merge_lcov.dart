import 'dart:collection';
import 'dart:io';

String mergeLcovReports(Iterable<String> reports) {
  final files = SplayTreeMap<String, SplayTreeMap<int, int>>();

  for (final report in reports) {
    SplayTreeMap<int, int>? current;
    for (final rawLine in report.split('\n')) {
      final line = rawLine.endsWith('\r')
          ? rawLine.substring(0, rawLine.length - 1)
          : rawLine;
      if (line.startsWith('SF:')) {
        current = files.putIfAbsent(line.substring(3), SplayTreeMap.new);
        continue;
      }
      if (line == 'end_of_record') {
        current = null;
        continue;
      }
      if (current == null || !line.startsWith('DA:')) {
        continue;
      }
      final parts = line.substring(3).split(',');
      if (parts.length < 2) {
        throw FormatException('Malformed DA record: $line');
      }
      final lineNumber = int.tryParse(parts[0]);
      final hits = int.tryParse(parts[1]);
      if (lineNumber == null || hits == null || lineNumber < 1 || hits < 0) {
        throw FormatException('Malformed DA record: $line');
      }
      current[lineNumber] = (current[lineNumber] ?? 0) + hits;
    }
  }

  final buffer = StringBuffer();
  for (final entry in files.entries) {
    final lines = entry.value;
    var hitCount = 0;
    buffer
      ..writeln('TN:')
      ..writeln('SF:${entry.key}');
    for (final line in lines.entries) {
      if (line.value > 0) {
        hitCount++;
      }
      buffer.writeln('DA:${line.key},${line.value}');
    }
    buffer
      ..writeln('LF:${lines.length}')
      ..writeln('LH:$hitCount')
      ..writeln('end_of_record');
  }
  return buffer.toString();
}

void main(List<String> arguments) {
  if (arguments.length < 2) {
    stderr.writeln(
      'Usage: dart run tool/merge_lcov.dart <output> <input1> [input2 ...]',
    );
    exit(64);
  }

  final outputPath = arguments.first;
  final reports = <String>[];
  for (final path in arguments.skip(1)) {
    final file = File(path);
    if (!file.existsSync()) {
      stderr.writeln('Coverage report not found: $path');
      exit(1);
    }
    reports.add(file.readAsStringSync());
  }

  final merged = mergeLcovReports(reports);
  final outputFile = File(outputPath);
  outputFile.parent.createSync(recursive: true);
  outputFile.writeAsStringSync(merged);
  stdout.writeln('Merged ${reports.length} coverage report(s) to $outputPath');
}
