import 'dart:convert';
import 'dart:typed_data';

import 'package:rust_api/rust_api.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';

import 'dart:math';

final _multiSeparatorPattern = RegExp(r'[, ;]+');
final _urlPathDelimiterPattern = RegExp('[/?#]');

extension StringExtension on String {
  bool get isUrl => webUri != null;

  Uri? get webUri {
    final uri = Uri.tryParse(this) ?? _parseWithBareAtInUserInfo(this);
    return uri != null &&
            (uri.scheme == 'http' ||
                uri.scheme == 'https' ||
                uri.scheme == 'ftp') &&
            uri.host.isNotEmpty
        ? uri
        : null;
  }

  bool get isShareLink {
    final index = indexOf('://');
    return index > 0 &&
        length > index + 3 &&
        !contains('\n') &&
        shareLinkSchemes.contains(substring(0, index).toLowerCase());
  }

  List<String> splitMultiSeparators() {
    return split(
      _multiSeparatorPattern,
    ).where((part) => part.isNotEmpty).toList(growable: false);
  }

  Object get splitByMultipleSeparators {
    final parts = splitMultiSeparators();
    return parts.length > 1 ? parts : this;
  }

  int compareToLower(String other) {
    final lenA = length;
    final lenB = other.length;
    final minLen = lenA < lenB ? lenA : lenB;
    for (var i = 0; i < minLen; i++) {
      var a = codeUnitAt(i);
      var b = other.codeUnitAt(i);
      if (a >= 0x80 || b >= 0x80) {
        return toLowerCase().compareTo(other.toLowerCase());
      }
      if (a >= 0x41 && a <= 0x5A) a += 0x20;
      if (b >= 0x41 && b <= 0x5A) b += 0x20;
      if (a != b) {
        return a - b;
      }
    }
    return lenA - lenB;
  }

  String get countryFlagEmoji {
    final code = toUpperCase();
    if (code.length != 2) {
      return this;
    }
    final first = code.codeUnitAt(0);
    final second = code.codeUnitAt(1);
    if (first < 0x41 || first > 0x5A || second < 0x41 || second > 0x5A) {
      return this;
    }
    const regionalIndicatorA = 0x1F1E6;
    return String.fromCharCodes([
      first - 0x41 + regionalIndicatorA,
      second - 0x41 + regionalIndicatorA,
    ]);
  }

  String safeSubstring(int start, [int? end]) {
    if (isEmpty) return '';
    final safeStart = start.clamp(0, length);
    if (end == null) {
      return substring(safeStart);
    }
    final safeEnd = end.clamp(safeStart, length);
    return substring(safeStart, safeEnd);
  }

  Uint8List get encodeUtf16LeWithBom {
    final bytes = Uint8List(2 + length * 2);
    bytes[0] = 0xFF;
    bytes[1] = 0xFE;
    final byteData = ByteData.sublistView(bytes, 2);
    for (var i = 0; i < length; i++) {
      byteData.setUint16(i * 2, codeUnitAt(i), Endian.little);
    }
    return bytes;
  }

  Uint8List? get getBase64 {
    const marker = 'base64,';
    final index = indexOf(marker);
    if (index < 0) {
      return null;
    }
    final start = index + marker.length;
    var end = start;
    while (end < length) {
      final unit = codeUnitAt(end);
      if (unit == 0x0A || unit == 0x0D || unit == 0x2028 || unit == 0x2029) {
        break;
      }
      end++;
    }
    final realValue = substring(start, end);
    if (realValue.isEmpty) {
      return null;
    }
    try {
      return base64.decode(realValue);
    } catch (e) {
      commonPrint.log(
        'invalid base64 data ${e.toString()}',
        logLevel: LogLevel.debug,
      );
      return null;
    }
  }

  bool get isSvg {
    if (startsWith('data:')) {
      return startsWith('data:image/svg+xml');
    }
    final queryIndex = indexOf('?');
    final fragmentIndex = indexOf('#');
    var end = length;
    if (queryIndex >= 0 && queryIndex < end) {
      end = queryIndex;
    }
    if (fragmentIndex >= 0 && fragmentIndex < end) {
      end = fragmentIndex;
    }
    if (end < 4) {
      return false;
    }
    return codeUnitAt(end - 4) == 0x2E &&
        (codeUnitAt(end - 3) | 0x20) == 0x73 &&
        (codeUnitAt(end - 2) | 0x20) == 0x76 &&
        (codeUnitAt(end - 1) | 0x20) == 0x67;
  }

  bool get isRegex {
    try {
      RegExp(this);
      return true;
    } catch (e) {
      commonPrint.log(e.toString());
      return false;
    }
  }

  String toMd5() => md5HexSync(input: this);

  Future<T> decodeJson<T>() async {
    const thresholdLimit = 51200;
    if (length < thresholdLimit) {
      return json.decode(this);
    } else {
      return decodeJSONTask<T>(this);
    }
  }

  String? get value {
    if (isEmpty) {
      return null;
    }
    return this;
  }

  String take(int maxLength) {
    return length <= maxLength ? this : substring(0, maxLength);
  }

  String get fileStem {
    final dot = lastIndexOf('.');
    return dot > 0 ? substring(0, dot) : this;
  }

  String get urlFileName {
    final segments = Uri.tryParse(this)?.pathSegments ?? const [];
    return segments.lastWhere(
      (segment) => segment.isNotEmpty,
      orElse: () => '',
    );
  }
}

Uri? _parseWithBareAtInUserInfo(String url) {
  final schemeEnd = url.indexOf('://');
  if (schemeEnd == -1) return null;
  final authorityStart = schemeEnd + 3;
  final pathStart = url.indexOf(_urlPathDelimiterPattern, authorityStart);
  final authorityEnd = pathStart == -1 ? url.length : pathStart;
  final at = url.lastIndexOf('@', authorityEnd - 1);
  if (at <= authorityStart) return null;
  final userInfo = url.substring(authorityStart, at).replaceAll('@', '%40');
  return Uri.tryParse(
    '${url.substring(0, authorityStart)}$userInfo${url.substring(at)}',
  );
}

final _labelCounter = RegExp(r'\((\d{1,9})\)$');

String uniqueLabelFor(
  String name, {
  required String fallback,
  required bool Function(String label) taken,
}) {
  const maxLength = TextInputLimits.name;
  final label = name.trim().takeFirstValid([fallback]).take(maxLength).trim();
  if (!taken(label)) {
    return label;
  }
  final counter = _labelCounter.firstMatch(label);
  final stem = counter == null ? label : label.substring(0, counter.start);
  for (var index = int.parse(counter?[1] ?? '0') + 1; ; index++) {
    final suffix = '($index)';
    final candidate = stem.take(maxLength - suffix.length) + suffix;
    if (!taken(candidate)) {
      return candidate;
    }
  }
}

extension StringNullExt on String? {
  String takeFirstValid(List<String?> others, {String defaultValue = ''}) {
    if (this != null && this!.trim().isNotEmpty) return this!.trim();

    for (final s in others) {
      if (s != null && s.trim().isNotEmpty) {
        return s.trim();
      }
    }
    return defaultValue;
  }
}

String generateRandomString({int minLength = 10, int maxLength = 100}) {
  const latinChars =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  final random = Random();

  final int length = minLength + random.nextInt(maxLength - minLength + 1);

  String result = '';
  for (int i = 0; i < length; i++) {
    if (random.nextBool()) {
      result += String.fromCharCode(
        0x4E00 + random.nextInt(0x9FA5 - 0x4E00 + 1),
      );
    } else {
      result += latinChars[random.nextInt(latinChars.length)];
    }
  }

  return result;
}

String generateRandomSecret(int length) {
  const chars =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  final random = Random.secure();
  return String.fromCharCodes(
    Iterable.generate(
      length,
      (_) => chars.codeUnitAt(random.nextInt(chars.length)),
    ),
  );
}
