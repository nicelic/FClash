import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/event.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'transport.dart';

/// How many timeout windows a request may be extended across while Core keeps
/// answering other requests, before it fails regardless.
const _maxTimeoutExtension = 3;

const _maxExtensionGrace = Duration(seconds: 30);

const _connectTimeout = Duration(seconds: 10);

const _backgroundDecodeThresholdBytes = 16 * 1024;

final _requestEncoder = JsonUtf8Encoder();
final _frameDecoder = utf8.decoder.fuse(json.decoder);

abstract interface class CoreRpcChannel {
  Future<T?> invoke<T>({
    required CoreMethod method,
    Object? arguments,
    Duration? timeout,
  });

  Future<void> close();
}

final class CoreRpcClient implements CoreRpcChannel {
  final DesktopCoreTransport transport;
  final Duration extensionGrace;
  final Map<String, Completer<Object?>> _pending = {};
  late final StreamSubscription<Uint8List> _frameSubscription;
  late final StreamSubscription<DesktopTransportEvent> _eventSubscription;

  int _methodCallId = 0;
  Future<void>? _closeOperation;
  _FrameDecodeWorker? _decodeWorker;

  /// Time since Core last answered any request. A method timeout is a liveness
  /// guard for a stalled link (a restart mid-flight, a stream that stopped
  /// carrying data), not a budget for how long a single method may take — so a
  /// request that is still waiting while Core demonstrably keeps replying to
  /// its siblings gets its window re-armed instead of being failed.
  final Stopwatch _sinceLastResponse = Stopwatch()..start();

  CoreRpcClient(
    this.transport, {
    @visibleForTesting this.extensionGrace = _maxExtensionGrace,
  }) {
    _frameSubscription = transport.frames.listen(
      _handleFrame,
      onError: _handleFrameError,
    );
    _eventSubscription = transport.events.listen(_handleTransportEvent);
  }

  int get pendingCount => _pending.length;

  @override
  Future<T?> invoke<T>({
    required CoreMethod method,
    Object? arguments,
    Duration? timeout,
  }) async {
    if (_closeOperation != null) {
      throw const CoreMethodException(
        code: 'transport_disconnected',
        message: 'Core RPC client is closed',
      );
    }
    final id = '${++_methodCallId}';
    final completer = Completer<Object?>();
    _pending[id] = completer;
    final requestTimeout = timeout ?? const Duration(minutes: 3);
    final stopwatch = Stopwatch()..start();
    try {
      await Future.any<Object?>([
        transport.waitUntilConnected(_shorter(_connectTimeout, requestTimeout)),
        completer.future,
      ]);
      if (completer.isCompleted) {
        return await completer.future as T?;
      }
      if (stopwatch.elapsed >= requestTimeout) {
        throw TimeoutException('Core method ${method.name} timed out');
      }
      transport.send(
        _requestEncoder.convert(
          CoreMethodCall(id: id, method: method, arguments: arguments),
        ),
      );
      return await _awaitResponse(
            method: method,
            completer: completer,
            idleTimeout: requestTimeout,
            elapsed: stopwatch,
          )
          as T?;
    } on TimeoutException {
      commonPrint.log(
        'Core method ${method.name} timed out after '
        '${stopwatch.elapsedMilliseconds}ms',
        logLevel: LogLevel.warning,
      );
      _removePending(id, completer);
      return null;
    } on CoreMethodException {
      _pending.remove(id);
      rethrow;
    } catch (error) {
      _removePending(id, completer);
      throw CoreMethodException(
        code: 'transport_error',
        message: 'Unable to send ${method.name} to Core',
        details: error.toString(),
      );
    } finally {
      stopwatch.stop();
    }
  }

  /// Waits for [completer], re-arming the window every time Core proves the
  /// link is still alive by answering some other request, so a slow method is
  /// not failed on behalf of a healthy link. Two things still end the wait:
  /// [idleTimeout] of silence, and a hard deadline set by whichever of
  /// [_maxTimeoutExtension] windows and [extensionGrace] on top binds first —
  /// a Core answering everything except this request has to surface as well.
  Future<Object?> _awaitResponse({
    required CoreMethod method,
    required Completer<Object?> completer,
    required Duration idleTimeout,
    required Stopwatch elapsed,
  }) async {
    final hardDeadline = _shorter(
      idleTimeout * _maxTimeoutExtension,
      idleTimeout + extensionGrace,
    );
    while (true) {
      // Silence is measured from the last response or from this request's own
      // start, whichever is later: an idle app must not shorten a fresh window.
      final silence = _shorter(_sinceLastResponse.elapsed, elapsed.elapsed);
      final remaining = _shorter(
        idleTimeout - silence,
        hardDeadline - elapsed.elapsed,
      );
      if (remaining <= Duration.zero) {
        throw TimeoutException('Core method ${method.name} timed out');
      }
      try {
        return await completer.future.timeout(remaining);
      } on TimeoutException {
        continue;
      }
    }
  }

  static Duration _shorter(Duration a, Duration b) => a < b ? a : b;

  void _removePending(String id, Completer<Object?> completer) {
    final removed = _pending.remove(id);
    if (identical(removed, completer) && !completer.isCompleted) {
      completer.complete(null);
    }
  }

  void _handleFrame(Uint8List frame) {
    final worker = _decodeWorker;
    if (frame.length >= _backgroundDecodeThresholdBytes ||
        (worker != null && worker.hasInFlight)) {
      final nextWorker = worker ?? _FrameDecodeWorker(_handleDecodedFrame);
      _decodeWorker = nextWorker;
      nextWorker.enqueue(frame);
      return;
    }
    try {
      _dispatchDecodedFrame(_frameDecoder.convert(frame));
    } catch (error) {
      commonPrint.log(
        'Failed to parse transport data: $error',
        logLevel: LogLevel.error,
      );
    }
  }

  void _handleDecodedFrame(Object? decoded, Object? error) {
    if (error != null) {
      commonPrint.log(
        'Failed to parse transport data: $error',
        logLevel: LogLevel.error,
      );
      return;
    }
    try {
      _dispatchDecodedFrame(decoded);
    } catch (parseError) {
      commonPrint.log(
        'Failed to parse transport data: $parseError',
        logLevel: LogLevel.error,
      );
    }
  }

  void _dispatchDecodedFrame(Object? decoded) {
    if (decoded is! Map) {
      throw const FormatException('Core transport data is not an object');
    }
    final data = Map<String, Object?>.from(decoded);
    if (data.containsKey('method')) {
      _handleMethodCall(CoreMethodCall.fromJson(data));
    } else {
      _handleResponse(CoreMethodResponse.fromJson(data));
    }
  }

  void _handleMethodCall(CoreMethodCall call) {
    if (call.method != CoreMethod.message) {
      commonPrint.log(
        'Unknown core callback method: ${call.method.name}',
        logLevel: LogLevel.warning,
      );
      return;
    }
    for (final event in coreEventsFromData(call.arguments)) {
      coreEventManager.sendEvent(event);
    }
  }

  void _handleResponse(CoreMethodResponse response) {
    // Proof of life for every pending request, including a late response whose
    // own caller already gave up.
    _sinceLastResponse
      ..reset()
      ..start();
    final id = response.id;
    final completer = id == null ? null : _pending.remove(id);
    if (completer == null || completer.isCompleted) {
      return;
    }
    final error = response.error;
    if (error != null) {
      completer.completeError(
        CoreMethodException(
          code: error.code,
          message: error.message,
          details: error.details,
        ),
      );
      return;
    }
    completer.complete(response.result);
  }

  void _handleFrameError(Object error, StackTrace stackTrace) {
    commonPrint.log(
      'Transport data stream error: $error',
      logLevel: LogLevel.debug,
    );
  }

  void _handleTransportEvent(DesktopTransportEvent event) {
    switch (event) {
      case TransportDisconnected():
        _failPending(
          const CoreMethodException(
            code: 'transport_disconnected',
            message: 'Core transport disconnected',
          ),
        );
      case TransportFailed(:final error):
        _failPending(
          CoreMethodException(
            code: 'transport_error',
            message: 'Core transport failed',
            details: error.toString(),
          ),
        );
      case TransportReady() || TransportConnected():
        break;
    }
  }

  void _failPending(CoreMethodException error) {
    final completers = _pending.values.toList(growable: false);
    _pending.clear();
    for (final completer in completers) {
      if (!completer.isCompleted) {
        completer.completeError(error);
      }
    }
  }

  @override
  Future<void> close() {
    return _closeOperation ??= _close();
  }

  Future<void> _close() async {
    _decodeWorker?.close();
    _decodeWorker = null;
    _failPending(
      const CoreMethodException(
        code: 'transport_disconnected',
        message: 'Core RPC client is closed',
      ),
    );
    await _frameSubscription.cancel();
    await _eventSubscription.cancel();
  }
}

final class _FrameDecodeWorker {
  final ReceivePort _receivePort = ReceivePort();
  final Completer<SendPort?> _sendPort = Completer<SendPort?>();
  final void Function(Object? decoded, Object? error) _onResult;
  late final StreamSubscription<Object?> _subscription;
  Isolate? _isolate;
  var _closed = false;
  var _inFlight = 0;

  _FrameDecodeWorker(this._onResult) {
    _subscription = _receivePort.listen(_handleMessage);
    unawaited(_start());
  }

  bool get hasInFlight => _inFlight > 0;

  Future<void> _start() async {
    try {
      final isolate = await Isolate.spawn<SendPort>(
        _frameDecodeWorkerEntry,
        _receivePort.sendPort,
        debugName: 'core-frame-decoder',
      );
      if (_closed) {
        isolate.kill(priority: Isolate.immediate);
        return;
      }
      _isolate = isolate;
    } catch (error) {
      if (!_sendPort.isCompleted) {
        _sendPort.completeError(error);
      }
    }
  }

  void enqueue(Uint8List frame) {
    if (_closed) {
      return;
    }
    _inFlight++;
    unawaited(_post(TransferableTypedData.fromList([frame])));
  }

  Future<void> _post(TransferableTypedData transferable) async {
    try {
      final sendPort = await _sendPort.future;
      if (_closed || sendPort == null) {
        _inFlight = 0;
        return;
      }
      sendPort.send(transferable);
    } catch (error) {
      if (_closed) {
        return;
      }
      _inFlight = _inFlight > 0 ? _inFlight - 1 : 0;
      _onResult(null, error);
    }
  }

  void _handleMessage(Object? message) {
    if (_closed) {
      return;
    }
    if (message is SendPort) {
      if (!_sendPort.isCompleted) {
        _sendPort.complete(message);
      }
      return;
    }
    _inFlight = _inFlight > 0 ? _inFlight - 1 : 0;
    if (message is _FrameDecodeOutcome) {
      _onResult(message.decoded, message.error);
    }
  }

  void close() {
    if (_closed) {
      return;
    }
    _closed = true;
    _inFlight = 0;
    if (!_sendPort.isCompleted) {
      _sendPort.complete(null);
    }
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    unawaited(_subscription.cancel());
    _receivePort.close();
  }
}

final class _FrameDecodeOutcome {
  final Object? decoded;
  final Object? error;

  const _FrameDecodeOutcome({this.decoded, this.error});
}

void _frameDecodeWorkerEntry(SendPort mainPort) {
  final commandPort = ReceivePort();
  mainPort.send(commandPort.sendPort);
  final decoder = utf8.decoder.fuse(json.decoder);
  commandPort.listen((message) {
    if (message is! TransferableTypedData) {
      return;
    }
    try {
      final bytes = message.materialize().asUint8List();
      mainPort.send(_FrameDecodeOutcome(decoded: decoder.convert(bytes)));
    } catch (error) {
      mainPort.send(_FrameDecodeOutcome(error: error.toString()));
    }
  });
}
