import 'dart:io';

import 'package:fl_clash/core/concord/concord_path_diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('concord_path_diag_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('error classifiers', () {
    test(
      'recognizes Concord open permission and uninitialized home errors',
      () {
        expect(
          isConcordOpenPermissionError(
            r'open Z:\y1\temp123: permission denied',
          ),
          isTrue,
        );
        expect(
          isConcordOpenPermissionError(
            'elevated process requires an initialized home directory',
          ),
          isTrue,
        );
        expect(isConcordOpenPermissionError('bad yaml syntax'), isFalse);
      },
    );

    test('extracts failing path from Concord open permission errors', () {
      expect(
        extractConcordOpenErrorPath(r'open Z:\y1\temp1: permission denied'),
        r'Z:\y1\temp1',
      );
      expect(
        extractConcordOpenErrorPath(
          'rules:12:4: open /tmp/my file.yaml: permission denied',
        ),
        '/tmp/my file.yaml',
      );
      expect(extractConcordOpenErrorPath('permission denied'), isNull);
    });

    test('recognizes broader core file access failures', () {
      expect(isCoreFileAccessError('no such file or directory'), isTrue);
      expect(
        isCoreFileAccessError('path is outside the home directory'),
        isTrue,
      );
      expect(isCoreFileAccessError('path escapes the home directory'), isTrue);
      expect(isCoreFileAccessError('path crosses a symlink'), isTrue);
      expect(isCoreFileAccessError('refusing to follow reparse point'), isTrue);
      expect(isCoreFileAccessError('not a regular single-link file'), isTrue);
      expect(isCoreFileAccessError('proxy group not found'), isFalse);
    });
  });

  group('formatConcordValidationIssue', () {
    test('preserves path, line, and column when present', () {
      expect(
        formatConcordValidationIssue({
          'path': 'rules',
          'line': 12,
          'column': 4,
          'message': 'unknown rule type',
        }),
        'rules:12:4: unknown rule type',
      );
      expect(
        formatConcordValidationIssue({'line': 3, 'message': 'bad scalar'}),
        '3: bad scalar',
      );
      expect(formatConcordValidationIssue({'message': 'bad rule'}), 'bad rule');
      expect(formatConcordValidationIssue({'path': 'x'}), isEmpty);
      expect(formatConcordValidationIssue('raw error'), 'raw error');
    });
  });

  group('isPathWithinDirectory', () {
    test('handles exact match, nested children, and sibling prefix traps', () {
      final root = p.join(tempDir.path, 'home');
      final child = p.join(root, '.core_staging', 'a.yaml');
      final sibling = p.join(tempDir.path, 'home_extra', 'a.yaml');

      expect(isPathWithinDirectory(root, root), isTrue);
      expect(isPathWithinDirectory(child, root), isTrue);
      expect(isPathWithinDirectory(sibling, root), isFalse);
      expect(
        isPathWithinDirectory(p.join(root, '..', 'outside.yaml'), root),
        isFalse,
      );
    });

    test('supports case-insensitive comparison when requested', () {
      final root = p.join(tempDir.path, 'Home');
      final child = p.join(tempDir.path, 'home', 'sub', 'a.yaml');

      expect(isPathWithinDirectory(child, root, caseInsensitive: true), isTrue);
    });
  });

  group('diagnoseConcordPathAccess', () {
    test(
      'reports outsideHome when target lies outside home directory',
      () async {
        final homeDir = Directory(p.join(tempDir.path, 'home'))..createSync();
        final outsideFile = File(p.join(tempDir.path, 'outside.yaml'))
          ..writeAsStringSync('proxies: []');

        final diagnosis = await diagnoseConcordPathAccess(
          outsideFile.path,
          homeDirPath: homeDir.path,
        );

        expect(diagnosis.kind, ConcordPathIssueKind.outsideHome);
        expect(diagnosis.errorCode, 'concord_path_outside_home');
        expect(
          diagnosis.technicalSummary('open outside.yaml: permission denied'),
          contains('outside home directory'),
        );
      },
    );

    test('reports homeUnavailable when home directory is missing', () async {
      final missingHome = p.join(tempDir.path, 'missing_home');

      final diagnosis = await diagnoseConcordPathAccess(
        p.join(missingHome, 'a.yaml'),
        homeDirPath: missingHome,
      );

      expect(diagnosis.kind, ConcordPathIssueKind.homeUnavailable);
      expect(diagnosis.errorCode, 'concord_path_home_unavailable');
    });

    test(
      'reports elevatedPermissionDenied for a plain file inside home',
      () async {
        final homeDir = Directory(p.join(tempDir.path, 'home'))..createSync();
        final innerFile = File(p.join(homeDir.path, 'a.yaml'))
          ..writeAsStringSync('proxies: []');

        final diagnosis = await diagnoseConcordPathAccess(
          innerFile.path,
          homeDirPath: homeDir.path,
        );

        expect(diagnosis.kind, ConcordPathIssueKind.elevatedPermissionDenied);
        expect(diagnosis.errorCode, 'concord_path_permission_denied');
      },
    );

    test('reports symlinkInPath when a child segment is a symlink', () async {
      final homeDir = Directory(p.join(tempDir.path, 'home'))..createSync();
      final realFile = File(p.join(tempDir.path, 'real.yaml'))
        ..writeAsStringSync('proxies: []');
      final linkPath = p.join(homeDir.path, 'linked.yaml');
      try {
        Link(linkPath).createSync(realFile.path);
      } on FileSystemException {
        return;
      }

      final diagnosis = await diagnoseConcordPathAccess(
        linkPath,
        homeDirPath: homeDir.path,
      );

      expect(diagnosis.kind, ConcordPathIssueKind.symlinkInPath);
      expect(diagnosis.errorCode, 'concord_path_symlink');
      expect(diagnosis.linkPath, linkPath);
    });

    test(
      'reports elevatedPermissionDenied when homeDirPath is omitted',
      () async {
        final diagnosis = await diagnoseConcordPathAccess('/tmp/a.yaml');

        expect(diagnosis.kind, ConcordPathIssueKind.elevatedPermissionDenied);
        expect(diagnosis.errorCode, 'concord_path_permission_denied');
      },
    );
  });
}
