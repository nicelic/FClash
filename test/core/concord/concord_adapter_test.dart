import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/core/concord/concord_adapter.dart';
import 'package:fl_clash/core/concord/concord_rpc_client.dart';
import 'package:fl_clash/core/connection_delta.dart';
import 'package:fl_clash/core/desktop/model.dart';
import 'package:fl_clash/core/event.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeChannel implements ConcordFrameChannel {
  final _frames = StreamController<Uint8List>.broadcast();
  final _disconnects = StreamController<Object?>.broadcast();
  final List<Map<String, Object?>> calls = [];
  Object? Function(String method, Map<String, Object?> params)? handler;

  @override
  Stream<Uint8List> get frames => _frames.stream;

  @override
  Stream<Object?> get disconnects => _disconnects.stream;

  @override
  void send(Uint8List frame) {
    final msg = jsonDecode(utf8.decode(frame)) as Map<String, Object?>;
    calls.add(msg);
    final id = msg['id'];
    if (id == null) {
      return;
    }
    final method = msg['method']?.toString() ?? '';
    final params = (msg['params'] as Map?)?.cast<String, Object?>() ?? const {};
    try {
      final result = handler?.call(method, params);
      deliver({'jsonrpc': '2.0', 'id': id, 'result': result});
    } on CoreMethodException catch (error) {
      deliver({
        'jsonrpc': '2.0',
        'id': id,
        'error': {
          'code': -32000,
          'message': error.message,
          'data': {'kind': error.code},
        },
      });
    }
  }

  void deliver(Map<String, Object?> payload) {
    _frames.add(Uint8List.fromList(utf8.encode(jsonEncode(payload))));
  }

  void emitBatch(int sub, List<Object?> data, {bool resync = false}) {
    deliver({
      'jsonrpc': '2.0',
      'method': r'$/event',
      'params': {'sub': sub, 'seq': 1, 'data': data, 'resync': resync},
    });
  }

  @override
  Future<void> close() async {
    await _frames.close();
    await _disconnects.close();
  }
}

final class _TestConcordAdapter extends ConcordCoreAdapter {
  @override
  Future<CoreLifecycleResult> start() async => const CoreLifecycleResult(
    revision: 1,
    outcome: CoreLifecycleOutcome.applied,
  );

  @override
  Future<CoreLifecycleResult> restart() => start();

  @override
  Future<CoreLifecycleResult> stop() => start();

  @override
  Future<CoreLifecycleResult> close() => start();
}

final class _Recorder with CoreEventListener {
  final List<Log> logs = [];
  final List<Delay> delays = [];
  final List<String> loaded = [];
  final List<String> loops = [];
  final List<String> geoEvents = [];
  final List<RouteSnapshot> routes = [];
  final List<TrackerInfo> requests = [];

  @override
  void onLog(Log log) => logs.add(log);

  @override
  void onDelay(Delay delay) => delays.add(delay);

  @override
  void onLoaded(String providerName) => loaded.add(providerName);

  @override
  void onDialerLoop(String proxyName) => loops.add(proxyName);

  @override
  void onGeoUpdate(
    String geoType,
    bool updating,
    bool skipped,
    String? error,
  ) => geoEvents.add('$geoType:$updating:$skipped:${error ?? ''}');

  @override
  void onRouteChanged(RouteSnapshot snapshot) => routes.add(snapshot);

  @override
  void onRequest(TrackerInfo connection) => requests.add(connection);
}

void main() {
  late Directory tempDir;
  late File profileFile;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('concord_adapter_test_');
    profileFile = File('${tempDir.path}/profile.yaml')
      ..writeAsStringSync(
        '\uFEFFx-base: &base\n'
        '  cipher: aes-128-gcm\n'
        'proxies:\n'
        '  - name: N1\n'
        '    type: ss\n'
        '    <<: *base\n'
        'proxy-groups:\n'
        '  - name: G1\n'
        '    type: select\n'
        '    proxies:\n'
        '      - N1\n'
        'rules:\n'
        '  - MATCH,G1\n'
        'sub-rules:\n'
        '  sub:\n'
        '    - MATCH,DIRECT\n'
        'proxy-providers:\n'
        '  pp:\n'
        '    type: inline\n'
        'rule-providers:\n'
        '  rp:\n'
        '    type: inline\n',
      );
    AppPath.supportDirectory = () async => tempDir;
    AppPath.temporaryDirectory = () async => tempDir;
    AppPath.cacheDirectory = () async => tempDir;
    AppPath.downloadDirectory = () async => tempDir;
  });

  tearDownAll(() {
    tempDir.deleteSync(recursive: true);
  });

  test('init, streams, events, and all RPC adapter methods', () async {
    final channel = _FakeChannel();
    final rpc = ConcordRpcClient(channel);
    final adapter = _TestConcordAdapter()..attachClient(rpc);
    final recorder = _Recorder();
    coreEventManager.addListener(recorder);
    addTearDown(() async {
      coreEventManager.removeListener(recorder);
      adapter.detachClient();
      await rpc.close();
    });

    var failNext = false;
    channel.handler = (method, params) {
      if (failNext) {
        failNext = false;
        throw const CoreMethodException(code: 'failed', message: 'boom');
      }
      return switch (method) {
        'core.hello' => {'ok': true},
        'core.init' => {'ok': true},
        'core.releaseMemory' => {'ok': true},
        'events.watch' => {'sub': 1},
        'traffic.watch' => {'sub': 2},
        'connection.watch' => {'sub': 3},
        'log.watch' => {'sub': 4},
        'route.watch' => {'sub': 5},
        'config.general' => {
          'seq': 1,
          'fellBack': false,
          'selections': {'G1': 'N1'},
        },
        'config.validate' => {
          'issues': [
            {'message': 'bad rule'},
          ],
        },
        'config.decrypt' => {'text': 'decrypted'},
        'validate.proxies' => {
          'issues': [
            {'index': 1, 'message': 'invalid proxy'},
          ],
        },
        'validate.filters' => {
          'issues': [
            {'index': 0, 'message': 'invalid filter'},
          ],
        },
        'convert.subscription' => {
          'proxies': [
            {'name': 'p1', 'type': 'ss'},
          ],
        },
        'convert.encodeLinks' => {
          'links': ['ss://abc'],
        },
        'convert.decodeLinks' => {
          'results': [
            [
              {'name': 'p1'},
            ],
          ],
        },
        'profile.inspect' => {
          'config': {
            'proxies': null,
            'proxy-groups': null,
            'rule': null,
            'sub-rules': null,
          },
        },
        'config.apply' => {
          'warnings': [
            {'level': 'warning', 'message': 'minor'},
          ],
        },
        'config.patch' => {'ok': true},
        'proxy.groups' => {
          'order': ['G1'],
          'groups': [
            {
              'name': 'G1',
              'type': 'Selector',
              'now': 'N1',
              'all': ['N1'],
              'expectedStatus': '200',
              'fixed': 'N1',
              'hidden': false,
              'icon': '',
            },
          ],
          'nodes': [
            {'name': 'N1', 'type': 'ss', 'provider': 'sub1'},
          ],
        },
        'proxy.states' => {
          'proxies': [
            {
              'name': 'N1',
              'udp': true,
              'alive': true,
              'history': <Object?>[],
              'extra': [
                {'url': 'https://example.com', 'alive': true, 'history': []},
              ],
            },
          ],
        },
        'proxy.select' => {'seq': 5, 'changed': true},
        'engine.start' || 'engine.stop' => {'ok': true},
        'provider.list' => {
          'providers': [
            {
              'name': 'sub1',
              'type': 'proxy',
              'path': '/tmp/sub1.yaml',
              'count': 2,
              'vehicleType': 'HTTP',
              'updatedAt': 1700000000000,
              'subscriptionInfo': {
                'upload': 1,
                'download': 2,
                'total': 10,
                'expire': 99,
              },
            },
            {
              'name': 'rp1',
              'type': 'rule',
              'path': '/tmp/rp1.yaml',
              'count': 5,
              'vehicleType': 'File',
            },
          ],
        },
        'provider.get' => {
          'name': 'sub1',
          'type': 'proxy',
          'count': 2,
          'vehicleType': 'HTTP',
          'updatedAt': 1700000000000,
        },
        'geo.update' ||
        'provider.sideLoad' ||
        'provider.update' => {'ok': true},
        'ruleSet.dump' => {'text': 'payload: []'},
        'ruleSet.compile' => {'behavior': 'domain', 'format': 'mrs'},
        'delay.test' => {
          'name': 'N1',
          'url': 'https://example.com',
          'value': 88,
        },
        'probe.outboundIp' => {
          'url': 'https://ip.example',
          'body': '1.2.3.4',
          'delay': 55,
          'chains': ['N1'],
          'epoch': 2,
          'version': 3,
        },
        'probe.services' => {
          'items': [
            {
              'name': 'yt',
              'status': 'ok',
              'region': 'US',
              'delay': 60,
              'chains': ['N1'],
              'checkedAt': 10,
              'epoch': 2,
              'version': 3,
            },
          ],
        },
        'core.stats' => {
          'rss': 1000,
          'process': {'nativeHeapInUseBytes': 400},
          'sharedIdleBytes': 100,
        },
        'traffic.reset' ||
        'debug.crash' ||
        'connection.close' ||
        'network.reset' ||
        'profile.clearEffect' => {'ok': true},
        _ => const <String, Object?>{},
      };
    };

    expect(await adapter.isInit, isFalse);
    expect(
      await adapter.init(const InitParams(homeDir: '/tmp', version: 34)),
      isTrue,
    );
    expect(await adapter.isInit, isTrue);

    await adapter.startLog();
    await adapter.watchRoute(true);
    channel.emitBatch(1, [
      {'type': 'delay', 'name': 'N1', 'url': 'https://t', 'value': 42},
      {'type': 'delay', 'name': 'N2', 'url': 'https://t', 'value': 0},
      {'type': 'dialerLoop', 'name': 'N1'},
      {
        'type': 'resourceUpdate',
        'kind': 'geo',
        'name': 'MMDB',
        'phase': 'updating',
      },
      {
        'type': 'resourceUpdate',
        'kind': 'geo',
        'name': 'MMDB',
        'phase': 'unchanged',
      },
      {
        'type': 'resourceUpdate',
        'kind': 'geo',
        'name': 'ASN',
        'phase': 'failed',
        'error': 'net',
      },
      {
        'type': 'resourceUpdate',
        'kind': 'proxyProvider',
        'name': 'sub1',
        'phase': 'updated',
      },
      {
        'type': 'resourceUpdate',
        'kind': 'ruleProvider',
        'name': 'rp1',
        'phase': 'failed',
        'error': 'bad',
      },
      {
        'type': 'stateChanged',
        'seq': 1,
        'change': {'type': 'selected', 'group': 'G1', 'proxy': 'OLD'},
      },
      {
        'type': 'stateChanged',
        'seq': 2,
        'change': {'type': 'selected', 'group': 'G1', 'proxy': 'N2'},
      },
      {
        'type': 'stateChanged',
        'seq': 3,
        'change': {
          'type': 'general',
          'fellBack': true,
          'selections': {'BAD': 'X'},
        },
      },
      {
        'type': 'stateChanged',
        'seq': 4,
        'change': {
          'type': 'general',
          'fellBack': false,
          'selections': {'G1': 'N3'},
        },
      },
    ]);
    channel.emitBatch(2, [
      {'up': 11, 'down': 22, 'totalUp': 111, 'totalDown': 222},
    ]);
    channel.emitBatch(3, [
      {
        'opened': [
          {'id': 77, 'start': 1700000000000, 'network': 'tcp'},
        ],
      },
    ]);
    channel.emitBatch(4, [
      {'level': 'info', 'text': 'hello'},
    ]);
    channel.emitBatch(5, [
      {'epoch': 9, 'version': 12},
    ]);
    await Future<void>.delayed(Duration.zero);

    expect(recorder.delays, hasLength(2));
    expect(recorder.loops, ['N1']);
    expect(recorder.geoEvents, hasLength(3));
    expect(recorder.loaded, ['sub1']);
    expect(recorder.logs.single.payload, 'hello');
    expect(recorder.routes, hasLength(3));
    expect(recorder.routes.last.picks['G1'], 'N3');
    expect(recorder.routes.last.coreEpoch, 9);
    expect(recorder.routes.last.picksVersion, 12);

    expect(await adapter.forceGc(), isTrue);
    expect(await adapter.validateConfig('/tmp/c.yaml'), 'bad rule');
    expect(await adapter.decryptConfig('/tmp/c.yaml', 'k'), 'decrypted');
    expect(
      await adapter.validateProxies([
        {'name': 'a'},
        {'name': 'b'},
      ]),
      ['', 'invalid proxy'],
    );
    expect(await adapter.validateFilters(['f1']), ['invalid filter']);
    expect(await adapter.convertProxies('/tmp/s.yaml'), hasLength(1));
    expect(
      await adapter.encodeShareLinks([
        {'name': 'p1'},
      ]),
      ['ss://abc'],
    );
    expect(await adapter.decodeShareLinks(['ss://abc']), hasLength(1));
    final cfg = await adapter.getConfig(profileFile.path);
    expect(cfg['rule'], ['MATCH,G1']);
    expect(cfg['proxies'], hasLength(1));
    expect((cfg['proxies'] as List).first['cipher'], 'aes-128-gcm');
    expect(cfg['proxy-groups'], hasLength(1));
    expect(cfg['sub-rules'], isA<Map>());
    expect(cfg['proxy-providers'], isA<Map>());
    expect(cfg['rule-providers'], isA<Map>());

    expect(
      await adapter.setupConfig(
        const SetupParams(selectedMap: {'G1': 'N1'}, testUrl: 'https://t'),
      ),
      isEmpty,
    );
    const updateBase = UpdateParams(
      tun: Tun(mtu: 1400),
      mixedPort: 7890,
      allowLan: false,
      findProcessMode: FindProcessMode.always,
      mode: Mode.rule,
      logLevel: LogLevel.info,
      tcpConcurrent: true,
      externalController: ExternalControllerStatus.open,
      unifiedDelay: true,
      geoXUrl: {'geoip': 'skip', 'mmdb': 'https://m'},
    );
    expect(await adapter.updateConfig(updateBase), isEmpty);
    expect(
      await adapter.updateConfig(
        updateBase.copyWith(interfaceName: 'eth0', tun: const Tun(mtu: 1500)),
      ),
      isEmpty,
    );

    final proxies = await adapter.getProxies();
    expect(proxies.all, ['G1']);
    expect(proxies.proxies['G1'], isNotNull);
    expect(proxies.proxies['N1'], isNotNull);
    expect(
      (await adapter.changeProxy(
        const ChangeProxyParams(groupName: 'G1', proxyName: 'N1'),
      )).changed,
      isTrue,
    );
    expect(await adapter.startListener(), isTrue);
    expect(await adapter.stopListener(), isTrue);
    final listedProviders = await adapter.getExternalProviders();
    expect(listedProviders, hasLength(2));
    expect(listedProviders.first.type, 'Proxy');
    expect(listedProviders.last.type, 'Rule');
    final fetchedProvider = await adapter.getExternalProvider('sub1');
    expect(fetchedProvider?.name, 'sub1');
    expect(fetchedProvider?.type, 'Proxy');
    expect(await adapter.updateGeoData('GEOIP'), isEmpty);
    await Future<void>.delayed(Duration.zero);
    expect(recorder.geoEvents, hasLength(4));
    expect(recorder.geoEvents.last, 'GEOIP:false:true:');
    expect(await adapter.updateGeoData('MMDB'), isEmpty);
    expect(
      await adapter.sideLoadExternalProvider(providerName: 's', data: 'd'),
      isEmpty,
    );
    expect(await adapter.updateExternalProvider('s'), isEmpty);
    expect(await adapter.dumpRuleSet('/tmp/r.yaml'), 'payload: []');
    final compiled = await adapter.compileRuleSet('r', url: 'https://u');
    expect(compiled.behavior, RuleProviderBehavior.domain);
    expect(compiled.format, RuleProviderFormat.mrs);
    expect((await adapter.asyncTestDelay('https://t', 'N1'))?.value, 88);
    final savedHandler = channel.handler;
    channel.handler = (method, params) => method == 'delay.test'
        ? {'name': 'N1', 'url': 'https://t', 'value': -2}
        : <String, Object?>{};
    expect((await adapter.asyncTestDelay('https://t', 'N1'))?.value, -2);
    channel.handler = savedHandler;
    await expectLater(
      adapter.probe(const ProbeParams(url: 'https://t', timeout: 1000)),
      throwsA(isA<CoreMethodException>()),
    );
    await expectLater(
      adapter.invokeMethod<void>(method: CoreMethod.getIsInit),
      throwsA(isA<CoreMethodException>()),
    );
    expect(
      (await adapter.outboundIp(
        const OutboundIpParams(timeout: 1000, urls: ['https://ip']),
      ))?.body,
      '1.2.3.4',
    );
    expect(
      await adapter.serviceCheck(
        const ServiceCheckParams(timeout: 1000, names: ['yt']),
      ),
      hasLength(1),
    );
    final mem = await adapter.getMemoryStats();
    expect(mem?.rss, 1000);
    expect(mem?.heapInuse, 400);
    expect((await adapter.getTraffic()).up, 11);
    expect((await adapter.getTotalTraffic())?.down, 222);
    await adapter.resetTraffic();
    expect((await adapter.getConnections()), hasLength(1));
    expect(await adapter.getConnectionCount(), 1);
    expect(
      (await adapter.getConnectionsDelta(
        const ConnectionsDeltaRequest(sessionId: 's', full: true),
      ))?.added,
      hasLength(1),
    );
    expect(await adapter.closeConnection('bad'), isFalse);
    expect(await adapter.closeConnection('77'), isTrue);
    expect(await adapter.closeConnections(), isTrue);
    expect(await adapter.resetConnections(), isTrue);
    expect(await adapter.setHostActive(false), isFalse);
    expect(await adapter.clearEffect(1), isEmpty);
    expect(await adapter.crash(), isTrue);
    await adapter.watchRoute(false);
    await adapter.stopLog();

    failNext = true;
    expect(await adapter.updateGeoData('MMDB'), 'boom');
    failNext = true;
    expect(await adapter.updateExternalProvider('s'), 'boom');
    failNext = true;
    expect(
      await adapter.sideLoadExternalProvider(providerName: 's', data: 'd'),
      'boom',
    );
    failNext = true;
    expect(await adapter.clearEffect(1), 'boom');
    failNext = true;
    expect(
      await adapter.setupConfig(
        const SetupParams(selectedMap: {}, testUrl: ''),
      ),
      'boom',
    );
    failNext = true;
    expect(await adapter.updateConfig(updateBase), 'boom');

    channel.handler = (method, params) => switch (method) {
      'config.validate' => {'issues': <Object?>[]},
      'config.decrypt' || 'ruleSet.dump' => <String, Object?>{},
      'validate.proxies' || 'validate.filters' => {'issues': <Object?>[]},
      'convert.subscription' ||
      'convert.encodeLinks' ||
      'convert.decodeLinks' ||
      'proxy.groups' ||
      'provider.list' ||
      'probe.services' => <String, Object?>{},
      'profile.inspect' => <String, Object?>{},
      'provider.get' ||
      'delay.test' ||
      'probe.outboundIp' ||
      'core.stats' => null,
      _ => <String, Object?>{},
    };
    expect(await adapter.validateConfig('/tmp/c.yaml'), isEmpty);
    expect(await adapter.decryptConfig('/tmp/c.yaml', 'k'), isEmpty);
    expect(
      await adapter.validateProxies([
        {'name': 'a'},
      ]),
      [''],
    );
    expect(await adapter.validateFilters(['f1']), ['']);
    expect(await adapter.convertProxies('/tmp/s.yaml'), isEmpty);
    expect(
      await adapter.encodeShareLinks([
        {'name': 'a'},
      ]),
      [''],
    );
    expect(await adapter.decodeShareLinks(['ss://a']), [[]]);
    await expectLater(
      adapter.getConfig('${tempDir.path}/does_not_exist.yaml'),
      throwsA(
        isA<CoreMethodException>().having(
          (e) => e.code,
          'code',
          'config_read_error',
        ),
      ),
    );
    expect((await adapter.getProxies()).all, isEmpty);
    expect(await adapter.getExternalProviders(), isEmpty);
    expect(await adapter.getExternalProvider('x'), isNull);
    expect(await adapter.dumpRuleSet('/tmp/r.yaml'), isEmpty);
    expect(await adapter.asyncTestDelay('https://t', 'N1'), isNull);
    expect(
      await adapter.outboundIp(const OutboundIpParams(timeout: 1000)),
      isNull,
    );
    expect(
      await adapter.serviceCheck(const ServiceCheckParams(timeout: 1000)),
      isEmpty,
    );
    expect(await adapter.getMemoryStats(), isNull);

    channel.emitBatch(1, const [
      {'type': 'dialerLoop', 'name': ''},
      {'type': 'stateChanged', 'seq': 99, 'change': 'bad'},
    ], resync: true);
    await Future<void>.delayed(Duration.zero);

    adapter.detachClient();
    await adapter.resetTraffic();
    await adapter.startLog();
    expect(await adapter.setHostActive(true), isTrue);
  });

  test('consumes watch snapshots, resubscribes on resync, handles applied, '
      'and filters geo-ip', () async {
    final channel = _FakeChannel();
    final rpc = ConcordRpcClient(channel);
    final adapter = _TestConcordAdapter();
    final recorder = _Recorder();
    coreEventManager.addListener(recorder);
    addTearDown(() async {
      coreEventManager.removeListener(recorder);
      adapter.detachClient();
      await rpc.close();
    });

    var nextSub = 10;
    var generalSeq = 1;
    var generalPicks = <String, String>{'G1': 'N1'};
    final subsByMethod = <String, int>{};
    Map<String, Object?>? lastPatch;
    channel.handler = (method, params) {
      switch (method) {
        case 'core.hello' || 'core.init':
          return <String, Object?>{};
        case 'events.watch':
          final sub = nextSub++;
          subsByMethod[method] = sub;
          return {'sub': sub};
        case 'traffic.watch':
          final sub = nextSub++;
          subsByMethod[method] = sub;
          return {
            'sub': sub,
            'snapshot': {'up': 5, 'down': 6, 'totalUp': 50, 'totalDown': 60},
          };
        case 'connection.watch':
          final sub = nextSub++;
          subsByMethod[method] = sub;
          return {
            'sub': sub,
            'snapshot': {
              'connections': [
                {
                  'id': 9,
                  'start': 1700000000000,
                  'network': 'tcp',
                  'host': 'snap.example',
                  'upload': 12,
                  'download': 34,
                },
              ],
            },
          };
        case 'route.watch':
          final sub = nextSub++;
          subsByMethod[method] = sub;
          return {
            'sub': sub,
            'snapshot': {'epoch': 7, 'version': 11, 'running': true},
          };
        case 'log.watch':
          final sub = nextSub++;
          subsByMethod[method] = sub;
          return {'sub': sub};
        case 'config.general':
          return {'seq': generalSeq, 'selections': generalPicks};
        case 'config.patch':
          lastPatch = params;
          return {'seq': ++generalSeq};
        default:
          return <String, Object?>{};
      }
    };

    adapter.attachClient(rpc);
    expect(
      await adapter.init(const InitParams(homeDir: '/tmp', version: 34)),
      isTrue,
    );
    expect((await adapter.getTraffic()).up, 5);
    expect((await adapter.getTotalTraffic())?.down, 60);
    expect((await adapter.getConnections()).single.id, '9');
    final routeSnap = await adapter.watchRoute(true);
    expect(routeSnap?.coreEpoch, 7);
    expect(routeSnap?.picksVersion, 11);
    await adapter.startLog();

    final oldEventsSub = subsByMethod['events.watch']!;
    final oldConnSub = subsByMethod['connection.watch']!;
    final oldLogSub = subsByMethod['log.watch']!;
    final oldRouteSub = subsByMethod['route.watch']!;
    channel.calls.clear();

    channel.emitBatch(oldEventsSub, const [], resync: true);
    channel.emitBatch(oldConnSub, const [], resync: true);
    channel.emitBatch(oldLogSub, const [], resync: true);
    channel.emitBatch(oldRouteSub, const [], resync: true);
    await Future<void>.delayed(Duration.zero);

    expect(subsByMethod['events.watch'], greaterThan(oldEventsSub));
    expect(subsByMethod['connection.watch'], greaterThan(oldConnSub));
    expect(subsByMethod['log.watch'], greaterThan(oldLogSub));
    expect(subsByMethod['route.watch'], greaterThan(oldRouteSub));
    final oldSubs = {oldEventsSub, oldConnSub, oldLogSub, oldRouteSub};
    expect(
      channel.calls.where(
        (c) =>
            c['method'] == r'$/credit' &&
            oldSubs.contains((c['params'] as Map?)?['sub']),
      ),
      isEmpty,
    );

    generalSeq = 5;
    generalPicks = {'G1': 'N2'};
    final prevRouteCount = recorder.routes.length;
    channel.emitBatch(subsByMethod['events.watch']!, const [
      {
        'type': 'stateChanged',
        'seq': 4,
        'origin': 'controller',
        'change': {'type': 'applied'},
      },
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(recorder.routes.length, greaterThan(prevRouteCount));
    expect(recorder.routes.last.picks['G1'], 'N2');

    expect(
      await adapter.updateConfig(
        const UpdateParams(
          tun: Tun(),
          mixedPort: 7890,
          allowLan: false,
          findProcessMode: FindProcessMode.always,
          mode: Mode.rule,
          logLevel: LogLevel.info,
          tcpConcurrent: true,
          externalController: ExternalControllerStatus.open,
          unifiedDelay: true,
          geoXUrl: {
            'geoip': 'drop1',
            'geo-ip': 'drop2',
            'mmdb': 'https://m',
            'asn': 'https://a',
            'geosite': 'https://s',
          },
        ),
      ),
      isEmpty,
    );
    expect(lastPatch?['geoxUrl'], {
      'mmdb': 'https://m',
      'asn': 'https://a',
      'geosite': 'https://s',
    });

    await adapter.setRequestsStreamEnabled(true);
    final connSub = subsByMethod['connection.watch']!;
    channel.emitBatch(connSub, const [
      {
        'opened': [
          {
            'id': 77,
            'start': 1700000000000,
            'network': 'tcp',
            'host': 'req.example',
            'destinationPort': 443,
            'chains': ['DIRECT'],
          },
        ],
      },
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(recorder.requests.map((r) => r.id), contains('77'));
    expect(
      recorder.requests.firstWhere((r) => r.id == '77').metadata.host,
      'req.example',
    );
  });

  test('init resets isInit on stream failure and updateConfig keeps '
      'last applied on error', () async {
    final channel = _FakeChannel();
    final rpc = ConcordRpcClient(channel);
    final adapter = _TestConcordAdapter()..attachClient(rpc);
    addTearDown(() async {
      adapter.detachClient();
      await rpc.close();
    });

    channel.handler = (method, params) {
      if (method == 'events.watch') {
        throw const CoreMethodException(
          code: 'internal',
          message: 'watch failed',
        );
      }
      return const <String, Object?>{};
    };
    await expectLater(
      adapter.init(const InitParams(homeDir: '/tmp', version: 34)),
      throwsA(isA<CoreMethodException>()),
    );
    expect(await adapter.isInit, isFalse);

    var nextSub = 1;
    var failPatch = false;
    var applyCount = 0;
    String? statsView;
    Map<String, Object?>? lastPatch;
    channel.handler = (method, params) {
      switch (method) {
        case 'events.watch':
        case 'traffic.watch':
        case 'connection.watch':
          return {'sub': nextSub++};
        case 'core.stats':
          statsView = params['view']?.toString();
          return {
            'rss': 500,
            'process': {'nativeHeapInUseBytes': 200},
          };
        case 'config.patch':
          if (failPatch) {
            throw const CoreMethodException(
              code: 'rejected',
              message: 'patch denied',
            );
          }
          lastPatch = params;
          return {'seq': 2};
        case 'config.apply':
          applyCount++;
          return const <String, Object?>{};
        default:
          return const <String, Object?>{};
      }
    };

    expect(
      await adapter.init(const InitParams(homeDir: '/tmp', version: 34)),
      isTrue,
    );
    final mem = await adapter.getMemoryStats();
    expect(statsView, 'detail');
    expect(mem?.heapInuse, 200);

    const base = UpdateParams(
      tun: Tun(),
      mixedPort: 7890,
      allowLan: false,
      findProcessMode: FindProcessMode.always,
      mode: Mode.rule,
      logLevel: LogLevel.info,
      tcpConcurrent: true,
      externalController: ExternalControllerStatus.open,
      unifiedDelay: true,
      geoXUrl: {'MMDB': 'https://m', 'GEOIP': 'drop'},
    );
    expect(await adapter.updateConfig(base), isEmpty);
    expect(lastPatch?['geoxUrl'], {'mmdb': 'https://m'});
    expect(applyCount, 0);

    failPatch = true;
    expect(
      await adapter.updateConfig(base.copyWith(interfaceName: 'eth0')),
      'patch denied',
    );
    expect(applyCount, 0);

    failPatch = false;
    expect(
      await adapter.updateConfig(base.copyWith(interfaceName: 'eth0')),
      isEmpty,
    );
    expect(applyCount, 1);
  });

  test('guards stale seq, resets session state, checks reapply need, and '
      'rejects unsupported ruleSet format', () async {
    final channel = _FakeChannel();
    final rpc = ConcordRpcClient(channel);
    final adapter = _TestConcordAdapter()..attachClient(rpc);
    addTearDown(() async {
      adapter.detachClient();
      await rpc.close();
    });

    var nextSub = 1;
    final subsByMethod = <String, int>{};
    var generalSeq = 1;
    var generalPicks = <String, String>{'G1': 'N1'};
    Map<String, Object?>? lastApplyParams;
    var compiledBehavior = 'classical';
    var compiledFormat = 'domain-set';
    channel.handler = (method, params) {
      switch (method) {
        case 'events.watch':
        case 'traffic.watch':
        case 'connection.watch':
        case 'route.watch':
          final sub = nextSub++;
          subsByMethod[method] = sub;
          return method == 'route.watch'
              ? {
                  'sub': sub,
                  'snapshot': {'epoch': 3, 'version': 4, 'running': true},
                }
              : {'sub': sub};
        case 'config.general':
          return {'seq': generalSeq, 'selections': generalPicks};
        case 'config.patch':
          return {'seq': generalSeq};
        case 'config.apply':
          lastApplyParams = params;
          return const <String, Object?>{};
        case 'ruleSet.compile':
          return {'behavior': compiledBehavior, 'format': compiledFormat};
        default:
          return const <String, Object?>{};
      }
    };

    expect(
      await adapter.init(const InitParams(homeDir: '/tmp', version: 34)),
      isTrue,
    );
    await adapter.watchRoute(true);

    const base = UpdateParams(
      tun: Tun(mtu: 1400),
      mixedPort: 7890,
      allowLan: false,
      findProcessMode: FindProcessMode.always,
      mode: Mode.rule,
      logLevel: LogLevel.info,
      tcpConcurrent: true,
      externalController: ExternalControllerStatus.open,
      secret: 'top-secret',
      unifiedDelay: true,
    );
    expect(adapter.needsFullReapplyForUpdate(base), isFalse);
    expect(await adapter.updateConfig(base), isEmpty);
    expect(
      adapter.needsFullReapplyForUpdate(
        base.copyWith(mixedPort: 7891, tun: const Tun(enable: true, mtu: 1400)),
      ),
      isFalse,
    );
    expect(
      adapter.needsFullReapplyForUpdate(base.copyWith(interfaceName: 'eth0')),
      isTrue,
    );
    expect(
      adapter.needsFullReapplyForUpdate(
        base.copyWith(tun: const Tun(mtu: 1500)),
      ),
      isTrue,
    );

    final eventsSub = subsByMethod['events.watch']!;
    channel.emitBatch(eventsSub, const [
      {
        'type': 'stateChanged',
        'seq': 10,
        'origin': 'controller',
        'change': {'type': 'selected', 'group': 'G1', 'proxy': 'FRESH'},
      },
    ]);
    await Future<void>.delayed(Duration.zero);

    generalSeq = 9;
    generalPicks = {'G1': 'STALE'};
    channel.emitBatch(eventsSub, const [
      {
        'type': 'stateChanged',
        'seq': 11,
        'origin': 'controller',
        'change': {'type': 'applied'},
      },
    ]);
    await Future<void>.delayed(Duration.zero);
    final routeAfterStale = await adapter.watchRoute(true);
    expect(routeAfterStale?.picks['G1'], 'FRESH');

    await expectLater(
      adapter.compileRuleSet('rs'),
      throwsA(
        isA<CoreMethodException>().having((e) => e.code, 'code', 'unsupported'),
      ),
    );
    compiledBehavior = 'unknown-behavior';
    compiledFormat = 'yaml';
    await expectLater(
      adapter.compileRuleSet('rs'),
      throwsA(
        isA<CoreMethodException>().having((e) => e.code, 'code', 'unsupported'),
      ),
    );

    adapter.detachClient();
    expect(
      adapter.needsFullReapplyForUpdate(base.copyWith(interfaceName: 'eth0')),
      isFalse,
    );
    adapter.attachClient(rpc);
    expect(
      await adapter.init(const InitParams(homeDir: '/tmp', version: 34)),
      isTrue,
    );
    expect(
      await adapter.setupConfig(
        const SetupParams(selectedMap: {}, testUrl: ''),
      ),
      isEmpty,
    );
    final whole =
        ((lastApplyParams?['source'] as Map?)?['whole'] as Map?) ?? const {};
    expect(whole.containsKey('host'), isFalse);
  });

  test('diagnoses Concord path permission failures and guards uninitialized '
      'RPCs', () async {
    final outsideDir = Directory.systemTemp.createTempSync(
      'concord_outside_test_',
    );
    final outsideFile = File('${outsideDir.path}/sub.yaml')
      ..writeAsStringSync('proxies: []');
    final missingHome = '${tempDir.path}/missing_home';
    final channel = _FakeChannel();
    final rpc = ConcordRpcClient(channel);
    final adapter = _TestConcordAdapter()..attachClient(rpc);
    addTearDown(() async {
      adapter.detachClient();
      await rpc.close();
      if (outsideDir.existsSync()) {
        outsideDir.deleteSync(recursive: true);
      }
    });

    await expectLater(
      adapter.validateConfig(outsideFile.path),
      throwsA(
        isA<CoreMethodException>().having(
          (e) => e.code,
          'code',
          'core_not_initialized',
        ),
      ),
    );

    channel.handler = (method, params) {
      if (method == 'core.init') {
        throw const CoreMethodException(
          code: 'permission_denied',
          message: 'elevated process requires an initialized home directory',
        );
      }
      return const <String, Object?>{};
    };
    await expectLater(
      adapter.init(InitParams(homeDir: missingHome, version: 34)),
      throwsA(
        isA<CoreMethodException>().having(
          (e) => e.code,
          'code',
          'concord_path_home_unavailable',
        ),
      ),
    );
    await expectLater(
      adapter.init(InitParams(homeDir: tempDir.path, version: 34)),
      throwsA(
        isA<CoreMethodException>().having(
          (e) => e.code,
          'code',
          'concord_path_permission_denied',
        ),
      ),
    );

    var validateAsRpcError = false;
    channel.handler = (method, params) => switch (method) {
      'events.watch' => {'sub': 1},
      'traffic.watch' => {'sub': 2},
      'connection.watch' => {'sub': 3},
      'log.watch' => {'sub': 4},
      'route.watch' => {'sub': 5},
      'config.validate' =>
        validateAsRpcError
            ? throw CoreMethodException(
                code: 'open_failed',
                message: 'open ${outsideFile.path}: permission denied',
              )
            : {
                'issues': [
                  {
                    'path': 'rules',
                    'line': 7,
                    'column': 3,
                    'message': 'unknown rule',
                  },
                ],
              },
      'config.decrypt' ||
      'convert.subscription' ||
      'ruleSet.dump' ||
      'config.apply' => throw CoreMethodException(
        code: 'open_failed',
        message: 'open ${outsideFile.path}: permission denied',
      ),
      _ => const <String, Object?>{},
    };

    expect(
      await adapter.init(InitParams(homeDir: tempDir.path, version: 34)),
      isTrue,
    );
    expect(
      await adapter.validateConfig(profileFile.path),
      'rules:7:3: unknown rule',
    );

    validateAsRpcError = true;
    for (final action in <Future<Object?> Function()>[
      () => adapter.validateConfig(outsideFile.path),
      () => adapter.decryptConfig(outsideFile.path, 'k'),
      () => adapter.convertProxies(outsideFile.path),
      () => adapter.dumpRuleSet(outsideFile.path),
    ]) {
      await expectLater(
        action(),
        throwsA(
          isA<CoreMethodException>().having(
            (e) => e.code,
            'code',
            'concord_path_outside_home',
          ),
        ),
      );
    }

    validateAsRpcError = false;
    channel.handler = (method, params) => switch (method) {
      'config.validate' => {
        'issues': [
          {'message': 'open ${outsideFile.path}: permission denied'},
        ],
      },
      'config.apply' => throw CoreMethodException(
        code: 'open_failed',
        message: 'open ${outsideFile.path}: permission denied',
      ),
      _ => const <String, Object?>{},
    };
    await expectLater(
      adapter.validateConfig(outsideFile.path),
      throwsA(
        isA<CoreMethodException>().having(
          (e) => e.code,
          'code',
          'concord_path_outside_home',
        ),
      ),
    );
    expect(
      await adapter.setupConfig(
        const SetupParams(selectedMap: {}, testUrl: ''),
      ),
      contains('outside home directory'),
    );

    final linkPath = '${tempDir.path}/linked_profile.yaml';
    var linkCreated = false;
    try {
      Link(linkPath).createSync(profileFile.path);
      linkCreated = true;
    } on FileSystemException {
      linkCreated = false;
    }
    if (linkCreated) {
      addTearDown(() => Link(linkPath).deleteSync());
      channel.handler = (method, params) => switch (method) {
        'config.validate' => {
          'issues': [
            {'message': 'open $linkPath: permission denied'},
          ],
        },
        _ => const <String, Object?>{},
      };
      await expectLater(
        adapter.validateConfig(linkPath),
        throwsA(
          isA<CoreMethodException>().having(
            (e) => e.code,
            'code',
            'concord_path_symlink',
          ),
        ),
      );
    }
  });
}
