import 'dart:convert';

import 'package:rust_api/rust_api.dart';

/// Block-style YAML in which every string value is double-quoted, apart from
/// multi-line text, and a key stays plain only when neither a YAML 1.1 nor a
/// YAML 1.2 reader can resolve it to anything but that string.
String writeYaml(Object? value, {bool sanitize = false}) {
  return RustProfileFfi.instance.writeYamlFromJson(
    json.encode(_toJsonValue(value)),
    sanitize: sanitize,
  );
}

String _sanitizeUtf16(String text) {
  StringBuffer? out;
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (unit >= 0xD800 && unit <= 0xDFFF) {
      if (unit <= 0xDBFF &&
          i + 1 < text.length &&
          (text.codeUnitAt(i + 1) & 0xFC00) == 0xDC00) {
        final low = text.codeUnitAt(++i);
        if (out != null) {
          out
            ..writeCharCode(unit)
            ..writeCharCode(low);
        }
        continue;
      }
      out ??= StringBuffer(text.substring(0, i));
      out.write('\ufffd');
    } else {
      out?.writeCharCode(unit);
    }
  }
  return out?.toString() ?? text;
}

Object? _toJsonValue(Object? value) => switch (value) {
  null || bool() || int() => value,
  final String text => _sanitizeUtf16(text),
  double() when value.isNaN => const {'__fc_yaml_float__': 'nan'},
  double() when value.isInfinite => {
    '__fc_yaml_float__': value.isNegative ? '-inf' : 'inf',
  },
  double() => value,
  Map() => _encodeMap(value),
  Iterable() => [for (final item in value) _toJsonValue(item)],
  _ => _toJsonValue((value as dynamic).toJson()),
};

Map<String, Object?> _encodeMap(Map<Object?, Object?> map) {
  if (map.keys.every((key) => key is String)) {
    return {
      for (final entry in map.entries)
        entry.key as String: _toJsonValue(entry.value),
    };
  }
  return {
    '__fc_yaml_map__': [
      for (final entry in map.entries)
        [_toJsonValue(entry.key), _toJsonValue(entry.value)],
    ],
  };
}
