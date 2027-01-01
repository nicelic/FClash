import 'dart:io';

import 'package:path/path.dart' as p;

enum ConcordPathIssueKind {
  none,
  outsideHome,
  symlinkInPath,
  homeUnavailable,
  elevatedPermissionDenied,
}

final class ConcordPathDiagnosis {
  final ConcordPathIssueKind kind;
  final String path;
  final String? homeDirPath;
  final String? linkPath;

  const ConcordPathDiagnosis({
    required this.kind,
    required this.path,
    this.homeDirPath,
    this.linkPath,
  });

  String get errorCode => switch (kind) {
    ConcordPathIssueKind.outsideHome => 'concord_path_outside_home',
    ConcordPathIssueKind.symlinkInPath => 'concord_path_symlink',
    ConcordPathIssueKind.homeUnavailable => 'concord_path_home_unavailable',
    ConcordPathIssueKind.elevatedPermissionDenied ||
    ConcordPathIssueKind.none => 'concord_path_permission_denied',
  };

  String technicalSummary(String rawMessage) {
    final suffix = switch (kind) {
      ConcordPathIssueKind.outsideHome =>
        'path is outside home directory (${homeDirPath ?? ''})',
      ConcordPathIssueKind.symlinkInPath =>
        'symlink/junction detected at ${linkPath ?? path}',
      ConcordPathIssueKind.homeUnavailable =>
        'home directory unavailable or linked (${homeDirPath ?? ''})',
      ConcordPathIssueKind.elevatedPermissionDenied =>
        'elevated home permission check failed; verify no symlinks/hard links and re-authorize Helper if needed',
      ConcordPathIssueKind.none => '',
    };
    if (suffix.isEmpty) {
      return rawMessage;
    }
    return '$rawMessage ($suffix)';
  }
}

bool isConcordOpenPermissionError(String message) {
  final lower = message.toLowerCase();
  return lower.contains('permission denied') ||
      lower.contains('elevated process requires an initialized home directory');
}

String? extractConcordOpenErrorPath(String message) {
  final match = RegExp(
    r'open\s+(.+?):\s*permission denied',
    caseSensitive: false,
  ).firstMatch(message);
  final extracted = match?.group(1)?.trim();
  if (extracted == null || extracted.isEmpty) {
    return null;
  }
  return extracted;
}

bool isCoreFileAccessError(String message) {
  final lower = message.toLowerCase();
  return isConcordOpenPermissionError(message) ||
      lower.contains('no such file or directory') ||
      lower.contains('is a directory') ||
      lower.contains('path is outside the home directory') ||
      lower.contains('path escapes the home directory') ||
      lower.contains('path crosses a symlink') ||
      lower.contains('refusing to follow reparse point') ||
      lower.contains('not a regular single-link file');
}

String formatConcordValidationIssue(Object? issue) {
  if (issue is! Map) {
    return issue?.toString() ?? '';
  }
  final message = issue['message']?.toString() ?? '';
  final path = issue['path']?.toString() ?? '';
  final line = issue['line'];
  final column = issue['column'];
  if (message.isEmpty) {
    return '';
  }
  final location = [
    if (path.isNotEmpty) path,
    if (line != null) '$line',
    if (line != null && column != null) '$column',
  ].join(':');
  if (location.isEmpty) {
    return message;
  }
  return '$location: $message';
}

String _normalizeForCompare(String value, {required bool caseInsensitive}) {
  final normalized = p.normalize(p.absolute(value));
  final isDriveRoot = RegExp(r'^[a-zA-Z]:[\\/]$').hasMatch(normalized);
  final stripped = normalized.length > 1 && !isDriveRoot
      ? normalized.replaceAll(RegExp(r'[\\/]+$'), '')
      : normalized;
  return caseInsensitive ? stripped.toLowerCase() : stripped;
}

bool isPathWithinDirectory(
  String candidate,
  String root, {
  bool? caseInsensitive,
}) {
  final fold = caseInsensitive ?? Platform.isWindows;
  final normRoot = _normalizeForCompare(root, caseInsensitive: fold);
  final normCandidate = _normalizeForCompare(candidate, caseInsensitive: fold);
  if (normCandidate == normRoot) {
    return true;
  }
  final rel = p.relative(normCandidate, from: normRoot);
  if (rel.isEmpty || rel == '.') {
    return true;
  }
  return rel != '..' &&
      !rel.startsWith('../') &&
      !rel.startsWith(r'..\') &&
      !p.isAbsolute(rel);
}

Future<ConcordPathDiagnosis> diagnoseConcordPathAccess(
  String path, {
  String? homeDirPath,
  bool? caseInsensitive,
}) async {
  if (homeDirPath == null || homeDirPath.isEmpty) {
    return ConcordPathDiagnosis(
      kind: ConcordPathIssueKind.elevatedPermissionDenied,
      path: path,
    );
  }
  try {
    final homeType = await FileSystemEntity.type(
      homeDirPath,
      followLinks: false,
    );
    final rootLinkAllowed =
        homeType == FileSystemEntityType.link &&
        !Platform.isWindows &&
        await FileSystemEntity.type(homeDirPath, followLinks: true) ==
            FileSystemEntityType.directory;
    if (!rootLinkAllowed &&
        (homeType == FileSystemEntityType.notFound ||
            homeType == FileSystemEntityType.link ||
            homeType != FileSystemEntityType.directory)) {
      return ConcordPathDiagnosis(
        kind: ConcordPathIssueKind.homeUnavailable,
        path: path,
        homeDirPath: homeDirPath,
        linkPath: homeType == FileSystemEntityType.link ? homeDirPath : null,
      );
    }
    if (!isPathWithinDirectory(
      path,
      homeDirPath,
      caseInsensitive: caseInsensitive,
    )) {
      return ConcordPathDiagnosis(
        kind: ConcordPathIssueKind.outsideHome,
        path: path,
        homeDirPath: homeDirPath,
      );
    }
    final rel = p.relative(
      p.normalize(p.absolute(path)),
      from: p.normalize(p.absolute(homeDirPath)),
    );
    if (rel.isNotEmpty && rel != '.') {
      var walked = p.normalize(p.absolute(homeDirPath));
      for (final segment in p.split(rel)) {
        if (segment.isEmpty || segment == '.') {
          continue;
        }
        walked = p.join(walked, segment);
        final entityType = await FileSystemEntity.type(
          walked,
          followLinks: false,
        );
        if (entityType == FileSystemEntityType.link) {
          return ConcordPathDiagnosis(
            kind: ConcordPathIssueKind.symlinkInPath,
            path: path,
            homeDirPath: homeDirPath,
            linkPath: walked,
          );
        }
        if (entityType == FileSystemEntityType.notFound) {
          break;
        }
      }
    }
  } catch (_) {}
  return ConcordPathDiagnosis(
    kind: ConcordPathIssueKind.elevatedPermissionDenied,
    path: path,
    homeDirPath: homeDirPath,
  );
}
