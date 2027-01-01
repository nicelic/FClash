import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_clash/common/http_types.dart';
import 'package:fl_clash/common/ip_quality.dart';
import 'package:fl_clash/common/request.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

const _ip = '203.0.113.9';
const _cooldown = Duration(milliseconds: 200);

class _Adapter implements HttpTransport {
  _Adapter({required this.succeed});

  final bool succeed;
  int requests = 0;

  @override
  Future<HttpResponse<Uint8List>> send(HttpRequestOptions options) async {
    requests++;
    if (succeed && options.uri.host == 'iplocate.io') {
      return HttpResponse<Uint8List>(
        statusCode: 200,
        headers: HttpHeadersMap(),
        data: Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              'asn': {'asn': 'AS64500', 'type': 'isp'},
            }),
          ),
        ),
      );
    }
    return HttpResponse<Uint8List>(
      statusCode: 503,
      headers: HttpHeadersMap(),
      data: Uint8List(0),
    );
  }
}

void main() {
  HttpTransport? originalTransport;

  setUp(() {
    originalTransport = request.testTransport;
  });

  tearDown(() {
    request.testTransport = originalTransport;
  });

  ProviderContainer build(_Adapter adapter) {
    request.testTransport = adapter;
    final container = ProviderContainer(
      overrides: [
        ipQualityFailureCooldownProvider.overrideWithValue(_cooldown),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  final provider = ipQualityProvider(_ip);

  test('keeps a result after the last listener leaves', () async {
    final adapter = _Adapter(succeed: true);
    final container = build(adapter);
    final subscription = container.listen(provider, (_, _) {});
    final quality = await container.read(provider.future);
    expect(quality.type, IpType.residential);
    final sent = adapter.requests;

    subscription.close();
    await pumpEventQueue();
    container.listen(provider, (_, _) {});

    expect(container.read(provider).value, quality);
    expect(adapter.requests, sent);
  });

  test('keeps a failed lookup through the cooldown', () async {
    final adapter = _Adapter(succeed: false);
    final container = build(adapter);
    final subscription = container.listen(provider, (_, _) {});
    await expectLater(
      container.read(provider.future),
      throwsA(isA<IpQualityLookupException>()),
    );
    final sent = adapter.requests;

    await Future<void>.delayed(_cooldown ~/ 2);
    expect(adapter.requests, sent);

    subscription.close();
    await pumpEventQueue();
    container.listen(provider, (_, _) {});
    await expectLater(
      container.read(provider.future),
      throwsA(isA<IpQualityLookupException>()),
    );
    expect(adapter.requests, sent);
  });

  test('asks again once the cooldown has passed', () async {
    final adapter = _Adapter(succeed: false);
    final container = build(adapter);
    final subscription = container.listen(provider, (_, _) {});
    await expectLater(
      container.read(provider.future),
      throwsA(isA<IpQualityLookupException>()),
    );
    final sent = adapter.requests;

    subscription.close();
    await Future<void>.delayed(_cooldown * 2);
    container.listen(provider, (_, _) {});
    await expectLater(
      container.read(provider.future),
      throwsA(isA<IpQualityLookupException>()),
    );
    expect(adapter.requests, sent * 2);
  });

  test('queries again once invalidated', () async {
    final adapter = _Adapter(succeed: true);
    final container = build(adapter);
    container.listen(provider, (_, _) {});
    await container.read(provider.future);
    final sent = adapter.requests;

    container.invalidate(provider);
    await container.read(provider.future);

    expect(adapter.requests, sent * 2);
  });
}
