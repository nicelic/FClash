import 'package:fl_clash/core/event.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingListener with CoreEventListener {
  _RecordingListener({this.onLoadedCallback});

  final void Function()? onLoadedCallback;
  final List<String> loaded = [];
  final List<String> dialerLoops = [];
  final List<Log> logs = [];
  final List<TrackerInfo> requests = [];
  final List<DnsQuery> dnsQueries = [];
  final List<Delay> delays = [];

  @override
  void onLoaded(String providerName) {
    loaded.add(providerName);
    onLoadedCallback?.call();
  }

  @override
  void onDialerLoop(String proxyName) {
    dialerLoops.add(proxyName);
  }

  @override
  void onLogBatch(List<Log> batch) {
    logs.addAll(batch);
  }

  @override
  void onRequestBatch(List<TrackerInfo> batch) {
    requests.addAll(batch);
  }

  @override
  void onDnsBatch(List<DnsQuery> batch) {
    dnsQueries.addAll(batch);
  }

  @override
  void onDelay(Delay delay) {
    delays.add(delay);
  }
}

void main() {
  test(
    'a listener may unregister itself while an event is dispatched',
    () async {
      late _RecordingListener first;
      final second = _RecordingListener();
      first = _RecordingListener(
        onLoadedCallback: () => coreEventManager.removeListener(first),
      );

      coreEventManager.addListener(first);
      coreEventManager.addListener(second);
      addTearDown(() {
        coreEventManager.removeListener(first);
        coreEventManager.removeListener(second);
      });

      coreEventManager.sendEvent(
        const CoreEvent(type: CoreEventType.loaded, data: 'provider-a'),
      );
      await pumpEventQueue();

      expect(first.loaded, ['provider-a']);
      expect(second.loaded, ['provider-a']);

      coreEventManager.sendEvent(
        const CoreEvent(type: CoreEventType.loaded, data: 'provider-b'),
      );
      await pumpEventQueue();

      expect(first.loaded, ['provider-a']);
      expect(second.loaded, ['provider-a', 'provider-b']);
    },
  );

  test('a dialer loop the core stopped reaches the listeners', () async {
    final listener = _RecordingListener();
    coreEventManager.addListener(listener);
    addTearDown(() => coreEventManager.removeListener(listener));

    coreEventsFromData({
      'type': 'dialerLoop',
      'data': 'Front',
    }).forEach(coreEventManager.sendEvent);
    await pumpEventQueue();

    expect(listener.dialerLoops, ['Front']);
  });

  test('sendDecodedBatch delivers each typed group to listeners', () async {
    final listener = _RecordingListener();
    coreEventManager.addListener(listener);
    addTearDown(() => coreEventManager.removeListener(listener));

    final batch = DecodedCoreEventBatch(
      logs: const [
        Log(
          logLevel: LogLevel.info,
          payload: 'hello',
          dateTime: '2026-01-01 00:00:00',
        ),
      ],
      requests: [
        TrackerInfo(
          id: 'r1',
          upload: 1,
          download: 2,
          start: DateTime.utc(2026),
          metadata: const Metadata(host: 'example.com'),
          chains: const ['DIRECT'],
          rule: 'MATCH',
          rulePayload: '',
        ),
      ],
      dnsQueries: [
        DnsQuery(
          domain: 'example.com',
          type: 'A',
          answers: const ['1.1.1.1'],
          time: DateTime.utc(2026),
        ),
      ],
      delays: const [Delay(name: 'DIRECT', url: 'http://1.1.1.1', value: 12)],
      otherEvents: const [
        CoreEvent(type: CoreEventType.loaded, data: 'provider-x'),
      ],
    );
    expect(batch.isEmpty, isFalse);
    coreEventManager.sendDecodedBatch(batch);
    await pumpEventQueue();

    expect(listener.loaded, ['provider-x']);
    expect(listener.delays.single.value, 12);
    expect(listener.logs.single.payload, 'hello');
    expect(listener.requests.single.id, 'r1');
    expect(listener.dnsQueries.single.domain, 'example.com');
  });
}
