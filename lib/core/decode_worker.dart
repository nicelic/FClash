import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'connection_delta.dart';

const backgroundDecodeThresholdBytes = 16 * 1024;
const _defaultIdleTimeout = Duration(minutes: 5);

const _rpcIdPrefix = [123, 34, 105, 100, 34, 58]; // {"id":
const _maxPeekedIdLength = 64;

enum FrameDecodeKind { raw, connectionsDelta }

bool looksLikeRpcResponse(Uint8List frame) {
  if (frame.length < _rpcIdPrefix.length) {
    return false;
  }
  for (var i = 0; i < _rpcIdPrefix.length; i++) {
    if (frame[i] != _rpcIdPrefix[i]) {
      return false;
    }
  }
  return true;
}

String? peekRpcResponseId(Uint8List frame) {
  if (!looksLikeRpcResponse(frame) ||
      frame.length <= _rpcIdPrefix.length + 1 ||
      frame[_rpcIdPrefix.length] != 34) {
    return null;
  }
  final start = _rpcIdPrefix.length + 1;
  final endLimit = frame.length < start + _maxPeekedIdLength
      ? frame.length
      : start + _maxPeekedIdLength;
  for (var i = start; i < endLimit; i++) {
    final byte = frame[i];
    if (byte == 34) {
      return String.fromCharCodes(frame, start, i);
    }
    if (byte == 92 || byte < 0x20 || byte > 0x7e) {
      return null;
    }
  }
  return null;
}

final class FrameDecodeWorker {
  final void Function(Object? decoded, Object? error)? _onResult;
  final Duration idleTimeout;
  final Map<int, Completer<Object?>?> _waiters = {};
  ReceivePort? _receivePort;
  StreamSubscription<Object?>? _subscription;
  Completer<SendPort?>? _sendPort;
  Isolate? _isolate;
  Timer? _idleTimer;
  Timer? _killTimer;
  var _nextToken = 0;
  var _isolateGeneration = 0;
  var _closed = false;

  FrameDecodeWorker({
    void Function(Object? decoded, Object? error)? onResult,
    this.idleTimeout = _defaultIdleTimeout,
  }) : _onResult = onResult;

  bool get hasInFlight => _waiters.isNotEmpty;

  void enqueue(
    Uint8List frame, {
    FrameDecodeKind kind = FrameDecodeKind.raw,
  }) {
    if (_closed) {
      return;
    }
    _submit(frame, kind: kind, completer: null);
  }

  Future<Object?> decode(
    Uint8List frame, {
    FrameDecodeKind kind = FrameDecodeKind.raw,
  }) {
    if (_closed) {
      return Future.error(StateError('Frame decode worker is closed'));
    }
    final completer = Completer<Object?>();
    _submit(frame, kind: kind, completer: completer);
    return completer.future;
  }

  void _submit(
    Uint8List frame, {
    required FrameDecodeKind kind,
    required Completer<Object?>? completer,
  }) {
    _idleTimer?.cancel();
    _idleTimer = null;
    final token = ++_nextToken;
    _waiters[token] = completer;
    final sendPortFuture = _ensureStarted();
    final generation = _isolateGeneration;
    unawaited(
      _post(
        token: token,
        generation: generation,
        sendPortFuture: sendPortFuture,
        transferable: TransferableTypedData.fromList([frame]),
        kind: kind,
      ),
    );
  }

  Future<SendPort?> _ensureStarted() {
    final existing = _sendPort;
    if (existing != null) {
      return existing.future;
    }
    final generation = ++_isolateGeneration;
    final receivePort = ReceivePort();
    final sendPort = Completer<SendPort?>();
    _receivePort = receivePort;
    _sendPort = sendPort;
    _subscription = receivePort.listen(
      (message) => _handleMessage(generation, message),
    );
    unawaited(_spawn(generation, receivePort.sendPort, sendPort));
    return sendPort.future;
  }

  Future<void> _spawn(
    int generation,
    SendPort mainPort,
    Completer<SendPort?> sendPort,
  ) async {
    try {
      final isolate = await Isolate.spawn<SendPort>(
        _frameDecodeWorkerEntry,
        mainPort,
        debugName: 'core-frame-decoder',
      );
      if (_closed || generation != _isolateGeneration) {
        isolate.kill(priority: Isolate.immediate);
        return;
      }
      _isolate = isolate;
    } catch (error) {
      if (!sendPort.isCompleted) {
        sendPort.completeError(error);
      }
      if (generation == _isolateGeneration) {
        _stopIsolate();
      }
    }
  }

  Future<void> _post({
    required int token,
    required int generation,
    required Future<SendPort?> sendPortFuture,
    required TransferableTypedData transferable,
    required FrameDecodeKind kind,
  }) async {
    try {
      final sendPort = await sendPortFuture;
      if (_closed || generation != _isolateGeneration || sendPort == null) {
        _failWaiter(token, StateError('Frame decode worker stopped'));
        return;
      }
      sendPort.send(_WorkerTask(token: token, payload: transferable, kind: kind));
    } catch (error) {
      _failWaiter(token, error);
    }
  }

  void _handleMessage(int generation, Object? message) {
    if (_closed || generation != _isolateGeneration) {
      return;
    }
    if (message is SendPort) {
      final sendPort = _sendPort;
      if (sendPort != null && !sendPort.isCompleted) {
        sendPort.complete(message);
      }
      return;
    }
    if (message is _FrameDecodeOutcome) {
      final completer = _waiters.remove(message.token);
      final error = message.error;
      if (completer != null) {
        if (error != null) {
          completer.completeError(FormatException(error));
        } else {
          completer.complete(message.decoded);
        }
      } else {
        _onResult?.call(message.decoded, error);
      }
      _scheduleIdleStop();
    }
  }

  void _failWaiter(int token, Object error) {
    final hasWaiter = _waiters.containsKey(token);
    if (!hasWaiter) {
      return;
    }
    final completer = _waiters.remove(token);
    if (completer != null) {
      if (!completer.isCompleted) {
        completer.completeError(error);
      }
    } else if (!_closed) {
      _onResult?.call(null, error);
    }
    _scheduleIdleStop();
  }

  void _scheduleIdleStop() {
    if (_closed ||
        _waiters.isNotEmpty ||
        (_isolate == null && _sendPort == null)) {
      return;
    }
    _idleTimer?.cancel();
    _idleTimer = Timer(idleTimeout, () {
      _idleTimer = null;
      if (!_closed && _waiters.isEmpty) {
        _stopIsolate();
      }
    });
  }

  void _stopIsolate({bool immediate = false}) {
    _idleTimer?.cancel();
    _idleTimer = null;
    _killTimer?.cancel();
    _killTimer = null;
    _isolateGeneration++;
    final sendPort = _sendPort;
    _sendPort = null;
    final isolate = _isolate;
    _isolate = null;
    if (sendPort != null && !sendPort.isCompleted) {
      sendPort.complete(null);
      isolate?.kill(priority: Isolate.immediate);
    } else if (!immediate && sendPort != null && isolate != null) {
      unawaited(
        sendPort.future.then((port) {
          port?.send(null);
        }),
      );
      final exitPort = ReceivePort();
      Timer? fallback;
      fallback = Timer(const Duration(seconds: 2), () {
        _killTimer = null;
        exitPort.close();
        isolate.kill(priority: Isolate.immediate);
      });
      _killTimer = fallback;
      isolate.addOnExitListener(exitPort.sendPort);
      exitPort.listen((_) {
        fallback?.cancel();
        if (identical(_killTimer, fallback)) {
          _killTimer = null;
        }
        exitPort.close();
      });
    } else {
      isolate?.kill(priority: Isolate.immediate);
    }
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
    final receivePort = _receivePort;
    _receivePort = null;
    receivePort?.close();
  }

  void close() {
    if (_closed) {
      return;
    }
    _closed = true;
    final pending = _waiters.values.toList(growable: false);
    _waiters.clear();
    _stopIsolate(immediate: true);
    final error = StateError('Frame decode worker is closed');
    for (final completer in pending) {
      if (completer != null && !completer.isCompleted) {
        completer.completeError(error);
      }
    }
  }
}

final class _WorkerTask {
  final int token;
  final TransferableTypedData payload;
  final FrameDecodeKind kind;

  const _WorkerTask({
    required this.token,
    required this.payload,
    required this.kind,
  });
}

final class _FrameDecodeOutcome {
  final int token;
  final Object? decoded;
  final String? error;

  const _FrameDecodeOutcome({required this.token, this.decoded, this.error});
}

void _frameDecodeWorkerEntry(SendPort mainPort) {
  final commandPort = ReceivePort();
  mainPort.send(commandPort.sendPort);
  final decoder = utf8.decoder.fuse(json.decoder);
  commandPort.listen((message) {
    if (message == null) {
      commandPort.close();
      return;
    }
    if (message is! _WorkerTask) {
      return;
    }
    try {
      final bytes = message.payload.materialize().asUint8List();
      final decoded = decoder.convert(bytes);
      if (message.kind == FrameDecodeKind.connectionsDelta &&
          decoded is Map<String, Object?> &&
          decoded['error'] == null) {
        final result = decoded['result'];
        if (result is Map<String, Object?>) {
          decoded['result'] = ConnectionsDelta.fromJson(result);
        }
      }
      mainPort.send(_FrameDecodeOutcome(token: message.token, decoded: decoded));
    } catch (error) {
      mainPort.send(
        _FrameDecodeOutcome(token: message.token, error: error.toString()),
      );
    }
  });
}
