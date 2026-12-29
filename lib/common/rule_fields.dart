const _knownStandardRuleActions = {
  'DOMAIN',
  'DOMAIN-SUFFIX',
  'DOMAIN-KEYWORD',
  'DOMAIN-WILDCARD',
  'GEOSITE',
  'IP-CIDR',
  'IP-CIDR6',
  'IP-SUFFIX',
  'IP-ASN',
  'GEOIP',
  'SRC-GEOIP',
  'SRC-IP-ASN',
  'SRC-IP-CIDR',
  'SRC-IP-SUFFIX',
  'DST-PORT',
  'SRC-PORT',
  'IN-PORT',
  'IN-TYPE',
  'IN-USER',
  'IN-NAME',
  'REMATCH-NAME',
  'PROCESS-PATH',
  'PROCESS-PATH-WILDCARD',
  'PROCESS-NAME',
  'PROCESS-NAME-WILDCARD',
  'UID',
  'NETWORK',
  'DSCP',
  'RULE-SET',
};

const _commaPayloadRuleActions = {
  'AND',
  'OR',
  'NOT',
  'SUB-RULE',
  'DOMAIN-REGEX',
  'PROCESS-NAME-REGEX',
  'PROCESS-PATH-REGEX',
};

class RawRuleFields {
  final String rawAction;
  final String upperAction;
  final String payload;
  final String target;
  final List<String> tail;
  final bool isMatch;
  final bool isSubRule;

  const RawRuleFields({
    required this.rawAction,
    required this.upperAction,
    required this.payload,
    required this.target,
    required this.tail,
    required this.isMatch,
    required this.isSubRule,
  });

  String rebuildWithTarget(String nextTarget) {
    if (isMatch) {
      return '$rawAction,$nextTarget';
    }
    if (tail.isEmpty) {
      return '$rawAction,$payload,$nextTarget';
    }
    return '$rawAction,$payload,$nextTarget,${tail.join(',')}';
  }
}

RawRuleFields? parseRawRuleFields(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  final fields = trimmed.split(',').map((item) => item.trim()).toList();
  if (fields.length < 2) {
    return null;
  }
  final rawAction = fields.first;
  final upperAction = rawAction.toUpperCase();
  if (upperAction == 'MATCH') {
    final target = fields[1];
    if (target.isEmpty) return null;
    return RawRuleFields(
      rawAction: rawAction,
      upperAction: upperAction,
      payload: '',
      target: target,
      tail: const [],
      isMatch: true,
      isSubRule: false,
    );
  }
  if (fields.length < 3) {
    return null;
  }
  if (_commaPayloadRuleActions.contains(upperAction)) {
    final target = fields.last;
    final payload = fields.sublist(1, fields.length - 1).join(',');
    if (target.isEmpty || payload.isEmpty) return null;
    return RawRuleFields(
      rawAction: rawAction,
      upperAction: upperAction,
      payload: payload,
      target: target,
      tail: const [],
      isMatch: false,
      isSubRule: upperAction == 'SUB-RULE',
    );
  }
  if (!_knownStandardRuleActions.contains(upperAction)) {
    return null;
  }
  final payload = fields[1];
  final target = fields[2];
  if (target.isEmpty) return null;
  return RawRuleFields(
    rawAction: rawAction,
    upperAction: upperAction,
    payload: payload,
    target: target,
    tail: fields.skip(3).toList(),
    isMatch: false,
    isSubRule: false,
  );
}
