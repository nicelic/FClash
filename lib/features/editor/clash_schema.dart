import 'dart:convert';

import 'package:rust_api/rust_api.dart';

enum YamlKind { scalar, map, list }

/// Where a scalar's completions come from besides [YamlSchema.values].
enum YamlScalar {
  plain,
  rule,
  rulePayload,
  policy,

  /// A policy the core looks up once the config is loaded, when GLOBAL exists.
  outbound,
  proxyProvider,
  ruleProvider,
  subRule,
}

/// The part of the mihomo configuration the editor completes against. A map
/// lists its [fields], plus [variants] keyed by the value of its `type`; a map
/// with free keys and a list both describe their members with [entry].
class YamlSchema {
  final YamlKind kind;
  final Map<String, YamlSchema> fields;
  final Map<String, Map<String, YamlSchema>> variants;
  final YamlSchema? entry;
  final List<String> values;
  final YamlScalar scalar;

  const YamlSchema.scalar([this.values = const []])
    : kind = YamlKind.scalar,
      fields = const {},
      variants = const {},
      entry = null,
      scalar = YamlScalar.plain;

  const YamlSchema.of(this.scalar, [this.values = const []])
    : kind = YamlKind.scalar,
      fields = const {},
      variants = const {},
      entry = null;

  const YamlSchema.map(this.fields, {this.variants = const {}})
    : kind = YamlKind.map,
      entry = null,
      values = const [],
      scalar = YamlScalar.plain;

  const YamlSchema.dict(YamlSchema this.entry)
    : kind = YamlKind.map,
      fields = const {},
      variants = const {},
      values = const [],
      scalar = YamlScalar.plain;

  const YamlSchema.list(YamlSchema this.entry)
    : kind = YamlKind.list,
      fields = const {},
      variants = const {},
      values = const [],
      scalar = YamlScalar.plain;

  String get hint => switch (kind) {
    YamlKind.map => '{…}',
    YamlKind.list => '[…]',
    YamlKind.scalar when values.length > 3 =>
      '${values.take(3).join(' | ')} | …',
    YamlKind.scalar => values.join(' | '),
  };

  /// The fields of a map whose `type` is [type], all variants when unknown.
  Map<String, YamlSchema> fieldsFor(String? type) {
    if (variants.isEmpty) {
      return fields;
    }
    final variant = variants[type];
    return {
      ...fields,
      if (variant != null)
        ...variant
      else
        for (final fields in variants.values) ...fields,
    };
  }
}

enum EditorSchema {
  config,
  dns,
  ntp,
  sniffer,
  proxy,
  proxyGroup,
  rules,
  shareLinks,
  provider;

  YamlSchema get root => _bundle.schemas[name]!;

  /// The configuration key that holds this part, which a pasted fragment may
  /// still carry.
  String? get section => _bundle.sections[name];
}

YamlSchema get clashConfigSchema => EditorSchema.config.root;
Map<String, String> get ruleTypes => _bundle.ruleTypes;

/// Rules that take the options after their policy.
Set<String> get noResolveRuleTypes => _bundle.noResolveRuleTypes;
Map<String, List<String>> get rulePayloadValues => _bundle.rulePayloadValues;
List<String> get ruleOptions => _bundle.ruleOptions;

const _scalarByName = {
  'plain': YamlScalar.plain,
  'rule': YamlScalar.rule,
  'rulePayload': YamlScalar.rulePayload,
  'policy': YamlScalar.policy,
  'outbound': YamlScalar.outbound,
  'proxyProvider': YamlScalar.proxyProvider,
  'ruleProvider': YamlScalar.ruleProvider,
  'subRule': YamlScalar.subRule,
};

final _SchemaBundle _bundle = _loadBundle();

_SchemaBundle _loadBundle() {
  if (!isRustLibInitialized) {
    throw StateError('RustLib must be initialized before reading clash schema');
  }
  return _SchemaBundle.fromJson(
    json.decode(clashSchemaJsonSync()) as Map<String, dynamic>,
  );
}

class _SchemaBundle {
  final Map<String, String> ruleTypes;
  final Set<String> noResolveRuleTypes;
  final Map<String, List<String>> rulePayloadValues;
  final List<String> ruleOptions;
  final Map<String, YamlSchema> schemas;
  final Map<String, String?> sections;

  const _SchemaBundle({
    required this.ruleTypes,
    required this.noResolveRuleTypes,
    required this.rulePayloadValues,
    required this.ruleOptions,
    required this.schemas,
    required this.sections,
  });

  factory _SchemaBundle.fromJson(Map<String, dynamic> raw) {
    final defs = raw['defs'] as Map<String, dynamic>;
    final resolved = <String, YamlSchema>{};
    final rawSchemas = raw['schemas'] as Map<String, dynamic>;
    final schemas = <String, YamlSchema>{};
    final sections = <String, String?>{};
    for (final entry in rawSchemas.entries) {
      final spec = entry.value as Map<String, dynamic>;
      schemas[entry.key] = _decodeNode(
        spec['root'] as Map<String, dynamic>,
        defs,
        resolved,
      );
      sections[entry.key] = spec['section'] as String?;
    }
    final rawPayloads = raw['rulePayloadValues'] as Map<String, dynamic>;
    return _SchemaBundle(
      ruleTypes: Map<String, String>.unmodifiable(
        (raw['ruleTypes'] as Map<String, dynamic>).cast<String, String>(),
      ),
      noResolveRuleTypes: Set<String>.unmodifiable(
        (raw['noResolveRuleTypes'] as List<dynamic>).cast<String>(),
      ),
      rulePayloadValues: Map<String, List<String>>.unmodifiable({
        for (final entry in rawPayloads.entries)
          entry.key: List<String>.unmodifiable(
            (entry.value as List<dynamic>).cast<String>(),
          ),
      }),
      ruleOptions: List<String>.unmodifiable(
        (raw['ruleOptions'] as List<dynamic>).cast<String>(),
      ),
      schemas: Map<String, YamlSchema>.unmodifiable(schemas),
      sections: Map<String, String?>.unmodifiable(sections),
    );
  }
}

YamlSchema _decodeNode(
  Map<String, dynamic> node,
  Map<String, dynamic> defs,
  Map<String, YamlSchema> resolved,
) {
  if (node[r'$ref'] case final String ref) {
    return resolved[ref] ??= _decodeNode(
      defs[ref] as Map<String, dynamic>,
      defs,
      resolved,
    );
  }
  switch (node['kind']) {
    case 'scalar':
      final values = node['values'] is List<dynamic>
          ? List<String>.unmodifiable(
              (node['values'] as List<dynamic>).cast<String>(),
            )
          : const <String>[];
      final scalarName = node['scalar'] as String?;
      if (scalarName == null || scalarName == 'plain') {
        return YamlSchema.scalar(values);
      }
      return YamlSchema.of(_scalarByName[scalarName]!, values);
    case 'list':
      return YamlSchema.list(
        _decodeNode(node['entry'] as Map<String, dynamic>, defs, resolved),
      );
    case 'map':
      if (node['entry'] case final Map<String, dynamic> entry) {
        return YamlSchema.dict(_decodeNode(entry, defs, resolved));
      }
      final rawFields = node['fields'] as Map<String, dynamic>? ?? const {};
      final fields = Map<String, YamlSchema>.unmodifiable({
        for (final entry in rawFields.entries)
          entry.key: _decodeNode(
            entry.value as Map<String, dynamic>,
            defs,
            resolved,
          ),
      });
      final rawVariants = node['variants'] as Map<String, dynamic>?;
      final variants = rawVariants == null
          ? const <String, Map<String, YamlSchema>>{}
          : Map<String, Map<String, YamlSchema>>.unmodifiable({
              for (final variant in rawVariants.entries)
                variant.key: Map<String, YamlSchema>.unmodifiable({
                  for (final field
                      in (variant.value as Map<String, dynamic>).entries)
                    field.key: _decodeNode(
                      field.value as Map<String, dynamic>,
                      defs,
                      resolved,
                    ),
                }),
            });
      return YamlSchema.map(fields, variants: variants);
    default:
      throw FormatException('Unknown schema kind: ${node['kind']}');
  }
}
