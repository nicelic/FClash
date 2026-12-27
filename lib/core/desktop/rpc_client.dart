import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:typed_data';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/binary_proto.dart';
import 'package:fl_clash/core/connection_delta.dart';
import 'package:fl_clash/core/decode_worker.dart';
import 'package:fl_clash/core/event.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'transport.dart';

/// How many timeout windows a request may be extended across while Core keeps
/// answering other requests, before it fails regardless.
const _maxTimeoutExtension = 3;

const _maxExtensionGrace = Duration(seconds: 30);

const _connectTimeout = Duration(seconds: 10);

const _nonExtendingMethods = {
  CoreMethod.getConnectionsDelta,
  CoreMethod.getConnections,
  CoreMethod.getConnectionCount,
  CoreMethod.getProcessTraffic,
  CoreMethod.getProcessEndpoints,
  CoreMethod.getTraffic,
  CoreMethod.getTotalTraffic,
  CoreMethod.setHostActive,
};

final _requestEncoder = JsonUtf8Encoder();
final _frameDecoder = utf8.decoder.fuse(json.decoder);

typedef _SizedFreeNative =
    ffi.Void Function(ffi.Pointer<ffi.Uint8> ptr, ffi.Size len, ffi.Size cap);
typedef _SizedFreeDart =
    void Function(ffi.Pointer<ffi.Uint8> ptr, int len, int cap);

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
  final Set<String> _deltaDecodeIds = {};
  final Map<String, ProxiesGroupsDecodeParams> _groupsDecodeParams = {};
  late final StreamSubscription<Uint8List> _frameSubscription;
  late final StreamSubscription<DesktopTransportEvent> _eventSubscription;

  int _methodCallId = 0;
  Future<void>? _closeOperation;
  FrameDecodeWorker? _decodeWorker;
  int _cachedFreeFnAddress = 0;
  _SizedFreeDart? _cachedFreeFn;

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
    if (transport case final NativeFrameTransport native) {
      native.setRawFrameHandler(_handleRawNativeFrame);
    }
    _frameSubscription = transport.frames.listen(
      _handleFrame,
      onError: _handleFrameError,
    );
    _eventSubscription = transport.events.listen(_handleTransportEvent);
  }

  int get pendingCount => _pending.length;

  Future<List<Group>?> invokeGroups(
    ProxiesGroupsDecodeParams params, {
    Duration? timeout,
  }) {
    return _invoke<List<Group>>(
      method: CoreMethod.getProxies,
      timeout: timeout,
      groupsParams: params,
    );
  }

  @override
  Future<T?> invoke<T>({
    required CoreMethod method,
    Object? arguments,
    Duration? timeout,
  }) {
    return _invoke<T>(method: method, arguments: arguments, timeout: timeout);
  }

  Future<T?> _invoke<T>({
    required CoreMethod method,
    Object? arguments,
    Duration? timeout,
    ProxiesGroupsDecodeParams? groupsParams,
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
    if (groupsParams != null) {
      _groupsDecodeParams[id] = groupsParams;
    } else if (method == CoreMethod.getConnectionsDelta &&
        const <ConnectionsDelta>[] is List<T>) {
      _deltaDecodeIds.add(id);
    }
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
            extendOnActivity: !_nonExtendingMethods.contains(method),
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
      _deltaDecodeIds.remove(id);
      _groupsDecodeParams.remove(id);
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
    required bool extendOnActivity,
  }) async {
    if (!extendOnActivity) {
      final remaining = idleTimeout - elapsed.elapsed;
      if (remaining <= Duration.zero) {
        throw TimeoutException('Core method ${method.name} timed out');
      }
      return completer.future.timeout(remaining);
    }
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
    _deltaDecodeIds.remove(id);
    _groupsDecodeParams.remove(id);
    final removed = _pending.remove(id);
    if (identical(removed, completer) && !completer.isCompleted) {
      completer.complete(null);
    }
  }

  void _releaseSizedBuffer(
    int address,
    int length,
    int capacity,
    int freeFnAddress,
  ) {
    if (address == 0 || capacity <= 0 || freeFnAddress == 0) {
      return;
    }
    final freeFn =
        _cachedFreeFnAddress == freeFnAddress && _cachedFreeFn != null
        ? _cachedFreeFn!
        : (_cachedFreeFn =
              ffi.Pointer<ffi.NativeFunction<_SizedFreeNative>>.fromAddress(
                _cachedFreeFnAddress = freeFnAddress,
              ).asFunction<_SizedFreeDart>());
    freeFn(ffi.Pointer<ffi.Uint8>.fromAddress(address), length, capacity);
  }

  void _failBinaryFrame(String id, Object error) {
    commonPrint.log(
      'Failed to parse transport data: $error',
      logLevel: LogLevel.error,
    );
    _deltaDecodeIds.remove(id);
    _groupsDecodeParams.remove(id);
    final completer = _pending.remove(id);
    if (completer != null && !completer.isCompleted) {
      completer.completeError(
        CoreMethodException(
          code: 'protocol_error',
          message: 'Failed to decode binary response: $error',
        ),
      );
    }
  }

  bool _handleRawNativeFrame(
    int address,
    int length,
    int capacity,
    int freeFnAddress,
  ) {
    if (_closeOperation != null || address == 0 || length <= 0) {
      _releaseSizedBuffer(address, length, capacity, freeFnAddress);
      return true;
    }
    final view = ffi.Pointer<ffi.Uint8>.fromAddress(
      address,
    ).asTypedList(length);
    var handedToWorker = false;
    try {
      handedToWorker = _processFrameView(
        view,
        enqueueWorker: (kind, groupsParams, reqId) {
          final nextWorker =
              _decodeWorker ??
              FrameDecodeWorker(
                onResult: _handleDecodedFrame,
                onRequestError: _failBinaryFrame,
              );
          _decodeWorker = nextWorker;
          nextWorker.enqueueNativeBuffer(
            address: address,
            length: length,
            capacity: capacity,
            freeFnAddress: freeFnAddress,
            isSizedFree: true,
            kind: kind,
            groupsParams: groupsParams,
            reqId: reqId,
          );
        },
      );
    } finally {
      if (!handedToWorker) {
        _releaseSizedBuffer(address, length, capacity, freeFnAddress);
      }
    }
    return true;
  }

  void _handleFrame(Uint8List frame) {
    _processFrameView(
      frame,
      enqueueWorker: (kind, groupsParams, reqId) {
        final nextWorker =
            _decodeWorker ??
            FrameDecodeWorker(
              onResult: _handleDecodedFrame,
              onRequestError: _failBinaryFrame,
            );
        _decodeWorker = nextWorker;
        nextWorker.enqueue(
          frame,
          kind: kind,
          groupsParams: groupsParams,
          reqId: reqId,
        );
      },
    );
  }

  bool _processFrameView(
    Uint8List frame, {
    required void Function(
      FrameDecodeKind kind,
      ProxiesGroupsDecodeParams? groupsParams,
      String? reqId,
    )
    enqueueWorker,
  }) {
    final worker = _decodeWorker;
    if (isBinaryCoreFrame(frame)) {
      final kind = binaryFrameKind(frame);
      if (kind == binKindControl) {
        return false;
      }
      if (kind == binKindTrafficPair) {
        final reqId = '${binaryFrameReqId(frame)}';
        if (frame.length < binFrameHeaderSize + 16) {
          _failBinaryFrame(reqId, 'Truncated binary traffic frame');
          return false;
        }
        final data = ByteData.sublistView(frame);
        final up = data.getInt64(8, Endian.little);
        final down = data.getInt64(16, Endian.little);
        _handleResponse(
          CoreMethodResponse(
            id: reqId,
            result: Traffic(up: up, down: down),
          ),
        );
        return false;
      }
      if (kind == binKindConnDelta) {
        final reqId = binaryFrameReqId(frame);
        if (frame.length < backgroundDecodeThresholdBytes) {
          try {
            final delta = decodeBinaryConnectionsDeltaPayload(
              frame,
              binFrameHeaderSize,
              _frameDecoder,
            );
            _handleResponse(CoreMethodResponse(id: '$reqId', result: delta));
          } catch (error) {
            _failBinaryFrame('$reqId', error);
          }
          return false;
        }
        enqueueWorker(FrameDecodeKind.connectionsDelta, null, '$reqId');
        return true;
      }
      final responseId = kind == binKindResponseJson
          ? '${binaryFrameReqId(frame)}'
          : null;
      final groupsParams = responseId == null
          ? null
          : _groupsDecodeParams.remove(responseId);
      final decodeKind = groupsParams != null
          ? FrameDecodeKind.proxiesGroups
          : (responseId != null && _deltaDecodeIds.contains(responseId))
          ? FrameDecodeKind.connectionsDelta
          : kind == binKindEventBatchJson
          ? FrameDecodeKind.eventBatch
          : FrameDecodeKind.raw;
      final shouldDecodeInBackground =
          groupsParams != null ||
          frame.length >= backgroundDecodeThresholdBytes ||
          (worker != null && worker.hasInFlight && responseId == null);
      if (shouldDecodeInBackground) {
        enqueueWorker(decodeKind, groupsParams, responseId);
        return true;
      }
      try {
        final slice = Uint8List.sublistView(frame, binFrameHeaderSize);
        _dispatchDecodedFrame(_frameDecoder.convert(slice));
      } catch (error) {
        if (responseId != null) {
          _failBinaryFrame(responseId, error);
        } else {
          commonPrint.log(
            'Failed to parse transport data: $error',
            logLevel: LogLevel.error,
          );
        }
      }
      return false;
    }

    final responseId = peekRpcResponseId(frame);
    final groupsParams = responseId == null
        ? null
        : _groupsDecodeParams.remove(responseId);
    final decodeKind = groupsParams != null
        ? FrameDecodeKind.proxiesGroups
        : (responseId != null && _deltaDecodeIds.contains(responseId))
        ? FrameDecodeKind.connectionsDelta
        : FrameDecodeKind.raw;
    final shouldDecodeInBackground =
        groupsParams != null ||
        frame.length >= backgroundDecodeThresholdBytes ||
        (worker != null && worker.hasInFlight && responseId == null);
    if (shouldDecodeInBackground) {
      enqueueWorker(decodeKind, groupsParams, responseId);
      return true;
    }
    try {
      _dispatchDecodedFrame(_frameDecoder.convert(frame));
    } catch (error) {
      if (responseId != null) {
        _failBinaryFrame(responseId, error);
      } else {
        commonPrint.log(
          'Failed to parse transport data: $error',
          logLevel: LogLevel.error,
        );
      }
    }
    return false;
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
    if (decoded is DecodedCoreEventBatch) {
      if (!decoded.isEmpty) {
        coreEventManager.sendDecodedBatch(decoded);
      }
      return;
    }
    if (decoded is List<CoreEvent>) {
      if (decoded.isNotEmpty) {
        coreEventManager.sendEvents(decoded);
      }
      return;
    }
    if (decoded is! Map) {
      throw const FormatException('Core transport data is not an object');
    }
    final data = decoded is Map<String, Object?>
        ? decoded
        : Map<String, Object?>.from(decoded);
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
    final events = coreEventsFromData(call.arguments);
    if (events.isNotEmpty) {
      coreEventManager.sendEvents(events);
    }
  }

  void _handleResponse(CoreMethodResponse response) {
    // Proof of life for every pending request, including a late response whose
    // own caller already gave up.
    _sinceLastResponse
      ..reset()
      ..start();
    final id = response.id;
    if (id != null) {
      _deltaDecodeIds.remove(id);
      _groupsDecodeParams.remove(id);
    }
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
    _deltaDecodeIds.clear();
    _groupsDecodeParams.clear();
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
    if (transport case final NativeFrameTransport native) {
      native.setRawFrameHandler(null);
    }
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
