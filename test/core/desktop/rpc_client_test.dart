import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:fl_clash/core/binary_proto.dart';
import 'package:fl_clash/core/connection_delta.dart';
import 'package:fl_clash/core/decode_worker.dart';
import 'package:fl_clash/core/desktop/rpc_client.dart';
import 'package:fl_clash/core/desktop/transport.dart';
import 'package:fl_clash/core/event.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

Future<Map<String, Object?>> _sentRequest(
  FakeDesktopCoreTransport transport,
) async {
  await pumpEventQueue();
  return jsonDecode(transport.sentMessages.single) as Map<String, Object?>;
}

void main() {
  test('correlates a response and ignores a late duplicate', () async {
    final transport = FakeDesktopCoreTransport.connected();
    final client = CoreRpcClient(transport);
    final invocation = client.invoke<bool>(method: CoreMethod.getIsInit);
    final request = await _sentRequest(transport);

    transport.addJson({'id': request['id'], 'result': true});
    expect(await invocation, isTrue);
    transport.addJson({'id': request['id'], 'result': false});
    await pumpEventQueue();

    expect(client.pendingCount, 0);
    await client.close();
    await transport.close();
  });

  test('disconnect fails every pending request exactly once', () async {
    final transport = FakeDesktopCoreTransport.connected();
    final client = CoreRpcClient(transport);
    final invocation = client.invoke<bool>(method: CoreMethod.getIsInit);
    await _sentRequest(transport);

    transport.disconnect(1);

    await expectLater(
      invocation,
      throwsA(
        isA<CoreMethodException>().having(
          (error) => error.code,
          'code',
          'transport_disconnected',
        ),
      ),
    );
    expect(client.pendingCount, 0);
    await client.close();
    await transport.close();
  });

  test('maps a Core error envelope to CoreMethodException', () async {
    final transport = FakeDesktopCoreTransport.connected();
    final client = CoreRpcClient(transport);
    final invocation = client.invoke<bool>(method: CoreMethod.getIsInit);
    final request = await _sentRequest(transport);

    transport.addJson({
      'id': request['id'],
      'error': {
        'code': 'core_error',
        'message': 'Core rejected the request',
        'details': 'details',
      },
    });

    await expectLater(
      invocation,
      throwsA(
        isA<CoreMethodException>()
            .having((error) => error.code, 'code', 'core_error')
            .having((error) => error.details, 'details', 'details'),
      ),
    );
    await client.close();
    await transport.close();
  });

  test('maps send failures to a transport error', () async {
    final transport = FakeDesktopCoreTransport.connected()
      ..sendError = StateError('send failed');
    final client = CoreRpcClient(transport);

    await expectLater(
      client.invoke<bool>(method: CoreMethod.getIsInit),
      throwsA(
        isA<CoreMethodException>().having(
          (error) => error.code,
          'code',
          'transport_error',
        ),
      ),
    );
    expect(client.pendingCount, 0);
    await client.close();
    await transport.close();
  });

  test('request timeout cleans only that pending request', () async {
    final transport = FakeDesktopCoreTransport.connected();
    final client = CoreRpcClient(transport);

    final result = await client.invoke<bool>(
      method: CoreMethod.getIsInit,
      timeout: Duration.zero,
    );

    expect(result, isNull);
    expect(client.pendingCount, 0);
    await client.close();
    await transport.close();
  });

  test('waiting for a connection never outlives the request timeout', () async {
    final transport = FakeDesktopCoreTransport();
    final client = CoreRpcClient(transport);
    final stopwatch = Stopwatch()..start();

    final result = await client.invoke<bool>(
      method: CoreMethod.asyncTestDelay,
      timeout: const Duration(milliseconds: 150),
    );

    expect(result, isNull);
    expect(stopwatch.elapsed, lessThan(const Duration(seconds: 5)));
    expect(transport.sentMessages, isEmpty);
    expect(client.pendingCount, 0);
    await client.close();
    await transport.close();
  });

  test('a silent link times out the pending request', () async {
    final transport = FakeDesktopCoreTransport.connected();
    final client = CoreRpcClient(transport);

    final result = await client.invoke<bool>(
      method: CoreMethod.getIsInit,
      timeout: const Duration(milliseconds: 150),
    );

    expect(result, isNull);
    expect(client.pendingCount, 0);
    await client.close();
    await transport.close();
  });

  test('a pending request survives while Core answers its siblings', () async {
    final transport = FakeDesktopCoreTransport.connected();
    final client = CoreRpcClient(transport);
    const timeout = Duration(milliseconds: 300);

    final slow = client.invoke<bool>(
      method: CoreMethod.asyncTestDelay,
      timeout: timeout,
    );
    final sibling = client.invoke<bool>(
      method: CoreMethod.asyncTestDelay,
      timeout: timeout,
    );
    await pumpEventQueue();
    final requests = transport.sentMessages
        .map((message) => jsonDecode(message) as Map<String, Object?>)
        .toList();
    expect(requests, hasLength(2));

    await Future<void>.delayed(const Duration(milliseconds: 200));
    transport.addJson({'id': requests[1]['id'], 'result': true});
    expect(await sibling, isTrue);

    // Past the original window, but the link proved itself 200ms in.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(client.pendingCount, 1);
    transport.addJson({'id': requests[0]['id'], 'result': true});
    expect(await slow, isTrue);

    await client.close();
    await transport.close();
  });

  test('extension is capped so a wedged request still fails', () async {
    final transport = FakeDesktopCoreTransport.connected();
    final client = CoreRpcClient(transport);
    const timeout = Duration(milliseconds: 200);

    final wedged = client.invoke<bool>(
      method: CoreMethod.asyncTestDelay,
      timeout: timeout,
    );
    await pumpEventQueue();
    final request = jsonDecode(transport.sentMessages.first) as Map;

    // Core stays chatty about everything except this request.
    final chatter = Timer.periodic(
      const Duration(milliseconds: 50),
      (_) => transport.addJson({'id': 'other', 'result': true}),
    );
    addTearDown(chatter.cancel);

    expect(await wedged, isNull);
    expect(client.pendingCount, 0);
    expect(request['id'], isNotNull);

    await client.close();
    await transport.close();
  });

  test(
    'a long request budget stops extending once the grace is spent',
    () async {
      const timeout = Duration(milliseconds: 200);
      const grace = Duration(milliseconds: 100);
      expect(timeout + grace, lessThan(timeout * 3));

      final transport = FakeDesktopCoreTransport.connected();
      final client = CoreRpcClient(transport, extensionGrace: grace);

      final stopwatch = Stopwatch()..start();
      final wedged = client.invoke<bool>(
        method: CoreMethod.getIsInit,
        timeout: timeout,
      );
      final chatter = Timer.periodic(
        const Duration(milliseconds: 30),
        (_) => transport.addJson({'id': 'other', 'result': true}),
      );
      addTearDown(chatter.cancel);

      expect(await wedged, isNull);
      expect(stopwatch.elapsed, lessThan(const Duration(milliseconds: 500)));
      expect(client.pendingCount, 0);

      await client.close();
      await transport.close();
    },
  );

  test('malformed data does not terminate response processing', () async {
    final transport = FakeDesktopCoreTransport.connected();
    final client = CoreRpcClient(transport);
    transport.addFrame(Uint8List.fromList(utf8.encode('{invalid')));
    final invocation = client.invoke<bool>(method: CoreMethod.getIsInit);
    final request = await _sentRequest(transport);

    transport.addJson({'id': request['id'], 'result': true});

    expect(await invocation, isTrue);
    await client.close();
    await transport.close();
  });

  test('forwards Core message events', () async {
    final transport = FakeDesktopCoreTransport.connected();
    final client = CoreRpcClient(transport);
    final listener = _LoadedListener();
    coreEventManager.addListener(listener);

    transport.addJson({
      'method': CoreMethod.message.name,
      'arguments': {'type': 'loaded', 'data': 'provider-a'},
    });

    expect(await listener.loaded.future, 'provider-a');
    coreEventManager.removeListener(listener);
    await client.close();
    await transport.close();
  });

  test('close fails pending requests and is idempotent', () async {
    final transport = FakeDesktopCoreTransport.connected();
    final client = CoreRpcClient(transport);
    final invocation = client.invoke<bool>(method: CoreMethod.getIsInit);
    await _sentRequest(transport);

    final failure = expectLater(
      invocation,
      throwsA(
        isA<CoreMethodException>().having(
          (error) => error.code,
          'code',
          'transport_disconnected',
        ),
      ),
    );
    await client.close();
    await client.close();

    await failure;
    expect(client.pendingCount, 0);
    await transport.close();
  });

  test('decodes large frames via background worker isolate', () async {
    final transport = FakeDesktopCoreTransport.connected();
    final client = CoreRpcClient(transport);
    final invocation = client.invoke<Map<String, dynamic>>(
      method: CoreMethod.getConnections,
    );
    final request = await _sentRequest(transport);
    final payload = 'x' * (20 * 1024);

    transport.addJson({
      'id': request['id'],
      'result': {'payload': payload},
    });

    final result = await invocation;
    expect(result?['payload'], payload);
    expect(client.pendingCount, 0);
    await client.close();
    await transport.close();
  });

  test('transport failure before connection fails without waiting', () async {
    final transport = FakeDesktopCoreTransport();
    final client = CoreRpcClient(transport);
    final invocation = client.invoke<bool>(method: CoreMethod.getIsInit);

    transport.fail(StateError('bind failed'));

    await expectLater(
      invocation,
      throwsA(
        isA<CoreMethodException>().having(
          (error) => error.code,
          'code',
          'transport_error',
        ),
      ),
    );
    expect(client.pendingCount, 0);
    await client.close();
    await transport.close();
  });

  test('polling request times out even when siblings reply', () async {
    final transport = FakeDesktopCoreTransport.connected();
    final client = CoreRpcClient(transport);
    final stopwatch = Stopwatch()..start();

    final wedged = client.invoke<Object?>(
      method: CoreMethod.getConnectionsDelta,
      timeout: const Duration(milliseconds: 200),
    );
    final chatter = Timer.periodic(
      const Duration(milliseconds: 40),
      (_) => transport.addJson({'id': 'other', 'result': true}),
    );
    addTearDown(chatter.cancel);

    expect(await wedged, isNull);
    chatter.cancel();
    expect(stopwatch.elapsed, lessThan(const Duration(milliseconds: 450)));
    expect(client.pendingCount, 0);
    await client.close();
    await transport.close();
  });

  test(
    'decodes large getConnectionsDelta frame into ConnectionsDelta',
    () async {
      final transport = FakeDesktopCoreTransport.connected();
      final client = CoreRpcClient(transport);
      final invocation = client.invoke<Object?>(
        method: CoreMethod.getConnectionsDelta,
      );
      final request = await _sentRequest(transport);
      final closed = List.generate(2000, (index) => 'conn-$index');

      transport.addJson({
        'id': request['id'],
        'result': {
          'epoch': 7,
          'full': false,
          'total': 12,
          'elapsedUs': 950000,
          'closed': closed,
        },
      });

      final result = await invocation;
      expect(result, isA<ConnectionsDelta>());
      final delta = result as ConnectionsDelta;
      expect(delta.epoch, 7);
      expect(delta.elapsedUs, 950000);
      expect(delta.closed, closed);
      await client.close();
      await transport.close();
    },
  );

  test('recognizes RPC response envelopes without full decoding', () {
    final response = Uint8List.fromList(
      utf8.encode('{"id":"42","result":true}'),
    );
    final event = Uint8List.fromList(
      utf8.encode('{"method":"message","arguments":[]}'),
    );
    expect(looksLikeRpcResponse(response), isTrue);
    expect(peekRpcResponseId(response), '42');
    expect(looksLikeRpcResponse(event), isFalse);
    expect(peekRpcResponseId(event), isNull);

    final binResp = Uint8List(binFrameHeaderSize);
    binResp[0] = binFrameMagic;
    binResp[1] = binFrameVersion;
    binResp[2] = binKindResponseJson;
    ByteData.sublistView(binResp).setUint32(4, 99, Endian.little);
    expect(looksLikeRpcResponse(binResp), isTrue);
    expect(peekRpcResponseId(binResp), '99');

    final binEvent = Uint8List(binFrameHeaderSize);
    binEvent[0] = binFrameMagic;
    binEvent[1] = binFrameVersion;
    binEvent[2] = binKindEventBatchJson;
    expect(looksLikeRpcResponse(binEvent), isFalse);
    expect(peekRpcResponseId(binEvent), isNull);
  });

  test('decodes binary traffic pair and ignores truncated frame', () async {
    final transport = FakeDesktopCoreTransport.connected();
    final client = CoreRpcClient(transport);
    final invocation = client.invoke<Traffic>(method: CoreMethod.getTraffic);
    final request = await _sentRequest(transport);
    final reqId = int.parse(request['id'] as String);

    final truncated = Uint8List(binFrameHeaderSize + 4);
    truncated[0] = binFrameMagic;
    truncated[1] = binFrameVersion;
    truncated[2] = binKindTrafficPair;
    transport.addFrame(truncated);

    final frame = Uint8List(binFrameHeaderSize + 16);
    frame[0] = binFrameMagic;
    frame[1] = binFrameVersion;
    frame[2] = binKindTrafficPair;
    final view = ByteData.sublistView(frame);
    view.setUint32(4, reqId, Endian.little);
    view.setInt64(8, 2048, Endian.little);
    view.setInt64(16, 4096, Endian.little);
    transport.addFrame(frame);

    expect(await invocation, const Traffic(up: 2048, down: 4096));
    await client.close();
    await transport.close();
  });

  test('decodes binary delta, json response, and control frames', () async {
    final transport = FakeDesktopCoreTransport.connected();
    final client = CoreRpcClient(transport);
    final deltaCall = client.invoke<Object?>(
      method: CoreMethod.getConnectionsDelta,
    );
    await pumpEventQueue();
    final firstReq = jsonDecode(transport.sentMessages.first) as Map;
    final deltaReqId = int.parse(firstReq['id'] as String);

    transport.addFrame(encodeBinaryControlFrame(binCtrlShmReady));

    final idBytes = utf8.encode('c1');
    final deltaFrame = Uint8List(
      binFrameHeaderSize + 8 + 1 + 4 + 8 + 4 + 4 + 2 + idBytes.length + 16 + 4,
    );
    deltaFrame[0] = binFrameMagic;
    deltaFrame[1] = binFrameVersion;
    deltaFrame[2] = binKindConnDelta;
    final dv = ByteData.sublistView(deltaFrame);
    var pos = 4;
    dv.setUint32(pos, deltaReqId, Endian.little);
    pos += 4;
    dv.setUint64(pos, 5, Endian.little);
    pos += 8;
    deltaFrame[pos++] = 0;
    dv.setUint32(pos, 1, Endian.little);
    pos += 4;
    dv.setInt64(pos, 500000, Endian.little);
    pos += 8;
    dv.setUint32(pos, 0, Endian.little);
    pos += 4;
    dv.setUint32(pos, 1, Endian.little);
    pos += 4;
    dv.setUint16(pos, idBytes.length, Endian.little);
    pos += 2;
    deltaFrame.setRange(pos, pos + idBytes.length, idBytes);
    pos += idBytes.length;
    dv.setInt64(pos, 10, Endian.little);
    pos += 8;
    dv.setInt64(pos, 20, Endian.little);
    pos += 8;
    dv.setUint32(pos, 0, Endian.little);
    transport.addFrame(deltaFrame);

    final delta = await deltaCall as ConnectionsDelta;
    expect(delta.epoch, 5);
    expect(delta.updates.single.id, 'c1');

    final boolCall = client.invoke<bool>(method: CoreMethod.getIsInit);
    await pumpEventQueue();
    final secondReq = jsonDecode(transport.sentMessages.last) as Map;
    final boolReqId = int.parse(secondReq['id'] as String);
    final body = utf8.encode(jsonEncode({'id': '$boolReqId', 'result': true}));
    final respFrame = Uint8List(binFrameHeaderSize + body.length);
    respFrame[0] = binFrameMagic;
    respFrame[1] = binFrameVersion;
    respFrame[2] = binKindResponseJson;
    ByteData.sublistView(respFrame).setUint32(4, boolReqId, Endian.little);
    respFrame.setRange(binFrameHeaderSize, respFrame.length, body);
    transport.addFrame(respFrame);

    expect(await boolCall, isTrue);
    await client.close();
    await transport.close();
  });

  test('decodes large binary event batch through worker', () async {
    final transport = FakeDesktopCoreTransport.connected();
    final client = CoreRpcClient(transport);
    final listener = _LoadedListener();
    coreEventManager.addListener(listener);
    addTearDown(() => coreEventManager.removeListener(listener));

    final filler = 'p' * 17000;
    final body = utf8.encode(
      jsonEncode({
        'method': CoreMethod.message.name,
        'arguments': [
          {'type': CoreEventType.loaded.name, 'data': filler},
        ],
      }),
    );
    final frame = Uint8List(binFrameHeaderSize + body.length);
    frame[0] = binFrameMagic;
    frame[1] = binFrameVersion;
    frame[2] = binKindEventBatchJson;
    frame.setRange(binFrameHeaderSize, frame.length, body);
    transport.addFrame(frame);

    expect(
      await listener.loaded.future.timeout(const Duration(seconds: 5)),
      filler,
    );
    await client.close();
    await transport.close();
  });

  test('decodes large binary connections delta through worker', () async {
    final transport = FakeDesktopCoreTransport.connected();
    final client = CoreRpcClient(transport);
    final call = client.invoke<Object?>(method: CoreMethod.getConnectionsDelta);
    final request = await _sentRequest(transport);
    final reqId = int.parse(request['id'] as String);
    final ids = List.generate(1500, (index) => utf8.encode('conn-$index'));
    final closedBytes = ids.fold<int>(0, (sum, item) => sum + 2 + item.length);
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
    view.setUint64(pos, 11, Endian.little);
    pos += 8;
    frame[pos++] = 0;
    view.setUint32(pos, ids.length, Endian.little);
    pos += 4;
    view.setInt64(pos, 750000, Endian.little);
    pos += 8;
    view.setUint32(pos, 0, Endian.little);
    pos += 4;
    view.setUint32(pos, 0, Endian.little);
    pos += 4;
    view.setUint32(pos, ids.length, Endian.little);
    pos += 4;
    for (final id in ids) {
      view.setUint16(pos, id.length, Endian.little);
      pos += 2;
      frame.setRange(pos, pos + id.length, id);
      pos += id.length;
    }
    transport.addFrame(frame);

    final delta = await call as ConnectionsDelta;
    expect(delta.epoch, 11);
    expect(delta.elapsedUs, 750000);
    expect(delta.closed.length, ids.length);
    await client.close();
    await transport.close();
  });

  test('invokeGroups decodes proxies response in worker', () async {
    final transport = FakeDesktopCoreTransport.connected();
    final client = CoreRpcClient(transport);
    final call = client.invokeGroups(
      const ProxiesGroupsDecodeParams(
        sortType: ProxiesSortType.none,
        delayMap: {},
        selectedMap: {},
        defaultTestUrl: 'http://1.1.1.1',
      ),
    );
    final request = await _sentRequest(transport);
    transport.addJson({
      'id': request['id'],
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
    });

    final groups = await call;
    expect(groups, isNotNull);
    expect(groups!.single.name, 'Proxy');
    expect(groups.single.all.single.name, 'HK');
    await client.close();
    await transport.close();
  });

  test(
    'fails pending request on truncated binary traffic or delta frame',
    () async {
      final transport = FakeDesktopCoreTransport.connected();
      final client = CoreRpcClient(transport);

      final trafficCall = client.invoke<Traffic>(method: CoreMethod.getTraffic);
      await pumpEventQueue();
      final trafficReq = jsonDecode(transport.sentMessages.last) as Map;
      final trafficReqId = int.parse(trafficReq['id'] as String);
      final badTraffic = Uint8List(binFrameHeaderSize + 4);
      badTraffic[0] = binFrameMagic;
      badTraffic[1] = binFrameVersion;
      badTraffic[2] = binKindTrafficPair;
      ByteData.sublistView(
        badTraffic,
      ).setUint32(4, trafficReqId, Endian.little);
      transport.addFrame(badTraffic);

      await expectLater(
        trafficCall,
        throwsA(
          isA<CoreMethodException>().having(
            (error) => error.code,
            'code',
            'protocol_error',
          ),
        ),
      );

      final deltaCall = client.invoke<Object?>(
        method: CoreMethod.getConnectionsDelta,
      );
      await pumpEventQueue();
      final deltaReq = jsonDecode(transport.sentMessages.last) as Map;
      final deltaReqId = int.parse(deltaReq['id'] as String);
      final badDelta = Uint8List(binFrameHeaderSize + 4);
      badDelta[0] = binFrameMagic;
      badDelta[1] = binFrameVersion;
      badDelta[2] = binKindConnDelta;
      ByteData.sublistView(badDelta).setUint32(4, deltaReqId, Endian.little);
      transport.addFrame(badDelta);

      await expectLater(
        deltaCall,
        throwsA(
          isA<CoreMethodException>().having(
            (error) => error.code,
            'code',
            'protocol_error',
          ),
        ),
      );
      expect(client.pendingCount, 0);
      await client.close();
      await transport.close();
    },
  );

  test('decodes native buffers through FrameDecodeWorker', () async {
    final freeAddr = _lookupLibcFree();
    if (freeAddr == null) {
      return;
    }
    final decodedCompleter = Completer<Object?>();
    final worker = FrameDecodeWorker(
      onResult: (decoded, error) {
        if (error != null) {
          decodedCompleter.completeError(error);
        } else {
          decodedCompleter.complete(decoded);
        }
      },
    );

    final jsonBytes = utf8.encode(jsonEncode({'id': '1', 'result': 'ok'}));
    final ptr1 = malloc<ffi.Uint8>(jsonBytes.length);
    ptr1.asTypedList(jsonBytes.length).setAll(0, jsonBytes);
    final res = await worker.decodeNativeBuffer(
      address: ptr1.address,
      length: jsonBytes.length,
      freeFnAddress: freeAddr,
    );
    expect(res, {'id': '1', 'result': 'ok'});

    final ptr2 = malloc<ffi.Uint8>(jsonBytes.length);
    ptr2.asTypedList(jsonBytes.length).setAll(0, jsonBytes);
    worker.enqueueNativeBuffer(
      address: ptr2.address,
      length: jsonBytes.length,
      freeFnAddress: freeAddr,
    );
    expect(await decodedCompleter.future, {'id': '1', 'result': 'ok'});

    worker.close();

    final ptr3 = malloc<ffi.Uint8>(jsonBytes.length);
    ptr3.asTypedList(jsonBytes.length).setAll(0, jsonBytes);
    await expectLater(
      worker.decodeNativeBuffer(
        address: ptr3.address,
        length: jsonBytes.length,
        freeFnAddress: freeAddr,
      ),
      throwsStateError,
    );

    final ptr4 = malloc<ffi.Uint8>(jsonBytes.length);
    ptr4.asTypedList(jsonBytes.length).setAll(0, jsonBytes);
    worker.enqueueNativeBuffer(
      address: ptr4.address,
      length: jsonBytes.length,
      freeFnAddress: freeAddr,
    );
  });

  test('handles inline raw native frames via NativeFrameTransport', () async {
    final inner = FakeDesktopCoreTransport.connected();
    final native = _FakeNativeTransport(inner);
    final binding = DesktopCoreTransportBinding(native);
    final client = CoreRpcClient(binding);
    expect(native.rawHandler, isNotNull);

    void deliverInline(Uint8List frame) {
      final ptr = malloc<ffi.Uint8>(frame.length);
      try {
        ptr.asTypedList(frame.length).setAll(0, frame);
        expect(native.rawHandler!(ptr.address, frame.length, 0, 0), isTrue);
      } finally {
        malloc.free(ptr);
      }
    }

    deliverInline(encodeBinaryControlFrame(binCtrlShmReady));

    final trafficCall = client.invoke<Traffic>(method: CoreMethod.getTraffic);
    await pumpEventQueue();
    final trafficReq = jsonDecode(inner.sentMessages.last) as Map;
    final trafficReqId = int.parse(trafficReq['id'] as String);
    final trafficFrame = Uint8List(binFrameHeaderSize + 16);
    trafficFrame[0] = binFrameMagic;
    trafficFrame[1] = binFrameVersion;
    trafficFrame[2] = binKindTrafficPair;
    final tv = ByteData.sublistView(trafficFrame);
    tv.setUint32(4, trafficReqId, Endian.little);
    tv.setInt64(8, 300, Endian.little);
    tv.setInt64(16, 600, Endian.little);
    deliverInline(trafficFrame);
    expect(await trafficCall, const Traffic(up: 300, down: 600));

    final boolCall = client.invoke<bool>(method: CoreMethod.getIsInit);
    await pumpEventQueue();
    final boolReq = jsonDecode(inner.sentMessages.last) as Map;
    final boolReqId = int.parse(boolReq['id'] as String);
    final boolBody = utf8.encode(
      jsonEncode({'id': '$boolReqId', 'result': true}),
    );
    final boolFrame = Uint8List(binFrameHeaderSize + boolBody.length);
    boolFrame[0] = binFrameMagic;
    boolFrame[1] = binFrameVersion;
    boolFrame[2] = binKindResponseJson;
    ByteData.sublistView(boolFrame).setUint32(4, boolReqId, Endian.little);
    boolFrame.setRange(binFrameHeaderSize, boolFrame.length, boolBody);
    deliverInline(boolFrame);
    expect(await boolCall, isTrue);

    final jsonCall = client.invoke<bool>(method: CoreMethod.getIsInit);
    await pumpEventQueue();
    final jsonReq = jsonDecode(inner.sentMessages.last) as Map;
    deliverInline(
      Uint8List.fromList(
        utf8.encode(jsonEncode({'id': jsonReq['id'], 'result': false})),
      ),
    );
    expect(await jsonCall, isFalse);

    final deltaCall = client.invoke<Object?>(
      method: CoreMethod.getConnectionsDelta,
    );
    await pumpEventQueue();
    final deltaReq = jsonDecode(inner.sentMessages.last) as Map;
    final deltaReqId = int.parse(deltaReq['id'] as String);
    final deltaFrame = Uint8List(binFrameHeaderSize + 25 + 8);
    deltaFrame[0] = binFrameMagic;
    deltaFrame[1] = binFrameVersion;
    deltaFrame[2] = binKindConnDelta;
    final dv = ByteData.sublistView(deltaFrame);
    dv.setUint32(4, deltaReqId, Endian.little);
    dv.setUint64(8, 9, Endian.little);
    deltaFrame[16] = 0;
    dv.setUint32(17, 0, Endian.little);
    dv.setInt64(21, 100000, Endian.little);
    deliverInline(deltaFrame);
    final delta = await deltaCall as ConnectionsDelta;
    expect(delta.epoch, 9);

    final nextInner = FakeDesktopCoreTransport.connected();
    final nextNative = _FakeNativeTransport(nextInner);
    await binding.replace(nextNative);
    expect(native.rawHandler, isNull);
    expect(nextNative.rawHandler, isNotNull);

    await client.close();
    expect(nextNative.rawHandler, isNull);
    await binding.close();
  });

  test(
    'fails pending request when large binary delta fails in worker',
    () async {
      final transport = FakeDesktopCoreTransport.connected();
      final client = CoreRpcClient(transport);
      addTearDown(client.close);

      final call = client.invoke<Object?>(
        method: CoreMethod.getConnectionsDelta,
        timeout: const Duration(seconds: 5),
      );
      final expectation = expectLater(
        call,
        throwsA(
          isA<CoreMethodException>().having(
            (error) => error.code,
            'code',
            'protocol_error',
          ),
        ),
      );
      await pumpEventQueue();
      final req = jsonDecode(transport.sentMessages.single) as Map;
      final reqId = int.parse(req['id'] as String);
      final frame = Uint8List(backgroundDecodeThresholdBytes + 32);
      frame[0] = binFrameMagic;
      frame[1] = binFrameVersion;
      frame[2] = binKindConnDelta;
      final view = ByteData.sublistView(frame);
      view.setUint32(4, reqId, Endian.little);
      view.setUint32(binFrameHeaderSize + 25, 0xFFFFFFFF, Endian.little);
      transport.addFrame(frame);

      await expectation;
    },
  );

  test(
    'fails pending request immediately on malformed small binary json reply',
    () async {
      final transport = FakeDesktopCoreTransport.connected();
      final client = CoreRpcClient(transport);
      addTearDown(client.close);

      final call = client.invoke<bool>(
        method: CoreMethod.getIsInit,
        timeout: const Duration(seconds: 5),
      );
      final expectation = expectLater(
        call,
        throwsA(
          isA<CoreMethodException>().having(
            (error) => error.code,
            'code',
            'protocol_error',
          ),
        ),
      );
      await pumpEventQueue();
      final req = jsonDecode(transport.sentMessages.single) as Map;
      final reqId = int.parse(req['id'] as String);
      final body = utf8.encode('{broken');
      final frame = Uint8List(binFrameHeaderSize + body.length);
      frame[0] = binFrameMagic;
      frame[1] = binFrameVersion;
      frame[2] = binKindResponseJson;
      ByteData.sublistView(frame).setUint32(4, reqId, Endian.little);
      frame.setRange(binFrameHeaderSize, frame.length, body);
      transport.addFrame(frame);

      await expectation;
    },
  );

  test('decodes large binary event batch as typed payload in worker', () async {
    final transport = FakeDesktopCoreTransport.connected();
    final client = CoreRpcClient(transport);
    final listener = _BatchEventListener();
    coreEventManager.addListener(listener);
    addTearDown(() {
      coreEventManager.removeListener(listener);
      return client.close();
    });

    final body = utf8.encode(
      jsonEncode({
        'method': CoreMethod.message.name,
        'arguments': [
          {
            'type': 'log',
            'data': {'LogLevel': 'info', 'Payload': 'x' * 17000},
          },
          {
            'type': 'delay',
            'data': {'name': 'N1', 'url': 'http://1.1.1.1', 'value': 25},
          },
          {'type': 'loaded', 'data': 'p1'},
        ],
      }),
    );
    final frame = Uint8List(binFrameHeaderSize + body.length);
    frame[0] = binFrameMagic;
    frame[1] = binFrameVersion;
    frame[2] = binKindEventBatchJson;
    frame.setRange(binFrameHeaderSize, frame.length, body);
    transport.addFrame(frame);

    expect(await listener.loaded.future, 'p1');
    expect(listener.logs.single.payload.length, 17000);
    expect(listener.delays.single.value, 25);
  });
}

int? _lookupLibcFree() {
  if (!Platform.isLinux && !Platform.isMacOS) {
    return null;
  }
  try {
    return ffi.DynamicLibrary.process()
        .lookup<ffi.NativeFunction<ffi.Void Function(ffi.Pointer<ffi.Void>)>>(
          'free',
        )
        .address;
  } catch (_) {
    return null;
  }
}

final class _FakeNativeTransport
    implements DesktopCoreTransport, NativeFrameTransport {
  _FakeNativeTransport(this._inner);

  final FakeDesktopCoreTransport _inner;
  RawNativeFrameHandler? rawHandler;

  @override
  void setRawFrameHandler(RawNativeFrameHandler? handler) {
    rawHandler = handler;
  }

  @override
  String get address => _inner.address;

  @override
  DesktopTransportState get state => _inner.state;

  @override
  Stream<DesktopTransportEvent> get events => _inner.events;

  @override
  Stream<Uint8List> get frames => _inner.frames;

  @override
  Future<void> open() => _inner.open();

  @override
  Future<TransportConnected> waitUntilConnected(Duration timeout) {
    return _inner.waitUntilConnected(timeout);
  }

  @override
  void send(List<int> frame) => _inner.send(frame);

  @override
  Future<void> close() => _inner.close();
}

final class _LoadedListener with CoreEventListener {
  final Completer<String> loaded = Completer<String>();

  @override
  void onLoaded(String providerName) {
    loaded.complete(providerName);
  }
}

final class _BatchEventListener with CoreEventListener {
  final Completer<String> loaded = Completer<String>();
  final List<Log> logs = [];
  final List<Delay> delays = [];

  @override
  void onLoaded(String providerName) {
    if (!loaded.isCompleted) {
      loaded.complete(providerName);
    }
  }

  @override
  void onLogBatch(List<Log> batch) {
    logs.addAll(batch);
  }

  @override
  void onDelay(Delay delay) {
    delays.add(delay);
  }
}
