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
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Keep well below `probeConcurrency` (8) in core/probe.go so dashboard probes
// stay responsive.
const maxConcurrentNodeRegionProbes = 3;
const nodeRegionCacheMaxEntries = 1000;
const nodeRegionSources = [
  'https://www.cloudflare.com/cdn-cgi/trace',
  'https://api.country.is',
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

  Future<LinkedHashMap<String, String>> load() async {
    final result = LinkedHashMap<String, String>();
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
        final value = entry.value;
        if (!entry.key.contains('\u0000') || value is! String) {
          continue;
        }
        final code = normalizeRegionCode(value);
        if (code == null) {
          continue;
        }
        result.remove(entry.key);
        result[entry.key] = code;
      }
      while (result.length > maxEntries) {
        result.remove(result.keys.first);
      }
    } catch (_) {}
    return result;
  }

  Future<void> save(Map<String, String> snapshot) {
    _writeChain = _writeChain.then((_) async {
      try {
        final file = await _cacheFile();
        await file.parent.create(recursive: true);
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(jsonEncode(snapshot));
        await temp.rename(file.path);
      } catch (_) {}
    });
    return _writeChain;
  }
}

final nodeRegionCacheStoreProvider = Provider<NodeRegionCacheStore>(
  (_) => NodeRegionCacheStore(),
);

final nodeRegionProvider =
    NotifierProvider<NodeRegionStore, Map<String, String>>(NodeRegionStore.new);

class NodeRegionStore extends Notifier<Map<String, String>> {
  final TaskPool _pool = TaskPool(maxConcurrentNodeRegionProbes);
  final LinkedHashMap<String, String> _cache = LinkedHashMap<String, String>();
  final Map<String, int> _inFlight = {};
  final Set<int> _removedDuringLoad = {};

  late NodeRegionCacheStore _store;
  Future<void>? _loadFuture;
  bool _loaded = false;
  bool _dirtyState = false;
  bool _dirtyDisk = false;
  Timer? _flushTimer;
  Timer? _persistTimer;
  int _generation = 0;
  int _nextToken = 0;

  @override
  Map<String, String> build() {
    _store = ref.read(nodeRegionCacheStoreProvider);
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
    final merged = LinkedHashMap<String, String>();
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
      merged.remove(entry.key);
      merged[entry.key] = entry.value;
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
      state = Map<String, String>.unmodifiable(_cache);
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
    for (final target in targets) {
      if (target.name.isEmpty || unprobeableProxyTypes.contains(target.type)) {
        continue;
      }
      final key = nodeRegionKey(profileId, target.name);
      if (_inFlight.containsKey(key)) {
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
    try {
      if (!_isCurrentRun(profileId, key, generation, token)) {
        return;
      }
      final code = await _lookupRegion(
        ref.read(coreHandlerProvider),
        proxyName,
      );
      if (code == null || !_isCurrentRun(profileId, key, generation, token)) {
        return;
      }
      _record(key, code);
    } catch (error) {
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
      }
    }
  }

  bool _isCurrentRun(int profileId, String key, int generation, int token) {
    return ref.mounted &&
        generation == _generation &&
        _inFlight[key] == token &&
        profileId == ref.read(currentProfileIdProvider);
  }

  // Request one URL at a time so core/outbound_ip.go never fans out 3 slots
  // per node.
  Future<String?> _lookupRegion(CoreController core, String proxyName) async {
    for (final url in nodeRegionSources) {
      final result = await core.outboundIp(
        OutboundIpParams(
          proxyName: proxyName,
          urls: [url],
          timeout: outboundIpTimeoutDuration.inMilliseconds,
        ),
      );
      if (result == null || result.error == 'timeout') {
        return null;
      }
      if (result.error != null) {
        continue;
      }
      final code = normalizeRegionCode(parseOutboundIp(result)?.countryCode);
      if (code != null) {
        return code;
      }
    }
    return null;
  }

  void _record(String key, String code) {
    final unchanged = _cache[key] == code;
    _cache.remove(key);
    _cache[key] = code;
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
    state = Map<String, String>.unmodifiable(_cache);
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
    unawaited(_store.save(Map<String, String>.of(_cache)));
  }

  void removeProfile(int profileId) {
    if (profileId == ref.read(currentProfileIdProvider)) {
      cancelPending();
    }
    if (!_loaded) {
      _removedDuringLoad.add(profileId);
    }
    final prefix = _profileKeyPrefix(profileId);
    final before = _cache.length;
    _cache.removeWhere((key, _) => key.startsWith(prefix));
    final removed = _cache.length != before;
    if (removed) {
      _dirtyState = false;
      _flushTimer?.cancel();
      _flushTimer = null;
      state = Map<String, String>.unmodifiable(_cache);
    }
    if (removed || !_loaded) {
      _dirtyDisk = true;
      _schedulePersist();
    }
  }
}
