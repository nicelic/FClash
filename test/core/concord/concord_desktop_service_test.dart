import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fl_clash/core/concord/concord_desktop_service.dart';
import 'package:fl_clash/core/desktop/helper_client.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Adapter implements HttpClientAdapter {
  final ResponseBody Function(RequestOptions options) handle;

  _Adapter(this.handle);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => handle(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Map<String, Object?> body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );
}

void main() {
  const sessionId = '0123456789abcdef0123456789abcdef';

  test('ConcordHelperLauncher issues token and returns lease', () async {
    String? issued;
    final dio = Dio()
      ..httpClientAdapter = _Adapter((options) {
        expect(options.path, endsWith('/start'));
        final body = options.data as Map<String, Object?>;
        expect(body['kernel'], 'concord');
        expect(body['token'], issued);
        return _json({'sessionId': sessionId, 'pid': 4242});
      });
    final client = HelperClient(dio: dio, baseUrl: 'http://127.0.0.1:47890');
    final launcher = ConcordHelperLauncher(
      client: client,
      onTokenIssued: (token) => issued = token,
    );

    final lease = await launcher.start(
      sessionId: sessionId,
      address: 'pipe-test',
    );
    expect(lease.pid, 4242);
    expect(issued, hasLength(32));
  });

  test('ConcordHelperLauncher releases session when start fails', () async {
    final paths = <String>[];
    final dio = Dio()
      ..httpClientAdapter = _Adapter((options) {
        paths.add(options.path);
        if (options.path.endsWith('/start')) {
          return _json({
            'code': 'processLaunchFailed',
            'message': 'boom',
          }, statusCode: 500);
        }
        return _json({'sessionId': sessionId, 'stopped': true});
      });
    final client = HelperClient(dio: dio, baseUrl: 'http://127.0.0.1:47890');
    final launcher = ConcordHelperLauncher(
      client: client,
      onTokenIssued: (_) {},
    );

    await expectLater(
      launcher.start(sessionId: sessionId, address: 'pipe-test'),
      throwsA(isA<HelperException>()),
    );
    expect(paths.any((p) => p.endsWith('/stop')), isTrue);
  });

  test(
    'ConcordDirectLauncher writes token to stdin and stops process',
    () async {
      if (Platform.isWindows) {
        return;
      }
      final dir = Directory.systemTemp.createTempSync('concord_launcher_test_');
      final script = File('${dir.path}/fake_concord.sh')
        ..writeAsStringSync('#!/bin/sh\nhead -n 1 >/dev/null\nsleep 10\n');
      await Process.run('chmod', ['+x', script.path]);
      addTearDown(() => dir.deleteSync(recursive: true));

      String? issued;
      final launcher = ConcordDirectLauncher(
        corePath: script.path,
        onTokenIssued: (token) => issued = token,
      );
      final lease = await launcher.start(
        sessionId: sessionId,
        address: 'sock-test',
      );
      expect(issued, hasLength(32));
      expect(lease.pid, greaterThan(0));
      await lease.stop(const Duration(seconds: 2));
    },
  );
}
