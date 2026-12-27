import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/common.dart';

final class ProcessTrafficRequest {
  final int sinceRev;

  const ProcessTrafficRequest({this.sinceRev = 0});

  Map<String, Object?> toJson() {
    return {if (sinceRev != 0) 'sinceRev': sinceRev};
  }
}

final class ProcessTrafficItem {
  final String key;
  final int directUp;
  final int directDown;
  final int proxyUp;
  final int proxyDown;

  const ProcessTrafficItem({
    required this.key,
    this.directUp = 0,
    this.directDown = 0,
    this.proxyUp = 0,
    this.proxyDown = 0,
  });

  static const empty = ProcessTrafficItem(key: '');

  bool get hasDirect => directUp > 0 || directDown > 0;

  bool get hasProxy => proxyUp > 0 || proxyDown > 0;

  bool get hasAny => hasDirect || hasProxy;

  int get total => directUp + directDown + proxyUp + proxyDown;

  ProcessTrafficItem add(ProcessTrafficItem other) {
    return ProcessTrafficItem(
      key: key.isNotEmpty ? key : other.key,
      directUp: directUp + other.directUp,
      directDown: directDown + other.directDown,
      proxyUp: proxyUp + other.proxyUp,
      proxyDown: proxyDown + other.proxyDown,
    );
  }

  factory ProcessTrafficItem.fromJson(Map<String, Object?> json) {
    return ProcessTrafficItem(
      key: json['key'] as String? ?? '',
      directUp: (json['directUp'] as num?)?.toInt() ?? 0,
      directDown: (json['directDown'] as num?)?.toInt() ?? 0,
      proxyUp: (json['proxyUp'] as num?)?.toInt() ?? 0,
      proxyDown: (json['proxyDown'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ProcessTrafficItem &&
            key == other.key &&
            directUp == other.directUp &&
            directDown == other.directDown &&
            proxyUp == other.proxyUp &&
            proxyDown == other.proxyDown;
  }

  @override
  int get hashCode =>
      Object.hash(key, directUp, directDown, proxyUp, proxyDown);
}

final class ProcessTrafficSnapshot {
  final int rev;
  final bool unchanged;
  final int resetDays;
  final int cycleStartMillis;
  final List<ProcessTrafficItem> items;

  const ProcessTrafficSnapshot({
    this.rev = 0,
    this.unchanged = false,
    this.resetDays = 0,
    this.cycleStartMillis = 0,
    this.items = const [],
  });

  factory ProcessTrafficSnapshot.fromJson(Map<String, Object?> json) {
    final rawItems = json['items'];
    final items = <ProcessTrafficItem>[
      if (rawItems is List)
        for (final item in rawItems)
          if (item is Map<String, Object?>)
            ProcessTrafficItem.fromJson(item)
          else if (item is Map)
            ProcessTrafficItem.fromJson(Map<String, Object?>.from(item)),
    ];
    return ProcessTrafficSnapshot(
      rev: (json['rev'] as num?)?.toInt() ?? 0,
      unchanged: json['unchanged'] == true,
      resetDays: (json['resetDays'] as num?)?.toInt() ?? 0,
      cycleStartMillis: (json['cycleStartMillis'] as num?)?.toInt() ?? 0,
      items: items,
    );
  }
}

String formatProcessTrafficBytes(int bytes) {
  return bytes.trafficUsage.show;
}
