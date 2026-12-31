import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:setup_hooks/src/build.dart';
import 'package:setup_hooks/src/error.dart';
import 'package:test/test.dart';

void main() {
  group('validateConcordStaging', () {
    late Directory dir;
    late String concordPath;
    late String tsnetPath;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('setup_hooks_concord_');
      concordPath = p.join(dir.path, 'concord');
      tsnetPath = p.join(dir.path, 'libconcord_tsnet.so');
    });

    tearDown(() {
      dir.deleteSync(recursive: true);
    });

    test('allows missing pair only when Concord is not required', () {
      expect(
        validateConcordStaging(
          concordDir: dir.path,
          concordPath: concordPath,
          concordTsnetPath: tsnetPath,
          required: false,
        ),
        isFalse,
      );
      expect(
        () => validateConcordStaging(
          concordDir: dir.path,
          concordPath: concordPath,
          concordTsnetPath: tsnetPath,
          required: true,
        ),
        throwsA(isA<BuildException>()),
      );
    });

    test('rejects partial staging regardless of requirement', () {
      File(concordPath).writeAsStringSync('core');
      for (final required in [false, true]) {
        expect(
          () => validateConcordStaging(
            concordDir: dir.path,
            concordPath: concordPath,
            concordTsnetPath: tsnetPath,
            required: required,
          ),
          throwsA(isA<BuildException>()),
        );
      }
    });

    test('rejects empty placeholder files', () {
      File(concordPath).writeAsStringSync('');
      File(tsnetPath).writeAsStringSync('');

      expect(
        validateConcordStaging(
          concordDir: dir.path,
          concordPath: concordPath,
          concordTsnetPath: tsnetPath,
          required: false,
        ),
        isFalse,
      );
      expect(
        () => validateConcordStaging(
          concordDir: dir.path,
          concordPath: concordPath,
          concordTsnetPath: tsnetPath,
          required: true,
        ),
        throwsA(isA<BuildException>()),
      );
    });

    test('rejects staged binaries missing license notices', () {
      File(concordPath).writeAsStringSync('core');
      File(tsnetPath).writeAsStringSync('tsnet');

      for (final required in [false, true]) {
        expect(
          () => validateConcordStaging(
            concordDir: dir.path,
            concordPath: concordPath,
            concordTsnetPath: tsnetPath,
            required: required,
          ),
          throwsA(isA<BuildException>()),
        );
      }
    });

    test('rejects symlinked Concord binaries', () {
      final target = File(p.join(dir.path, 'target.bin'))
        ..writeAsStringSync('core');
      File(tsnetPath).writeAsStringSync('tsnet');
      File(p.join(dir.path, concordLicenseName)).writeAsStringSync('license');
      File(
        p.join(dir.path, concordThirdPartyNoticesName),
      ).writeAsStringSync('notices');
      try {
        Link(concordPath).createSync(target.path);
      } on FileSystemException {
        return;
      }

      expect(
        () => validateConcordStaging(
          concordDir: dir.path,
          concordPath: concordPath,
          concordTsnetPath: tsnetPath,
          required: true,
        ),
        throwsA(isA<BuildException>()),
      );
    });

    test('accepts a complete staged pair with notices', () {
      File(concordPath).writeAsStringSync('core');
      File(tsnetPath).writeAsStringSync('tsnet');
      File(p.join(dir.path, concordLicenseName)).writeAsStringSync('license');
      File(
        p.join(dir.path, concordThirdPartyNoticesName),
      ).writeAsStringSync('notices');

      expect(
        validateConcordStaging(
          concordDir: dir.path,
          concordPath: concordPath,
          concordTsnetPath: tsnetPath,
          required: true,
        ),
        isTrue,
      );
    });
  });
}
