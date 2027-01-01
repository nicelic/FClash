import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/core/connection_delta.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:rust_api/rust_api.dart';

/// Thin Dart facade over Rust's [ConcordStreamBridge] state machine.
final class ConcordStreamState {
  ConcordStreamState() : _bridge = ConcordStreamBridge.create();

  final ConcordStreamBridge _bridge;

  Map<String, dynamic> _snapshot() =>
      json.decode(_bridge.snapshotJson()) as Map<String, dynamic>;

  Traffic get currentTraffic =>
      _trafficFromJson(_snapshot()['currentTraffic']);

  Traffic get totalTraffic => _trafficFromJson(_snapshot()['totalTraffic']);

  int get connectionCount =>
      (_snapshot()['connectionCount'] as num?)?.toInt() ?? 0;

  List<TrackerInfo> get connections {
    final decoded = json.decode(_bridge.connectionsJson()) as List<dynamic>;
    return [
      for (final item in decoded)
        if (item is Map) _trackerFromConcord(Map<String, Object?>.from(item)),
    ];
  }

  void resetAll() {
    _bridge.resetAll();
  }

  void resetTraffic() {
    _bridge.resetTraffic();
  }

  void applyTrafficBatch(List<Object?> items) {
    if (items.isEmpty) {
      return;
    }
    _bridge.applyTrafficBatchJson(itemsJson: json.encode(items));
  }

  List<TrackerInfo> applyConnectionBatch(
    List<Object?> items, {
    bool resync = false,
  }) {
    final raw = _bridge.applyConnectionBatchJson(
      itemsJson: json.encode(items),
      resync: resync,
      nowMillis: DateTime.now().millisecondsSinceEpoch,
      windowsCi: Platform.isWindows,
      isAndroid: Platform.isAndroid,
    );
    final decoded = json.decode(raw) as Map<String, dynamic>;
    final opened = decoded['newlyOpened'];
    if (opened is! List) {
      return const [];
    }
    return [
      for (final item in opened)
        if (item is Map) _trackerFromConcord(Map<String, Object?>.from(item)),
    ];
  }

  ConnectionsDelta buildDelta(ConnectionsDeltaRequest request) {
    final raw = _bridge.buildDeltaJson(
      requestEpoch: BigInt.from(request.epoch),
      full: request.full,
      release: request.release,
      nowUs: DateTime.now().microsecondsSinceEpoch,
    );
    final decoded = json.decode(raw) as Map<String, dynamic>;
    final addedRaw = decoded['added'];
    final updatedRaw = decoded['updated'];
    final closedRaw = decoded['closed'];
    return ConnectionsDelta(
      epoch: (decoded['epoch'] as num?)?.toInt() ?? 1,
      full: decoded['full'] == true,
      total: (decoded['total'] as num?)?.toInt() ?? 0,
      elapsedUs: (decoded['elapsedUs'] as num?)?.toInt() ?? 0,
      added: [
        if (addedRaw is List)
          for (final item in addedRaw)
            if (item is Map)
              _trackerFromConcord(Map<String, Object?>.from(item)),
      ],
      updates: [
        if (updatedRaw is List)
          for (final item in updatedRaw)
            if (item is Map)
              ConnectionCounterDelta(
                id: item['id']?.toString() ?? '',
                upload: (item['upload'] as num?)?.toInt() ?? 0,
                download: (item['download'] as num?)?.toInt() ?? 0,
              ),
      ],
      closed: [
        if (closedRaw is List)
          for (final item in closedRaw)
            if (item != null) item.toString(),
      ],
    );
  }

  static Traffic _trafficFromJson(Object? raw) {
    if (raw is! Map) {
      return const Traffic();
    }
    return Traffic(
      up: (raw['up'] as num?)?.toInt() ?? 0,
      down: (raw['down'] as num?)?.toInt() ?? 0,
    );
  }

  static DnsMode? _parseDnsMode(String? raw) {
    return switch (raw) {
      'normal' => DnsMode.normal,
      'fake-ip' => DnsMode.fakeIp,
      'redir-host' => DnsMode.redirHost,
      'hosts' => DnsMode.hosts,
      _ => null,
    };
  }

  static List<String> _stringList(Object? value) {
    if (value is! List) {
      return const [];
    }
    return [
      for (final item in value)
        if (item != null) item.toString(),
    ];
  }

  static TrackerInfo _trackerFromConcord(Map<String, Object?> map) {
    final startMs = (map['start'] as num?)?.toInt() ?? 0;
    final rawHost = map['host']?.toString() ?? '';
    final host = rawHost.isNotEmpty
        ? rawHost
        : (map['sniffHost']?.toString() ?? '');
    return TrackerInfo(
      id: map['id']?.toString() ?? '',
      upload: (map['upload'] as num?)?.toInt() ?? 0,
      download: (map['download'] as num?)?.toInt() ?? 0,
      start: DateTime.fromMillisecondsSinceEpoch(startMs),
      chains: _stringList(map['chains']),
      rule: map['rule']?.toString() ?? '',
      rulePayload: map['rulePayload']?.toString() ?? '',
      metadata: Metadata(
        uid: (map['uid'] as num?)?.toInt() ?? 0,
        network: map['network']?.toString() ?? '',
        sourceIP: map['sourceIp']?.toString() ?? '',
        sourcePort: map['sourcePort']?.toString() ?? '',
        destinationIP: map['destinationIp']?.toString() ?? '',
        destinationPort: map['destinationPort']?.toString() ?? '',
        host: host,
        dnsMode: _parseDnsMode(map['dnsMode']?.toString()),
        process: map['process']?.toString() ?? '',
        processPath: map['processPath']?.toString() ?? '',
        remoteDestination: map['remoteDestination']?.toString() ?? '',
        sourceGeoIP: _stringList(map['sourceGeoIp']),
        destinationGeoIP: _stringList(map['destinationGeoIp']),
        sourceIPASN: map['sourceAsn']?.toString() ?? '',
        destinationIPASN: map['destinationAsn']?.toString() ?? '',
        specialRules: map['specialRules']?.toString() ?? '',
        specialProxy: map['specialProxy']?.toString() ?? '',
      ),
    );
  }
}
