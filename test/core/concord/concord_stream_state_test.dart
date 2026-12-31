import 'package:fl_clash/core/concord/concord_stream_state.dart';
import 'package:fl_clash/core/connection_delta.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tracks traffic batches and resets cleanly', () {
    final state = ConcordStreamState();

    state.applyTrafficBatch(const []);
    state.applyTrafficBatch(const ['invalid']);
    state.applyTrafficBatch(const [
      {'up': 10, 'down': 20, 'totalUp': 100, 'totalDown': 200},
      {'up': 30, 'down': 40, 'totalUp': 130, 'totalDown': 240},
    ]);

    expect(state.currentTraffic.up, 30);
    expect(state.currentTraffic.down, 40);
    expect(state.totalTraffic.up, 130);
    expect(state.totalTraffic.down, 240);

    state.resetTraffic();
    expect(state.currentTraffic.up, 0);
    expect(state.totalTraffic.down, 0);
  });

  test('applies connection open, counter, close, and resync deltas', () {
    final state = ConcordStreamState();

    state.applyConnectionBatch(const [
      'ignored',
      {
        'opened': [
          'bad',
          {'id': ''},
          {
            'id': 1,
            'start': 1700000000000,
            'network': 'tcp',
            'sourceIp': '127.0.0.1',
            'sourcePort': 50000,
            'destinationIp': '1.1.1.1',
            'destinationPort': 443,
            'host': 'example.com',
            'dnsMode': 'fake-ip',
            'process': 'curl',
            'processPath': '/usr/bin/curl',
            'uid': 1000,
            'upload': 10,
            'download': 20,
            'chains': ['DIRECT'],
            'rule': 'MATCH',
            'rulePayload': '',
            'sourceAsn': 'AS1',
            'destinationAsn': 'AS2',
          },
          {
            'id': 2,
            'start': 1700000001000,
            'network': 'udp',
            'sourceIp': '127.0.0.1',
            'sourcePort': 50001,
            'destinationIp': '8.8.8.8',
            'destinationPort': 53,
            'dnsMode': 'normal',
            'process': 'app',
            'upload': 5,
            'download': 6,
            'chains': ['ProxyNode'],
          },
          {
            'id': 3,
            'start': 1700000002000,
            'network': 'tcp',
            'sourceIp': '127.0.0.1',
            'sourcePort': 50002,
            'destinationPort': 80,
            'dnsMode': 'redir-host',
            'uid': 42,
            'chains': <String>[],
          },
          {
            'id': 4,
            'start': 1700000003000,
            'network': 'tcp',
            'sourceIp': '127.0.0.1',
            'sourcePort': 50003,
            'destinationPort': 80,
            'host': '',
            'sniffHost': 'sniff.example',
            'dnsMode': 'hosts',
          },
        ],
      },
    ]);

    expect(state.connectionCount, 4);
    final first = state.connections.firstWhere((c) => c.id == '1');
    expect(first.metadata.host, 'example.com');
    final fourth = state.connections.firstWhere((c) => c.id == '4');
    expect(fourth.metadata.host, 'sniff.example');
    expect(first.metadata.dnsMode, DnsMode.fakeIp);
    expect(first.metadata.sourceIPASN, 'AS1');
    expect(first.metadata.destinationIPASN, 'AS2');

    final release = state.buildDelta(
      const ConnectionsDeltaRequest(sessionId: 's', release: true),
    );
    expect(release.total, 4);
    expect(release.added, isEmpty);

    final full = state.buildDelta(
      const ConnectionsDeltaRequest(sessionId: 's', full: true),
    );
    expect(full.full, isTrue);
    expect(full.added, hasLength(4));

    state.applyConnectionBatch(const [
      {
        'counters': [
          'bad',
          {'id': '999', 'upload': 1, 'download': 1},
          {'id': 1, 'upload': 35, 'download': 70},
        ],
        'closed': ['', 2],
      },
    ]);

    expect(state.connectionCount, 3);
    final delta = state.buildDelta(
      ConnectionsDeltaRequest(sessionId: 's', epoch: full.epoch),
    );
    expect(delta.full, isFalse);
    expect(delta.updates, hasLength(1));
    expect(delta.updates.single.upload, 35);
    expect(delta.updates.single.download, 70);
    expect(delta.closed, ['2']);

    state.applyConnectionBatch(const [
      {
        'opened': [
          {'id': 10, 'start': 1700000004000, 'network': 'tcp'},
        ],
      },
    ], resync: true);
    expect(state.connectionCount, 1);

    final afterResync = state.buildDelta(
      ConnectionsDeltaRequest(sessionId: 's', epoch: full.epoch),
    );
    expect(afterResync.full, isTrue);
    expect(afterResync.added.single.id, '10');

    state.resetAll();
    expect(state.connectionCount, 0);
    expect(state.connections, isEmpty);
  });

  test('resync keeps existing connections and updates totals cleanly', () {
    final state = ConcordStreamState();

    state.applyConnectionBatch(const [
      {
        'opened': [
          {
            'id': 42,
            'start': 1700000000000,
            'network': 'tcp',
            'host': 'example.com',
            'process': 'curl',
            'upload': 100,
            'download': 200,
          },
          {
            'id': 43,
            'start': 1700000000001,
            'network': 'tcp',
            'host': 'fail.example',
            'process': 'curl',
            'failure': {'kind': 'refused', 'message': 'refused'},
          },
        ],
        'closed': [43],
      },
    ]);
    expect(state.connectionCount, 1);

    state.applyConnectionBatch(const [
      {
        'opened': [
          {
            'id': 42,
            'start': 1700000000000,
            'network': 'tcp',
            'host': 'example.com',
            'process': 'curl',
            'upload': 150,
            'download': 260,
          },
        ],
      },
    ], resync: true);
    expect(state.connectionCount, 1);
    expect(state.connections.single.upload, 150);
    expect(state.connections.single.download, 260);
  });

  test(
    'delta release clears pending queues and same-batch close omits phantom',
    () {
      final state = ConcordStreamState();

      final initialOpened = state.applyConnectionBatch(const [
        {
          'opened': [
            {
              'id': 1,
              'start': 1700000000000,
              'network': 'tcp',
              'host': 'Example.COM.',
              'destinationIp': '::ffff:1.1.1.1',
              'process': 'curl',
              'chains': ['DIRECT'],
              'upload': 10,
              'download': 20,
            },
            {
              'id': 2,
              'start': 1700000000001,
              'network': 'tcp',
              'host': '1.2.3.4',
              'chains': ['REJECT'],
              'upload': 5,
              'download': 6,
            },
            {
              'id': 3,
              'start': 1700000000002,
              'network': 'tcp',
              'host': 'fail.example',
              'failure': {'kind': 'refused', 'message': 'refused'},
            },
          ],
          'closed': [3],
        },
      ]);
      expect(initialOpened.map((e) => e.id).toList(), ['1', '2']);

      final full = state.buildDelta(
        const ConnectionsDeltaRequest(sessionId: 's', full: true),
      );
      expect(full.added.map((e) => e.id).toSet(), {'1', '2'});

      final transient = state.applyConnectionBatch(const [
        {
          'opened': [
            {
              'id': 9,
              'start': 1700000000010,
              'network': 'tcp',
              'host': 'short.example',
              'chains': ['REJECT-DROP'],
            },
          ],
          'closed': [9],
        },
      ]);
      expect(transient.map((e) => e.id).toList(), ['9']);
      final delta = state.buildDelta(
        ConnectionsDeltaRequest(sessionId: 's', epoch: full.epoch),
      );
      expect(delta.added, isEmpty);
      expect(delta.closed, isEmpty);

      final repeatOpened = state.applyConnectionBatch(const [
        {
          'opened': [
            {
              'id': 1,
              'start': 1700000000000,
              'network': 'tcp',
              'host': 'Example.COM.',
            },
          ],
        },
      ]);
      expect(repeatOpened, isEmpty);

      state.buildDelta(
        const ConnectionsDeltaRequest(sessionId: 's', release: true),
      );
      state.applyConnectionBatch(const [
        {
          'opened': [
            {'id': 20, 'start': 1700000000020, 'network': 'tcp'},
          ],
          'counters': [
            {'id': 1, 'upload': 99, 'download': 199},
          ],
          'closed': [2],
        },
      ]);
      final reopened = state.buildDelta(
        ConnectionsDeltaRequest(sessionId: 's', epoch: full.epoch, full: true),
      );
      expect(reopened.full, isTrue);
      expect(reopened.added.map((e) => e.id).toSet(), {'1', '20'});
      expect(reopened.closed, isEmpty);
    },
  );
}
