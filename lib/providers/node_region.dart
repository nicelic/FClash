import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/ip_info_cache.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Keep well below `probeConcurrency` (8) in core/probe.go so dashboard probes
// stay responsive.
const maxConcurrentNodeRegionProbes = 3;
const nodeRegionCacheMaxEntries = 1000;
const nodeRegionMaxIps = 20;
const nodeRegionSuccessCooldown = Duration(seconds: 60);
const nodeRegionFailureCooldown = Duration(seconds: 15);
const nodeRegionSecondaryTimeout = Duration(seconds: 3);

const nodeRegionSources = [
  'https://www.cloudflare.com/cdn-cgi/trace',
  'https://api.country.is',
];

const nodeRegionIpv4Sources = [
  'https://1.1.1.1/cdn-cgi/trace',
  'https://api4.ipify.org',
  'https://v4.ident.me',
  'https://ipv4.icanhazip.com',
];

const nodeRegionIpv6Sources = [
  'https://[2606:4700:4700::1111]/cdn-cgi/trace',
  'https://api6.ipify.org',
  'https://v6.ident.me',
  'https://ipv6.icanhazip.com',
];

const _persistDebounce = Duration(seconds: 2);
const _unknownRegionCodes = {'XX', 'ZZ'};
final _alpha2RegionPattern = RegExp(r'^[A-Z]{2}$');

String nodeRegionKey(int profileId, String proxyName) =>
    '$profileId\u0000$proxyName';

String _profileKeyPrefix(int profileId) => '$profileId\u0000';

String? normalizeRegionCode(String? raw) {
  final code = normalizeCountryCode(raw ?? '');
  if (!_alpha2RegionPattern.hasMatch(code) ||
      _unknownRegionCodes.contains(code)) {
    return null;
  }
  return code;
}

List<String> mergeNodeIps(
  Iterable<String> existing,
  Iterable<String> incoming, {
  int maxIps = nodeRegionMaxIps,
}) {
  final seen = <String>{};
  final result = <String>[];
  void add(String raw) {
    if (result.length >= maxIps) {
      return;
    }
    final ip = normalizePublicIp(raw);
    if (ip == null) {
      return;
    }
    final key = canonicalPublicIpKey(ip);
    if (key == null || !seen.add(key)) {
      return;
    }
    result.add(ip);
  }

  for (final ip in incoming) {
    add(ip);
  }
  for (final ip in existing) {
    add(ip);
  }
  return List<String>.unmodifiable(result);
}

class NodeRegionEntry {
  NodeRegionEntry({required this.countryCode, Iterable<String> ips = const []})
    : ips = List<String>.unmodifiable(ips);

  final String countryCode;
  final List<String> ips;

  @override
  bool operator ==(Object other) =>
      other is NodeRegionEntry &&
      other.countryCode == countryCode &&
      listEquals(other.ips, ips);

  @override
  int get hashCode => Object.hash(countryCode, Object.hashAll(ips));
}

typedef _ParsedProbe = ({String? ip, String? countryCode});

enum _IpFamily { any, v4, v6 }

bool _matchesFamily(String ip, _IpFamily family) {
  if (family == _IpFamily.any) {
    return true;
  }
  final address = InternetAddress.tryParse(ip);
  if (address == null) {
    return false;
  }
  final raw = address.rawAddress;
  final isV4Mapped =
      raw.length == 16 &&
      raw.take(10).every((byte) => byte == 0) &&
      raw[10] == 0xff &&
      raw[11] == 0xff;
  final isV4 = address.type == InternetAddressType.IPv4 || isV4Mapped;
  return family == _IpFamily.v4 ? isV4 : !isV4;
}

_ParsedProbe? _parseNodeProbeResult(
  OutboundIpResult? result,
  _IpFamily family,
) {
  if (result == null || result.error != null || result.body.isEmpty) {
    return null;
  }
  final body = result.body.trim();
  if (body.isEmpty) {
    return null;
  }
  final url = result.url;
  String? ip;
  String? code;
  if (url.endsWith('/cdn-cgi/trace')) {
    try {
      final info = IpInfo.fromCloudflareTrace(body);
      ip = normalizePublicIp(info.ip);
      code = normalizeRegionCode(info.countryCode);
    } on FormatException {
      return null;
    }
  } else if (url == 'https://api.country.is') {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final rawIp = decoded['ip'];
        final rawCountry = decoded['country'];
        ip = rawIp is String ? normalizePublicIp(rawIp) : null;
        code = rawCountry is String ? normalizeRegionCode(rawCountry) : null;
      }
    } on FormatException {
      return null;
    }
  } else {
    ip = normalizePublicIp(body);
  }
  if (ip != null && !_matchesFamily(ip, family)) {
    ip = null;
  }
  if (ip == null && code == null) {
    return null;
  }
  return (ip: ip, countryCode: code);
}

NodeRegionEntry? _decodeCacheEntry(Object? raw) {
  if (raw is String) {
    final code = normalizeRegionCode(raw);
    return code == null ? null : NodeRegionEntry(countryCode: code);
  }
  if (raw is Map<String, dynamic>) {
    final rawCode = raw['code'];
    if (rawCode is! String) {
      return null;
    }
    final code = normalizeRegionCode(rawCode);
    if (code == null) {
      return null;
    }
    final rawIps = raw['ips'];
    final ips = rawIps is List
        ? mergeNodeIps(const [], rawIps.whereType<String>())
        : const <String>[];
    return NodeRegionEntry(countryCode: code, ips: ips);
  }
  return null;
}

class NodeRegionCacheStore {
  NodeRegionCacheStore({
    Future<Directory> Function()? directoryLoader,
    this.maxEntries = nodeRegionCacheMaxEntries,
  }) : _directoryLoader = directoryLoader ?? (() => AppPath().cacheDir.future);

  static const _fileName = 'node_region_cache.json';

  final Future<Directory> Function() _directoryLoader;
  final int maxEntries;
  Future<void> _writeChain = Future.value();

  Future<File> _cacheFile() async {
    final dir = await _directoryLoader();
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  Future<Map<String, NodeRegionEntry>> load() async {
    final result = <String, NodeRegionEntry>{};
    try {
      final file = await _cacheFile();
      if (!await file.exists()) {
        return result;
      }
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) {
        return result;
      }
      for (final entry in decoded.entries) {
        if (!entry.key.contains('\u0000')) {
          continue;
        }
        final parsed = _decodeCacheEntry(entry.value);
        if (parsed == null) {
          continue;
        }
        result.remove(entry.key);
        result[entry.key] = parsed;
      }
      while (result.length > maxEntries) {
        result.remove(result.keys.first);
      }
    } catch (error) {
      commonPrint.log(
        'NodeRegionCacheStore load failed: $error',
        logLevel: LogLevel.debug,
      );
    }
    return result;
  }

  Future<void> save(Map<String, NodeRegionEntry> snapshot) {
    final payload = <String, Object>{
      for (final entry in snapshot.entries)
        entry.key: {
          'code': entry.value.countryCode,
          if (entry.value.ips.isNotEmpty) 'ips': entry.value.ips,
        },
    };
    _writeChain = _writeChain.then((_) async {
      try {
        final file = await _cacheFile();
        await file.parent.create(recursive: true);
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(jsonEncode(payload));
        await temp.rename(file.path);
      } catch (error) {
        commonPrint.log(
          'NodeRegionCacheStore save failed: $error',
          logLevel: LogLevel.debug,
        );
      }
    });
    return _writeChain;
  }
}

final nodeRegionClockProvider = Provider<DateTime Function()>(
  (_) => DateTime.now,
);

final nodeRegionCacheStoreProvider = Provider<NodeRegionCacheStore>(
  (_) => NodeRegionCacheStore(),
);

final nodeRegionProvider =
    NotifierProvider<NodeRegionStore, Map<String, NodeRegionEntry>>(
      NodeRegionStore.new,
    );

class NodeRegionStore extends Notifier<Map<String, NodeRegionEntry>> {
  final TaskPool _pool = TaskPool(maxConcurrentNodeRegionProbes);
  final LinkedHashMap<String, NodeRegionEntry> _cache =
      LinkedHashMap<String, NodeRegionEntry>();
  final Map<String, int> _inFlight = {};
  final Map<String, DateTime> _cooldownUntil = {};
  final Set<int> _removedDuringLoad = {};

  late NodeRegionCacheStore _store;
  late DateTime Function() _now;
  Future<void>? _loadFuture;
  bool _loaded = false;
  bool _dirtyState = false;
  bool _dirtyDisk = false;
  Timer? _flushTimer;
  Timer? _persistTimer;
  int _generation = 0;
  int _nextToken = 0;

  @override
  Map<String, NodeRegionEntry> build() {
    _store = ref.read(nodeRegionCacheStoreProvider);
    _now = ref.read(nodeRegionClockProvider);
    ref.onDispose(_disposeTimers);
    ref.listen(coreStatusProvider, (_, next) {
      if (next != CoreStatus.connected) {
        cancelPending();
      }
    });
    ref.listen(currentProfileIdProvider, (prev, next) {
      if (prev != next) {
        cancelPending();
      }
    });
    ref.listen(initProvider, (_, initialized) {
      if (initialized) {
        unawaited(_ensureLoaded());
      }
    });
    if (ref.read(initProvider)) {
      unawaited(_ensureLoaded());
    }
    return const {};
  }

  void _disposeTimers() {
    _generation++;
    _inFlight.clear();
    _cooldownUntil.clear();
    _flushTimer?.cancel();
    _flushTimer = null;
    _persistTimer?.cancel();
    _persistTimer = null;
  }

  void cancelPending() {
    _generation++;
    _inFlight.clear();
  }

  Future<void> _ensureLoaded() {
    return _loadFuture ??= _readFromDisk();
  }

  Future<void> _readFromDisk() async {
    final diskEntries = await _store.load();
    if (!ref.mounted) {
      return;
    }
    final merged = <String, NodeRegionEntry>{};
    final removedPrefixes = [
      for (final id in _removedDuringLoad) _profileKeyPrefix(id),
    ];
    for (final entry in diskEntries.entries) {
      if (removedPrefixes.any(entry.key.startsWith)) {
        continue;
      }
      merged[entry.key] = entry.value;
    }
    for (final entry in _cache.entries) {
      final previous = merged.remove(entry.key);
      merged[entry.key] = NodeRegionEntry(
        countryCode: entry.value.countryCode,
        ips: previous == null
            ? entry.value.ips
            : mergeNodeIps(previous.ips, entry.value.ips),
      );
    }
    while (merged.length > _store.maxEntries) {
      merged.remove(merged.keys.first);
    }
    _cache
      ..clear()
      ..addAll(merged);
    final shouldPersist = _dirtyDisk || _removedDuringLoad.isNotEmpty;
    _loaded = true;
    _removedDuringLoad.clear();
    if (!mapEquals(_cache, state)) {
      state = Map<String, NodeRegionEntry>.unmodifiable(_cache);
    }
    if (shouldPersist) {
      _schedulePersist();
    }
  }

  void enqueue({
    required int profileId,
    required Iterable<({String name, String type})> targets,
  }) {
    if (!ref.mounted || profileId != ref.read(currentProfileIdProvider)) {
      return;
    }
    if (ref.read(initProvider)) {
      unawaited(_ensureLoaded());
    }
    final gen = _generation;
    final now = _now();
    for (final target in targets) {
      if (target.name.isEmpty || unprobeableProxyTypes.contains(target.type)) {
        continue;
      }
      final key = nodeRegionKey(profileId, target.name);
      if (_inFlight.containsKey(key)) {
        continue;
      }
      final cooldownUntil = _cooldownUntil[key];
      if (cooldownUntil != null && now.isBefore(cooldownUntil)) {
        continue;
      }
      final token = ++_nextToken;
      _inFlight[key] = token;
      unawaited(
        _pool.run(
          () => _runProbe(
            profileId: profileId,
            proxyName: target.name,
            key: key,
            generation: gen,
            token: token,
          ),
        ),
      );
    }
  }

  Future<void> _runProbe({
    required int profileId,
    required String proxyName,
    required String key,
    required int generation,
    required int token,
  }) async {
    var succeeded = false;
    var aborted = false;
    try {
      if (!_isCurrentRun(profileId, key, generation, token)) {
        aborted = true;
        return;
      }
      final core = ref.read(coreHandlerProvider);
      String? code;
      final discoveredIps = <String>[];

      void recordPartial(String? nextCode, String? nextIp) {
        if (!_isCurrentRun(profileId, key, generation, token)) {
          return;
        }
        if (nextCode != null) {
          code ??= nextCode;
        }
        if (nextIp != null) {
          discoveredIps.add(nextIp);
        }
        final effectiveCode = code ?? _cache[key]?.countryCode;
        if (effectiveCode == null) {
          return;
        }
        succeeded = true;
        _record(key, code: effectiveCode, incomingIps: discoveredIps);
      }

      final v4 = await _probeFamily(
        core: core,
        proxyName: proxyName,
        urls: nodeRegionIpv4Sources,
        family: _IpFamily.v4,
        timeout: outboundIpTimeoutDuration,
      );
      if (!_isCurrentRun(profileId, key, generation, token)) {
        aborted = true;
        return;
      }
      if (v4 != null) {
        recordPartial(v4.countryCode, v4.ip);
      }

      final v6 = await _probeFamily(
        core: core,
        proxyName: proxyName,
        urls: nodeRegionIpv6Sources,
        family: _IpFamily.v6,
        timeout: nodeRegionSecondaryTimeout,
      );
      if (!_isCurrentRun(profileId, key, generation, token)) {
        aborted = true;
        return;
      }
      if (v6 != null) {
        recordPartial(v6.countryCode, v6.ip);
      }

      if (code == null) {
        final geo = await _probeFamily(
          core: core,
          proxyName: proxyName,
          urls: nodeRegionSources,
          family: _IpFamily.any,
          timeout: outboundIpTimeoutDuration,
        );
        if (!_isCurrentRun(profileId, key, generation, token)) {
          aborted = true;
          return;
        }
        if (geo != null) {
          recordPartial(geo.countryCode, geo.ip);
        }
      }
    } catch (error) {
      aborted = true;
      if (error is CoreMethodException && error.isCoreUnavailable) {
        cancelPending();
      }
      commonPrint.log(
        'Region probe failed for $proxyName: $error',
        logLevel: coreFailureLogLevel(error),
      );
    } finally {
      if (_inFlight[key] == token) {
        _inFlight.remove(key);
        if (!aborted && ref.mounted && generation == _generation) {
          final cooldown = succeeded
              ? nodeRegionSuccessCooldown
              : nodeRegionFailureCooldown;
          _cooldownUntil[key] = _now().add(cooldown);
        }
      }
    }
  }

  bool _isCurrentRun(int profileId, String key, int generation, int token) {
    return ref.mounted &&
        generation == _generation &&
        _inFlight[key] == token &&
        profileId == ref.read(currentProfileIdProvider);
  }

  // Request one URL at a time so core/outbound_ip.go never races multiple
  // slots per node.
  Future<_ParsedProbe?> _probeFamily({
    required CoreController core,
    required String proxyName,
    required List<String> urls,
    required _IpFamily family,
    required Duration timeout,
  }) async {
    for (final url in urls) {
      final result = await core.outboundIp(
        OutboundIpParams(
          proxyName: proxyName,
          urls: [url],
          timeout: timeout.inMilliseconds,
        ),
      );
      if (result == null || result.error == 'timeout') {
        return null;
      }
      if (result.error != null) {
        continue;
      }
      final parsed = _parseNodeProbeResult(result, family);
      if (parsed != null) {
        return parsed;
      }
    }
    return null;
  }

  void _record(
    String key, {
    required String code,
    required List<String> incomingIps,
  }) {
    final previous = _cache[key];
    final nextIps = mergeNodeIps(previous?.ips ?? const [], incomingIps);
    final next = NodeRegionEntry(countryCode: code, ips: nextIps);
    final unchanged = previous == next;
    _cache.remove(key);
    _cache[key] = next;
    if (unchanged) {
      return;
    }
    while (_cache.length > _store.maxEntries) {
      _cache.remove(_cache.keys.first);
    }
    _dirtyState = true;
    _dirtyDisk = true;
    _scheduleFlush();
    _schedulePersist();
  }

  void _scheduleFlush() {
    _flushTimer ??= Timer(renderThrottleDuration, _flushState);
  }

  void _flushState() {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (!ref.mounted || !_dirtyState) {
      return;
    }
    _dirtyState = false;
    state = Map<String, NodeRegionEntry>.unmodifiable(_cache);
  }

  void _schedulePersist() {
    _persistTimer?.cancel();
    _persistTimer = Timer(_persistDebounce, _persistNow);
  }

  void _persistNow() {
    _persistTimer?.cancel();
    _persistTimer = null;
    if (!ref.mounted || !_dirtyDisk) {
      return;
    }
    if (!_loaded) {
      if (!ref.read(initProvider)) {
        return;
      }
      unawaited(
        _ensureLoaded().then((_) {
          if (ref.mounted) {
            _schedulePersist();
          }
        }),
      );
      return;
    }
    _dirtyDisk = false;
    unawaited(_store.save(Map<String, NodeRegionEntry>.of(_cache)));
  }

  void removeProfile(int profileId) {
    if (profileId == ref.read(currentProfileIdProvider)) {
      cancelPending();
    }
    if (!_loaded) {
      _removedDuringLoad.add(profileId);
    }
    final prefix = _profileKeyPrefix(profileId);
    _cooldownUntil.removeWhere((key, _) => key.startsWith(prefix));
    final before = _cache.length;
    _cache.removeWhere((key, _) => key.startsWith(prefix));
    final removed = _cache.length != before;
    if (removed) {
      _dirtyState = false;
      _flushTimer?.cancel();
      _flushTimer = null;
      state = Map<String, NodeRegionEntry>.unmodifiable(_cache);
    }
    if (removed || !_loaded) {
      _dirtyDisk = true;
      _schedulePersist();
    }
  }
}
