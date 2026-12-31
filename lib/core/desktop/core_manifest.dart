import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/constant.dart';
import 'package:path/path.dart' as p;

final _sha256HexPattern = RegExp(r'^[0-9a-f]{64}$');

final class CoreManifest {
  const CoreManifest._();

  static Future<String?> readCoreSha256({String? path}) =>
      _readSha256Field('coreSha256', path: path);

  static Future<String?> readConcordSha256({String? path}) =>
      _readSha256Field('concordSha256', path: path);

  static Future<String?> readConcordTsnetSha256({String? path}) =>
      _readSha256Field('concordTsnetSha256', path: path);

  static Future<String?> _readSha256Field(String field, {String? path}) async {
    try {
      final file = File(path ?? _defaultPath());
      final value = jsonDecode(await file.readAsString());
      if (value is! Map) return null;
      final sha256 = value[field];
      if (sha256 is! String || !_sha256HexPattern.hasMatch(sha256)) {
        return null;
      }
      return sha256;
    } on Object {
      return null;
    }
  }

  static String _defaultPath() {
    return p.join(p.dirname(Platform.resolvedExecutable), coreManifestName);
  }
}
