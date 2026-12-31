import 'dart:io';

import 'package:fl_clash/core/connection_delta.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:rust_api/rust_api.dart';

final class _TrackedConnection {
  final String id;
  final TrackerInfo info;
  int upload;
  int download;

  _TrackedConnection({
    required this.id,
    required this.info,
    required this.upload,
    required this.download,
  });

  TrackerInfo toTrackerInfo() =>
      info.copyWith(upload: upload, download: download);
}

enum _TrafficKind { ignore, direct, proxy }

final class ConcordStreamState {
  final Map<String, _TrackedConnection> _connections = {};
  final Set<String> _pendingAddedIds = {};
  final Map<String, ConnectionCounterDelta> _pendingUpdates = {};
  final Set<String> _pendingClosedIds = {};
  final Map<String, List<int>> _pendingTrafficByProcess = {};
  final List<Map<String, Object?>> _pendingEndpoints = [];

  int _epoch = 1;
  bool _deltaSessionActive = false;
  int _lastDeltaUs = DateTime.now().microsecondsSinceEpoch;
  Traffic _currentTraffic = const Traffic();
  Traffic _totalTraffic = const Traffic();

  Traffic get currentTraffic => _currentTraffic;

  Traffic get totalTraffic => _totalTraffic;

  int get connectionCount => _connections.length;

  List<TrackerInfo> get connections =>
      _connections.values.map((entry) => entry.toTrackerInfo()).toList();

  void resetAll() {
    _connections.clear();
    _pendingAddedIds.clear();
    _pendingUpdates.clear();
    _pendingClosedIds.clear();
    _pendingTrafficByProcess.clear();
    _pendingEndpoints.clear();
    _deltaSessionActive = false;
    _currentTraffic = const Traffic();
    _totalTraffic = const Traffic();
    _epoch++;
  }

  void resetTraffic() {
    _currentTraffic = const Traffic();
    _totalTraffic = const Traffic();
  }

  void applyTrafficBatch(List<Object?> items) {
    if (items.isEmpty) {
      return;
    }
    final last = items.last;
    if (last is! Map) {
      return;
    }
    final up = (last['up'] as num?)?.toInt() ?? 0;
    final down = (last['down'] as num?)?.toInt() ?? 0;
    final totalUp = (last['totalUp'] as num?)?.toInt() ?? 0;
    final totalDown = (last['totalDown'] as num?)?.toInt() ?? 0;
    _currentTraffic = Traffic(up: up, down: down);
    _totalTraffic = Traffic(up: totalUp, down: totalDown);
  }

  List<TrackerInfo> applyConnectionBatch(
    List<Object?> items, {
    bool resync = false,
  }) {
    final newlyOpened = <TrackerInfo>[];
    // Preserve byte totals across resync to avoid double-counting stats.redb.
    final prevTotals = resync
        ? <String, (int, int)>{
            for (final entry in _connections.entries)
              entry.key: (entry.value.upload, entry.value.download),
          }
        : null;
    if (resync) {
      _connections.clear();
      _pendingAddedIds.clear();
      _pendingUpdates.clear();
      _pendingClosedIds.clear();
      _epoch++;
    }
    final nowMillis = DateTime.now().millisecondsSinceEpoch;
    for (final rawBatch in items) {
      if (rawBatch is! Map) {
        continue;
      }
      final opened = rawBatch['opened'];
      if (opened is List) {
        for (final item in opened) {
          if (item is! Map) {
            continue;
          }
          final map = Map<String, Object?>.from(item);
          final info = _trackerFromConcord(map);
          if (info.id.isEmpty) {
            continue;
          }
          final previous = _connections[info.id];
          final priorTotal = prevTotals?[info.id];
          final knownBefore = previous != null || priorTotal != null;
          _connections[info.id] = _TrackedConnection(
            id: info.id,
            info: info,
            upload: info.upload,
            download: info.download,
          );
          if (!resync && previous == null && map['failure'] == null) {
            newlyOpened.add(info);
          }
          if (_deltaSessionActive && previous == null) {
            _pendingAddedIds.add(info.id);
            _pendingClosedIds.remove(info.id);
          }
          if (!knownBefore && map['failure'] == null) {
            _recordEndpoint(info, nowMillis);
          }
          if (info.upload > 0 || info.download > 0) {
            final prevUp = previous?.upload ?? priorTotal?.$1 ?? 0;
            final prevDown = previous?.download ?? priorTotal?.$2 ?? 0;
            _recordTrafficDelta(
              info,
              info.upload - prevUp,
              info.download - prevDown,
            );
          }
        }
      }
      final counters = rawBatch['counters'];
      if (counters is List) {
        for (final item in counters) {
          if (item is! Map) {
            continue;
          }
          final id = item['id']?.toString() ?? '';
          final entry = _connections[id];
          if (entry == null) {
            continue;
          }
          final nextUp = (item['upload'] as num?)?.toInt() ?? entry.upload;
          final nextDown =
              (item['download'] as num?)?.toInt() ?? entry.download;
          final deltaUp = nextUp - entry.upload;
          final deltaDown = nextDown - entry.download;
          entry.upload = nextUp;
          entry.download = nextDown;
          if (deltaUp != 0 || deltaDown != 0) {
            if (_deltaSessionActive) {
              _pendingUpdates[id] = ConnectionCounterDelta(
                id: id,
                upload: nextUp,
                download: nextDown,
              );
            }
            _recordTrafficDelta(entry.info, deltaUp, deltaDown);
          }
        }
      }
      final closed = rawBatch['closed'];
      if (closed is List) {
        for (final item in closed) {
          final id = item?.toString() ?? '';
          if (id.isEmpty) {
            continue;
          }
          _connections.remove(id);
          final wasPendingAdd = _pendingAddedIds.remove(id);
          _pendingUpdates.remove(id);
          if (_deltaSessionActive && !wasPendingAdd) {
            _pendingClosedIds.add(id);
          }
        }
      }
    }
    _flushStatsToRust(nowMillis);
    return newlyOpened;
  }

  ConnectionsDelta buildDelta(ConnectionsDeltaRequest request) {
    final nowUs = DateTime.now().microsecondsSinceEpoch;
    final elapsedUs = nowUs > _lastDeltaUs ? nowUs - _lastDeltaUs : 0;
    _lastDeltaUs = nowUs;

    if (request.release) {
      _deltaSessionActive = false;
      _pendingAddedIds.clear();
      _pendingUpdates.clear();
      _pendingClosedIds.clear();
      return ConnectionsDelta(epoch: _epoch, total: _connections.length);
    }

    _deltaSessionActive = true;
    if (request.full || request.epoch != _epoch) {
      _pendingAddedIds.clear();
      _pendingUpdates.clear();
      _pendingClosedIds.clear();
      return ConnectionsDelta(
        epoch: _epoch,
        full: true,
        total: _connections.length,
        elapsedUs: elapsedUs,
        added: connections,
      );
    }

    final added = <TrackerInfo>[
      for (final id in _pendingAddedIds)
        if (_connections[id] case final entry?) entry.toTrackerInfo(),
    ];
    final updates = _pendingUpdates.values.toList();
    final closed = _pendingClosedIds.toList();
    _pendingAddedIds.clear();
    _pendingUpdates.clear();
    _pendingClosedIds.clear();
    return ConnectionsDelta(
      epoch: _epoch,
      total: _connections.length,
      elapsedUs: elapsedUs,
      added: added,
      updates: updates,
      closed: closed,
    );
  }

  String _processKey(TrackerInfo info) {
    final process = info.metadata.process.trim();
    final processPath = info.metadata.processPath.trim();
    final raw = Platform.isAndroid
        ? (process.isNotEmpty ? process : processPath)
        : (processPath.isNotEmpty ? processPath : process);
    if (raw.isNotEmpty) {
      return Platform.isWindows ? raw.toLowerCase() : raw;
    }
    if (info.metadata.uid != 0) {
      return 'uid:${info.metadata.uid}';
    }
    return '';
  }

  _TrafficKind _classifyTraffic(TrackerInfo info) {
    if (info.chains.isEmpty) {
      return _TrafficKind.ignore;
    }
    final exit = info.chains.first.toUpperCase();
    if (exit == 'DIRECT') {
      return _TrafficKind.direct;
    }
    if (exit == 'REJECT' || exit == 'REJECT-DROP') {
      return _TrafficKind.ignore;
    }
    return _TrafficKind.proxy;
  }

  void _recordTrafficDelta(TrackerInfo info, int deltaUp, int deltaDown) {
    if (deltaUp <= 0 && deltaDown <= 0) {
      return;
    }
    final kind = _classifyTraffic(info);
    if (kind == _TrafficKind.ignore) {
      return;
    }
    final key = _processKey(info);
    if (key.isEmpty) {
      return;
    }
    final bucket = _pendingTrafficByProcess.putIfAbsent(
      key,
      () => [0, 0, 0, 0],
    );
    if (kind == _TrafficKind.direct) {
      if (deltaUp > 0) bucket[0] += deltaUp;
      if (deltaDown > 0) bucket[1] += deltaDown;
    } else {
      if (deltaUp > 0) bucket[2] += deltaUp;
      if (deltaDown > 0) bucket[3] += deltaDown;
    }
  }

  static String? _parseIpLiteral(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
      trimmed = trimmed.substring(1, trimmed.length - 1);
    }
    final addr = InternetAddress.tryParse(trimmed);
    if (addr == null) {
      return null;
    }
    final bytes = addr.rawAddress;
    if (bytes.every((b) => b == 0)) {
      return null;
    }
    if (addr.type == InternetAddressType.IPv6 &&
        bytes.length == 16 &&
        bytes.take(10).every((b) => b == 0) &&
        bytes[10] == 0xff &&
        bytes[11] == 0xff) {
      return '${bytes[12]}.${bytes[13]}.${bytes[14]}.${bytes[15]}';
    }
    return addr.address;
  }

  void _recordEndpoint(TrackerInfo info, int nowMillis) {
    final key = _processKey(info);
    if (key.isEmpty) {
      return;
    }
    var ip = _parseIpLiteral(info.metadata.destinationIP);
    ip ??= _parseIpLiteral(info.metadata.remoteDestination);
    String? domain;
    final rawHost = info.metadata.host.trim();
    if (rawHost.isNotEmpty) {
      final hostIp = _parseIpLiteral(rawHost);
      if (hostIp != null) {
        ip ??= hostIp;
      } else {
        final normalized = rawHost.endsWith('.')
            ? rawHost.substring(0, rawHost.length - 1).toLowerCase()
            : rawHost.toLowerCase();
        if (normalized.isNotEmpty) {
          domain = normalized;
        }
      }
    }
    if (ip != null) {
      _pendingEndpoints.add({
        'processKey': key,
        'kind': 1,
        'value': ip,
        'countDelta': 1,
        'lastSeenMillis': nowMillis,
      });
    }
    if (domain != null) {
      _pendingEndpoints.add({
        'processKey': key,
        'kind': 2,
        'value': domain,
        'countDelta': 1,
        'lastSeenMillis': nowMillis,
      });
    }
  }

  void _flushStatsToRust(int nowMillis) {
    if (_pendingTrafficByProcess.isEmpty && _pendingEndpoints.isEmpty) {
      return;
    }
    final stats = RustStatsFfi.maybeInstance;
    if (stats == null) {
      _pendingTrafficByProcess.clear();
      _pendingEndpoints.clear();
      return;
    }
    final traffic = [
      for (final entry in _pendingTrafficByProcess.entries)
        {
          'processKey': entry.key,
          'directUp': entry.value[0],
          'directDown': entry.value[1],
          'proxyUp': entry.value[2],
          'proxyDown': entry.value[3],
        },
    ];
    final endpoints = List<Map<String, Object?>>.from(_pendingEndpoints);
    _pendingTrafficByProcess.clear();
    _pendingEndpoints.clear();
    stats.ingestStatsJson({
      'nowMillis': nowMillis,
      'windowsCi': Platform.isWindows,
      'traffic': traffic,
      'endpoints': endpoints,
    });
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
