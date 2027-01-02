import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/connection_delta.dart';
import 'package:fl_clash/core/event.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'concord_path_diagnostics.dart';
import 'concord_rpc_client.dart';
import 'concord_stream_state.dart';

typedef ConcordProfileConfigReader =
    Future<Map<String, dynamic>> Function(String path);

const _defaultCredit = 4;

abstract class ConcordCoreAdapter extends CoreHandlerInterface {
  @visibleForTesting
  ConcordProfileConfigReader? profileConfigReader;

  final ConcordStreamState _streamState = ConcordStreamState();
  final Map<String, String> _currentPicks = {};

  ConcordRpcClient? _client;
  ConcordStreamSubscription? _eventsSub;
  ConcordStreamSubscription? _trafficSub;
  ConcordStreamSubscription? _connSub;
  ConcordStreamSubscription? _logSub;
  ConcordStreamSubscription? _routeSub;

  int _eventsWatchGen = 0;
  int _trafficWatchGen = 0;
  int _connWatchGen = 0;
  int _logWatchGen = 0;
  int _routeWatchGen = 0;

  bool _initialized = false;
  bool _hostActive = true;
  bool _requestsStreamEnabled = false;
  int _totalSeenRequests = 0;
  bool _logWanted = false;
  bool _routeWanted = false;
  int _lastStateSeq = 0;
  int _lastCoreEpoch = 0;
  int _lastPicksVersion = 0;
  String? _lastAppliedInterfaceName;
  Map<String, Object?>? _lastAppliedTunExtras;
  String _lastExternalController = '';
  String _lastSecret = '';
  String _lastTestUrl = '';
  bool _lastSkipCertVerify = false;

  ConcordRpcClient? get client => _client;

  void attachClient(ConcordRpcClient next) {
    _client = next;
    _initialized = false;
    _clearSubscriptionsState();
    _streamState.resetAll();
  }

  void detachClient() {
    _client = null;
    _initialized = false;
    _clearSubscriptionsState();
    _streamState.resetAll();
  }

  void _clearSubscriptionsState() {
    _eventsSub = null;
    _trafficSub = null;
    _connSub = null;
    _logSub = null;
    _routeSub = null;
    _eventsWatchGen++;
    _trafficWatchGen++;
    _connWatchGen++;
    _logWatchGen++;
    _routeWatchGen++;
    _lastStateSeq = 0;
    _lastCoreEpoch = 0;
    _lastPicksVersion = 0;
    _currentPicks.clear();
    _lastAppliedInterfaceName = null;
    _lastAppliedTunExtras = null;
    _lastExternalController = '';
    _lastSecret = '';
    _lastTestUrl = '';
    _lastSkipCertVerify = false;
  }

  ConcordRpcClient _requireClient() {
    final active = _client;
    if (active == null || active.isClosed) {
      throw const CoreMethodException(
        code: 'transport_disconnected',
        message: 'Concord core is not connected',
      );
    }
    return active;
  }

  void _requireInitialized() {
    _requireClient();
    if (!_initialized) {
      throw const CoreMethodException(
        code: 'core_not_initialized',
        message: 'Concord core is not initialized yet',
      );
    }
  }

  Future<CoreMethodException> _diagnosePermissionException(
    String path,
    String rawMessage, {
    String? homeDirOverride,
  }) async {
    final diagnosedPath = extractConcordOpenErrorPath(rawMessage) ?? path;
    final homeDir =
        homeDirOverride ??
        (AppPath.isInitialized ? await appPath.homeDirPath : null);
    final diagnosis = await diagnoseConcordPathAccess(
      diagnosedPath,
      homeDirPath: homeDir,
    );
    final summary = diagnosis.technicalSummary(rawMessage);
    commonPrint.log('[concord] $summary', logLevel: LogLevel.error);
    return CoreMethodException(
      code: diagnosis.errorCode,
      message: summary,
      details: <String, Object?>{
        'path': diagnosedPath,
        'homeDir': ?homeDir,
        'linkPath': ?diagnosis.linkPath,
        'rawMessage': rawMessage,
      },
    );
  }

  Future<void> _performHandshake(ConcordRpcClient rpc) async {
    await rpc.call<Object?>('core.hello', {
      'protocol': {'min': 1, 'max': 1},
      'client': {'name': 'flclash', 'version': concordVersion},
    });
  }

  Future<void> _startCoreStreams(ConcordRpcClient rpc) async {
    await _ensureEventsWatch(rpc);
    await _syncGeneralState(rpc);
    await _ensureTrafficWatch(rpc);
    await _ensureConnectionWatch(rpc, withCounters: _hostActive);
    if (_logWanted) {
      await _ensureLogWatch(rpc);
    }
    if (_routeWanted) {
      await _ensureRouteWatch(rpc);
    }
  }

  bool _canResubscribe(ConcordRpcClient rpc) =>
      identical(_client, rpc) && !rpc.isClosed && _initialized;

  void _logDropped(String stream, ConcordStreamBatch batch, int gen, int cur) {
    if (batch.dropped > 0 && gen == cur) {
      commonPrint.log(
        'Concord $stream dropped ${batch.dropped} event(s)',
        logLevel: LogLevel.warning,
      );
    }
  }

  Future<void> _ensureEventsWatch(ConcordRpcClient rpc) async {
    if (_eventsSub != null) {
      return;
    }
    final gen = ++_eventsWatchGen;
    final sub = await rpc.subscribe(
      'events.watch',
      {'delays': true, 'state': true, 'credit': _defaultCredit},
      (batch) {
        _logDropped('events.watch', batch, gen, _eventsWatchGen);
        if (batch.resync) {
          if (gen != _eventsWatchGen || !_canResubscribe(rpc)) {
            return;
          }
          _eventsSub = null;
          unawaited(() async {
            try {
              await _ensureEventsWatch(rpc);
              if (_canResubscribe(rpc)) {
                await _syncGeneralState(
                  rpc,
                  emitRouteChanged: _routeSub != null,
                );
              }
            } catch (error) {
              commonPrint.log(
                'Concord events.watch resubscribe failed: $error',
                logLevel: coreFailureLogLevel(error),
              );
            }
          }());
          return;
        }
        _handleEventsBatch(batch.data);
        if (gen == _eventsWatchGen) {
          rpc.sendCredit(batch.sub, 1);
        }
      },
    );
    if (gen != _eventsWatchGen || !identical(_client, rpc)) {
      sub.cancel();
      return;
    }
    _eventsSub = sub;
  }

  Future<void> _ensureTrafficWatch(ConcordRpcClient rpc) async {
    if (_trafficSub != null) {
      return;
    }
    final gen = ++_trafficWatchGen;
    final sub = await rpc.subscribe(
      'traffic.watch',
      {'intervalMs': 1000, 'credit': _defaultCredit},
      (batch) {
        _logDropped('traffic.watch', batch, gen, _trafficWatchGen);
        if (batch.resync) {
          if (gen != _trafficWatchGen || !_canResubscribe(rpc)) {
            return;
          }
          _trafficSub = null;
          unawaited(
            _ensureTrafficWatch(rpc).catchError((Object error) {
              commonPrint.log(
                'Concord traffic.watch resubscribe failed: $error',
                logLevel: coreFailureLogLevel(error),
              );
            }),
          );
          return;
        }
        _streamState.applyTrafficBatch(batch.data);
        if (gen == _trafficWatchGen) {
          rpc.sendCredit(batch.sub, 1);
        }
      },
      onSnapshot: (snapshot) {
        if (gen == _trafficWatchGen && snapshot is Map) {
          _streamState.applyTrafficBatch([snapshot]);
        }
      },
    );
    if (gen != _trafficWatchGen || !identical(_client, rpc)) {
      sub.cancel();
      return;
    }
    _trafficSub = sub;
  }

  Future<void> _ensureConnectionWatch(
    ConcordRpcClient rpc, {
    required bool withCounters,
  }) async {
    final gen = ++_connWatchGen;
    _connSub?.cancel();
    _connSub = null;
    final sub = await rpc.subscribe(
      'connection.watch',
      {'counters': withCounters, 'credit': _defaultCredit},
      (batch) {
        _logDropped('connection.watch', batch, gen, _connWatchGen);
        if (batch.resync) {
          if (gen != _connWatchGen || !_canResubscribe(rpc)) {
            return;
          }
          _connSub = null;
          unawaited(
            _ensureConnectionWatch(rpc, withCounters: _hostActive).catchError((
              Object error,
            ) {
              commonPrint.log(
                'Concord connection.watch resubscribe failed: $error',
                logLevel: coreFailureLogLevel(error),
              );
            }),
          );
          return;
        }
        final newlyOpened = _streamState.applyConnectionBatch(
          batch.data,
          resync: false,
        );
        if (newlyOpened.isNotEmpty) {
          _totalSeenRequests += newlyOpened.length;
          if (_requestsStreamEnabled) {
            coreEventManager.sendEvents([
              for (final info in newlyOpened)
                CoreEvent(
                  type: CoreEventType.request,
                  data: <String, dynamic>{
                    ...info.toJson(),
                    'metadata': info.metadata.toJson(),
                  },
                ),
            ]);
          }
        }
        if (gen == _connWatchGen) {
          rpc.sendCredit(batch.sub, 1);
        }
      },
      onSnapshot: (snapshot) {
        if (gen != _connWatchGen) {
          return;
        }
        final connections = snapshot is Map ? snapshot['connections'] : null;
        _streamState.applyConnectionBatch(
          connections is List
              ? [
                  {'opened': connections},
                ]
              : const [],
          resync: true,
        );
      },
    );
    if (gen != _connWatchGen || !identical(_client, rpc)) {
      sub.cancel();
      return;
    }
    _connSub = sub;
  }

  Future<void> _ensureLogWatch(ConcordRpcClient rpc) async {
    if (_logSub != null) {
      return;
    }
    final gen = ++_logWatchGen;
    final sub = await rpc.subscribe(
      'log.watch',
      {'ignoreLogLevel': true, 'credit': _defaultCredit},
      (batch) {
        _logDropped('log.watch', batch, gen, _logWatchGen);
        if (batch.resync) {
          if (gen != _logWatchGen || !_logWanted || !_canResubscribe(rpc)) {
            return;
          }
          _logSub = null;
          unawaited(
            _ensureLogWatch(rpc).catchError((Object error) {
              commonPrint.log(
                'Concord log.watch resubscribe failed: $error',
                logLevel: coreFailureLogLevel(error),
              );
            }),
          );
          return;
        }
        final events = <CoreEvent>[];
        for (final item in batch.data) {
          if (item is! Map) {
            continue;
          }
          events.add(
            CoreEvent(
              type: CoreEventType.log,
              data: <String, dynamic>{
                'LogLevel': item['level']?.toString() ?? 'info',
                'Payload': item['text']?.toString() ?? '',
              },
            ),
          );
        }
        if (events.isNotEmpty) {
          coreEventManager.sendEvents(events);
        }
        if (gen == _logWatchGen) {
          rpc.sendCredit(batch.sub, 1);
        }
      },
    );
    if (gen != _logWatchGen || !_logWanted || !identical(_client, rpc)) {
      sub.cancel();
      return;
    }
    _logSub = sub;
  }

  Future<void> _ensureRouteWatch(ConcordRpcClient rpc) async {
    if (_routeSub != null) {
      return;
    }
    final gen = ++_routeWatchGen;
    final sub = await rpc.subscribe(
      'route.watch',
      {'credit': _defaultCredit},
      (batch) {
        _logDropped('route.watch', batch, gen, _routeWatchGen);
        if (batch.resync) {
          if (gen != _routeWatchGen || !_routeWanted || !_canResubscribe(rpc)) {
            return;
          }
          _routeSub = null;
          unawaited(
            _ensureRouteWatch(rpc).catchError((Object error) {
              commonPrint.log(
                'Concord route.watch resubscribe failed: $error',
                logLevel: coreFailureLogLevel(error),
              );
            }),
          );
          return;
        }
        for (final item in batch.data) {
          if (item is! Map) {
            continue;
          }
          _lastCoreEpoch = (item['epoch'] as num?)?.toInt() ?? _lastCoreEpoch;
          _lastPicksVersion =
              (item['version'] as num?)?.toInt() ?? _lastPicksVersion;
          coreEventManager.sendEvent(
            CoreEvent(
              type: CoreEventType.routeChanged,
              data: _currentRouteSnapshot().toJson(),
            ),
          );
        }
        if (gen == _routeWatchGen) {
          rpc.sendCredit(batch.sub, 1);
        }
      },
      onSnapshot: (snapshot) {
        if (gen == _routeWatchGen && snapshot is Map) {
          _lastCoreEpoch =
              (snapshot['epoch'] as num?)?.toInt() ?? _lastCoreEpoch;
          _lastPicksVersion =
              (snapshot['version'] as num?)?.toInt() ?? _lastPicksVersion;
        }
      },
    );
    if (gen != _routeWatchGen || !_routeWanted || !identical(_client, rpc)) {
      sub.cancel();
      return;
    }
    _routeSub = sub;
  }

  Future<void> _syncGeneralState(
    ConcordRpcClient rpc, {
    bool emitRouteChanged = false,
  }) async {
    try {
      final result = await rpc.call<Object?>('config.general');
      if (result is! Map) {
        return;
      }
      final seq = (result['seq'] as num?)?.toInt() ?? 0;
      if (seq < _lastStateSeq) {
        return;
      }
      if (seq > _lastStateSeq) {
        _lastStateSeq = seq;
      }
      if (result['fellBack'] == true) {
        return;
      }
      final selections = result['selections'];
      if (selections is Map) {
        _currentPicks
          ..clear()
          ..addAll({
            for (final entry in selections.entries)
              if (entry.key != null && entry.value != null)
                entry.key.toString(): entry.value.toString(),
          });
        if (emitRouteChanged) {
          coreEventManager.sendEvent(
            CoreEvent(
              type: CoreEventType.routeChanged,
              data: _currentRouteSnapshot().toJson(),
            ),
          );
        }
      }
    } catch (error) {
      commonPrint.log(
        'Concord config.general sync failed: $error',
        logLevel: LogLevel.debug,
      );
    }
  }

  void _handleEventsBatch(List<Object?> items) {
    final events = <CoreEvent>[];
    for (final raw in items) {
      if (raw is! Map) {
        continue;
      }
      final type = raw['type']?.toString() ?? '';
      switch (type) {
        case 'delay':
          events.add(
            CoreEvent(
              type: CoreEventType.delay,
              data: <String, dynamic>{
                'name': raw['name']?.toString() ?? '',
                'url': raw['url']?.toString() ?? '',
                'value': _normalizeDelay(raw['value']),
              },
            ),
          );
        case 'dialerLoop':
          final name = raw['name']?.toString() ?? '';
          if (name.isNotEmpty) {
            events.add(CoreEvent(type: CoreEventType.dialerLoop, data: name));
          }
        case 'resourceUpdate':
          final kind = raw['kind']?.toString() ?? '';
          final name = raw['name']?.toString() ?? '';
          final phase = raw['phase']?.toString() ?? '';
          final error = raw['error']?.toString() ?? '';
          if (kind == 'geo') {
            events.add(
              CoreEvent(
                type: CoreEventType.geoUpdate,
                data: <String, dynamic>{
                  'type': name,
                  'updating': phase == 'updating',
                  'skipped': phase == 'unchanged',
                  'error': phase == 'failed' && error.isNotEmpty ? error : null,
                },
              ),
            );
          } else if (kind == 'proxyProvider' || kind == 'ruleProvider') {
            if (phase == 'updated' || phase == 'unchanged') {
              events.add(CoreEvent(type: CoreEventType.loaded, data: name));
            } else if (phase == 'failed' && error.isNotEmpty) {
              commonPrint.log(
                'Concord provider $name update failed: $error',
                logLevel: LogLevel.warning,
              );
            }
          }
        case 'stateChanged':
          final seq = (raw['seq'] as num?)?.toInt() ?? 0;
          if (seq <= _lastStateSeq) {
            continue;
          }
          _lastStateSeq = seq;
          final change = raw['change'];
          if (change is! Map) {
            continue;
          }
          final changeType = change['type']?.toString();
          if (changeType == 'selected') {
            final group = change['group']?.toString() ?? '';
            final proxy = change['proxy']?.toString() ?? '';
            if (group.isNotEmpty) {
              if (proxy.isEmpty) {
                _currentPicks.remove(group);
              } else {
                _currentPicks[group] = proxy;
              }
              if (_routeSub != null) {
                events.add(
                  CoreEvent(
                    type: CoreEventType.routeChanged,
                    data: _currentRouteSnapshot().toJson(),
                  ),
                );
              }
            }
          } else if (changeType == 'general') {
            if (change['fellBack'] == true) {
              continue;
            }
            final selections = change['selections'];
            if (selections is Map) {
              _currentPicks
                ..clear()
                ..addAll({
                  for (final entry in selections.entries)
                    if (entry.key != null && entry.value != null)
                      entry.key.toString(): entry.value.toString(),
                });
              if (_routeSub != null) {
                events.add(
                  CoreEvent(
                    type: CoreEventType.routeChanged,
                    data: _currentRouteSnapshot().toJson(),
                  ),
                );
              }
            }
          } else if (changeType == 'applied') {
            final rpc = _client;
            if (rpc != null && !rpc.isClosed) {
              unawaited(
                _syncGeneralState(rpc, emitRouteChanged: _routeSub != null),
              );
            }
          }
      }
    }
    if (events.isNotEmpty) {
      coreEventManager.sendEvents(events);
    }
  }

  RouteSnapshot _currentRouteSnapshot() => RouteSnapshot(
    coreEpoch: _lastCoreEpoch,
    picksVersion: _lastPicksVersion,
    picks: Map<String, String>.from(_currentPicks),
  );

  static int _normalizeDelay(Object? value) {
    final numeric = (value as num?)?.toInt() ?? delayTimedOutValue;
    if (numeric > 0) {
      return numeric;
    }
    return numeric < 0 ? numeric : delayTimedOutValue;
  }

  static void _logWarnings(Object? rawWarnings) {
    if (rawWarnings is! List || rawWarnings.isEmpty) {
      return;
    }
    for (final item in rawWarnings) {
      if (item is! Map) {
        continue;
      }
      final level = item['level']?.toString() ?? 'info';
      final message = item['message']?.toString() ?? '';
      if (message.isEmpty) {
        continue;
      }
      commonPrint.log(
        '[concord] $message',
        logLevel: level == 'warning' ? LogLevel.warning : LogLevel.info,
      );
    }
  }

  @override
  Future<T?> invokeMethod<T>({
    required CoreMethod method,
    Object? arguments,
    Duration? timeout,
  }) {
    return Future.error(
      CoreMethodException(
        code: 'unsupported',
        message: 'Unhandled Concord method: ${method.name}',
      ),
    );
  }

  @override
  Future<bool> init(InitParams params) async {
    final rpc = _requireClient();
    await _performHandshake(rpc);
    try {
      await rpc.call<Object?>('core.init', {
        'home': params.homeDir,
        if (system.isAndroid && params.version > 0) 'sdkInt': params.version,
      });
    } on CoreMethodException catch (error) {
      if (isConcordOpenPermissionError(error.message) ||
          error.message.toLowerCase().contains('home directory')) {
        throw await _diagnosePermissionException(
          params.homeDir,
          error.message,
          homeDirOverride: params.homeDir,
        );
      }
      rethrow;
    }
    _initialized = true;
    try {
      await _startCoreStreams(rpc);
    } catch (_) {
      _initialized = false;
      rethrow;
    }
    return true;
  }

  @override
  Future<bool> get isInit async =>
      _client != null && !_client!.isClosed && _initialized;

  @override
  Future<bool> forceGc() async {
    final rpc = _requireClient();
    await rpc.call<Object?>('core.releaseMemory', const {});
    return true;
  }

  @override
  Future<String> validateConfig(String path) async {
    _requireInitialized();
    final rpc = _requireClient();
    final Object? res;
    try {
      res = await rpc.call<Object?>('config.validate', {
        'profile': {'path': path},
      });
    } on CoreMethodException catch (error) {
      if (isConcordOpenPermissionError(error.message)) {
        throw await _diagnosePermissionException(path, error.message);
      }
      rethrow;
    }
    final issues = res is Map ? res['issues'] : null;
    if (issues is! List || issues.isEmpty) {
      return '';
    }
    final message = issues
        .map(formatConcordValidationIssue)
        .where((text) => text.isNotEmpty)
        .join('\n');
    if (isConcordOpenPermissionError(message)) {
      throw await _diagnosePermissionException(path, message);
    }
    return message;
  }

  @override
  Future<String> decryptConfig(String path, String ageSecretKey) async {
    _requireInitialized();
    final rpc = _requireClient();
    try {
      final res = await rpc.call<Object?>('config.decrypt', {
        'profile': {'path': path},
        'key': ageSecretKey,
        'output': {'inline': true},
      });
      return res is Map ? (res['text']?.toString() ?? '') : '';
    } on CoreMethodException catch (error) {
      if (isConcordOpenPermissionError(error.message)) {
        throw await _diagnosePermissionException(path, error.message);
      }
      rethrow;
    }
  }

  @override
  Future<List<String>> validateProxies(
    List<Map<String, dynamic>> proxies,
  ) async {
    final rpc = _requireClient();
    final res = await rpc.call<Object?>('validate.proxies', {
      'proxies': proxies,
    });
    return _expandIndexedIssues(res, proxies.length);
  }

  @override
  Future<List<String>> validateFilters(List<String> filters) async {
    final rpc = _requireClient();
    final res = await rpc.call<Object?>('validate.filters', {
      'filters': filters,
    });
    return _expandIndexedIssues(res, filters.length);
  }

  static List<String> _expandIndexedIssues(Object? res, int length) {
    final out = List<String>.filled(length, '');
    final issues = res is Map ? res['issues'] : null;
    if (issues is List) {
      for (final item in issues) {
        if (item is! Map) {
          continue;
        }
        final idx = (item['index'] as num?)?.toInt();
        final message = item['message']?.toString() ?? '';
        if (idx != null && idx >= 0 && idx < length) {
          out[idx] = message;
        }
      }
    }
    return out;
  }

  @override
  Future<List<Map<String, dynamic>>> convertProxies(String path) async {
    _requireInitialized();
    final rpc = _requireClient();
    try {
      final res = await rpc.call<Object?>('convert.subscription', {
        'profile': {'path': path},
      });
      final proxies = res is Map ? res['proxies'] : null;
      if (proxies is! List) {
        return const [];
      }
      return [
        for (final item in proxies)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    } on CoreMethodException catch (error) {
      if (isConcordOpenPermissionError(error.message)) {
        throw await _diagnosePermissionException(path, error.message);
      }
      rethrow;
    }
  }

  @override
  Future<List<String>> encodeShareLinks(
    List<Map<String, dynamic>> proxies,
  ) async {
    final rpc = _requireClient();
    final res = await rpc.call<Object?>('convert.encodeLinks', {
      'proxies': proxies,
    });
    final links = res is Map ? res['links'] : null;
    if (links is! List) {
      return List<String>.filled(proxies.length, '');
    }
    return links.map((item) => item?.toString() ?? '').toList();
  }

  @override
  Future<List<List<Map<String, dynamic>>>> decodeShareLinks(
    List<String> lines,
  ) async {
    final rpc = _requireClient();
    final res = await rpc.call<Object?>('convert.decodeLinks', {
      'lines': lines,
    });
    final results = res is Map ? res['results'] : null;
    if (results is! List) {
      return List.generate(lines.length, (_) => const []);
    }
    return [
      for (final line in results)
        [
          for (final item in line is List ? line : const [])
            if (item is Map) Map<String, dynamic>.from(item),
        ],
    ];
  }

  @override
  Future<Map<String, dynamic>> getConfig(String path) async {
    try {
      final reader = profileConfigReader ?? loadProfileConfigFromFile;
      return await reader(path);
    } on CoreMethodException {
      rethrow;
    } catch (error) {
      throw CoreMethodException(
        code: 'config_read_error',
        message: error.toString(),
        details: {'path': path},
      );
    }
  }

  @override
  Future<String> setupConfig(SetupParams setupParams) async {
    final configPath = await appPath.configFilePath;
    _lastTestUrl = setupParams.testUrl;
    _lastSkipCertVerify = setupParams.skipCertVerify;
    _lastAppliedInterfaceName = null;
    _lastAppliedTunExtras = null;
    _currentPicks
      ..clear()
      ..addAll(setupParams.selectedMap);
    return _applyWholeConfig(
      configPath: configPath,
      selection: setupParams.selectedMap,
      testUrl: setupParams.testUrl,
      skipCertVerify: setupParams.skipCertVerify,
    );
  }

  Future<String> _applyWholeConfig({
    required String configPath,
    required Map<String, String> selection,
    required String testUrl,
    required bool skipCertVerify,
  }) async {
    _requireInitialized();
    final rpc = _requireClient();
    final host = <String, Object?>{
      if (_lastExternalController.isNotEmpty)
        'externalController': _lastExternalController,
      if (_lastExternalController.isNotEmpty) 'secret': _lastSecret,
    };
    try {
      final res = await rpc.call<Object?>('config.apply', {
        'source': {
          'whole': {
            'path': configPath,
            'selection': selection,
            'options': {'testUrl': testUrl, 'skipCertVerify': skipCertVerify},
            if (host.isNotEmpty) 'host': host,
          },
        },
      });
      if (res is Map) {
        _logWarnings(res['warnings']);
      }
      return '';
    } on CoreMethodException catch (error) {
      if (isConcordOpenPermissionError(error.message)) {
        final diagnosed = await _diagnosePermissionException(
          configPath,
          error.message,
        );
        return diagnosed.message;
      }
      return error.message;
    }
  }

  Map<String, Object?> _tunReapplySignature(Tun tun) => {
    'mtu': tun.mtu,
    'dnsMode': tun.dnsMode.name,
    'dnsHijack': tun.dnsHijack,
    'strictRoute': tun.strictRoute,
    'autoDetectInterface': tun.autoDetectInterface,
    'disableIcmpForwarding': tun.disableIcmpForwarding,
    'routeAddress': tun.routeAddress,
    'routeExcludeAddress': tun.routeExcludeAddress,
    'congestionController': normalizeTunCongestionForKernel(
      tun.congestionController,
      KernelKind.concord,
    ),
  };

  bool _mapsEqual(Map<String, Object?>? a, Map<String, Object?> b) {
    if (a == null || a.length != b.length) {
      return false;
    }
    for (final entry in b.entries) {
      final av = a[entry.key];
      final bv = entry.value;
      if (av is List && bv is List) {
        if (av.length != bv.length) {
          return false;
        }
        for (var i = 0; i < av.length; i++) {
          if (av[i] != bv[i]) {
            return false;
          }
        }
      } else if (av != bv) {
        return false;
      }
    }
    return true;
  }

  @override
  bool needsFullReapplyForUpdate(UpdateParams updateParams) {
    final tunExtras = _tunReapplySignature(updateParams.tun);
    return (_lastAppliedInterfaceName != null &&
            _lastAppliedInterfaceName != updateParams.interfaceName) ||
        (_lastAppliedTunExtras != null &&
            !_mapsEqual(_lastAppliedTunExtras, tunExtras));
  }

  @override
  Future<String> updateConfig(UpdateParams updateParams) async {
    final rpc = _requireClient();
    final externalController = updateParams.externalController.value;

    final tunExtras = _tunReapplySignature(updateParams.tun);
    final needsReapply = needsFullReapplyForUpdate(updateParams);

    final geoxUrl = <String, String>{
      for (final entry in updateParams.geoXUrl.entries)
        if (const {'mmdb', 'asn', 'geosite'}.contains(entry.key.toLowerCase()))
          entry.key.toLowerCase(): entry.value,
    };

    try {
      final patchParams = <String, Object?>{
        'tun': {
          'enable': updateParams.tun.enable,
          'device': updateParams.tun.device,
          'autoRoute': updateParams.tun.autoRoute,
        },
        'allowLan': updateParams.allowLan,
        'mixedPort': updateParams.mixedPort,
        'findProcessMode': updateParams.findProcessMode.name,
        'mode': updateParams.mode.name,
        'logLevel': updateParams.logLevel.name,
        if (updateParams.ipv6 != null) 'ipv6': updateParams.ipv6,
        'tcpConcurrent': updateParams.tcpConcurrent,
        'externalController': externalController,
        'secret': updateParams.secret,
        'unifiedDelay': updateParams.unifiedDelay,
        'authentication': updateParams.authentication,
        'geoAutoUpdate': updateParams.geoAutoUpdate,
        'geoUpdateInterval': updateParams.geoUpdateInterval,
        if (geoxUrl.isNotEmpty) 'geoxUrl': geoxUrl,
        'options': {'skipCertVerify': updateParams.skipCertVerify},
      };
      await rpc.call<Object?>('config.patch', patchParams);
      _lastExternalController = externalController;
      _lastSecret = updateParams.secret;
      _lastSkipCertVerify = updateParams.skipCertVerify;
      if (needsReapply) {
        final configPath = await appPath.configFilePath;
        final applyError = await _applyWholeConfig(
          configPath: configPath,
          selection: Map<String, String>.from(_currentPicks),
          testUrl: _lastTestUrl,
          skipCertVerify: _lastSkipCertVerify,
        );
        if (applyError.isNotEmpty) {
          return applyError;
        }
      }
      _lastAppliedInterfaceName = updateParams.interfaceName;
      _lastAppliedTunExtras = tunExtras;
      return '';
    } on CoreMethodException catch (error) {
      return error.message;
    }
  }

  @override
  Future<ProxiesData> getProxies() async {
    final rpc = _requireClient();
    final (groupsRaw, statesRaw) = await (
      rpc.call<Object?>('proxy.groups'),
      rpc.call<Object?>('proxy.states', const {}),
    ).wait;
    if (groupsRaw is! Map) {
      return const ProxiesData(proxies: {}, all: []);
    }
    final stateByName = <String, Map<Object?, Object?>>{};
    final rawStates = statesRaw is Map ? statesRaw['proxies'] : null;
    if (rawStates is List) {
      for (final item in rawStates) {
        if (item is Map && item['name'] != null) {
          stateByName[item['name'].toString()] = item;
        }
      }
    }
    final proxies = <String, dynamic>{};
    final order = [
      for (final item in (groupsRaw['order'] as List?) ?? const [])
        item.toString(),
    ];
    final rawGroups = groupsRaw['groups'];
    if (rawGroups is List) {
      for (final item in rawGroups) {
        if (item is! Map) {
          continue;
        }
        final name = item['name']?.toString() ?? '';
        if (name.isEmpty) {
          continue;
        }
        final state = stateByName[name];
        proxies[name] = {
          'name': name,
          'type': item['type']?.toString() ?? 'Selector',
          if (item['now'] != null) 'now': item['now'],
          'all':
              (item['all'] as List?)?.map((e) => e.toString()).toList() ??
              const <String>[],
          'testUrl': item['testUrl']?.toString() ?? '',
          if (item['expectedStatus'] != null)
            'expectedStatus': item['expectedStatus'],
          if (item['fixed'] != null) 'fixed': item['fixed'],
          'hidden': item['hidden'] == true,
          'icon': item['icon']?.toString() ?? '',
          'udp': state?['udp'] == true,
          'alive': state?['alive'] != false,
          'history': state?['history'] ?? const [],
          'extra': _convertExtraHealth(state?['extra']),
        };
      }
    }
    final rawNodes = groupsRaw['nodes'];
    if (rawNodes is List) {
      for (final item in rawNodes) {
        if (item is! Map) {
          continue;
        }
        final name = item['name']?.toString() ?? '';
        if (name.isEmpty) {
          continue;
        }
        final state = stateByName[name];
        proxies[name] = {
          'name': name,
          'type': item['type']?.toString() ?? '',
          if (item['provider'] != null) 'provider-name': item['provider'],
          'udp': state?['udp'] == true,
          'alive': state?['alive'] != false,
          'history': state?['history'] ?? const [],
          'extra': _convertExtraHealth(state?['extra']),
        };
      }
    }
    return ProxiesData(proxies: proxies, all: order);
  }

  static Map<String, Object?> _convertExtraHealth(Object? rawExtra) {
    if (rawExtra is! List) {
      return const {};
    }
    final out = <String, Object?>{};
    for (final entry in rawExtra) {
      if (entry is! Map) {
        continue;
      }
      final url = entry['url']?.toString() ?? '';
      if (url.isEmpty) {
        continue;
      }
      out[url] = {
        'alive': entry['alive'] != false,
        'history': entry['history'] ?? const [],
      };
    }
    return out;
  }

  @override
  Future<ChangeProxyResult> changeProxy(
    ChangeProxyParams changeProxyParams,
  ) async {
    final rpc = _requireClient();
    final res = await rpc.call<Object?>('proxy.select', {
      'group': changeProxyParams.groupName,
      'proxy': changeProxyParams.proxyName,
    });
    final map = res is Map ? res : const {};
    final seq = (map['seq'] as num?)?.toInt() ?? 0;
    if (seq > _lastStateSeq) {
      _lastStateSeq = seq;
    }
    if (changeProxyParams.proxyName.isEmpty) {
      _currentPicks.remove(changeProxyParams.groupName);
    } else {
      _currentPicks[changeProxyParams.groupName] = changeProxyParams.proxyName;
    }
    return ChangeProxyResult(changed: map['changed'] == true);
  }

  @override
  Future<RouteSnapshot?> watchRoute(bool watch) async {
    final rpc = _requireClient();
    _routeWanted = watch;
    if (!watch) {
      _routeWatchGen++;
      _routeSub?.cancel();
      _routeSub = null;
      return _currentRouteSnapshot();
    }
    await _ensureRouteWatch(rpc);
    return _currentRouteSnapshot();
  }

  @override
  Future<bool> startListener() async {
    final rpc = _requireClient();
    await rpc.call<Object?>('engine.start', const {});
    return true;
  }

  @override
  Future<bool> stopListener() async {
    final rpc = _requireClient();
    await rpc.call<Object?>('engine.stop', const {});
    return true;
  }

  @override
  Future<List<ExternalProvider>> getExternalProviders() async {
    final rpc = _requireClient();
    final res = await rpc.call<Object?>('provider.list');
    final providers = res is Map ? res['providers'] : null;
    if (providers is! List) {
      return const [];
    }
    return [
      for (final item in providers)
        if (item is Map) _externalProviderFromConcord(item),
    ];
  }

  @override
  Future<ExternalProvider?> getExternalProvider(
    String externalProviderName,
  ) async {
    final rpc = _requireClient();
    final res = await rpc.call<Object?>('provider.get', {
      'name': externalProviderName,
    });
    return res is Map ? _externalProviderFromConcord(res) : null;
  }

  static ExternalProvider _externalProviderFromConcord(
    Map<Object?, Object?> m,
  ) {
    final updatedAtMs = (m['updatedAt'] as num?)?.toInt() ?? 0;
    final rawSub = m['subscriptionInfo'];
    SubscriptionInfo? subscriptionInfo;
    if (rawSub is Map) {
      subscriptionInfo = SubscriptionInfo(
        upload: (rawSub['upload'] as num?)?.toInt() ?? 0,
        download: (rawSub['download'] as num?)?.toInt() ?? 0,
        total: (rawSub['total'] as num?)?.toInt() ?? 0,
        expire: (rawSub['expire'] as num?)?.toInt() ?? 0,
      );
    }
    final rawType = m['type']?.toString() ?? '';
    final normalizedType = switch (rawType.toLowerCase()) {
      'proxy' => 'Proxy',
      'rule' => 'Rule',
      _ => rawType,
    };
    return ExternalProvider(
      name: m['name']?.toString() ?? '',
      type: normalizedType,
      path: m['path']?.toString(),
      count: (m['count'] as num?)?.toInt() ?? 0,
      subscriptionInfo: subscriptionInfo,
      vehicleType: m['vehicleType']?.toString() ?? '',
      updateAt: DateTime.fromMillisecondsSinceEpoch(updatedAtMs),
    );
  }

  @override
  Future<String> updateGeoData(String type) async {
    if (type.toUpperCase() == 'GEOIP') {
      commonPrint.log(
        '[concord] Skipping GEOIP.dat update (Concord uses MMDB)',
        logLevel: LogLevel.info,
      );
      coreEventManager.sendEvent(
        CoreEvent(
          type: CoreEventType.geoUpdate,
          data: <String, dynamic>{
            'type': 'GEOIP',
            'updating': false,
            'skipped': true,
            'error': null,
          },
        ),
      );
      return '';
    }
    final rpc = _requireClient();
    try {
      await rpc.call<Object?>('geo.update', {'type': type});
      return '';
    } on CoreMethodException catch (error) {
      return error.message;
    }
  }

  @override
  Future<String> sideLoadExternalProvider({
    required String providerName,
    required String data,
  }) async {
    final rpc = _requireClient();
    try {
      await rpc.call<Object?>('provider.sideLoad', {
        'name': providerName,
        'data': data,
      });
      return '';
    } on CoreMethodException catch (error) {
      return error.message;
    }
  }

  @override
  Future<String> updateExternalProvider(String providerName) async {
    final rpc = _requireClient();
    try {
      await rpc.call<Object?>('provider.update', {'name': providerName});
      return '';
    } on CoreMethodException catch (error) {
      return error.message;
    }
  }

  @override
  Future<String> dumpRuleSet(String path) async {
    _requireInitialized();
    final rpc = _requireClient();
    try {
      final res = await rpc.call<Object?>('ruleSet.dump', {
        'profile': {'path': path},
        'output': {'inline': true},
      });
      return res is Map ? (res['text']?.toString() ?? '') : '';
    } on CoreMethodException catch (error) {
      if (isConcordOpenPermissionError(error.message)) {
        throw await _diagnosePermissionException(path, error.message);
      }
      rethrow;
    }
  }

  @override
  Future<RuleSetInfo> compileRuleSet(String name, {String url = ''}) async {
    final rpc = _requireClient();
    final res = await rpc.call<Object?>('ruleSet.compile', {
      'name': name,
      if (url.isNotEmpty) 'url': url,
    });
    final map = res is Map ? res : const {};
    final behaviorName = (map['behavior']?.toString() ?? 'classical')
        .toLowerCase();
    final formatName = (map['format']?.toString() ?? 'yaml').toLowerCase();
    final behavior = RuleProviderBehavior.values.asNameMap()[behaviorName];
    if (behavior == null) {
      throw CoreMethodException(
        code: 'unsupported',
        message: 'Unsupported rule-set behavior: $behaviorName',
      );
    }
    final format = RuleProviderFormat.values.asNameMap()[formatName];
    if (format == null) {
      throw CoreMethodException(
        code: 'unsupported',
        message: 'Unsupported rule-set format: $formatName',
      );
    }
    return (behavior: behavior, format: format);
  }

  @override
  Future<Delay?> asyncTestDelay(String url, String proxyName) async {
    final rpc = _requireClient();
    final res = await rpc.call<Object?>('delay.test', {
      'proxy': proxyName,
      if (url.isNotEmpty) 'url': url,
      'timeout': delayTestTimeoutDuration.inMilliseconds,
    }, delayTestGuardDuration);
    if (res is! Map) {
      return null;
    }
    return Delay(
      name: res['name']?.toString() ?? proxyName,
      url: res['url']?.toString() ?? url,
      value: _normalizeDelay(res['value']),
    );
  }

  @override
  Future<ProbeResult?> probe(ProbeParams params) {
    return Future.error(
      const CoreMethodException(
        code: 'unsupported',
        message: 'Concord v0.1.1+3 does not expose generic CoreMethod.probe',
      ),
    );
  }

  @override
  Future<OutboundIpResult?> outboundIp(OutboundIpParams params) async {
    final rpc = _requireClient();
    final res = await rpc.call<Object?>('probe.outboundIp', {
      'proxy': params.proxyName,
      'urls': params.urls,
      'timeout': params.timeout,
    }, coreGuardFor(params.timeout));
    if (res is! Map) {
      return null;
    }
    return OutboundIpResult(
      url: res['url']?.toString() ?? '',
      body: res['body']?.toString() ?? '',
      delay: (res['delay'] as num?)?.toInt() ?? 0,
      chains: [
        for (final item in (res['chains'] as List?) ?? const [])
          item.toString(),
      ],
      error: res['error']?.toString(),
      coreEpoch: (res['epoch'] as num?)?.toInt() ?? 0,
      picksVersion: (res['version'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<List<ServiceCheckItem>> serviceCheck(ServiceCheckParams params) async {
    final rpc = _requireClient();
    final res = await rpc.call<Object?>('probe.services', {
      'proxy': params.proxyName,
      'names': params.names,
      'timeout': params.timeout,
    }, coreGuardFor(params.timeout, budgetFactor: serviceSweepBudgetFactor));
    final items = res is Map ? res['items'] : null;
    if (items is! List) {
      return const [];
    }
    return [
      for (final raw in items)
        if (raw is Map)
          ServiceCheckItem(
            name: raw['name']?.toString() ?? '',
            status: raw['status']?.toString() ?? '',
            region: raw['region']?.toString() ?? '',
            delay: (raw['delay'] as num?)?.toInt() ?? 0,
            chains: [
              for (final item in (raw['chains'] as List?) ?? const [])
                item.toString(),
            ],
            checkedAt: (raw['checkedAt'] as num?)?.toInt() ?? 0,
            coreEpoch: (raw['epoch'] as num?)?.toInt() ?? 0,
            picksVersion: (raw['version'] as num?)?.toInt() ?? 0,
          ),
    ];
  }

  @override
  Future<CoreMemoryStats?> getMemoryStats() async {
    final rpc = _requireClient();
    final res = await rpc.call<Object?>('core.stats', {'view': 'detail'});
    if (res is! Map) {
      return null;
    }
    final process = res['process'];
    final nativeHeapInUse = process is Map
        ? (process['nativeHeapInUseBytes'] as num?)?.toInt() ?? 0
        : 0;
    final sharedIdle = (res['sharedIdleBytes'] as num?)?.toInt() ?? 0;
    return CoreMemoryStats(
      rss: (res['rss'] as num?)?.toInt() ?? 0,
      heapInuse: nativeHeapInUse,
      heapIdle: sharedIdle,
    );
  }

  @override
  Future<Traffic> getTraffic() async => _streamState.currentTraffic;

  @override
  Future<Traffic?> getTotalTraffic({Duration? timeout}) async =>
      _streamState.totalTraffic;

  @override
  FutureOr<void> resetTraffic() async {
    _streamState.resetTraffic();
    final rpc = _client;
    if (rpc == null || rpc.isClosed) {
      return;
    }
    try {
      await rpc.call<Object?>('traffic.reset', const {});
    } catch (error) {
      commonPrint.log(
        'Concord traffic.reset failed: $error',
        logLevel: coreFailureLogLevel(error),
      );
    }
  }

  @override
  FutureOr<void> startLog() async {
    _logWanted = true;
    final rpc = _client;
    if (rpc == null || rpc.isClosed || !_initialized) {
      return;
    }
    try {
      await _ensureLogWatch(rpc);
    } catch (error) {
      commonPrint.log(
        'Concord log.watch failed: $error',
        logLevel: coreFailureLogLevel(error),
      );
    }
  }

  @override
  FutureOr<void> stopLog() {
    _logWanted = false;
    _logWatchGen++;
    _logSub?.cancel();
    _logSub = null;
  }

  @override
  Future<bool> crash() async {
    final rpc = _requireClient();
    await rpc.call<Object?>('debug.crash', const {});
    return true;
  }

  @override
  Future<List<TrackerInfo>> getConnections() async => _streamState.connections;

  @override
  Future<ConnectionsDelta?> getConnectionsDelta(
    ConnectionsDeltaRequest request,
  ) async => _streamState.buildDelta(request);

  @override
  Future<int> getConnectionCount() async => _streamState.connectionCount;

  @override
  Future<bool> closeConnection(String id) async {
    final parsed = int.tryParse(id);
    if (parsed == null) {
      return false;
    }
    final rpc = _requireClient();
    await rpc.call<Object?>('connection.close', {
      'ids': [parsed],
    });
    return true;
  }

  @override
  Future<bool> closeConnections() async {
    final rpc = _requireClient();
    await rpc.call<Object?>('connection.close', {'all': true});
    return true;
  }

  @override
  Future<bool> resetConnections() async {
    final rpc = _requireClient();
    await rpc.call<Object?>('network.reset', const {});
    return true;
  }

  @override
  Future<bool> setHostActive(bool active) async {
    _hostActive = active;
    final rpc = _client;
    if (rpc != null && !rpc.isClosed && _initialized) {
      try {
        await _ensureConnectionWatch(rpc, withCounters: active);
      } catch (error) {
        commonPrint.log(
          'Concord connection.watch toggle failed: $error',
          logLevel: LogLevel.debug,
        );
      }
    }
    return active;
  }

  @override
  Future<bool> setRequestsStreamEnabled(bool enabled) async {
    _requestsStreamEnabled = enabled;
    return enabled;
  }

  @override
  Future<int> getRequestCount() async => _totalSeenRequests;

  @override
  FutureOr<void> flushDnsCache() {}

  @override
  Future<String> clearEffect(int profileId) async {
    final rpc = _requireClient();
    try {
      await rpc.call<Object?>('profile.clearEffect', {'profileId': profileId});
      return '';
    } on CoreMethodException catch (error) {
      return error.message;
    }
  }
}
