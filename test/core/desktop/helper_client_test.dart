import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/http_types.dart';
import 'package:fl_clash/core/desktop/helper_client.dart';
import 'package:fl_clash/core/desktop/model.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const _sessionId = '0123456789abcdef0123456789abcdef';
const _coreSha256 =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

void main() {
  test('reads the port from the key the Windows service publishes it in', () {
    final peer = File(
      'rust/crates/helper/src/service/peer.rs',
    ).readAsStringSync();

    expect(peer, contains('const PORT_KEY: &str = r"$helperPortKey";'));
    expect(peer, contains('const PORT_VALUE: &str = "$helperPortValue";'));
  });

  test(
    'start returns a Helper lease identity with matching session and PID',
    () async {
      final adapter = _ResponseAdapter((options) {
        expect(options.path, endsWith('/start'));
        expect(options.data, {
          'address': r'\\.\pipe\FlClashCore_abc',
          'sessionId': _sessionId,
        });
        return _jsonResponse({'sessionId': _sessionId, 'pid': 6456});
      });
      final client = _client(adapter);

      final response = await client.start(
        address: r'\\.\pipe\FlClashCore_abc',
        sessionId: _sessionId,
      );

      expect(response.pid, 6456);
      expect(response.sessionId, _sessionId);
    },
  );

  test('start waits longer than a ping for the Helper to answer', () async {
    Duration? receiveTimeout;
    final client = _client(
      _ResponseAdapter((options) {
        receiveTimeout = options.receiveTimeout;
        return _jsonResponse({'sessionId': _sessionId, 'pid': 6456});
      }),
    );

    await client.start(address: 'test-address', sessionId: _sessionId);

    expect(receiveTimeout, HelperClient.startTimeout);
    expect(receiveTimeout, greaterThan(const Duration(seconds: 2)));
  });

  test('start surfaces the OS error the Helper attaches', () async {
    final client = _client(
      _ResponseAdapter(
        (_) => _jsonResponse({
          'code': 'processLaunchFailed',
          'message': 'spawn failed (os error 577)',
          'details': {'osError': 577},
        }, statusCode: 500),
      ),
    );

    await expectLater(
      client.start(address: 'test-address', sessionId: _sessionId),
      throwsA(
        isA<HelperException>()
            .having((error) => error.code, 'code', 'processLaunchFailed')
            .having((error) => error.details, 'details', {'osError': 577}),
      ),
    );
  });

  test('start rejects a response for another session', () async {
    final client = _client(
      _ResponseAdapter(
        (_) => _jsonResponse({
          'sessionId': 'fedcba9876543210fedcba9876543210',
          'pid': 6456,
        }),
      ),
    );

    await expectLater(
      client.start(address: 'test-address', sessionId: _sessionId),
      throwsA(
        isA<HelperException>().having(
          (error) => error.code,
          'code',
          'invalidResponse',
        ),
      ),
    );
  });

  test('stop waits out the Helper exit budget before giving up', () async {
    Duration? receiveTimeout;
    final client = _client(
      _ResponseAdapter((options) {
        receiveTimeout = options.receiveTimeout;
        return _jsonResponse({'sessionId': _sessionId, 'stopped': true});
      }),
    );

    await client.stop(_sessionId);

    expect(receiveTimeout, HelperClient.stopTimeout);
    expect(receiveTimeout, greaterThan(const Duration(milliseconds: 4500)));
  });

  test('matching stop parses a confirmed response', () async {
    final adapter = _ResponseAdapter((options) {
      expect(options.path, endsWith('/stop'));
      expect(options.data, {'sessionId': _sessionId});
      return _jsonResponse({'sessionId': _sessionId, 'stopped': true});
    });
    final client = _client(adapter);

    final response = await client.stop(_sessionId);

    expect(response.sessionId, _sessionId);
    expect(response.stopped, isTrue);
    expect(response.reason, isNull);
  });

  test('stop rejects an unknown unconfirmed reason', () async {
    final client = _client(
      _ResponseAdapter(
        (_) => _jsonResponse({
          'sessionId': _sessionId,
          'stopped': false,
          'reason': 'unknown',
        }),
      ),
    );

    await expectLater(
      client.stop(_sessionId),
      throwsA(
        isA<HelperException>().having(
          (error) => error.code,
          'code',
          'invalidResponse',
        ),
      ),
    );
  });

  test('session mismatch is typed and never reported as stopped', () async {
    final client = _client(
      _ResponseAdapter(
        (_) => _jsonResponse({
          'sessionId': _sessionId,
          'stopped': false,
          'reason': 'sessionMismatch',
        }, statusCode: 409),
      ),
    );

    await expectLater(
      client.stop(_sessionId),
      throwsA(
        isA<HelperException>().having(
          (error) => error.code,
          'code',
          'sessionMismatch',
        ),
      ),
    );
  });

  test('Helper lease stops only its immutable session', () async {
    final requestedSessions = <Object?>[];
    final client = _client(
      _ResponseAdapter((options) {
        if (options.path.endsWith('/start')) {
          return _jsonResponse({'sessionId': _sessionId, 'pid': 6456});
        }
        requestedSessions.add(options.data);
        return _jsonResponse({
          'sessionId': _sessionId,
          'stopped': false,
          'reason': 'notRunning',
        });
      }),
    );
    final launcher = HelperLauncher(client);
    final lease = await launcher.start(
      sessionId: _sessionId,
      address: 'test-address',
    );

    final result = await lease.stop(const Duration(seconds: 1));

    expect(lease.owner, CoreProcessOwner.helper);
    expect(lease.pid, 6456);
    expect(requestedSessions, [
      {'sessionId': _sessionId},
    ]);
    expect(result.stopped, isFalse);
    expect(result.exitConfirmed, isTrue);
  });

  test('Helper lease retries stop after a transport failure', () async {
    var stopRequests = 0;
    final client = _client(
      _ResponseAdapter((options) {
        if (options.path.endsWith('/start')) {
          return _jsonResponse({'sessionId': _sessionId, 'pid': 6456});
        }
        stopRequests++;
        if (stopRequests == 1) {
          throw const HttpClientException(kind: HttpErrorKind.connection);
        }
        return _jsonResponse({
          'sessionId': _sessionId,
          'stopped': false,
          'reason': 'notRunning',
        });
      }),
    );
    final launcher = HelperLauncher(client, livenessProbe: (_) async => true);
    final lease = await launcher.start(
      sessionId: _sessionId,
      address: 'test-address',
    );

    await expectLater(
      lease.stop(const Duration(seconds: 1)),
      throwsA(
        isA<HelperException>().having(
          (error) => error.code,
          'code',
          'transportError',
        ),
      ),
    );
    final result = await lease.stop(const Duration(seconds: 1));

    expect(stopRequests, 2);
    expect(result.stopped, isFalse);
    expect(result.exitConfirmed, isTrue);
  });

  test(
    'Helper lease confirms the exit of a Core whose Helper is gone',
    () async {
      var stopRequests = 0;
      final probedPids = <int>[];
      final client = _client(
        _ResponseAdapter((options) {
          if (options.path.endsWith('/start')) {
            return _jsonResponse({'sessionId': _sessionId, 'pid': 6456});
          }
          stopRequests++;
          throw const HttpClientException(kind: HttpErrorKind.connection);
        }),
      );
      final launcher = HelperLauncher(
        client,
        livenessProbe: (pid) async {
          probedPids.add(pid);
          return false;
        },
      );
      final lease = await launcher.start(
        sessionId: _sessionId,
        address: 'test-address',
      );

      final result = await lease.stop(const Duration(seconds: 1));
      final repeated = await lease.stop(const Duration(seconds: 1));

      expect(probedPids, [6456]);
      expect(stopRequests, 1);
      expect(result.stopped, isFalse);
      expect(result.exitConfirmed, isTrue);
      expect(repeated, result);
    },
  );

  test(
    'Helper lease keeps owning a live Core when only the Helper is gone',
    () async {
      final client = _client(
        _ResponseAdapter((options) {
          if (options.path.endsWith('/start')) {
            return _jsonResponse({'sessionId': _sessionId, 'pid': 6456});
          }
          return _jsonResponse({
            'code': 'coreStopFailed',
            'message': 'Helper could not stop the Core',
          }, statusCode: HttpStatus.conflict);
        }),
      );
      final launcher = HelperLauncher(
        client,
        livenessProbe: (_) async => false,
      );
      final lease = await launcher.start(
        sessionId: _sessionId,
        address: 'test-address',
      );

      await expectLater(
        lease.stop(const Duration(seconds: 1)),
        throwsA(
          isA<HelperException>().having(
            (error) => error.code,
            'code',
            'coreStopFailed',
          ),
        ),
      );
    },
  );

  test(
    'Helper launcher compensates an uncertain start with exact stop',
    () async {
      final requests = <_TestRequest>[];
      final client = _client(
        _ResponseAdapter((options) {
          requests.add(options);
          if (options.path.endsWith('/start')) {
            throw const HttpClientException(kind: HttpErrorKind.connection);
          }
          return _jsonResponse({
            'sessionId': _sessionId,
            'stopped': false,
            'reason': 'notRunning',
          });
        }),
      );
      final launcher = HelperLauncher(client);

      await expectLater(
        launcher.start(sessionId: _sessionId, address: 'test-address'),
        throwsA(isA<HelperException>()),
      );

      expect(requests.map((request) => request.path), [
        endsWith('/start'),
        endsWith('/stop'),
      ]);
      expect(requests.last.data, {'sessionId': _sessionId});
    },
  );

  test('ping requires protocol 6 and the expected Helper path', () async {
    final adapter = _ResponseAdapter((options) {
      expect(options.queryParameters, {'coreSha256': _coreSha256});
      return _textResponse(
        r'C:\Program Files\FlClash\FlClashHelperService.exe',
        200,
        headers: {
          helperProtocolVersionHeader: [helperProtocolVersion],
          'content-type': ['text/plain'],
        },
      );
    });
    final client = _client(
      adapter,
      expectedHelperPath: () =>
          r'C:\Program Files\FlClash\FlClashHelperService.exe',
    );

    expect(await client.readiness(), HelperReadiness.ready);
  });

  test('connection refusal reports a not-ready Helper', () async {
    final client = _client(
      _ResponseAdapter(
        (options) =>
            throw const HttpClientException(kind: HttpErrorKind.connection),
      ),
    );

    expect(await client.readiness(), HelperReadiness.notReady);
  });

  test('ping rejects a Helper with the wrong protocol', () async {
    final client = _client(
      _ResponseAdapter(
        (_) => _textResponse(
          r'C:\Helper.exe',
          HttpStatus.ok,
          headers: {
            helperProtocolVersionHeader: ['5'],
            'content-type': ['text/plain'],
          },
        ),
      ),
    );

    expect(await client.readiness(), HelperReadiness.notReady);
  });

  test('ping rejects a Helper at the wrong path', () async {
    final client = _client(
      _ResponseAdapter(
        (_) => _textResponse(
          r'C:\OtherHelper.exe',
          HttpStatus.ok,
          headers: {
            helperProtocolVersionHeader: [helperProtocolVersion],
            'content-type': ['text/plain'],
          },
        ),
      ),
    );

    expect(await client.readiness(), HelperReadiness.notReady);
  });

  test(
    'ping rejects a Helper built for another Core without hashing',
    () async {
      final client = _client(
        _ResponseAdapter(
          (_) => _jsonResponse({
            'code': 'coreSha256Mismatch',
            'message': 'Core SHA256 mismatch',
          }, statusCode: HttpStatus.conflict),
        ),
      );

      expect(await client.readiness(), HelperReadiness.notReady);
    },
  );

  test(
    'ping reports a not-ready Helper when the Core is inaccessible',
    () async {
      final client = _client(
        _ResponseAdapter(
          (_) => _textResponse(
            'Core executable not found',
            HttpStatus.conflict,
            headers: {
              helperProtocolVersionHeader: [helperProtocolVersion],
              'content-type': ['text/plain'],
            },
          ),
        ),
      );

      expect(await client.readiness(), HelperReadiness.notReady);
    },
  );

  test(
    'ping reports notReady for a conflict with an unknown protocol',
    () async {
      final client = _client(
        _ResponseAdapter(
          (_) => _textResponse(
            'unrecognized conflict body',
            HttpStatus.conflict,
            headers: {
              helperProtocolVersionHeader: ['5'],
              'content-type': ['text/plain'],
            },
          ),
        ),
      );

      expect(await client.readiness(), HelperReadiness.notReady);
    },
  );

  test('missing manifest never probes the Helper', () async {
    final adapter = _ResponseAdapter(
      (_) => throw StateError('ping should not be sent'),
    );
    final client = _client(adapter, readCoreSha256: () async => '');

    expect(await client.readiness(), HelperReadiness.manifestMissing);
    expect(adapter.requestCount, 0);
  });

  test('the bundled manifest SHA is read only once across probes', () async {
    var reads = 0;
    final client = _client(
      _ResponseAdapter(
        (_) => _textResponse(
          r'C:\Helper.exe',
          HttpStatus.ok,
          headers: {
            helperProtocolVersionHeader: [helperProtocolVersion],
            'content-type': ['text/plain'],
          },
        ),
      ),
      readCoreSha256: () async {
        reads++;
        return _coreSha256;
      },
    );

    expect(await client.readiness(), HelperReadiness.ready);
    expect(await client.readiness(), HelperReadiness.ready);
    expect(reads, 1);
  });

  test('an unreadable manifest is retried on the next probe', () async {
    var reads = 0;
    final client = _client(
      _ResponseAdapter(
        (_) => _textResponse(
          r'C:\Helper.exe',
          HttpStatus.ok,
          headers: {
            helperProtocolVersionHeader: [helperProtocolVersion],
            'content-type': ['text/plain'],
          },
        ),
      ),
      readCoreSha256: () async {
        reads++;
        return reads == 1 ? '' : _coreSha256;
      },
    );

    expect(await client.readiness(), HelperReadiness.manifestMissing);
    expect(await client.readiness(), HelperReadiness.ready);
    expect(reads, 2);
  });

  test('a throwing manifest read reports a missing manifest', () async {
    final adapter = _ResponseAdapter(
      (_) => throw StateError('ping should not be sent'),
    );
    final client = _client(
      adapter,
      readCoreSha256: () async => throw const FileSystemException('locked'),
    );

    expect(await client.readiness(), HelperReadiness.manifestMissing);
    expect(adapter.requestCount, 0);
  });

  test('an HTTP Helper response reports notReady', () async {
    final client = _client(
      _ResponseAdapter(
        (_) => _textResponse('broken helper', HttpStatus.badGateway),
      ),
    );

    expect(await client.readiness(), HelperReadiness.notReady);
  });

  test('invalid session IDs are rejected before the request', () async {
    final adapter = _ResponseAdapter(
      (_) => _jsonResponse({'sessionId': _sessionId, 'pid': 1}),
    );
    final client = _client(adapter);

    await expectLater(
      client.start(address: 'test-address', sessionId: 'ABCDEF'),
      throwsA(isA<HelperException>()),
    );
    expect(adapter.requestCount, 0);
  });

  test('launcher resolver uses Helper only while it is ready', () async {
    final direct = FakeLauncher(owner: CoreProcessOwner.direct, pid: 1);
    final helper = FakeLauncher(owner: CoreProcessOwner.helper, pid: 2);
    var helperReadiness = HelperReadiness.ready;
    final fallbacks = <HelperReadiness>[];
    final resolver = HelperLauncherResolver(
      hasHelper: true,
      directLauncher: direct,
      helperLauncher: helper,
      helperReady: () async => helperReadiness,
      onReadinessFallback: fallbacks.add,
    );

    final resolved = await resolver.resolve();
    expect(resolved, isA<FallbackCoreLauncher>());
    final fallback = resolved as FallbackCoreLauncher;
    expect(fallback.primary, same(helper));
    expect(fallback.fallback, same(direct));
    helperReadiness = HelperReadiness.notReady;
    expect(await resolver.resolve(), same(direct));
    helperReadiness = HelperReadiness.manifestMissing;
    expect(await resolver.resolve(), same(direct));
    expect(fallbacks, [
      HelperReadiness.notReady,
      HelperReadiness.manifestMissing,
    ]);
  });

  test(
    'HelperCoreLease waits for process exit when gracefulDisconnect is on',
    () async {
      var checks = 0;
      final lease = HelperCoreLease(
        sessionId: _sessionId,
        pid: 99,
        client: _client(_ResponseAdapter((_) => _jsonResponse({}))),
        gracefulDisconnect: true,
        livenessProbe: (_) async => ++checks < 2,
      );

      expect(lease.prefersTransportDisconnectBeforeStop, isTrue);
      expect(lease.releaseLeaseAfterExit, isTrue);
      expect(await lease.waitForExit(const Duration(seconds: 1)), isTrue);
      expect(checks, 2);

      final stuck = HelperCoreLease(
        sessionId: _sessionId,
        pid: 99,
        client: _client(_ResponseAdapter((_) => _jsonResponse({}))),
        gracefulDisconnect: true,
        livenessProbe: (_) async => true,
      );
      expect(
        await stuck.waitForExit(const Duration(milliseconds: 20)),
        isFalse,
      );
    },
  );

  test('launcher resolver never probes Helper without one installed', () async {
    final direct = FakeLauncher(owner: CoreProcessOwner.direct, pid: 1);
    final helper = FakeLauncher(owner: CoreProcessOwner.helper, pid: 2);
    var readyCalls = 0;
    final resolver = HelperLauncherResolver(
      hasHelper: false,
      directLauncher: direct,
      helperLauncher: helper,
      helperReady: () async {
        readyCalls++;
        return HelperReadiness.ready;
      },
    );

    expect(await resolver.resolve(), same(direct));
    expect(readyCalls, 0);
  });

  group('FallbackCoreLauncher', () {
    test('returns the Helper lease when the Helper starts the Core', () async {
      final helper = FakeLauncher(owner: CoreProcessOwner.helper, pid: 2);
      final direct = FakeLauncher(owner: CoreProcessOwner.direct, pid: 3);
      final launcher = FallbackCoreLauncher(primary: helper, fallback: direct);

      final lease = await launcher.start(
        sessionId: _sessionId,
        address: 'test-address',
      );

      expect(lease, same(helper.lease));
      expect(helper.startCount, 1);
      expect(direct.startCount, 0);
    });

    test(
      'falls back to the direct Core when the Helper cannot verify the Core',
      () async {
        final helper = FakeLauncher(owner: CoreProcessOwner.helper, pid: 2)
          ..startError = const HelperException(
            code: 'coreVerificationFailed',
            message: 'Core executable SHA256 mismatch',
          );
        final direct = FakeLauncher(owner: CoreProcessOwner.direct, pid: 3);
        final launcher = FallbackCoreLauncher(
          primary: helper,
          fallback: direct,
        );

        final lease = await launcher.start(
          sessionId: _sessionId,
          address: 'test-address',
        );

        expect(lease, same(direct.lease));
        expect(lease.owner, CoreProcessOwner.direct);
        expect(helper.startCount, 1);
        expect(direct.startCount, 1);
      },
    );

    test(
      'falls back to the direct Core when the Helper fails to spawn the Core',
      () async {
        final helper = FakeLauncher(owner: CoreProcessOwner.helper, pid: 2)
          ..startError = const HelperException(
            code: 'processLaunchFailed',
            message: 'unable to spawn the Core',
          );
        final direct = FakeLauncher(owner: CoreProcessOwner.direct, pid: 3);
        final launcher = FallbackCoreLauncher(
          primary: helper,
          fallback: direct,
        );

        final lease = await launcher.start(
          sessionId: _sessionId,
          address: 'test-address',
        );

        expect(lease, same(direct.lease));
        expect(lease.owner, CoreProcessOwner.direct);
        expect(helper.startCount, 1);
        expect(direct.startCount, 1);
      },
    );

    test('does not fall back for ambiguous Helper start failures', () async {
      final helper = FakeLauncher(owner: CoreProcessOwner.helper, pid: 2)
        ..startError = const HelperException(
          code: 'transportError',
          message: 'Helper start request failed',
        );
      final direct = FakeLauncher(owner: CoreProcessOwner.direct, pid: 3);
      final launcher = FallbackCoreLauncher(primary: helper, fallback: direct);

      await expectLater(
        launcher.start(sessionId: _sessionId, address: 'test-address'),
        throwsA(isA<HelperException>()),
      );
      expect(helper.startCount, 1);
      expect(direct.startCount, 0);
    });
  });

  group('Concord kernel helper requests', () {
    test('readiness queries concordSha256 when kernel is concord', () async {
      const concordSha =
          'fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210';
      final adapter = _ResponseAdapter((options) {
        expect(options.path, endsWith('/ping'));
        expect(options.queryParameters, {
          'concordSha256': concordSha,
          'concordTsnetSha256': _coreSha256,
        });
        return _textResponse(
          r'C:\Helper.exe',
          200,
          headers: {
            'content-type': ['text/plain'],
            helperProtocolVersionHeader: [helperProtocolVersion],
          },
        );
      });
      final client = _client(
        adapter,
        readConcordSha256: () async => concordSha,
        readConcordTsnetSha256: () async => _coreSha256,
      );

      final result = await client.readiness(kernel: KernelKind.concord);

      expect(result, HelperReadiness.ready);
    });

    test(
      'readiness reports manifestMissing when concordTsnetSha256 is empty',
      () async {
        final adapter = _ResponseAdapter((_) => _jsonResponse({}));
        final client = _client(
          adapter,
          readConcordSha256: () async => _coreSha256,
          readConcordTsnetSha256: () async => '',
        );

        final result = await client.readiness(kernel: KernelKind.concord);

        expect(result, HelperReadiness.manifestMissing);
        expect(adapter.requestCount, 0);
      },
    );

    test(
      'start sends kernel and token for concord and rejects bad token',
      () async {
        const token = 'abcdef0123456789abcdef0123456789';
        final adapter = _ResponseAdapter((options) {
          expect(options.data, {
            'address': r'\\.\pipe\FlClashCore_abc',
            'sessionId': _sessionId,
            'kernel': 'concord',
            'token': token,
          });
          return _jsonResponse({'sessionId': _sessionId, 'pid': 777});
        });
        final client = _client(adapter);

        final response = await client.start(
          address: r'\\.\pipe\FlClashCore_abc',
          sessionId: _sessionId,
          kernel: KernelKind.concord,
          token: token,
        );
        expect(response.pid, 777);

        await expectLater(
          client.start(
            address: r'\\.\pipe\FlClashCore_abc',
            sessionId: _sessionId,
            kernel: KernelKind.concord,
          ),
          throwsA(
            isA<HelperException>().having(
              (error) => error.code,
              'code',
              'invalidToken',
            ),
          ),
        );
      },
    );
  });
}

HelperClient _client(
  _ResponseAdapter adapter, {
  String Function()? expectedHelperPath,
  Future<String> Function()? readCoreSha256,
  Future<String> Function()? readConcordSha256,
  Future<String> Function()? readConcordTsnetSha256,
}) {
  return HelperClient(
    transport: adapter,
    expectedHelperPath: expectedHelperPath ?? () => r'C:\Helper.exe',
    readCoreSha256: readCoreSha256 ?? () async => _coreSha256,
    readConcordSha256: readConcordSha256 ?? () async => _coreSha256,
    readConcordTsnetSha256: readConcordTsnetSha256 ?? () async => _coreSha256,
  );
}

HttpResponse<Uint8List> _textResponse(
  String body,
  int statusCode, {
  Map<String, List<String>> headers = const {},
}) {
  return HttpResponse<Uint8List>(
    statusCode: statusCode,
    headers: HttpHeadersMap(headers),
    data: Uint8List.fromList(utf8.encode(body)),
  );
}

HttpResponse<Uint8List> _jsonResponse(
  Map<String, Object?> body, {
  int statusCode = 200,
}) {
  return _textResponse(
    jsonEncode(body),
    statusCode,
    headers: const {
      'content-type': ['application/json'],
    },
  );
}

final class _TestRequest {
  const _TestRequest(this._raw);

  final HttpRequestOptions _raw;

  String get path => _raw.uri.path;
  Map<String, String> get queryParameters => _raw.uri.queryParameters;
  Duration? get receiveTimeout => _raw.timeout;
  Object? get data =>
      _raw.body == null ? null : jsonDecode(utf8.decode(_raw.body!));
}

final class _ResponseAdapter implements HttpTransport {
  final HttpResponse<Uint8List> Function(_TestRequest options) response;
  int requestCount = 0;

  _ResponseAdapter(this.response);

  @override
  Future<HttpResponse<Uint8List>> send(HttpRequestOptions options) async {
    requestCount++;
    return response(_TestRequest(options));
  }
}
