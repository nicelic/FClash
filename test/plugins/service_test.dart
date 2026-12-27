import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/core/binary_proto.dart';
import 'package:fl_clash/core/connection_delta.dart';
import 'package:fl_clash/core/decode_worker.dart';
import 'package:fl_clash/core/event.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingListener with ServiceListener {
  final events = <CoreEvent>[];

  @override
  void onServiceEvent(CoreEvent event) => events.add(event);
}

class _DecodedBatchListener with ServiceListener {
  final batches = <DecodedCoreEventBatch>[];

  @override
  void onServiceDecodedBatch(DecodedCoreEventBatch batch) {
    batches.add(batch);
  }
}

class _RecordingStopListener with ServiceListener {
  var stops = 0;

  @override
  void onServiceStopped() => stops++;
}

class _ThrowingListener with ServiceListener {
  var called = false;

  @override
  void onServiceEvent(CoreEvent event) {
    called = true;
    throw StateError('listener boom');
  }

  @override
  void onServiceStopped() {
    throw StateError('listener boom');
  }
}

class _MutatingListener with ServiceListener {
  final ServiceListener target;

  _MutatingListener(this.target);

  @override
  void onServiceEvent(CoreEvent event) {
    Service().removeListener(target);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channelName = '$packageName/service';
  const channel = MethodChannel(channelName);
  const codec = StandardMethodCodec();

  late List<MethodCall> calls;

  void mockChannel(Future<Object?>? Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return handler(call);
        });
  }

  Future<void> emitFromPlatform(Object? arguments) async {
    final payload = json.encode(
      CoreMethodCall(method: CoreMethod.message, arguments: arguments).toJson(),
    );
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          channelName,
          codec.encodeMethodCall(MethodCall('event', payload)),
          null,
        );
  }

  setUp(() {
    calls = <MethodCall>[];
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('is a singleton so the platform handler is installed once', () {
    expect(Service(), same(Service()));
  });

  group('lifecycle commands', () {
    test('start and stop report the platform result', () async {
      mockChannel((call) async => call.method == 'start');

      expect(await Service().start(), isTrue);
      expect(await Service().stop(), isFalse);
      expect(calls.map((call) => call.method), ['start', 'stop']);
    });

    test('an absent start or stop result is treated as failure', () async {
      mockChannel((_) async => null);

      expect(await Service().start(), isFalse);
      expect(await Service().stop(), isFalse);
    });

    test('an absent shutdown result is treated as success', () async {
      mockChannel((_) async => null);

      expect(
        await Service().shutdown(),
        isTrue,
        reason:
            'shutdown defaults the opposite way from start/stop: a service '
            'that cannot answer is already gone',
      );
    });

    test('init and syncState fall back to an empty payload', () async {
      mockChannel((_) async => null);

      expect(await Service().init(), isEmpty);
      expect(
        await Service().syncState(
          const SharedState(
            stopTip: 'stopTip',
            startTip: 'startTip',
            localNetworkTip: 'localNetworkTip',
            currentProfileName: 'profile',
            stopText: 'stop',
            onlyStatisticsProxy: false,
          ),
        ),
        isEmpty,
      );
    });

    test('syncState sends the encoded shared state', () async {
      mockChannel((_) async => 'ok');
      const state = SharedState(
        stopTip: 'stopTip',
        startTip: 'startTip',
        localNetworkTip: 'localNetworkTip',
        currentProfileName: 'profile',
        stopText: 'stop',
        onlyStatisticsProxy: true,
      );

      expect(await Service().syncState(state), 'ok');

      final sent = json.decode(calls.single.arguments as String);
      expect(sent['currentProfileName'], 'profile');
      expect(sent['onlyStatisticsProxy'], isTrue);
    });
  });

  group('stop reports', () {
    late _RecordingStopListener listener;

    Future<void> reportStopped(Object? revision) async {
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            channelName,
            codec.encodeMethodCall(MethodCall('stopped', revision)),
            null,
          );
    }

    int lastRevision() => calls.last.arguments as int;

    setUp(() {
      mockChannel((_) async => true);
      listener = _RecordingStopListener();
      Service().addListener(listener);
    });

    tearDown(() => Service().removeListener(listener));

    test('every command carries a revision newer than the last', () async {
      await Service().start();
      final first = lastRevision();
      await Service().stop();

      expect(lastRevision(), greaterThan(first));
    });

    test(
      'a report for the start in force reaches the listeners once',
      () async {
        await Service().start();

        await reportStopped(lastRevision());
        await reportStopped(lastRevision());

        expect(listener.stops, 1);
      },
    );

    test('a report older than the newest command is dropped', () async {
      await Service().start();
      final stale = lastRevision();
      await Service().stop();
      await Service().start();

      await reportStopped(stale);

      expect(listener.stops, 0);
    });

    test(
      'a report is dropped while Flutter itself asked for the stop',
      () async {
        await Service().start();
        await Service().stop();

        await reportStopped(lastRevision());

        expect(listener.stops, 0);
      },
    );

    test('a throwing listener does not starve the next one', () async {
      final throwing = _ThrowingListener();
      Service().removeListener(listener);
      Service().addListener(throwing);
      Service().addListener(listener);
      addTearDown(() => Service().removeListener(throwing));
      await Service().start();

      await reportStopped(lastRevision());

      expect(listener.stops, 1);
    });
  });

  group('getRunTime', () {
    test('maps a millisecond stamp to a DateTime', () async {
      final stamp = DateTime.utc(2026, 8, 16).millisecondsSinceEpoch;
      mockChannel((_) async => stamp);

      expect(
        await Service().getRunTime(),
        DateTime.fromMillisecondsSinceEpoch(stamp),
      );
    });

    test('treats zero and a missing stamp as not running', () async {
      mockChannel((_) async => 0);
      expect(await Service().getRunTime(), isNull);

      mockChannel((_) async => null);
      expect(await Service().getRunTime(), isNull);
    });
  });

  group('invokeMethod', () {
    test('encodes the call and decodes the response envelope', () async {
      mockChannel(
        (_) async => utf8.encode(
          json.encode(
            const CoreMethodResponse(id: '7', result: {'up': 1}).toJson(),
          ),
        ),
      );

      final response = await Service().invokeMethod(
        const CoreMethodCall(
          id: '7',
          method: CoreMethod.getTraffic,
          arguments: true,
        ),
      );

      final sent =
          json.decode(utf8.decode(calls.single.arguments as Uint8List))
              as Map<String, Object?>;
      expect(calls.single.method, 'invokeMethod');
      expect(sent['id'], '7');
      expect(sent['method'], CoreMethod.getTraffic.name);
      expect(
        sent['arguments'],
        isTrue,
        reason: 'arguments stay structured JSON, never a pre-encoded string',
      );
      expect(response!.id, '7');
      expect(response.result, {'up': 1});
      expect(response.error, isNull);
    });

    test('decodes a large UTF-8 envelope off the calling isolate', () async {
      final names = List.generate(5000, (index) => '节点-$index');
      mockChannel(
        (_) async => utf8.encode(
          json.encode(CoreMethodResponse(id: '3', result: names).toJson()),
        ),
      );

      final response = await Service().invokeMethod(
        const CoreMethodCall(id: '3', method: CoreMethod.getProxies),
      );

      expect(response!.result, names);
    });

    test(
      'decodes a large getConnectionsDelta envelope into ConnectionsDelta',
      () async {
        final closed = List.generate(2000, (index) => 'conn-$index');
        mockChannel(
          (_) async => utf8.encode(
            json.encode(
              CoreMethodResponse(
                id: '9',
                result: {
                  'epoch': 4,
                  'full': false,
                  'total': 10,
                  'elapsedUs': 1000000,
                  'closed': closed,
                },
              ).toJson(),
            ),
          ),
        );

        final response = await Service().invokeMethod(
          const CoreMethodCall(id: '9', method: CoreMethod.getConnectionsDelta),
        );

        expect(response!.result, isA<ConnectionsDelta>());
        final delta = response.result as ConnectionsDelta;
        expect(delta.epoch, 4);
        expect(delta.elapsedUs, 1000000);
        expect(delta.closed, closed);
      },
    );

    test('decodes a binary json response frame inline and in worker', () async {
      Uint8List buildFrame(Object result) {
        final body = utf8.encode(
          json.encode(CoreMethodResponse(id: '5', result: result).toJson()),
        );
        final frame = Uint8List(binFrameHeaderSize + body.length);
        frame[0] = binFrameMagic;
        frame[1] = binFrameVersion;
        frame[2] = binKindResponseJson;
        frame.setRange(binFrameHeaderSize, frame.length, body);
        return frame;
      }

      mockChannel((_) async => buildFrame({'ok': true}));
      final small = await Service().invokeMethod(
        const CoreMethodCall(id: '5', method: CoreMethod.getConfig),
      );
      expect(small!.result, {'ok': true});

      final largeText = 'x' * 17000;
      mockChannel((_) async => buildFrame(largeText));
      final large = await Service().invokeMethod(
        const CoreMethodCall(id: '5', method: CoreMethod.getConfig),
      );
      expect(large!.result, largeText);
    });

    test('decodes a binary traffic pair response frame', () async {
      final frame = Uint8List(binFrameHeaderSize + 16);
      frame[0] = binFrameMagic;
      frame[1] = binFrameVersion;
      frame[2] = binKindTrafficPair;
      final view = ByteData.sublistView(frame);
      view.setUint32(4, 12, Endian.little);
      view.setInt64(8, 512, Endian.little);
      view.setInt64(16, 1024, Endian.little);
      mockChannel((_) async => frame);

      final response = await Service().invokeMethod(
        const CoreMethodCall(id: '12', method: CoreMethod.getTraffic),
      );

      expect(response!.id, '12');
      expect(response.result, {'up': 512, 'down': 1024});
    });

    test('returns null when the platform sends no envelope', () async {
      mockChannel((_) async => null);

      expect(
        await Service().invokeMethod(
          const CoreMethodCall(method: CoreMethod.getTraffic),
        ),
        isNull,
      );
    });

    test('returns null when the platform sends an empty envelope', () async {
      mockChannel((_) async => utf8.encode(''));

      expect(
        await Service().invokeMethod(
          const CoreMethodCall(method: CoreMethod.getTraffic),
        ),
        isNull,
      );
    });

    test('surfaces a Core error inside the envelope', () async {
      mockChannel(
        (_) async => utf8.encode(
          json.encode({
            'id': '1',
            'result': null,
            'error': {'code': 'unavailable', 'message': 'core down'},
          }),
        ),
      );

      final response = await Service().invokeMethod(
        const CoreMethodCall(id: '1', method: CoreMethod.getTraffic),
      );

      expect(response!.error, isNotNull);
      expect(response.error!.code, 'unavailable');
      expect(response.error!.message, 'core down');
    });

    test('decodes small and large binary connections delta frames', () async {
      Uint8List buildDelta(int reqId, List<String> closed) {
        final encoded = [for (final id in closed) utf8.encode(id)];
        final closedBytes = encoded.fold<int>(
          0,
          (sum, item) => sum + 2 + item.length,
        );
        final frame = Uint8List(
          binFrameHeaderSize + 8 + 1 + 4 + 8 + 4 + 4 + 4 + closedBytes,
        );
        frame[0] = binFrameMagic;
        frame[1] = binFrameVersion;
        frame[2] = binKindConnDelta;
        final view = ByteData.sublistView(frame);
        var pos = 4;
        view.setUint32(pos, reqId, Endian.little);
        pos += 4;
        view.setUint64(pos, 6, Endian.little);
        pos += 8;
        frame[pos++] = 0;
        view.setUint32(pos, closed.length, Endian.little);
        pos += 4;
        view.setInt64(pos, 500000, Endian.little);
        pos += 8;
        view.setUint32(pos, 0, Endian.little);
        pos += 4;
        view.setUint32(pos, 0, Endian.little);
        pos += 4;
        view.setUint32(pos, encoded.length, Endian.little);
        pos += 4;
        for (final id in encoded) {
          view.setUint16(pos, id.length, Endian.little);
          pos += 2;
          frame.setRange(pos, pos + id.length, id);
          pos += id.length;
        }
        return frame;
      }

      mockChannel((_) async => buildDelta(5, ['c1']));
      final small = await Service().invokeMethod(
        const CoreMethodCall(id: '5', method: CoreMethod.getConnectionsDelta),
      );
      expect((small!.result as ConnectionsDelta).closed, ['c1']);

      final many = List.generate(1800, (index) => 'conn-$index');
      mockChannel((_) async => buildDelta(6, many));
      final large = await Service().invokeMethod(
        const CoreMethodCall(id: '6', method: CoreMethod.getConnectionsDelta),
      );
      expect((large!.result as ConnectionsDelta).closed.length, many.length);
    });

    test('decodes binary and JSON responses with groupsParams', () async {
      final body = utf8.encode(
        json.encode({
          'id': '21',
          'result': {
            'all': ['Proxy'],
            'proxies': {
              'Proxy': {
                'name': 'Proxy',
                'type': 'Selector',
                'now': 'HK',
                'all': ['HK'],
              },
              'HK': {'name': 'HK', 'type': 'ss'},
            },
          },
        }),
      );
      final binFrame = Uint8List(binFrameHeaderSize + body.length);
      binFrame[0] = binFrameMagic;
      binFrame[1] = binFrameVersion;
      binFrame[2] = binKindResponseJson;
      ByteData.sublistView(binFrame).setUint32(4, 21, Endian.little);
      binFrame.setRange(binFrameHeaderSize, binFrame.length, body);

      const params = ProxiesGroupsDecodeParams(
        sortType: ProxiesSortType.none,
        delayMap: {},
        selectedMap: {},
        defaultTestUrl: 'http://1.1.1.1',
      );
      mockChannel((_) async => binFrame);
      final binResult = await Service().invokeMethod(
        const CoreMethodCall(id: '21', method: CoreMethod.getProxies),
        groupsParams: params,
      );
      expect((binResult!.result as List<Group>).single.name, 'Proxy');

      mockChannel((_) async => body);
      final jsonResult = await Service().invokeMethod(
        const CoreMethodCall(id: '21', method: CoreMethod.getProxies),
        groupsParams: params,
      );
      expect((jsonResult!.result as List<Group>).single.name, 'Proxy');

      final smallResp = utf8.encode(
        json.encode(const CoreMethodResponse(id: '22', result: true).toJson()),
      );
      final smallBin = Uint8List(binFrameHeaderSize + smallResp.length);
      smallBin[0] = binFrameMagic;
      smallBin[1] = binFrameVersion;
      smallBin[2] = binKindResponseJson;
      ByteData.sublistView(smallBin).setUint32(4, 22, Endian.little);
      smallBin.setRange(binFrameHeaderSize, smallBin.length, smallResp);
      mockChannel((_) async => smallBin);
      final boolResult = await Service().invokeMethod(
        const CoreMethodCall(id: '22', method: CoreMethod.getIsInit),
      );
      expect(boolResult!.result, isTrue);

      final largePayload = CoreMethodResponse(
        id: '23',
        result: 'x' * 17000,
      ).toJson();
      final largeResp = utf8.encode(json.encode(largePayload));
      final largeBin = Uint8List(binFrameHeaderSize + largeResp.length);
      largeBin[0] = binFrameMagic;
      largeBin[1] = binFrameVersion;
      largeBin[2] = binKindResponseJson;
      ByteData.sublistView(largeBin).setUint32(4, 23, Endian.little);
      largeBin.setRange(binFrameHeaderSize, largeBin.length, largeResp);
      mockChannel((_) async => largeBin);
      final largeResult = await Service().invokeMethod(
        const CoreMethodCall(id: '23', method: CoreMethod.getIsInit),
      );
      expect((largeResult!.result as String).length, 17000);
    });
  });

  group('event dispatch', () {
    test('fans a batched event list out to every listener', () async {
      final first = _RecordingListener();
      final second = _RecordingListener();
      Service().addListener(first);
      Service().addListener(second);
      addTearDown(() {
        Service().removeListener(first);
        Service().removeListener(second);
      });

      await emitFromPlatform([
        {'type': CoreEventType.crash.name, 'data': 'boom'},
        {'type': CoreEventType.loaded.name, 'data': 'provider'},
      ]);

      for (final listener in [first, second]) {
        expect(listener.events.map((event) => event.type), [
          CoreEventType.crash,
          CoreEventType.loaded,
        ]);
        expect(listener.events.first.data, 'boom');
      }
    });

    test('accepts a single event object as well as a list', () async {
      final listener = _RecordingListener();
      Service().addListener(listener);
      addTearDown(() => Service().removeListener(listener));

      await emitFromPlatform({
        'type': CoreEventType.crash.name,
        'data': 'boom',
      });

      expect(listener.events.single.type, CoreEventType.crash);
    });

    test('a throwing listener does not starve the others', () async {
      final throwing = _ThrowingListener();
      final healthy = _RecordingListener();
      Service().addListener(throwing);
      Service().addListener(healthy);
      addTearDown(() {
        Service().removeListener(throwing);
        Service().removeListener(healthy);
      });

      await emitFromPlatform([
        {'type': CoreEventType.crash.name, 'data': 'boom'},
      ]);

      expect(throwing.called, isTrue);
      expect(healthy.events.single.type, CoreEventType.crash);
    });

    test('mutating listeners during dispatch does not throw', () async {
      final second = _RecordingListener();
      final mutating = _MutatingListener(second);
      Service().addListener(mutating);
      Service().addListener(second);
      addTearDown(() {
        Service().removeListener(mutating);
        Service().removeListener(second);
      });

      await expectLater(
        emitFromPlatform([
          {'type': CoreEventType.crash.name, 'data': 'boom'},
        ]),
        completes,
      );
    });

    test('an unparsable event is dropped without losing the batch', () async {
      final listener = _RecordingListener();
      Service().addListener(listener);
      addTearDown(() => Service().removeListener(listener));

      await emitFromPlatform([
        {'type': 'notAnEventType'},
        {'type': CoreEventType.crash.name, 'data': 'boom'},
      ]);

      expect(listener.events.single.type, CoreEventType.crash);
    });

    test('a removed listener stops receiving events', () async {
      final listener = _RecordingListener();
      Service().addListener(listener);
      expect(Service().hasListeners, isTrue);
      Service().removeListener(listener);
      expect(Service().hasListeners, isFalse);

      await emitFromPlatform([
        {'type': CoreEventType.crash.name, 'data': 'boom'},
      ]);

      expect(listener.events, isEmpty);
    });

    test('an unknown platform method is reported as unimplemented', () async {
      final unknown = await TestDefaultBinaryMessengerBinding
          .instance
          .defaultBinaryMessenger
          .handlePlatformMessage(
            channelName,
            codec.encodeMethodCall(const MethodCall('nope')),
            null,
          );
      final known = await TestDefaultBinaryMessengerBinding
          .instance
          .defaultBinaryMessenger
          .handlePlatformMessage(
            channelName,
            codec.encodeMethodCall(const MethodCall('event', '')),
            null,
          );

      expect(
        unknown,
        isNull,
        reason:
            'the handler throws MissingPluginException, which a method channel '
            'answers with a null reply rather than an error envelope',
      );
      expect(known, isNotNull);
    });

    test('preserves FIFO order between large and small byte events', () async {
      final listener = _RecordingListener();
      Service().addListener(listener);
      addTearDown(() => Service().removeListener(listener));

      final largeBody = utf8.encode(
        json.encode(
          CoreMethodCall(
            method: CoreMethod.message,
            arguments: [
              {'type': CoreEventType.loaded.name, 'data': 'p' * 17000},
            ],
          ).toJson(),
        ),
      );
      final largeFrame = Uint8List(binFrameHeaderSize + largeBody.length);
      largeFrame[0] = binFrameMagic;
      largeFrame[1] = binFrameVersion;
      largeFrame[2] = binKindEventBatchJson;
      largeFrame.setRange(binFrameHeaderSize, largeFrame.length, largeBody);

      final smallBody = utf8.encode(
        json.encode(
          CoreMethodCall(
            method: CoreMethod.message,
            arguments: [
              {'type': CoreEventType.loaded.name, 'data': 'tail'},
            ],
          ).toJson(),
        ),
      );
      final smallFrame = Uint8List(binFrameHeaderSize + smallBody.length);
      smallFrame[0] = binFrameMagic;
      smallFrame[1] = binFrameVersion;
      smallFrame[2] = binKindEventBatchJson;
      smallFrame.setRange(binFrameHeaderSize, smallFrame.length, smallBody);

      final first = TestDefaultBinaryMessengerBinding
          .instance
          .defaultBinaryMessenger
          .handlePlatformMessage(
            channelName,
            codec.encodeMethodCall(MethodCall('event', largeFrame)),
            null,
          );
      final second = TestDefaultBinaryMessengerBinding
          .instance
          .defaultBinaryMessenger
          .handlePlatformMessage(
            channelName,
            codec.encodeMethodCall(MethodCall('event', smallFrame)),
            null,
          );
      await Future.wait([first, second]);

      expect(listener.events.length, 2);
      expect((listener.events[0].data as String).length, 17000);
      expect(listener.events[1].data, 'tail');
    });

    test('ignores empty, non-map, and invalid byte event payloads', () async {
      final listener = _RecordingListener();
      Service().addListener(listener);
      addTearDown(() => Service().removeListener(listener));

      Future<void> sendBytes(Uint8List bytes) async {
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        await messenger.handlePlatformMessage(
          channelName,
          codec.encodeMethodCall(MethodCall('event', bytes)),
          null,
        );
      }

      await sendBytes(Uint8List(0));
      await sendBytes(Uint8List.fromList(utf8.encode('[1,2,3]')));
      await sendBytes(Uint8List.fromList(utf8.encode('{broken')));
      expect(listener.events, isEmpty);
    });

    test(
      'delivers large binary event batch to onServiceDecodedBatch',
      () async {
        final listener = _DecodedBatchListener();
        Service().addListener(listener);
        addTearDown(() => Service().removeListener(listener));

        final body = utf8.encode(
          json.encode(
            CoreMethodCall(
              method: CoreMethod.message,
              arguments: [
                {
                  'type': CoreEventType.log.name,
                  'data': {'LogLevel': 'info', 'Payload': 'l' * 17000},
                },
                {
                  'type': CoreEventType.delay.name,
                  'data': {'name': 'D1', 'url': 'http://1.1.1.1', 'value': 18},
                },
                {'type': CoreEventType.loaded.name, 'data': 'provider-z'},
              ],
            ).toJson(),
          ),
        );
        final frame = Uint8List(binFrameHeaderSize + body.length);
        frame[0] = binFrameMagic;
        frame[1] = binFrameVersion;
        frame[2] = binKindEventBatchJson;
        frame.setRange(binFrameHeaderSize, frame.length, body);

        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              channelName,
              codec.encodeMethodCall(MethodCall('event', frame)),
              null,
            );

        final batch = listener.batches.single;
        expect(batch.logs.single.payload.length, 17000);
        expect(batch.delays.single.value, 18);
        expect(batch.otherEvents.single.data, 'provider-z');
      },
    );

    test(
      'drops empty large binary event batch and malformed large payload',
      () async {
        final listener = _DecodedBatchListener();
        Service().addListener(listener);
        addTearDown(() => Service().removeListener(listener));

        Future<void> sendBytes(Uint8List bytes) async {
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          await messenger.handlePlatformMessage(
            channelName,
            codec.encodeMethodCall(MethodCall('event', bytes)),
            null,
          );
        }

        final emptyJson = json.encode(
          const CoreMethodCall(
            method: CoreMethod.message,
            arguments: [],
          ).toJson(),
        );
        final emptyBody = utf8.encode('$emptyJson${' ' * 17000}');
        final emptyFrame = Uint8List(binFrameHeaderSize + emptyBody.length);
        emptyFrame[0] = binFrameMagic;
        emptyFrame[1] = binFrameVersion;
        emptyFrame[2] = binKindEventBatchJson;
        emptyFrame.setRange(binFrameHeaderSize, emptyFrame.length, emptyBody);

        await sendBytes(emptyFrame);
        await sendBytes(
          Uint8List.fromList(utf8.encode('{broken${' ' * 17000}')),
        );
        expect(listener.batches, isEmpty);
      },
    );

    test('delivers small raw and binary byte event batches inline', () async {
      final listener = _RecordingListener();
      final noopListener = _RecordingStopListener();
      Service().addListener(listener);
      Service().addListener(noopListener);
      addTearDown(() {
        Service().removeListener(listener);
        Service().removeListener(noopListener);
      });

      Future<void> sendBytes(Uint8List bytes) async {
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        await messenger.handlePlatformMessage(
          channelName,
          codec.encodeMethodCall(MethodCall('event', bytes)),
          null,
        );
      }

      final rawBody = Uint8List.fromList(
        utf8.encode(
          json.encode(
            const CoreMethodCall(
              method: CoreMethod.message,
              arguments: [
                {'type': 'loaded', 'data': 'raw-inline'},
              ],
            ).toJson(),
          ),
        ),
      );
      final binaryFrame = Uint8List(binFrameHeaderSize + rawBody.length);
      binaryFrame[0] = binFrameMagic;
      binaryFrame[1] = binFrameVersion;
      binaryFrame[2] = binKindEventBatchJson;
      binaryFrame.setRange(binFrameHeaderSize, binaryFrame.length, rawBody);

      await sendBytes(rawBody);
      await sendBytes(binaryFrame);

      expect(listener.events.map((event) => event.data), [
        'raw-inline',
        'raw-inline',
      ]);
    });
  });

  group('getTrafficHistory', () {
    test('returns null when platform returns null', () async {
      mockChannel((_) async => null);

      expect(await Service().getTrafficHistory(), isNull);
      expect(calls.single.method, 'getTrafficHistory');
    });

    test('decodes samples and baseline from Int64List', () async {
      final response = <String, Object?>{
        'samples': Int64List.fromList([10, 20, 30, 40]),
        'lastTotalUp': 1000,
        'lastTotalDown': 2000,
        'ageMillis': 350,
      };
      mockChannel((_) async => response);

      final snapshot = await Service().getTrafficHistory();

      expect(snapshot!.samples, const [
        Traffic(up: 10, down: 20),
        Traffic(up: 30, down: 40),
      ]);
      expect(snapshot.lastTotal, const Traffic(up: 1000, down: 2000));
      expect(snapshot.age, const Duration(milliseconds: 350));
    });

    test('omits baseline when age or totals are negative', () async {
      final response = <String, Object?>{
        'samples': [100, 200, 300],
        'lastTotalUp': -1,
        'lastTotalDown': -1,
        'ageMillis': -1,
      };
      mockChannel((_) async => response);

      final snapshot = await Service().getTrafficHistory();

      expect(snapshot!.samples, const [Traffic(up: 100, down: 200)]);
      expect(snapshot.lastTotal, isNull);
      expect(snapshot.age, isNull);
    });
  });
}
