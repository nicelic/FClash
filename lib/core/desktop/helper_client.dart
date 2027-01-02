import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'dart:typed_data';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/http_types.dart';
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:path/path.dart' as p;
import 'package:rust_api/rust_api.dart';
import 'package:win32_registry/win32_registry.dart';

import 'core_manifest.dart';
import 'launcher.dart';
import 'model.dart';
import 'process_probe.dart';

enum HelperReadiness { ready, notReady, manifestMissing }

final class HelperStartResponse {
  final String sessionId;
  final int pid;

  const HelperStartResponse({required this.sessionId, required this.pid});
}

final class HelperStopResponse {
  final String sessionId;
  final bool stopped;
  final String? reason;

  const HelperStopResponse({
    required this.sessionId,
    required this.stopped,
    this.reason,
  });
}

final class HelperException implements Exception {
  final String code;
  final String message;
  final Object? details;

  const HelperException({
    required this.code,
    required this.message,
    this.details,
  });

  @override
  String toString() => 'HelperException($code, $message, $details)';
}

final class HelperClient {
  final HttpTransport _transport;
  final String Function() _expectedHelperPath;
  final Future<String> Function() _readCoreSha256;
  final Future<String> Function() _readConcordSha256;
  final Future<String> Function() _readConcordTsnetSha256;
  final String Function() _baseUrl;
  String? _coreSha256Cache;
  String? _concordSha256Cache;
  String? _concordTsnetSha256Cache;

  HelperClient({
    HttpTransport? transport,
    String Function()? expectedHelperPath,
    Future<String> Function()? readCoreSha256,
    Future<String> Function()? readConcordSha256,
    Future<String> Function()? readConcordTsnetSha256,
    String? baseUrl,
  }) : _transport = transport ?? _createTransport(),
       _baseUrl = baseUrl == null ? _defaultBaseUrl : (() => baseUrl),
       _expectedHelperPath = expectedHelperPath ?? _defaultHelperPath,
       _readCoreSha256 = readCoreSha256 ?? _readBundledCoreSha256,
       _readConcordSha256 = readConcordSha256 ?? _readBundledConcordSha256,
       _readConcordTsnetSha256 =
           readConcordTsnetSha256 ?? _readBundledConcordTsnetSha256;

  // The bundled manifest.json is a fixed build artifact; a usable value is read
  // once. An empty result means it is unusable now, so the Helper is skipped.
  Future<String> _readSha256Once(KernelKind kernel) async {
    final cached = kernel == KernelKind.concord
        ? _concordSha256Cache
        : _coreSha256Cache;
    if (cached != null) {
      return cached;
    }
    String sha256;
    try {
      sha256 = kernel == KernelKind.concord
          ? await _readConcordSha256()
          : await _readCoreSha256();
    } catch (_) {
      sha256 = '';
    }
    if (sha256.isNotEmpty) {
      if (kernel == KernelKind.concord) {
        _concordSha256Cache = sha256;
      } else {
        _coreSha256Cache = sha256;
      }
    }
    return sha256;
  }

  // The Helper protocol never leaves the machine; never route it through a
  // proxy. Linux carries it over a Unix socket the systemd unit owns, so the
  // authority in the URL is a placeholder the connection factory ignores.
  static HttpTransport _createTransport() {
    if (Platform.isLinux) {
      return _UnixSocketHttpTransport(helperSocketPath);
    }
    return RustHttpTransport();
  }

  String get baseUrl => _baseUrl();

  static String _defaultBaseUrl() {
    return Platform.isLinux
        ? 'http://$appHelperService'
        : 'http://$localhost:${_readHelperPort()}';
  }

  /// Helpers installed before the port was published listen on [helperPort].
  static int _readHelperPort() {
    if (!Platform.isWindows) {
      return helperPort;
    }
    try {
      final key = LOCAL_MACHINE.open(helperPortKey);
      try {
        return key.getInt(helperPortValue) ?? helperPort;
      } finally {
        key.close();
      }
    } catch (_) {
      return helperPort;
    }
  }

  static Future<String> _readBundledCoreSha256() async {
    return (await CoreManifest.readCoreSha256()) ?? '';
  }

  static Future<String> _readBundledConcordSha256() async {
    return (await CoreManifest.readConcordSha256()) ?? '';
  }

  static Future<String> _readBundledConcordTsnetSha256() async {
    return (await CoreManifest.readConcordTsnetSha256()) ?? '';
  }

  Future<String> _readConcordTsnetSha256Once() async {
    final cached = _concordTsnetSha256Cache;
    if (cached != null) {
      return cached;
    }
    String sha256;
    try {
      sha256 = await _readConcordTsnetSha256();
    } catch (_) {
      sha256 = '';
    }
    if (sha256.isNotEmpty) {
      _concordTsnetSha256Cache = sha256;
    }
    return sha256;
  }

  static p.Context get _pathContext {
    return p.Context(
      style: Platform.isWindows ? p.Style.windows : p.Style.posix,
    );
  }

  static String _defaultHelperPath() {
    final context = _pathContext;
    return context.join(
      context.dirname(Platform.resolvedExecutable),
      Platform.isWindows ? '$appHelperService.exe' : appHelperService,
    );
  }

  Future<HelperReadiness> readiness({
    Duration? timeout,
    bool logFailure = true,
    KernelKind kernel = KernelKind.mihomo,
  }) async {
    if (timeout != null && timeout <= Duration.zero) {
      return HelperReadiness.notReady;
    }
    final cancelSignal = CancelSignal();
    final timeoutTimer = timeout == null
        ? null
        : Timer(
            timeout,
            () => cancelSignal.cancel('helper ping deadline exceeded'),
          );
    try {
      final sha256 = await _readSha256Once(kernel);
      final tsnetSha256 = kernel == KernelKind.concord
          ? await _readConcordTsnetSha256Once()
          : '';
      if (sha256.isEmpty ||
          (kernel == KernelKind.concord && tsnetSha256.isEmpty)) {
        _logPingFailure('Core manifest is missing or invalid', logFailure);
        return HelperReadiness.manifestMissing;
      }
      final queryParameters = kernel == KernelKind.concord
          ? {'concordSha256': sha256, 'concordTsnetSha256': tsnetSha256}
          : {'coreSha256': sha256};
      final uri = Uri.parse(
        '$baseUrl/ping',
      ).replace(queryParameters: queryParameters);
      final response = await _transport.send(
        HttpRequestOptions(
          method: 'GET',
          uri: uri,
          connectTimeout: const Duration(milliseconds: 300),
          timeout: const Duration(seconds: 2),
          cancelSignal: cancelSignal,
        ),
      );
      return response.statusCode == HttpStatus.ok
          ? _readyFromOk(response, logFailure)
          : _notReadyFromPing(response, logFailure);
    } catch (error) {
      _logPingFailure('helper ping failed: $error', logFailure);
      return HelperReadiness.notReady;
    } finally {
      timeoutTimer?.cancel();
    }
  }

  HelperReadiness _readyFromOk(
    HttpResponse<Uint8List> response,
    bool logFailure,
  ) {
    final protocolVersion = response.headers.value(helperProtocolVersionHeader);
    final helperPath = _textOf(response);
    if (helperPath == null) {
      _logPingFailure('helper ping returned invalid response', logFailure);
      return HelperReadiness.notReady;
    }
    if (protocolVersion != helperProtocolVersion) {
      _logPingFailure('helper protocol mismatch: $protocolVersion', logFailure);
      return HelperReadiness.notReady;
    }
    final matches = _pathContext.equals(
      helperPath.trim(),
      _expectedHelperPath(),
    );
    if (!matches) {
      _logPingFailure('helper executable path mismatch', logFailure);
      return HelperReadiness.notReady;
    }
    return HelperReadiness.ready;
  }

  HelperReadiness _notReadyFromPing(
    HttpResponse<Uint8List> response,
    bool logFailure,
  ) {
    final statusCode = response.statusCode;
    final protocolVersion = response.headers.value(helperProtocolVersionHeader);
    if (statusCode == HttpStatus.conflict) {
      final code = _mapFrom(_textOf(response))?['code'];
      if (code == 'coreSha256Mismatch') {
        _logPingFailure('Helper Core SHA256 mismatch', logFailure);
        return HelperReadiness.notReady;
      }
      if (protocolVersion == helperProtocolVersion) {
        _logPingFailure(
          'helper could not access the Core executable',
          logFailure,
        );
        return HelperReadiness.notReady;
      }
      _logPingFailure(
        'helper returned an unrecognized conflict '
        '(protocol $protocolVersion)',
        logFailure,
      );
      return HelperReadiness.notReady;
    }
    _logPingFailure(
      'helper ping returned HTTP $statusCode '
      '(protocol $protocolVersion)',
      logFailure,
    );
    return HelperReadiness.notReady;
  }

  void _logPingFailure(String message, bool enabled) {
    if (enabled) {
      commonPrint.log(message, logLevel: LogLevel.warning);
    }
  }

  /// /start hashes the whole Core binary before spawning it, and Smart App
  /// Control adds a cloud reputation lookup inside CreateProcess; the ping
  /// budget cut those off as a transport error and hid the Helper's answer.
  static const startTimeout = Duration(seconds: 15);

  /// Covers the Helper's graceful-exit wait plus its forced kill, so a Core
  /// slow to tear down its TUN reports as stopped rather than as a transport error.
  static const stopTimeout = Duration(seconds: 6);

  Future<HelperStartResponse> start({
    required String address,
    required String sessionId,
    KernelKind kernel = KernelKind.mihomo,
    String? token,
  }) async {
    _validateSessionId(sessionId);
    if (kernel == KernelKind.concord) {
      if (token == null || !isValidHex128Sync(value: token)) {
        throw const HelperException(
          code: 'invalidToken',
          message:
              'Concord session token must be 128-bit lowercase hexadecimal',
        );
      }
    }
    try {
      final payloadJson = buildHelperStartPayloadJsonSync(
        address: address,
        sessionId: sessionId,
        kernel: kernel.id,
        token: token,
      );
      final response = await _transport.send(
        HttpRequestOptions(
          method: 'POST',
          uri: Uri.parse('$baseUrl/start'),
          headers: const {'content-type': 'application/json'},
          body: Uint8List.fromList(utf8.encode(payloadJson)),
          connectTimeout: const Duration(milliseconds: 300),
          timeout: startTimeout,
        ),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw _mapErrorResponse(response, operation: 'start');
      }
      final data = _responseMap(response, operation: 'start');
      final String validatedJson;
      try {
        validatedJson = validateHelperStartResponseJsonSync(
          expectedSessionId: sessionId,
          bodyJson: jsonEncode(data),
        );
      } catch (_) {
        throw const HelperException(
          code: 'invalidResponse',
          message: 'Helper returned an invalid start response',
        );
      }
      final validated = jsonDecode(validatedJson) as Map<String, dynamic>;
      return HelperStartResponse(
        sessionId: validated['sessionId'] as String,
        pid: (validated['pid'] as num).toInt(),
      );
    } on HelperException {
      rethrow;
    } on HttpClientException catch (error) {
      throw HelperException(
        code: 'transportError',
        message: 'Helper start request failed',
        details: error.toString(),
      );
    } catch (error) {
      throw HelperException(
        code: 'transportError',
        message: 'Unable to start Core through Helper',
        details: error.toString(),
      );
    }
  }

  Future<HelperStopResponse> stop(String sessionId) async {
    _validateSessionId(sessionId);
    try {
      final payloadJson = buildHelperStopPayloadJsonSync(sessionId: sessionId);
      final response = await _transport.send(
        HttpRequestOptions(
          method: 'POST',
          uri: Uri.parse('$baseUrl/stop'),
          headers: const {'content-type': 'application/json'},
          body: Uint8List.fromList(utf8.encode(payloadJson)),
          connectTimeout: const Duration(milliseconds: 300),
          timeout: stopTimeout,
        ),
      );
      if (response.statusCode == HttpStatus.conflict) {
        final data = _mapFrom(_textOf(response));
        final reason = data?['reason'];
        if (reason is String) {
          throw HelperException(
            code: reason,
            message: 'Helper refused to stop the requested Core session',
            details: data,
          );
        }
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw _mapErrorResponse(response, operation: 'stop');
      }
      return _parseStopResponse(response, sessionId);
    } on HelperException {
      rethrow;
    } on HttpClientException catch (error) {
      throw HelperException(
        code: 'transportError',
        message: 'Helper stop request failed',
        details: error.toString(),
      );
    } catch (error) {
      throw HelperException(
        code: 'transportError',
        message: 'Unable to stop Core through Helper',
        details: error.toString(),
      );
    }
  }

  HelperStopResponse _parseStopResponse(
    HttpResponse<Uint8List> response,
    String sessionId,
  ) {
    final data = _responseMap(response, operation: 'stop');
    final String validatedJson;
    try {
      validatedJson = validateHelperStopResponseJsonSync(
        expectedSessionId: sessionId,
        bodyJson: jsonEncode(data),
      );
    } catch (_) {
      throw const HelperException(
        code: 'invalidResponse',
        message: 'Helper returned an invalid stop response',
      );
    }
    final validated = jsonDecode(validatedJson) as Map<String, dynamic>;
    return HelperStopResponse(
      sessionId: validated['sessionId'] as String,
      stopped: validated['stopped'] as bool,
      reason: validated['reason'] as String?,
    );
  }

  Map<String, Object?> _responseMap(
    HttpResponse<Uint8List> response, {
    required String operation,
  }) {
    final text = _textOf(response);
    if (response.statusCode != HttpStatus.ok) {
      throw HelperException(
        code: 'unexpectedStatus',
        message: 'Helper $operation returned HTTP ${response.statusCode}',
        details: text,
      );
    }
    final data = _mapFrom(text);
    if (data == null) {
      throw HelperException(
        code: 'invalidResponse',
        message: 'Helper returned an invalid $operation response',
        details: text,
      );
    }
    return data;
  }

  HelperException _mapErrorResponse(
    HttpResponse<Uint8List> response, {
    required String operation,
  }) {
    final data = _mapFrom(_textOf(response));
    final code = data?['code'];
    final message = data?['message'];
    if (code is String && message is String) {
      return HelperException(
        code: code,
        message: message,
        details: data?['details'],
      );
    }
    return HelperException(
      code: 'unexpectedStatus',
      message: 'Helper $operation returned HTTP ${response.statusCode}',
      details: _textOf(response),
    );
  }

  String? _textOf(HttpResponse<Uint8List> response) {
    final data = response.data;
    if (data == null) {
      return null;
    }
    return utf8.decode(data, allowMalformed: true);
  }

  Map<String, Object?>? _mapFrom(Object? data) {
    if (data is String) {
      try {
        data = jsonDecode(data);
      } on FormatException {
        return null;
      }
    }
    if (data is! Map) {
      return null;
    }
    return Map<String, Object?>.from(data);
  }

  void _validateSessionId(String sessionId) {
    if (!isValidHex128Sync(value: sessionId)) {
      throw const HelperException(
        code: 'invalidSessionId',
        message: 'Core session ID must be 128-bit lowercase hexadecimal',
      );
    }
  }
}

final class _UnixSocketHttpTransport implements HttpTransport {
  const _UnixSocketHttpTransport(this._socketPath);

  final String _socketPath;

  @override
  Future<HttpResponse<Uint8List>> send(HttpRequestOptions options) async {
    final client = HttpClient();
    client.findProxy = (_) => 'DIRECT';
    client.connectionTimeout = options.connectTimeout;
    client.connectionFactory = (uri, proxyHost, proxyPort) =>
        Socket.startConnect(
          InternetAddress(_socketPath, type: InternetAddressType.unix),
          0,
        );
    try {
      final request = await client.openUrl(options.method, options.uri);
      options.headers.forEach(request.headers.set);
      final body = options.body;
      if (body != null) {
        request.add(body);
      }
      final future = request.close().then((response) async {
        final builder = BytesBuilder(copy: false);
        await for (final chunk in response) {
          builder.add(chunk);
        }
        final headers = <String, List<String>>{};
        response.headers.forEach((name, values) {
          headers[name] = values;
        });
        return HttpResponse<Uint8List>(
          statusCode: response.statusCode,
          headers: HttpHeadersMap(headers),
          data: builder.takeBytes(),
          reasonPhrase: response.reasonPhrase,
        );
      });
      final timeout = options.timeout;
      final signal = options.cancelSignal;
      var work = timeout == null ? future : future.timeout(timeout);
      if (signal != null) {
        work = Future.any<HttpResponse<Uint8List>>([
          work,
          signal.whenCancelled.then<HttpResponse<Uint8List>>(
            (_) =>
                throw const HttpClientException(kind: HttpErrorKind.cancelled),
          ),
        ]);
      }
      return await work;
    } on TimeoutException catch (err) {
      throw HttpClientException(
        kind: HttpErrorKind.timeout,
        detail: err.toString(),
      );
    } on HttpClientException {
      rethrow;
    } catch (err) {
      throw HttpClientException(
        kind: HttpErrorKind.connection,
        detail: err.toString(),
      );
    } finally {
      client.close(force: true);
    }
  }
}

final class HelperLauncher implements CoreProcessLauncher {
  final HelperClient client;
  final ProcessLivenessProbe livenessProbe;

  const HelperLauncher(this.client, {this.livenessProbe = isProcessAlive});

  @override
  Future<CoreProcessLease> start({
    required String sessionId,
    required String address,
  }) async {
    try {
      final response = await client.start(
        address: address,
        sessionId: sessionId,
      );
      return HelperCoreLease(
        sessionId: response.sessionId,
        pid: response.pid,
        client: client,
        livenessProbe: livenessProbe,
      );
    } catch (error, stackTrace) {
      try {
        await client.stop(sessionId);
      } catch (releaseError) {
        commonPrint.log(
          'Failed to release Helper session $sessionId after a start failure: '
          '${compactError(releaseError)}',
          logLevel: LogLevel.warning,
        );
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }
}

typedef HelperStartFallbackCallback = void Function(HelperException error);

final class FallbackCoreLauncher implements CoreProcessLauncher {
  final CoreProcessLauncher primary;
  final CoreProcessLauncher fallback;
  final HelperStartFallbackCallback? onFallback;

  const FallbackCoreLauncher({
    required this.primary,
    required this.fallback,
    this.onFallback,
  });

  @override
  Future<CoreProcessLease> start({
    required String sessionId,
    required String address,
  }) async {
    try {
      return await primary.start(sessionId: sessionId, address: address);
    } on HelperException catch (error) {
      if (!isPreSpawnHelperErrorSync(code: error.code)) rethrow;
      commonPrint.log(
        'Helper could not start the Core ($error); '
        'falling back to direct Core',
        logLevel: LogLevel.warning,
      );
      onFallback?.call(error);
      return fallback.start(sessionId: sessionId, address: address);
    }
  }
}

typedef HelperReadinessProbe = Future<HelperReadiness> Function();
typedef HelperReadinessFallbackCallback =
    void Function(HelperReadiness readiness);

final class HelperLauncherResolver implements DesktopCoreLauncherResolver {
  final bool hasHelper;
  final CoreProcessLauncher directLauncher;
  final CoreProcessLauncher helperLauncher;
  final HelperReadinessProbe helperReady;
  final HelperReadinessFallbackCallback? onReadinessFallback;
  final HelperStartFallbackCallback? onStartFallback;

  const HelperLauncherResolver({
    required this.hasHelper,
    required this.directLauncher,
    required this.helperLauncher,
    required this.helperReady,
    this.onReadinessFallback,
    this.onStartFallback,
  });

  @override
  Future<CoreProcessLauncher> resolve() async {
    if (!hasHelper) return directLauncher;
    final readiness = await helperReady();
    if (readiness == HelperReadiness.ready) {
      return FallbackCoreLauncher(
        primary: helperLauncher,
        fallback: directLauncher,
        onFallback: onStartFallback,
      );
    }
    commonPrint.log(
      'Helper service is ${readiness.name}; falling back to direct Core',
      logLevel: LogLevel.warning,
    );
    onReadinessFallback?.call(readiness);
    return directLauncher;
  }
}

final class HelperCoreLease implements GracefulCoreProcessLease {
  static const _exitPollInterval = Duration(milliseconds: 100);

  @override
  final String sessionId;

  @override
  final int pid;

  final HelperClient _client;
  final ProcessLivenessProbe _livenessProbe;
  final bool _gracefulDisconnect;
  Future<CoreProcessStopResult>? _stopOperation;

  HelperCoreLease({
    required this.sessionId,
    required this.pid,
    required HelperClient client,
    ProcessLivenessProbe livenessProbe = isProcessAlive,
    bool? gracefulDisconnect,
  }) : _client = client,
       _livenessProbe = livenessProbe,
       _gracefulDisconnect = gracefulDisconnect ?? Platform.isWindows;

  @override
  CoreProcessOwner get owner => CoreProcessOwner.helper;

  @override
  bool get prefersTransportDisconnectBeforeStop => _gracefulDisconnect;

  @override
  bool get releaseLeaseAfterExit => true;

  @override
  Future<bool> waitForExit(Duration timeout) async {
    if (!await _livenessProbe(pid)) {
      return true;
    }
    final stopwatch = Stopwatch()..start();
    while (stopwatch.elapsed < timeout) {
      final remaining = timeout - stopwatch.elapsed;
      final step = remaining < _exitPollInterval
          ? remaining
          : _exitPollInterval;
      await Future<void>.delayed(step);
      if (!await _livenessProbe(pid)) {
        return true;
      }
    }
    return false;
  }

  @override
  Future<CoreProcessStopResult> stop(Duration timeout) {
    final stopOperation = _stopOperation;
    if (stopOperation != null) {
      return stopOperation;
    }
    final nextOperation = _stop().onError((
      Object error,
      StackTrace stackTrace,
    ) {
      _stopOperation = null;
      Error.throwWithStackTrace(error, stackTrace);
    });
    _stopOperation = nextOperation;
    return nextOperation;
  }

  // A dead Helper takes its Core with it; the OS is then the only witness.
  Future<CoreProcessStopResult> _stop() async {
    final HelperStopResponse response;
    try {
      response = await _client.stop(sessionId);
    } on HelperException catch (error) {
      if (error.code != 'transportError' || await _livenessProbe(pid)) {
        rethrow;
      }
      commonPrint.log(
        'Helper is unreachable and Core $pid has already exited; '
        'session $sessionId is released',
        logLevel: LogLevel.warning,
      );
      return const CoreProcessStopResult(stopped: false, exitConfirmed: true);
    }
    return CoreProcessStopResult(
      stopped: response.stopped,
      exitConfirmed: true,
    );
  }
}

final helperClient = HelperClient();
