import 'dart:io';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

const defaultForceProxySubRuleName = 'flclash_force_proxy';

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

const _privateDomainSuffixes = [
  'localhost',
  'local',
  'lan',
  'home.arpa',
  'localdomain',
];

final _privateRuleSetToken = RegExp(
  r'^(?:(?:geoip|geosite|category|rule|clash)[-_./:])*'
  r'(?:private|lan|local|local[-_]?lan|intranet|rfc1918|bogon)'
  r'(?:[-_./:](?:ip|ips|cidr|domain|domains|site|list|set|rule|rules|direct|addr|address))*'
  r'(?:\.(?:yaml|yml|txt|list|mrs))?$',
);

final _ipv4PrivateRanges = <(int, int)>[
  (_ipv4ToInt(0, 0, 0, 0), 8),
  (_ipv4ToInt(10, 0, 0, 0), 8),
  (_ipv4ToInt(100, 64, 0, 0), 10),
  (_ipv4ToInt(127, 0, 0, 0), 8),
  (_ipv4ToInt(169, 254, 0, 0), 16),
  (_ipv4ToInt(172, 16, 0, 0), 12),
  (_ipv4ToInt(192, 168, 0, 0), 16),
  (_ipv4ToInt(224, 0, 0, 0), 4),
  (_ipv4ToInt(255, 255, 255, 255), 32),
];

enum _RuleTargetKind { direct, reject, pass, global, mixed, proxy, unknown }

class ProxyFallbackResolution {
  final String? group;
  final ProxyFallbackSource source;
  final String? previousManualGroup;

  const ProxyFallbackResolution({
    required this.group,
    required this.source,
    this.previousManualGroup,
  });

  bool get needsSelection => group == null;
}

class BuiltAppAccessRules {
  final List<String> prependRules;
  final Map<String, List<String>> subRules;
  final ProxyFallbackResolution resolution;
  final bool hasProxyEntries;
  final List<String> candidates;
  final String? autoFallbackGroup;

  const BuiltAppAccessRules({
    required this.prependRules,
    required this.subRules,
    required this.resolution,
    required this.hasProxyEntries,
    this.candidates = const [],
    this.autoFallbackGroup,
  });
}

class SeenProcessEntry {
  final String key;
  final String process;
  final String processPath;
  final int lastSeenMillis;
  final int hitCount;
  final bool manual;

  const SeenProcessEntry({
    required this.key,
    required this.process,
    required this.processPath,
    required this.lastSeenMillis,
    this.hitCount = 1,
    this.manual = false,
  });

  String get displayName {
    if (process.isNotEmpty) {
      return process;
    }
    if (processPath.isNotEmpty) {
      return _basenameOf(processPath);
    }
    return key;
  }

  SeenProcessEntry copyWith({
    String? process,
    String? processPath,
    int? lastSeenMillis,
    int? hitCount,
    bool? manual,
  }) {
    return SeenProcessEntry(
      key: key,
      process: process ?? this.process,
      processPath: processPath ?? this.processPath,
      lastSeenMillis: lastSeenMillis ?? this.lastSeenMillis,
      hitCount: hitCount ?? this.hitCount,
      manual: manual ?? this.manual,
    );
  }

  Map<String, Object?> toJson() => {
    'key': key,
    'process': process,
    'processPath': processPath,
    'lastSeenMillis': lastSeenMillis,
    'hitCount': hitCount,
    'manual': manual,
  };

  factory SeenProcessEntry.fromJson(Map<String, Object?> json) {
    final process = json['process'] is String ? json['process']! as String : '';
    final processPath = json['processPath'] is String
        ? json['processPath']! as String
        : '';
    final key = json['key'] is String ? json['key']! as String : '';
    final lastSeenMillis = json['lastSeenMillis'] is num
        ? (json['lastSeenMillis']! as num).toInt()
        : 0;
    final hitCount = json['hitCount'] is num
        ? (json['hitCount']! as num).toInt()
        : 1;
    final manual = json['manual'] == true;
    return SeenProcessEntry(
      key: key,
      process: process,
      processPath: processPath,
      lastSeenMillis: lastSeenMillis,
      hitCount: hitCount < 1 ? 1 : hitCount,
      manual: manual,
    );
  }
}

class _RawRuleFields {
  final String rawAction;
  final String upperAction;
  final String payload;
  final String target;
  final List<String> tail;
  final bool isMatch;
  final bool isSubRule;

  const _RawRuleFields({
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

String currentAccessControlPlatformKey() {
  if (Platform.isAndroid) return 'android';
  if (Platform.isWindows) return 'windows';
  if (Platform.isMacOS) return 'macos';
  if (Platform.isLinux) return 'linux';
  return 'other';
}

String normalizeProcessKey({
  required String process,
  required String processPath,
  AppAccessMatchType matchType = AppAccessMatchType.processPath,
  bool isWindows = false,
}) {
  final raw =
      matchType == AppAccessMatchType.processPath &&
          processPath.trim().isNotEmpty
      ? processPath.trim()
      : process.trim().isNotEmpty
      ? process.trim()
      : processPath.trim();
  if (raw.isEmpty) {
    return '';
  }
  return isWindows ? raw.toLowerCase() : raw;
}

typedef AppAccessCloseTarget = ({
  AppAccessMatchType matchType,
  String targetKey,
  bool isWindows,
});

String processKeyForRuleMatching({
  required String process,
  required String processPath,
  required AppAccessMatchType matchType,
  required bool isWindows,
}) {
  final trimmedProcess = process.trim();
  final trimmedPath = processPath.trim();
  final raw = matchType == AppAccessMatchType.processPath
      ? (trimmedPath.isNotEmpty ? trimmedPath : trimmedProcess)
      : (trimmedProcess.isNotEmpty
            ? trimmedProcess
            : (trimmedPath.isNotEmpty
                  ? extractProcessBasename(trimmedPath)
                  : ''));
  if (raw.isEmpty) {
    return '';
  }
  return isWindows ? raw.toLowerCase() : raw;
}

AppAccessMatchType effectiveAppAccessMatchType(AppAccessRule rule) {
  return rule.matchType == AppAccessMatchType.processPath &&
          rule.processPath.trim().isNotEmpty
      ? AppAccessMatchType.processPath
      : AppAccessMatchType.processName;
}

String _resolveRuleProcessValue(
  AppAccessRule rule,
  AppAccessMatchType matchType,
) {
  if (matchType == AppAccessMatchType.processPath) {
    return rule.processPath.trim();
  }
  final name = rule.processName.trim();
  if (name.isNotEmpty) {
    return name;
  }
  final path = rule.processPath.trim();
  return path.isNotEmpty ? extractProcessBasename(path) : '';
}

AppAccessCloseTarget? resolveAppAccessCloseTarget(
  AppAccessRule rule, {
  required bool isWindows,
}) {
  final matchType = effectiveAppAccessMatchType(rule);
  final rawValue = _resolveRuleProcessValue(rule, matchType);
  if (rawValue.isEmpty) {
    return null;
  }
  return (
    matchType: matchType,
    targetKey: isWindows ? rawValue.toLowerCase() : rawValue,
    isWindows: isWindows,
  );
}

List<String> selectMatchingConnectionIds(
  Iterable<TrackerInfo> connections,
  Iterable<AppAccessCloseTarget> targets,
) {
  final byMatchBucket = <(AppAccessMatchType, bool), Set<String>>{};
  for (final target in targets) {
    if (target.targetKey.isEmpty) continue;
    byMatchBucket
        .putIfAbsent((target.matchType, target.isWindows), () => <String>{})
        .add(target.targetKey);
  }
  if (byMatchBucket.isEmpty) {
    return const [];
  }
  final idsToClose = <String>{};
  for (final info in connections) {
    if (info.id.isEmpty) continue;
    for (final entry in byMatchBucket.entries) {
      final (matchType, isWindows) = entry.key;
      final candidateKey = processKeyForRuleMatching(
        process: info.metadata.process,
        processPath: info.metadata.processPath,
        matchType: matchType,
        isWindows: isWindows,
      );
      if (candidateKey.isNotEmpty && entry.value.contains(candidateKey)) {
        idsToClose.add(info.id);
        break;
      }
    }
  }
  return idsToClose.toList(growable: false);
}

String extractProcessBasename(String path) => _basenameOf(path);

String _basenameOf(String path) {
  final normalized = path.replaceAll('\\', '/');
  final index = normalized.lastIndexOf('/');
  if (index == -1 || index == normalized.length - 1) {
    return path;
  }
  return normalized.substring(index + 1);
}

int _ipv4ToInt(int a, int b, int c, int d) {
  return ((a & 0xff) << 24) |
      ((b & 0xff) << 16) |
      ((c & 0xff) << 8) |
      (d & 0xff);
}

bool _isPrivateIpv4Cidr(String cidr) {
  final slash = cidr.indexOf('/');
  final ipText = slash == -1 ? cidr : cidr.substring(0, slash);
  final prefixLen = slash == -1 ? 32 : int.tryParse(cidr.substring(slash + 1));
  if (prefixLen == null || prefixLen < 0 || prefixLen > 32) {
    return false;
  }
  final addr = InternetAddress.tryParse(ipText);
  if (addr == null || addr.type != InternetAddressType.IPv4) {
    return false;
  }
  final bytes = addr.rawAddress;
  final value = _ipv4ToInt(bytes[0], bytes[1], bytes[2], bytes[3]);
  for (final (network, maskBits) in _ipv4PrivateRanges) {
    if (prefixLen < maskBits) {
      continue;
    }
    final mask = maskBits == 0
        ? 0
        : (0xffffffff << (32 - maskBits)) & 0xffffffff;
    if ((value & mask) == (network & mask)) {
      return true;
    }
  }
  return false;
}

bool _isPrivateIpv6Cidr(String cidr) {
  final slash = cidr.indexOf('/');
  final ipText = slash == -1 ? cidr : cidr.substring(0, slash);
  final prefixLen = slash == -1 ? 128 : int.tryParse(cidr.substring(slash + 1));
  if (prefixLen == null || prefixLen < 0 || prefixLen > 128) {
    return false;
  }
  final addr = InternetAddress.tryParse(ipText);
  if (addr == null || addr.type != InternetAddressType.IPv6) {
    return false;
  }
  final bytes = addr.rawAddress;
  final isUnspecified = prefixLen == 128 && bytes.every((b) => b == 0);
  if (isUnspecified) return true;
  final isLoopback =
      prefixLen == 128 &&
      bytes.sublist(0, 15).every((b) => b == 0) &&
      bytes[15] == 1;
  if (isLoopback) return true;
  if (prefixLen >= 7 && (bytes[0] & 0xfe) == 0xfc) return true;
  if (prefixLen >= 10 && bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80) {
    return true;
  }
  if (prefixLen >= 8 && bytes[0] == 0xff) return true;
  return false;
}

bool isPrivateDirectRule(String rawRule) {
  final parsed = _parseRawRuleFields(rawRule);
  if (parsed == null || parsed.isMatch) {
    return false;
  }
  final payload = parsed.payload.trim().toLowerCase();
  return switch (parsed.upperAction) {
    'GEOIP' => payload == 'private',
    'GEOSITE' => payload == 'private',
    'RULE-SET' => _privateRuleSetToken.hasMatch(payload),
    'DOMAIN' || 'DOMAIN-SUFFIX' => _privateDomainSuffixes.any(
      (suffix) => payload == suffix || payload.endsWith('.$suffix'),
    ),
    'IP-CIDR' => _isPrivateIpv4Cidr(payload),
    'IP-CIDR6' => _isPrivateIpv6Cidr(payload),
    _ => false,
  };
}

_RawRuleFields? _parseRawRuleFields(String raw) {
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
    return _RawRuleFields(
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
    return _RawRuleFields(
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
  return _RawRuleFields(
    rawAction: rawAction,
    upperAction: upperAction,
    payload: payload,
    target: target,
    tail: fields.skip(3).toList(),
    isMatch: false,
    isSubRule: false,
  );
}

List<Map<String, dynamic>> extractProxyGroupDefs(
  Map<String, dynamic> rawConfig, {
  List<ProxyGroup> customProxyGroups = const [],
}) {
  if (customProxyGroups.isNotEmpty) {
    return [for (final group in customProxyGroups) group.definition];
  }
  final rawGroups = rawConfig['proxy-groups'];
  if (rawGroups is! List) {
    return const [];
  }
  return [
    for (final item in rawGroups)
      if (item is Map) Map<String, dynamic>.from(item),
  ];
}

List<String> extractProxyNames(Map<String, dynamic> rawConfig) {
  final rawProxies = rawConfig['proxies'];
  if (rawProxies is! List) {
    return const [];
  }
  return [
    for (final item in rawProxies)
      if (item is Map && item['name'] is String)
        (item['name'] as String).trim(),
  ].where((name) => name.isNotEmpty).toList();
}

Map<String, List<String>> extractSubRules(Map<String, dynamic> rawConfig) {
  final rawSubRules = rawConfig['sub-rules'];
  if (rawSubRules is! Map) {
    return const {};
  }
  final result = <String, List<String>>{};
  for (final entry in rawSubRules.entries) {
    final name = entry.key.toString();
    final value = entry.value;
    if (value is List) {
      result[name] = [for (final rule in value) rule.toString()];
    }
  }
  return result;
}

List<String> listUsableProxyFallbackCandidates({
  required List<Map<String, dynamic>> proxyGroupDefs,
  required List<String> proxyNames,
}) {
  final classifier = _TargetClassifier(
    proxyGroupDefs: proxyGroupDefs,
    proxyNames: proxyNames,
  );
  final seen = <String>{};
  final candidates = <String>[];
  for (final group in proxyGroupDefs) {
    final name = _trimmedString(group['name']);
    if (name.isEmpty || !seen.add(name)) continue;
    if (classifier.isUsableProxyTarget(name)) {
      candidates.add(name);
    }
  }
  for (final proxy in proxyNames) {
    final name = proxy.trim();
    if (name.isEmpty || !seen.add(name)) continue;
    if (classifier.isUsableProxyTarget(name)) {
      candidates.add(name);
    }
  }
  return candidates;
}

ProxyFallbackResolution resolveProxyFallbackGroup({
  required List<Map<String, dynamic>> proxyGroupDefs,
  required List<String> proxyNames,
  required List<String> rules,
  String? manualGroup,
  String? overrideMatchTarget,
}) {
  final classifier = _TargetClassifier(
    proxyGroupDefs: proxyGroupDefs,
    proxyNames: proxyNames,
  );
  final trimmedManual = manualGroup?.trim();
  if (trimmedManual != null && trimmedManual.isNotEmpty) {
    if (classifier.isUsableProxyTarget(trimmedManual)) {
      return ProxyFallbackResolution(
        group: trimmedManual,
        source: ProxyFallbackSource.manual,
      );
    }
    final autoGroup = _detectAutoFallbackGroup(
      classifier: classifier,
      proxyGroupDefs: proxyGroupDefs,
      proxyNames: proxyNames,
      rules: rules,
      overrideMatchTarget: overrideMatchTarget,
    );
    return ProxyFallbackResolution(
      group: autoGroup,
      source: autoGroup != null
          ? ProxyFallbackSource.autoReplaced
          : ProxyFallbackSource.none,
      previousManualGroup: trimmedManual,
    );
  }
  final autoGroup = _detectAutoFallbackGroup(
    classifier: classifier,
    proxyGroupDefs: proxyGroupDefs,
    proxyNames: proxyNames,
    rules: rules,
    overrideMatchTarget: overrideMatchTarget,
  );
  return ProxyFallbackResolution(
    group: autoGroup,
    source: autoGroup != null
        ? ProxyFallbackSource.auto
        : ProxyFallbackSource.none,
  );
}

const _zhPrimaryExactPhrases = {
  '节点选择',
  '選擇節點',
  '选择节点',
  '節點選擇',
  '代理选择',
  '代理選擇',
  '选择代理',
  '選擇代理',
  '主节点',
  '主節點',
  '主代理',
  '手动选择',
  '手動選擇',
  '手动切换',
  '手動切換',
  '手工选择',
  '手工選擇',
  '全局代理',
  '全域代理',
  '全球代理',
  '默认代理',
  '默認代理',
  '預設代理',
  '默认节点',
  '默認節點',
  '預設節點',
  '全局选择',
  '全域選擇',
  '主要代理',
  '主要节点',
  '主要節點',
  '常用节点',
  '常用節點',
  '常用代理',
  '全部节点',
  '全部節點',
  '所有节点',
  '所有節點',
  '总节点',
  '總節點',
  '总代理',
  '總代理',
  '代理总控',
  '代理總控',
  '节点总控',
  '節點總控',
  '网络代理',
  '網路代理',
  '科学上网',
  '科學上網',
  '代理出口',
  '出口选择',
  '出口選擇',
  '选择出口',
  '選擇出口',
  '代理模式',
  '代理列表',
  '节点列表',
  '節點列表',
};

const _zhSecondaryPositive = ['选择', '選擇', '切换', '切換'];

const _zhPrimaryNounTokens = [
  '节点',
  '節點',
  '代理',
  '梯子',
  '机场',
  '機場',
  '专线',
  '專線',
  '手动',
  '手動',
  '手工',
  '默认',
  '默認',
  '预设',
  '預設',
  '通用',
  '常规',
  '常規',
  '日常',
];

const _zhForeignTokens = ['海外', '国外', '國外', '境外', '国际', '國際'];

const _zhCatchAllTokens = [
  '漏网之鱼',
  '漏網之魚',
  '兜底',
  '未匹配',
  '其他流量',
  '其他网站',
  '其他網站',
  '其他',
];

const _zhHardNegativeTokens = [
  '直连',
  '直連',
  '国内',
  '國內',
  '大陆',
  '大陸',
  '中国',
  '中國',
  '本地',
  '局域网',
  '局域網',
  '内网',
  '內網',
  '广告',
  '廣告',
  '拦截',
  '攔截',
  '过滤',
  '過濾',
  '屏蔽',
  '净化',
  '淨化',
  '拒绝',
  '拒絕',
  '黑洞',
  '隐私',
  '隱私',
  '恶意',
  '惡意',
  '追踪',
  '追蹤',
  '劫持',
  '剩余',
  '剩餘',
  '到期',
  '套餐',
  '官网',
  '官網',
  '公告',
  '说明',
  '說明',
  '重置',
  '更新',
  '回国',
  '回國',
  '穿梭',
  '失联',
  '失聯',
  '订阅',
  '訂閱',
  '信息',
  '通知',
  '提示',
];

const _zhAutoTestTokens = [
  '自动',
  '自動',
  '测速',
  '測速',
  '延迟',
  '延遲',
  '最快',
  '优选',
  '優選',
  '故障',
  '容灾',
  '容災',
  '均衡',
  '负载',
  '負載',
  '随机',
  '隨機',
  '轮询',
  '輪詢',
  '回退',
  '竞速',
  '競速',
];

const _zhSpecialtyTokens = [
  '谷歌',
  '苹果',
  '蘋果',
  '微软',
  '微軟',
  '电报',
  '電報',
  '油管',
  '奈飞',
  '奈飛',
  '网飞',
  '網飛',
  '迪士尼',
  '声田',
  '聲田',
  '哔哩',
  '嗶哩',
  '抖音',
  '微博',
  '微信',
  '支付宝',
  '支付寶',
  '淘宝',
  '淘寶',
  '京东',
  '京東',
  '百度',
  '网易',
  '網易',
  '腾讯',
  '騰訊',
  '迅雷',
  '知乎',
  '小红书',
  '小紅書',
  '媒体',
  '媒體',
  '流媒体',
  '流媒體',
  '视频',
  '視頻',
  '影音',
  '音乐',
  '音樂',
  '游戏',
  '遊戲',
  '动漫',
  '動漫',
  '漫画',
  '漫畫',
  '学术',
  '學術',
  '开发',
  '開發',
  '代码',
  '代碼',
  '人工智能',
  '大模型',
  '社交',
  '聊天',
  '消息',
  '资讯',
  '資訊',
  '新闻',
  '新聞',
  '银行',
  '銀行',
  '金融',
  '支付',
  '购物',
  '購物',
  '云盘',
  '雲盤',
  '网盘',
  '網盤',
  '下载',
  '下載',
  '加密',
  '币圈',
  '幣圈',
  '交易所',
  '办公',
  '辦公',
  '会议',
  '會議',
  '邮箱',
  '郵箱',
  '邮件',
  '郵件',
  '搜索',
  '百科',
  '地图',
  '地圖',
  '直播',
  '广播',
  '廣播',
  '播客',
  '体育',
  '體育',
  '成人',
  '色情',
  '低倍',
  '高倍',
  '倍率',
  '实验',
  '實驗',
  '冷门',
  '冷門',
  '加速',
];

const _zhRegionTokens = [
  '香港',
  '港台',
  '台湾',
  '臺灣',
  '日本',
  '东京',
  '東京',
  '大阪',
  '韩国',
  '韓國',
  '首尔',
  '首爾',
  '新加坡',
  '狮城',
  '獅城',
  '美国',
  '美國',
  '美西',
  '美东',
  '美東',
  '洛杉矶',
  '洛杉磯',
  '圣何塞',
  '聖何塞',
  '硅谷',
  '纽约',
  '紐約',
  '西雅图',
  '西雅圖',
  '英国',
  '英國',
  '伦敦',
  '倫敦',
  '德国',
  '德國',
  '法兰克福',
  '法蘭克福',
  '法国',
  '法國',
  '巴黎',
  '俄罗斯',
  '俄羅斯',
  '俄国',
  '俄國',
  '莫斯科',
  '印度',
  '孟买',
  '孟買',
  '印尼',
  '印度尼西亚',
  '泰国',
  '泰國',
  '越南',
  '马来西亚',
  '馬來西亞',
  '马来',
  '馬來',
  '菲律宾',
  '菲律賓',
  '澳洲',
  '澳大利亚',
  '澳大利亞',
  '悉尼',
  '加拿大',
  '土耳其',
  '阿根廷',
  '巴西',
  '荷兰',
  '荷蘭',
  '瑞士',
  '瑞典',
  '意大利',
  '西班牙',
  '波兰',
  '波蘭',
  '乌克兰',
  '烏克蘭',
  '阿联酋',
  '阿聯酋',
  '迪拜',
  '沙特',
  '南非',
  '墨西哥',
  '智利',
  '埃及',
  '以色列',
  '澳门',
  '澳門',
  '欧洲',
  '歐洲',
  '亚洲',
  '亞洲',
  '北美',
  '南美',
  '美洲',
  '亚太',
  '亞太',
];

const _enPrimaryExactStrong = {
  'proxy',
  'proxies',
  'proxy select',
  'select proxy',
  'node select',
  'select node',
  'manual select',
  'select manual',
  'main proxy',
  'default proxy',
  'primary proxy',
  'global proxy',
  'all proxy',
  'all proxies',
  'proxy mode',
  'main node',
  'default node',
  'primary node',
  'proxy list',
  'node list',
};

const _enPrimaryExactStandard = {
  'select',
  'selector',
  'manual',
  'main',
  'default',
  'general',
  'outbound',
  'nodes',
  'all nodes',
  'choose',
  'switch',
};

const _enCatchAllExact = {
  'final',
  'finals',
  'catchall',
  'catch all',
  'match',
  'others',
  'other',
  'remaining',
  'unmatched',
  'default route',
};

const _enCatchAllTokens = {
  'final',
  'finals',
  'catchall',
  'match',
  'others',
  'other',
  'unmatched',
};

const _enHardNegativeTokens = {
  'direct',
  'domestic',
  'china',
  'cn',
  'mainland',
  'local',
  'lan',
  'private',
  'reject',
  'drop',
  'block',
  'ad',
  'ads',
  'adblock',
  'adguard',
  'advert',
  'advertising',
  'hijack',
  'privacy',
  'tracking',
  'tracker',
  'malware',
  'ban',
  'deny',
  'bypass',
  'blackhole',
  'info',
  'expire',
  'expired',
  'traffic',
  'quota',
  'bandwidth',
  'usage',
  'status',
  'notice',
  'website',
  'portal',
  'return',
};

const _enAutoTestTokens = {
  'auto',
  'automatic',
  'urltest',
  'url',
  'speed',
  'speedtest',
  'latency',
  'ping',
  'fastest',
  'optimal',
  'fallback',
  'failover',
  'balance',
  'loadbalance',
  'lb',
  'roundrobin',
  'sticky',
  'test',
};

const _enSpecialtyTokens = {
  'ai',
  'openai',
  'chatgpt',
  'gpt',
  'claude',
  'anthropic',
  'gemini',
  'bard',
  'copilot',
  'perplexity',
  'midjourney',
  'grok',
  'deepseek',
  'google',
  'youtube',
  'ytb',
  'yt',
  'gmail',
  'fcm',
  'telegram',
  'tg',
  'netflix',
  'nf',
  'disney',
  'disneyplus',
  'hbo',
  'hulu',
  'primevideo',
  'spotify',
  'music',
  'tiktok',
  'douyin',
  'bilibili',
  'bili',
  'bahamut',
  'abema',
  'nico',
  'niconico',
  'twitch',
  'emby',
  'plex',
  'media',
  'stream',
  'streaming',
  'video',
  'tv',
  'apple',
  'icloud',
  'appstore',
  'microsoft',
  'ms',
  'onedrive',
  'office',
  'bing',
  'azure',
  'github',
  'gitlab',
  'docker',
  'npm',
  'dev',
  'developer',
  'steam',
  'epic',
  'game',
  'games',
  'gaming',
  'xbox',
  'playstation',
  'psn',
  'nintendo',
  'roblox',
  'discord',
  'twitter',
  'facebook',
  'fb',
  'meta',
  'instagram',
  'ins',
  'ig',
  'whatsapp',
  'signal',
  'reddit',
  'wiki',
  'wikipedia',
  'paypal',
  'stripe',
  'binance',
  'okx',
  'crypto',
  'zoom',
  'slack',
  'teams',
  'notion',
  'dropbox',
  'mega',
  'scholar',
  'academic',
  'email',
  'social',
  'movie',
  'anime',
  'porn',
  'nsfw',
  'download',
  'pt',
  'torrent',
};

const _enRegionTokens = {
  'hk',
  'hongkong',
  'hkg',
  'tw',
  'taiwan',
  'tpe',
  'jp',
  'japan',
  'tokyo',
  'osaka',
  'tyo',
  'kr',
  'korea',
  'seoul',
  'icn',
  'sg',
  'singapore',
  'sin',
  'us',
  'usa',
  'unitedstates',
  'america',
  'la',
  'lax',
  'sjc',
  'nyc',
  'sea',
  'uk',
  'gb',
  'britain',
  'england',
  'london',
  'lhr',
  'de',
  'germany',
  'frankfurt',
  'fra',
  'fr',
  'france',
  'paris',
  'ru',
  'russia',
  'moscow',
  'india',
  'indonesia',
  'th',
  'thailand',
  'vn',
  'vietnam',
  'malaysia',
  'ph',
  'philippines',
  'au',
  'australia',
  'sydney',
  'ca',
  'canada',
  'tr',
  'turkey',
  'ar',
  'argentina',
  'br',
  'brazil',
  'nl',
  'netherlands',
  'amsterdam',
  'ch',
  'switzerland',
  'se',
  'sweden',
  'italy',
  'es',
  'spain',
  'pl',
  'poland',
  'ua',
  'ukraine',
  'ae',
  'uae',
  'dubai',
  'mo',
  'macau',
  'macao',
  'eu',
  'europe',
  'asia',
  'apac',
};

class _NormalizedGroupName {
  final String normalized;
  final String cjkCompact;
  final Set<String> tokens;

  const _NormalizedGroupName({
    required this.normalized,
    required this.cjkCompact,
    required this.tokens,
  });
}

bool _isAsciiUpper(int c) => c >= 0x41 && c <= 0x5A;
bool _isAsciiLower(int c) => c >= 0x61 && c <= 0x7A;
bool _isAsciiDigit(int c) => c >= 0x30 && c <= 0x39;
bool _isAsciiAlpha(int c) => _isAsciiUpper(c) || _isAsciiLower(c);
bool _isCjkRune(int r) =>
    (r >= 0x4E00 && r <= 0x9FFF) || (r >= 0x3400 && r <= 0x4DBF);

_NormalizedGroupName _normalizeGroupName(String raw) {
  final spaced = StringBuffer();
  final cjk = StringBuffer();
  final asciiWord = StringBuffer();
  final tokens = <String>{};
  var lastWasSpace = true;
  var lastWasCjk = false;

  void appendSpace() {
    if (!lastWasSpace) {
      spaced.write(' ');
      lastWasSpace = true;
      lastWasCjk = false;
    }
  }

  void flushAsciiWord() {
    if (asciiWord.isEmpty) return;
    final word = asciiWord.toString();
    asciiWord.clear();
    final lowerFull = word.toLowerCase();
    tokens.add(lowerFull);

    final units = word.codeUnits;
    var start = 0;
    for (var i = 1; i < units.length; i++) {
      final prev = units[i - 1];
      final curr = units[i];
      final next = i + 1 < units.length ? units[i + 1] : 0;
      final splitBoundary =
          ((_isAsciiLower(prev) || _isAsciiDigit(prev)) &&
              _isAsciiUpper(curr)) ||
          (_isAsciiAlpha(prev) && _isAsciiDigit(curr)) ||
          (_isAsciiDigit(prev) && _isAsciiAlpha(curr)) ||
          (_isAsciiUpper(prev) && _isAsciiUpper(curr) && _isAsciiLower(next));
      if (splitBoundary) {
        final part = word.substring(start, i).toLowerCase();
        tokens.add(part);
        spaced.write(part);
        spaced.write(' ');
        start = i;
      }
    }
    final tail = word.substring(start).toLowerCase();
    tokens.add(tail);
    spaced.write(tail);
    lastWasSpace = false;
    lastWasCjk = false;
  }

  for (final rawRune in raw.runes) {
    final rune = rawRune >= 0xFF01 && rawRune <= 0xFF5E
        ? rawRune - 0xFEE0
        : rawRune == 0x3000
        ? 0x20
        : rawRune;
    if (_isAsciiAlpha(rune) || _isAsciiDigit(rune)) {
      if (lastWasCjk) {
        appendSpace();
      }
      asciiWord.writeCharCode(rune);
    } else if (_isCjkRune(rune)) {
      if (asciiWord.isNotEmpty) {
        flushAsciiWord();
        appendSpace();
      }
      final ch = String.fromCharCode(rune);
      cjk.write(ch);
      spaced.write(ch);
      lastWasSpace = false;
      lastWasCjk = true;
    } else {
      flushAsciiWord();
      appendSpace();
    }
  }
  flushAsciiWord();

  return _NormalizedGroupName(
    normalized: spaced.toString().trim(),
    cjkCompact: cjk.toString(),
    tokens: tokens,
  );
}

int _ruleCountBonus(int count) {
  if (count <= 0) return 0;
  if (count <= 2) return 4;
  if (count <= 9) return 8;
  if (count <= 29) return 14;
  return 20;
}

String? _detectAutoFallbackGroup({
  required _TargetClassifier classifier,
  required List<Map<String, dynamic>> proxyGroupDefs,
  required List<String> proxyNames,
  required List<String> rules,
  String? overrideMatchTarget,
}) {
  final trimmedOverride = overrideMatchTarget?.trim();
  if (trimmedOverride != null &&
      trimmedOverride.isNotEmpty &&
      classifier.isUsableProxyTarget(trimmedOverride) &&
      !classifier.defaultsToDirectLike(trimmedOverride)) {
    return trimmedOverride;
  }

  for (var i = rules.length - 1; i >= 0; i--) {
    final parsed = _parseRawRuleFields(rules[i]);
    if (parsed == null || !parsed.isMatch) continue;
    if (classifier.isUsableProxyTarget(parsed.target) &&
        !classifier.defaultsToDirectLike(parsed.target)) {
      return parsed.target;
    }
    break;
  }

  final ruleCounts = <String, int>{};
  for (final rule in rules) {
    final parsed = _parseRawRuleFields(rule);
    if (parsed == null || parsed.isMatch || parsed.isSubRule) continue;
    if (!classifier.isUsableProxyTarget(parsed.target)) continue;
    ruleCounts[parsed.target] = (ruleCounts[parsed.target] ?? 0) + 1;
  }

  final usableGroups = <(int index, String name, Map<String, dynamic> def)>[];
  final seenGroups = <String>{};
  for (var i = 0; i < proxyGroupDefs.length; i++) {
    final group = proxyGroupDefs[i];
    final name = _trimmedString(group['name']);
    if (name.isEmpty || !seenGroups.add(name)) continue;
    if (classifier.isUsableProxyTarget(name)) {
      usableGroups.add((i, name, group));
    }
  }
  if (usableGroups.isNotEmpty) {
    usableGroups.sort((a, b) {
      final countA = ruleCounts[a.$2] ?? 0;
      final countB = ruleCounts[b.$2] ?? 0;
      final scoreA =
          _scoreGroupCandidate(a.$2, a.$3, classifier) +
          _ruleCountBonus(countA);
      final scoreB =
          _scoreGroupCandidate(b.$2, b.$3, classifier) +
          _ruleCountBonus(countB);
      final scoreCmp = scoreB.compareTo(scoreA);
      if (scoreCmp != 0) return scoreCmp;
      final countCmp = countB.compareTo(countA);
      if (countCmp != 0) return countCmp;
      return a.$1.compareTo(b.$1);
    });
    return usableGroups.first.$2;
  }

  for (final name in proxyNames) {
    if (classifier.isUsableProxyTarget(name)) {
      return name;
    }
  }
  return null;
}

int _scoreGroupCandidate(
  String name,
  Map<String, dynamic>? def,
  _TargetClassifier classifier,
) {
  var score = 0;
  final type = def == null ? '' : _trimmedString(def['type']).toLowerCase();
  if (type == 'select') {
    score += 45;
  } else if (type == 'url-test' ||
      type == 'fallback' ||
      type == 'load-balance') {
    score += 5;
  } else if (type == 'relay') {
    score -= 20;
  } else if (def == null) {
    score -= 15;
  }

  if (def != null) {
    final kind = classifier.classify(name);
    if (classifier.defaultsToDirectLike(name)) {
      score -= 90;
    } else if (kind == _RuleTargetKind.proxy) {
      score += 25;
    } else if (kind == _RuleTargetKind.mixed) {
      score += 10;
    }
    if (classifier.hasDynamicProviders(name) &&
        !classifier.defaultsToDirectLike(name)) {
      score += 10;
    }
    final groupChildren = classifier.countUsableGroupChildren(name);
    if (groupChildren >= 2) {
      score += 12;
    } else if (groupChildren == 1) {
      score += 8;
    }
    final memberCount = classifier.countUsableMembers(name);
    if (memberCount >= 5) {
      score += 8;
    } else if (memberCount >= 2) {
      score += 4;
    }
  }

  final norm = _normalizeGroupName(name);
  final tokens = norm.tokens;
  final cjk = norm.cjkCompact;

  var matchedPrimary = false;
  if (_zhPrimaryExactPhrases.contains(cjk) ||
      _enPrimaryExactStrong.contains(norm.normalized)) {
    score += 75;
    matchedPrimary = true;
  } else if (_enPrimaryExactStandard.contains(norm.normalized)) {
    score += 60;
    matchedPrimary = true;
  } else if (_zhPrimaryExactPhrases.any(cjk.contains)) {
    score += 55;
    matchedPrimary = true;
  }

  if (!matchedPrimary) {
    var hasPrimaryEnToken = false;
    if (tokens.contains('proxies') || tokens.contains('proxy')) {
      score += 35;
      hasPrimaryEnToken = true;
    }
    if (tokens.contains('select') ||
        tokens.contains('selector') ||
        tokens.contains('manual') ||
        tokens.contains('choose') ||
        tokens.contains('switch')) {
      score += 25;
      hasPrimaryEnToken = true;
    }
    if (tokens.contains('main') ||
        tokens.contains('primary') ||
        tokens.contains('default') ||
        tokens.contains('general') ||
        tokens.contains('outbound')) {
      score += 20;
      hasPrimaryEnToken = true;
    }
    if (tokens.contains('node') || tokens.contains('nodes')) {
      score += 15;
      hasPrimaryEnToken = true;
    }
    if (hasPrimaryEnToken && tokens.contains('all')) {
      score += 10;
    }
    if (_zhSecondaryPositive.any(cjk.contains)) {
      score += 28;
    }
    if (_zhPrimaryNounTokens.any(cjk.contains)) {
      score += 18;
    }
    if (_zhForeignTokens.any(cjk.contains)) {
      score += 12;
    }
  }

  final isCatchAll =
      _zhCatchAllTokens.any(cjk.contains) ||
      _enCatchAllExact.contains(norm.normalized) ||
      tokens.any(_enCatchAllTokens.contains);
  if (isCatchAll && !matchedPrimary) {
    score += 25;
  }

  if (_zhHardNegativeTokens.any(cjk.contains) ||
      tokens.any(_enHardNegativeTokens.contains)) {
    score -= 120;
  }
  if (_zhAutoTestTokens.any(cjk.contains) ||
      tokens.any(_enAutoTestTokens.contains)) {
    score -= 25;
  }
  if (_zhSpecialtyTokens.any(cjk.contains) ||
      tokens.any(_enSpecialtyTokens.contains)) {
    score -= 65;
  }
  if (_zhRegionTokens.any(cjk.contains) ||
      tokens.any(_enRegionTokens.contains)) {
    score -= 60;
  }
  return score;
}

class _TargetClassifier {
  final Map<String, Map<String, dynamic>> _groups = {};
  final Set<String> _proxies = {};
  final Map<String, _RuleTargetKind> _cache = {};

  _TargetClassifier({
    required List<Map<String, dynamic>> proxyGroupDefs,
    required List<String> proxyNames,
  }) {
    for (final group in proxyGroupDefs) {
      final name = _trimmedString(group['name']);
      if (name.isNotEmpty) {
        _groups.putIfAbsent(name, () => group);
      }
    }
    for (final name in proxyNames) {
      final trimmed = name.trim();
      if (trimmed.isNotEmpty) {
        _proxies.add(trimmed);
      }
    }
  }

  bool hasDynamicProviders(String name) {
    final group = _groups[name.trim()];
    if (group == null) return false;
    return (group['use'] is List && (group['use'] as List).isNotEmpty) ||
        group['include-all'] == true ||
        group['include-all-proxies'] == true ||
        group['include-all-providers'] == true;
  }

  List<String> _staticMembersOf(Map<String, dynamic> group) {
    if (group['proxies'] is! List) return const [];
    return [
      for (final member in group['proxies'] as List)
        if (member != null && member.toString().trim().isNotEmpty)
          member.toString().trim(),
    ];
  }

  bool defaultsToDirectLike(String target, [Set<String>? visiting]) {
    final trimmed = target.trim();
    if (trimmed.isEmpty) return false;
    final kind = classify(trimmed);
    if (kind == _RuleTargetKind.direct ||
        kind == _RuleTargetKind.reject ||
        kind == _RuleTargetKind.global ||
        kind == _RuleTargetKind.pass ||
        kind == _RuleTargetKind.unknown) {
      return true;
    }
    final group = _groups[trimmed];
    if (group == null) return false;
    final nextVisiting = visiting ?? <String>{};
    if (!nextVisiting.add(trimmed)) return false;
    final staticMembers = _staticMembersOf(group);
    final result =
        staticMembers.isNotEmpty &&
        defaultsToDirectLike(staticMembers.first, nextVisiting);
    nextVisiting.remove(trimmed);
    return result;
  }

  int countUsableMembers(String name) {
    final group = _groups[name.trim()];
    if (group == null) return 0;
    var count = 0;
    for (final member in _staticMembersOf(group)) {
      if (isUsableProxyTarget(member)) {
        count++;
      }
    }
    return count;
  }

  int countUsableGroupChildren(String name) {
    final group = _groups[name.trim()];
    if (group == null) return 0;
    var count = 0;
    for (final member in _staticMembersOf(group)) {
      if (_groups.containsKey(member) && isUsableProxyTarget(member)) {
        count++;
      }
    }
    return count;
  }

  bool isUsableProxyTarget(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return false;
    final upper = trimmed.toUpperCase();
    if (RuleTarget.ruleTargets.contains(upper)) {
      return false;
    }
    if (!_groups.containsKey(trimmed) && !_proxies.contains(trimmed)) {
      return false;
    }
    final kind = classify(trimmed);
    return kind == _RuleTargetKind.proxy || kind == _RuleTargetKind.mixed;
  }

  _RuleTargetKind classify(String target, [Set<String>? visiting]) {
    final trimmed = target.trim();
    if (trimmed.isEmpty) return _RuleTargetKind.unknown;
    final upper = trimmed.toUpperCase();
    switch (upper) {
      case 'DIRECT':
      case 'COMPATIBLE':
        return _RuleTargetKind.direct;
      case 'REJECT':
      case 'REJECT-DROP':
        return _RuleTargetKind.reject;
      case 'PASS':
      case 'PASS-RULE':
        return _RuleTargetKind.pass;
      case 'GLOBAL':
        return _RuleTargetKind.global;
    }
    final cached = _cache[trimmed];
    if (cached != null) return cached;

    final group = _groups[trimmed];
    if (group == null) {
      final kind = _proxies.contains(trimmed)
          ? _RuleTargetKind.proxy
          : _RuleTargetKind.unknown;
      _cache[trimmed] = kind;
      return kind;
    }

    final nextVisiting = visiting ?? <String>{};
    if (!nextVisiting.add(trimmed)) {
      return _RuleTargetKind.proxy;
    }

    final hasProviders = hasDynamicProviders(trimmed);
    final staticMembers = _staticMembersOf(group);

    final _RuleTargetKind result;
    if (hasProviders) {
      var hasStaticDirect = false;
      for (final member in staticMembers) {
        final memberKind = classify(member, nextVisiting);
        if (memberKind == _RuleTargetKind.direct ||
            memberKind == _RuleTargetKind.global ||
            memberKind == _RuleTargetKind.mixed) {
          hasStaticDirect = true;
          break;
        }
      }
      result = hasStaticDirect ? _RuleTargetKind.mixed : _RuleTargetKind.proxy;
    } else if (staticMembers.isEmpty) {
      result = _RuleTargetKind.unknown;
    } else {
      var allDirect = true;
      var allReject = true;
      var hasDirectOrGlobal = false;
      var hasReject = false;
      var hasProxy = false;
      for (final member in staticMembers) {
        final memberKind = classify(member, nextVisiting);
        if (memberKind != _RuleTargetKind.direct) allDirect = false;
        if (memberKind != _RuleTargetKind.reject) allReject = false;
        if (memberKind == _RuleTargetKind.direct ||
            memberKind == _RuleTargetKind.global ||
            memberKind == _RuleTargetKind.mixed) {
          hasDirectOrGlobal = true;
        }
        if (memberKind == _RuleTargetKind.reject) {
          hasReject = true;
        }
        if (memberKind == _RuleTargetKind.proxy ||
            memberKind == _RuleTargetKind.mixed) {
          hasProxy = true;
        }
      }
      if (allDirect) {
        result = _RuleTargetKind.direct;
      } else if (allReject) {
        result = _RuleTargetKind.reject;
      } else if (hasDirectOrGlobal && hasProxy) {
        result = _RuleTargetKind.mixed;
      } else if (hasProxy) {
        result = _RuleTargetKind.proxy;
      } else if (hasDirectOrGlobal) {
        result = _RuleTargetKind.direct;
      } else if (hasReject) {
        result = _RuleTargetKind.reject;
      } else {
        result = _RuleTargetKind.unknown;
      }
    }

    nextVisiting.remove(trimmed);
    _cache[trimmed] = result;
    return result;
  }
}

String _trimmedString(Object? value) => value is String ? value.trim() : '';

String _allocateSubRuleName(String base, Set<String> occupied) {
  if (occupied.add(base)) {
    return base;
  }
  var index = 1;
  while (true) {
    final candidate = '${base}_$index';
    if (occupied.add(candidate)) {
      return candidate;
    }
    index++;
  }
}

bool _hasBalancedParens(String value) {
  var depth = 0;
  for (final codeUnit in value.codeUnits) {
    if (codeUnit == 0x28) {
      depth++;
    } else if (codeUnit == 0x29) {
      depth--;
      if (depth < 0) return false;
    }
  }
  return depth == 0;
}

String _escapeRegexPattern(String input) {
  return input.replaceAllMapped(
    RegExp(r'[.*+?^${}()|[\]\\]'),
    (match) => '\\${match.group(0)}',
  );
}

String _buildProcessMatcherForTopLevel(AppAccessRule rule, String target) {
  final matchType = effectiveAppAccessMatchType(rule);
  final isPath = matchType == AppAccessMatchType.processPath;
  final value = _resolveRuleProcessValue(rule, matchType);
  if (value.isEmpty) {
    return '';
  }
  if (!value.contains(',')) {
    final action = isPath ? 'PROCESS-PATH' : 'PROCESS-NAME';
    return '$action,$value,$target';
  }
  final action = isPath ? 'PROCESS-PATH-REGEX' : 'PROCESS-NAME-REGEX';
  return '$action,^${_escapeRegexPattern(value)}\$,$target';
}

String _buildProcessSubRuleRule(AppAccessRule rule, String subRuleName) {
  final matchType = effectiveAppAccessMatchType(rule);
  final isPath = matchType == AppAccessMatchType.processPath;
  final value = _resolveRuleProcessValue(rule, matchType);
  if (value.isEmpty) {
    return '';
  }
  if (!value.contains(',') && _hasBalancedParens(value)) {
    final action = isPath ? 'PROCESS-PATH' : 'PROCESS-NAME';
    return 'SUB-RULE,($action,$value),$subRuleName';
  }
  // Unbalanced parentheses break mihomo's logic-rule parser, so match them via '.'.
  final safePattern = _escapeRegexPattern(
    value,
  ).replaceAll(r'\(', '.').replaceAll(r'\)', '.');
  final action = isPath ? 'PROCESS-PATH-REGEX' : 'PROCESS-NAME-REGEX';
  return 'SUB-RULE,($action,^$safePattern\$),$subRuleName';
}

BuiltAppAccessRules buildAppAccessControlRules({
  required AppAccessControlConfig config,
  required String platformKey,
  required List<String> effectiveRules,
  required Map<String, List<String>> existingSubRules,
  required List<Map<String, dynamic>> proxyGroupDefs,
  required List<String> proxyNames,
  String? manualGroup,
  String? overrideMatchTarget,
}) {
  final classifier = _TargetClassifier(
    proxyGroupDefs: proxyGroupDefs,
    proxyNames: proxyNames,
  );
  final candidates = listUsableProxyFallbackCandidates(
    proxyGroupDefs: proxyGroupDefs,
    proxyNames: proxyNames,
  );
  final resolution = resolveProxyFallbackGroup(
    proxyGroupDefs: proxyGroupDefs,
    proxyNames: proxyNames,
    rules: effectiveRules,
    manualGroup: manualGroup,
    overrideMatchTarget: overrideMatchTarget,
  );
  final autoFallbackGroup = resolution.source == ProxyFallbackSource.manual
      ? _detectAutoFallbackGroup(
          classifier: classifier,
          proxyGroupDefs: proxyGroupDefs,
          proxyNames: proxyNames,
          rules: effectiveRules,
          overrideMatchTarget: overrideMatchTarget,
        )
      : resolution.group;
  final platformRules = config.rulesFor(platformKey);
  final hasProxyEntries = platformRules.any(
    (item) => item.action == AppAccessAction.proxy,
  );
  if (!config.isEffective || platformRules.isEmpty) {
    return BuiltAppAccessRules(
      prependRules: const [],
      subRules: const {},
      resolution: resolution,
      hasProxyEntries: hasProxyEntries,
      candidates: candidates,
      autoFallbackGroup: autoFallbackGroup,
    );
  }

  final rejectEntries = [
    for (final item in platformRules)
      if (item.action == AppAccessAction.reject) item,
  ];
  final directEntries = [
    for (final item in platformRules)
      if (item.action == AppAccessAction.direct) item,
  ];
  final proxyEntries = [
    for (final item in platformRules)
      if (item.action == AppAccessAction.proxy) item,
  ];

  final prepend = <String>[];
  for (final entry in rejectEntries) {
    final rule = _buildProcessMatcherForTopLevel(
      entry,
      RuleTarget.REJECT.value,
    );
    if (rule.isNotEmpty) prepend.add(rule);
  }
  for (final entry in directEntries) {
    final rule = _buildProcessMatcherForTopLevel(
      entry,
      RuleTarget.DIRECT.value,
    );
    if (rule.isNotEmpty) prepend.add(rule);
  }

  final generatedSubRules = <String, List<String>>{};
  final fallbackProxy = resolution.group;
  if (proxyEntries.isNotEmpty && fallbackProxy != null) {
    final occupiedNames = <String>{...existingSubRules.keys};
    final clonedNameMap = <String, String>{};
    final rootSubRuleName = _allocateSubRuleName(
      defaultForceProxySubRuleName,
      occupiedNames,
    );

    List<String> rewriteRuleList(
      List<String> sourceRules, {
      required bool ensureMatch,
    }) {
      final out = <String>[];
      var hasMatch = false;
      for (final rawRule in sourceRules) {
        final parsed = _parseRawRuleFields(rawRule);
        if (parsed == null) {
          out.add(rawRule);
          continue;
        }
        if (parsed.isMatch) {
          hasMatch = true;
          final kind = classifier.classify(parsed.target);
          final shouldRewrite =
              kind == _RuleTargetKind.direct ||
              kind == _RuleTargetKind.global ||
              kind == _RuleTargetKind.unknown ||
              (classifier.defaultsToDirectLike(parsed.target) &&
                  parsed.target != fallbackProxy);
          out.add(
            shouldRewrite ? parsed.rebuildWithTarget(fallbackProxy) : rawRule,
          );
          continue;
        }
        if (parsed.isSubRule) {
          final originalSubName = parsed.target;
          final originalSubRules = existingSubRules[originalSubName];
          if (originalSubRules != null) {
            var clonedName = clonedNameMap[originalSubName];
            if (clonedName == null) {
              clonedName = _allocateSubRuleName(
                '${rootSubRuleName}__$originalSubName',
                occupiedNames,
              );
              clonedNameMap[originalSubName] = clonedName;
              generatedSubRules[clonedName] = const [];
              generatedSubRules[clonedName] = rewriteRuleList(
                originalSubRules,
                ensureMatch: false,
              );
            }
            out.add(parsed.rebuildWithTarget(clonedName));
          } else {
            out.add(rawRule);
          }
          continue;
        }
        final kind = classifier.classify(parsed.target);
        if (kind == _RuleTargetKind.direct || kind == _RuleTargetKind.global) {
          if (config.keepPrivateDirect &&
              kind == _RuleTargetKind.direct &&
              isPrivateDirectRule(rawRule)) {
            out.add(rawRule);
          } else {
            out.add(parsed.rebuildWithTarget(fallbackProxy));
          }
        } else {
          out.add(rawRule);
        }
      }
      if (ensureMatch && !hasMatch) {
        out.add('MATCH,$fallbackProxy');
      }
      return out;
    }

    generatedSubRules[rootSubRuleName] = rewriteRuleList(
      effectiveRules,
      ensureMatch: true,
    );
    for (final entry in proxyEntries) {
      final rule = _buildProcessSubRuleRule(entry, rootSubRuleName);
      if (rule.isNotEmpty) prepend.add(rule);
    }
  }

  return BuiltAppAccessRules(
    prependRules: prepend,
    subRules: generatedSubRules,
    resolution: resolution,
    hasProxyEntries: hasProxyEntries,
    candidates: candidates,
    autoFallbackGroup: autoFallbackGroup,
  );
}
