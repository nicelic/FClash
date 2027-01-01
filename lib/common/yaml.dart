import 'dart:convert';

import 'package:fl_clash/common/yaml_writer.dart';
import 'package:rust_api/rust_api.dart';

class Yaml {
  static Yaml? _instance;

  Yaml._internal();

  factory Yaml() {
    _instance ??= Yaml._internal();
    return _instance!;
  }

  String encode(Object? value) {
    return writeYaml(value);
  }
}

final yaml = Yaml();

Object? loadPlainYaml(String content) {
  final String encoded;
  try {
    encoded = parseYamlToJsonSync(content: content);
  } catch (error) {
    if (!isRustLibInitialized) {
      rethrow;
    }
    throw FormatException(error.toString());
  }
  return _restoreYamlValue(json.decode(encoded));
}

Object? loadYamlScalar(String text) {
  final encoded = parseYamlScalarJsonSync(text: text);
  if (encoded == null) {
    return null;
  }
  return _restoreYamlValue(json.decode(encoded));
}

Future<Map<String, dynamic>> loadProfileConfigFromFile(String path) async {
  final encoded = await parseProfileYamlFileJson(path: path);
  final decoded = _restoreYamlValue(json.decode(encoded));
  if (decoded is Map<String, dynamic>) {
    return decoded;
  }
  if (decoded is Map) {
    return Map<String, dynamic>.from(decoded);
  }
  throw const FormatException('profile root must be a YAML mapping');
}

Object? _restoreYamlValue(Object? value) => switch (value) {
  Map<String, Object?> map
      when map.length == 1 && map['__fc_yaml_float__'] is String =>
    switch (map['__fc_yaml_float__']) {
      'nan' => double.nan,
      'inf' => double.infinity,
      '-inf' => double.negativeInfinity,
      _ => value,
    },
  Map map => <String, dynamic>{
    for (final entry in map.entries)
      entry.key.toString(): _restoreYamlValue(entry.value),
  },
  List list => [for (final item in list) _restoreYamlValue(item)],
  _ => value,
};
