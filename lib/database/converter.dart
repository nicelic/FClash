part of 'database.dart';

class StringMapConverter {
  const StringMapConverter();

  Map<String, String> fromSql(String fromDb) {
    return decodeOrRestoreDefault(
      'string map',
      () => Map<String, String>.from(json.decode(fromDb)),
      () => {},
    );
  }

  String toSql(Map<String, String> value) {
    return json.encode(value);
  }
}

class StringListConverter {
  const StringListConverter();

  List<String> fromSql(String fromDb) {
    return decodeOrRestoreDefault(
      'string list',
      () => List<String>.from(json.decode(fromDb)),
      () => [],
    );
  }

  String toSql(List<String> value) {
    return json.encode(value.toList());
  }
}

class StringListListConverter {
  const StringListListConverter();

  List<List<String>> fromSql(String fromDb) {
    return decodeOrRestoreDefault('string list list', () {
      final decoded = json.decode(fromDb);
      if (decoded is! List) {
        return <List<String>>[];
      }
      return [
        for (final item in decoded)
          if (item is List) List<String>.from(item),
      ];
    }, () => []);
  }

  String toSql(List<List<String>> value) {
    return json.encode(value);
  }
}

class StringSetConverter {
  const StringSetConverter();

  Set<String> fromSql(String fromDb) {
    return decodeOrRestoreDefault(
      'string set',
      () => Set<String>.from(json.decode(fromDb)),
      () => {},
    );
  }

  String toSql(Set<String> value) {
    return json.encode(value.toList());
  }
}

class JsonMapConverter {
  const JsonMapConverter();

  Map<String, dynamic> fromSql(String fromDb) {
    return Map<String, dynamic>.from(json.decode(fromDb));
  }

  String toSql(Map<String, dynamic> value) {
    return json.encode(value);
  }
}

class IconSetIconsConverter {
  const IconSetIconsConverter();

  List<IconSetIcon> fromSql(String fromDb) {
    return [
      for (final item in json.decode(fromDb) as List)
        IconSetIcon.fromJson(Map<String, Object?>.from(item as Map)),
    ];
  }

  String toSql(List<IconSetIcon> value) {
    return json.encode([for (final icon in value) icon.toJson()]);
  }
}
