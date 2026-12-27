enum EndpointSortOrder {
  countDesc('countDesc'),
  countAsc('countAsc'),
  recentDesc('recentDesc'),
  recentAsc('recentAsc'),
  nameAsc('nameAsc'),
  nameDesc('nameDesc');

  final String wireValue;

  const EndpointSortOrder(this.wireValue);
}

final class EndpointLayoutMetrics {
  final int maxCharsPerLine;
  final double firstLineHeight;
  final double lineAdvance;
  final double bubbleVerticalChrome;
  final double itemGap;
  final double bodyHeight;

  const EndpointLayoutMetrics({
    required this.maxCharsPerLine,
    required this.firstLineHeight,
    required this.lineAdvance,
    required this.bubbleVerticalChrome,
    required this.itemGap,
    required this.bodyHeight,
  });

  bool matchesBucket(EndpointLayoutMetrics other) {
    return maxCharsPerLine == other.maxCharsPerLine &&
        (firstLineHeight - other.firstLineHeight).abs() < 0.1 &&
        (lineAdvance - other.lineAdvance).abs() < 0.1 &&
        (bubbleVerticalChrome - other.bubbleVerticalChrome).abs() < 0.1 &&
        (itemGap - other.itemGap).abs() < 0.1 &&
        (bodyHeight - other.bodyHeight).abs() < 0.5;
  }

  Map<String, Object?> toJson() {
    return {
      'maxCharsPerLine': maxCharsPerLine,
      'firstLineHeight': firstLineHeight,
      'lineAdvance': lineAdvance,
      'bubbleVerticalChrome': bubbleVerticalChrome,
      'itemGap': itemGap,
      'bodyHeight': bodyHeight,
    };
  }
}

final class ProcessEndpointsRequest {
  final String key;
  final String matchType;
  final bool isWindows;
  final String query;
  final EndpointSortOrder sort;
  final int page;
  final int sinceRev;
  final EndpointLayoutMetrics layout;

  const ProcessEndpointsRequest({
    required this.key,
    this.matchType = '',
    this.isWindows = false,
    this.query = '',
    this.sort = EndpointSortOrder.countDesc,
    this.page = 1,
    this.sinceRev = 0,
    required this.layout,
  });

  Map<String, Object?> toJson() {
    return {
      'key': key,
      if (matchType.isNotEmpty) 'matchType': matchType,
      if (isWindows) 'isWindows': true,
      if (query.isNotEmpty) 'query': query,
      'sort': sort.wireValue,
      'page': page,
      if (sinceRev != 0) 'sinceRev': sinceRev,
      'layout': layout.toJson(),
    };
  }
}

final class ProcessEndpointItem {
  final String value;
  final int count;
  final int lastSeenMillis;
  final List<String> lines;
  final bool suffixOnNewLine;

  const ProcessEndpointItem({
    required this.value,
    required this.count,
    this.lastSeenMillis = 0,
    this.lines = const [],
    this.suffixOnNewLine = false,
  });

  String get countSuffix => 'X$count';

  factory ProcessEndpointItem.fromJson(Map<String, Object?> json) {
    final rawLines = json['lines'];
    final lines = <String>[
      if (rawLines is List)
        for (final line in rawLines)
          if (line is String) line,
    ];
    final value = json['value'] as String? ?? '';
    return ProcessEndpointItem(
      value: value,
      count: (json['count'] as num?)?.toInt() ?? 0,
      lastSeenMillis: (json['lastSeenMillis'] as num?)?.toInt() ?? 0,
      lines: lines.isEmpty && value.isNotEmpty ? [value] : lines,
      suffixOnNewLine: json['suffixOnNewLine'] == true,
    );
  }
}

final class ProcessEndpointsSnapshot {
  final int rev;
  final bool unchanged;
  final int page;
  final int totalPages;
  final int ipTotal;
  final int domainTotal;
  final bool hasAnyData;
  final bool ipLimitReached;
  final bool domainLimitReached;
  final List<ProcessEndpointItem> ips;
  final List<ProcessEndpointItem> domains;

  const ProcessEndpointsSnapshot({
    this.rev = 0,
    this.unchanged = false,
    this.page = 1,
    this.totalPages = 1,
    this.ipTotal = 0,
    this.domainTotal = 0,
    this.hasAnyData = false,
    this.ipLimitReached = false,
    this.domainLimitReached = false,
    this.ips = const [],
    this.domains = const [],
  });

  factory ProcessEndpointsSnapshot.fromJson(Map<String, Object?> json) {
    List<ProcessEndpointItem> parseList(Object? raw) {
      if (raw is! List) {
        return const [];
      }
      return [
        for (final item in raw)
          if (item is Map<String, Object?>)
            ProcessEndpointItem.fromJson(item)
          else if (item is Map)
            ProcessEndpointItem.fromJson(Map<String, Object?>.from(item)),
      ];
    }

    final rawTotalPages = (json['totalPages'] as num?)?.toInt() ?? 1;
    final totalPages = rawTotalPages < 1 ? 1 : rawTotalPages;
    final rawPage = (json['page'] as num?)?.toInt() ?? 1;
    final page = rawPage < 1
        ? 1
        : (rawPage > totalPages ? totalPages : rawPage);

    return ProcessEndpointsSnapshot(
      rev: (json['rev'] as num?)?.toInt() ?? 0,
      unchanged: json['unchanged'] == true,
      page: page,
      totalPages: totalPages,
      ipTotal: (json['ipTotal'] as num?)?.toInt() ?? 0,
      domainTotal: (json['domainTotal'] as num?)?.toInt() ?? 0,
      hasAnyData: json['hasAnyData'] == true,
      ipLimitReached: json['ipLimitReached'] == true,
      domainLimitReached: json['domainLimitReached'] == true,
      ips: parseList(json['ips']),
      domains: parseList(json['domains']),
    );
  }
}

final class ResetProcessEndpointsRequest {
  final String key;
  final String matchType;
  final bool isWindows;
  final bool all;

  const ResetProcessEndpointsRequest({
    this.key = '',
    this.matchType = '',
    this.isWindows = false,
    this.all = false,
  });

  const ResetProcessEndpointsRequest.all()
    : key = '',
      matchType = '',
      isWindows = false,
      all = true;

  Map<String, Object?> toJson() {
    if (all) {
      return const {'all': true};
    }
    return {
      'key': key,
      if (matchType.isNotEmpty) 'matchType': matchType,
      if (isWindows) 'isWindows': true,
    };
  }
}
