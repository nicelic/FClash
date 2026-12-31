import 'dart:io';

import 'package:fl_clash/core/desktop/core_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('flclash_manifest_test_');
  });

  tearDown(() {
    directory.deleteSync(recursive: true);
  });

  test('reads the Core SHA256 from the runtime manifest', () async {
    const hash =
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
    final file = File('${directory.path}/manifest.json')
      ..writeAsStringSync('{"coreSha256":"$hash"}');

    expect(await CoreManifest.readCoreSha256(path: file.path), hash);
  });

  test('rejects malformed or non-SHA256 manifest values', () async {
    final file = File('${directory.path}/manifest.json')
      ..writeAsStringSync('{"coreSha256":"not-a-sha256"}');

    expect(await CoreManifest.readCoreSha256(path: file.path), isNull);
  });

  test('returns null when the manifest is missing', () async {
    expect(
      await CoreManifest.readCoreSha256(
        path: '${directory.path}/missing-manifest.json',
      ),
      isNull,
    );
  });

  test('reads and validates concordSha256 from the runtime manifest', () async {
    const mihomoHash =
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
    const concordHash =
        'fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210';
    final file = File('${directory.path}/manifest.json')
      ..writeAsStringSync(
        '{"coreSha256":"$mihomoHash","concordSha256":"$concordHash"}',
      );

    expect(await CoreManifest.readCoreSha256(path: file.path), mihomoHash);
    expect(await CoreManifest.readConcordSha256(path: file.path), concordHash);

    file.writeAsStringSync(
      '{"coreSha256":"$mihomoHash","concordSha256":"bad"}',
    );
    expect(await CoreManifest.readConcordSha256(path: file.path), isNull);
  });
}
