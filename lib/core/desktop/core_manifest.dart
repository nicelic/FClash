import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/constant.dart';
import 'package:path/path.dart' as p;
import 'package:rust_api/rust_api.dart';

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
      final raw = readCoreManifestJsonSync(path: path ?? _defaultPath());
      final value = jsonDecode(raw);
      if (value is! Map) return null;
      final sha256 = value[field];
      return sha256 is String ? sha256 : null;
    } on Object {
      return null;
    }
  }

  static String _defaultPath() {
    return p.join(p.dirname(Platform.resolvedExecutable), coreManifestName);
  }
}
