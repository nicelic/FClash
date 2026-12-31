import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_clash/core/concord/concord_rpc_client.dart';
import 'package:fl_clash/core/method.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeFrameChannel implements ConcordFrameChannel {
  final _frames = StreamController<Uint8List>.broadcast();
  final _disconnects = StreamController<Object?>.broadcast();
  final List<Map<String, Object?>> sent = [];
  bool closed = false;

  @override
  Stream<Uint8List> get frames => _frames.stream;

  @override
  Stream<Object?> get disconnects => _disconnects.stream;

  @override
  void send(Uint8List frame) {
    sent.add(jsonDecode(utf8.decode(frame)) as Map<String, Object?>);
  }

  void deliver(Map<String, Object?> message) {
    _frames.add(Uint8List.fromList(utf8.encode(jsonEncode(message))));
  }

  void disconnect([Object? error]) {
    _disconnects.add(error);
  }

  @override
  Future<void> close() async {
    closed = true;
    await _frames.close();
    await _disconnects.close();
  }
}

void main() {
  test('call resolves matching result and maps RPC errors', () async {
    final channel = _FakeFrameChannel();
    final client = ConcordRpcClient(channel);
    addTearDown(client.close);

    final okFuture = client.call<Map<String, Object?>>('core.version', {});
    final first = channel.sent.single;
    expect(first['method'], 'core.version');
    channel.deliver({
      'jsonrpc': '2.0',
      'id': first['id'],
      'result': {'version': 'v0.1.1+3'},
    });
    expect(await okFuture, {'version': 'v0.1.1+3'});

    final errFuture = client.call<void>('core.probe');
    final second = channel.sent.last;
    channel.deliver({
      'jsonrpc': '2.0',
      'id': second['id'],
      'error': {
        'code': -32000,
        'message': 'not supported',
        'data': {'kind': 'unsupported'},
      },
    });
    await expectLater(
      errFuture,
      throwsA(
        isA<CoreMethodException>()
            .having((e) => e.code, 'code', 'unsupported')
            .having((e) => e.message, 'message', 'not supported'),
      ),
    );
  });

  test('subscribe dispatches batches, sends credit, and cancels', () async {
    final channel = _FakeFrameChannel();
    final client = ConcordRpcClient(channel);
    addTearDown(client.close);

    final batches = <ConcordStreamBatch>[];
    final subFuture = client.subscribe('log.watch', {
      'level': 'info',
    }, batches.add);
    final req = channel.sent.single;
    channel.deliver({
      'jsonrpc': '2.0',
      'id': req['id'],
      'result': {'sub': 7},
    });
    final sub = await subFuture;

    channel.deliver({
      'jsonrpc': '2.0',
      'method': r'$/event',
      'params': {
        'sub': 7,
        'seq': 2,
        'data': [
          {'level': 'info', 'payload': 'hello'},
        ],
        'resync': true,
        'dropped': 1,
      },
    });
    await Future<void>.delayed(Duration.zero);
    expect(batches, hasLength(1));
    expect(batches.single.seq, 2);
    expect(batches.single.resync, isTrue);
    expect(batches.single.dropped, 1);

    sub.grantCredit(4);
    expect(channel.sent.last['method'], r'$/credit');
    expect(channel.sent.last['params'], {'sub': 7, 'n': 4});

    sub.cancel();
    expect(channel.sent.last['method'], r'$/cancel');
    expect(channel.sent.last['params'], {'id': req['id']});
  });

  test('call cancels on timeout and fails on disconnect', () async {
    final channel = _FakeFrameChannel();
    final client = ConcordRpcClient(channel);
    addTearDown(client.close);

    final timedOut = client.call<void>(
      'proxy.delay',
      {},
      const Duration(milliseconds: 20),
    );
    final timedOutId = channel.sent.single['id'];
    await expectLater(timedOut, throwsA(isA<TimeoutException>()));
    expect(channel.sent.last['method'], r'$/cancel');
    expect(channel.sent.last['params'], {'id': timedOutId});

    final pending = client.call<void>('core.version');
    channel.disconnect('eof');
    await expectLater(
      pending,
      throwsA(
        isA<CoreMethodException>().having(
          (e) => e.code,
          'code',
          'transport_disconnected',
        ),
      ),
    );
  });

  test(
    'subscribe delivers snapshot and immediate events before awaiting',
    () async {
      final channel = _FakeFrameChannel();
      final client = ConcordRpcClient(channel);
      addTearDown(client.close);

      Object? receivedSnapshot;
      final batches = <ConcordStreamBatch>[];
      final subFuture = client.subscribe(
        'connection.watch',
        {'counters': true},
        batches.add,
        onSnapshot: (snapshot) => receivedSnapshot = snapshot,
      );
      final req = channel.sent.single;
      channel.deliver({
        'jsonrpc': '2.0',
        'id': req['id'],
        'result': {
          'sub': 11,
          'snapshot': {
            'connections': [
              {'id': 1},
            ],
          },
        },
      });
      channel.deliver({
        'jsonrpc': '2.0',
        'method': r'$/event',
        'params': {
          'sub': 11,
          'seq': 1,
          'data': [
            {
              'closed': [1],
            },
          ],
        },
      });

      final sub = await subFuture;
      await Future<void>.delayed(Duration.zero);
      expect(sub.sub, 11);
      expect(receivedSnapshot, {
        'connections': [
          {'id': 1},
        ],
      });
      expect(batches, hasLength(1));
      expect(batches.single.seq, 1);
    },
  );

  test('subscribe drops stream handler after resync', () async {
    final channel = _FakeFrameChannel();
    final client = ConcordRpcClient(channel);
    addTearDown(client.close);

    final batches = <ConcordStreamBatch>[];
    final subFuture = client.subscribe('events.watch', {
      'state': true,
    }, batches.add);
    final req = channel.sent.single;
    channel.deliver({
      'jsonrpc': '2.0',
      'id': req['id'],
      'result': {'sub': 19},
    });
    await subFuture;

    channel.deliver({
      'jsonrpc': '2.0',
      'method': r'$/event',
      'params': {'sub': 19, 'seq': 1, 'resync': true},
    });
    channel.deliver({
      'jsonrpc': '2.0',
      'method': r'$/event',
      'params': {
        'sub': 19,
        'seq': 2,
        'data': [
          {'type': 'dialerLoop', 'name': 'X'},
        ],
      },
    });
    await Future<void>.delayed(Duration.zero);

    expect(batches, hasLength(1));
    expect(batches.single.resync, isTrue);
  });

  test('ignores non-\$/event notifications carrying params.sub', () async {
    final channel = _FakeFrameChannel();
    final client = ConcordRpcClient(channel);
    addTearDown(client.close);

    final batches = <ConcordStreamBatch>[];
    final subFuture = client.subscribe('events.watch', {
      'state': true,
    }, batches.add);
    final req = channel.sent.single;
    channel.deliver({
      'jsonrpc': '2.0',
      'id': req['id'],
      'result': {'sub': 23},
    });
    await subFuture;

    channel.deliver({
      'jsonrpc': '2.0',
      'method': r'$/other',
      'params': {
        'sub': 23,
        'seq': 1,
        'data': [
          {'type': 'dialerLoop', 'name': 'X'},
        ],
      },
    });
    channel.deliver({
      'jsonrpc': '2.0',
      'method': r'$/event',
      'params': {
        'sub': 23,
        'seq': 2,
        'data': [
          {'type': 'dialerLoop', 'name': 'Y'},
        ],
      },
    });
    await Future<void>.delayed(Duration.zero);

    expect(batches, hasLength(1));
    expect(batches.single.seq, 2);
  });

  test('subscribe throws immediately when client is closed', () async {
    final channel = _FakeFrameChannel();
    final client = ConcordRpcClient(channel);
    await client.close();

    await expectLater(
      client.subscribe('log.watch', const {}, (_) {}),
      throwsA(
        isA<CoreMethodException>().having(
          (e) => e.code,
          'code',
          'transport_disconnected',
        ),
      ),
    );
  });
}
