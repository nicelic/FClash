import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/enum/enum.dart';

typedef ConcordStreamListener = void Function(ConcordStreamBatch batch);
typedef ConcordStreamSnapshotListener = void Function(Object? snapshot);

final class _PendingSubscription {
  final ConcordStreamListener onBatch;
  final ConcordStreamSnapshotListener? onSnapshot;

  const _PendingSubscription({required this.onBatch, this.onSnapshot});
}

final class ConcordStreamBatch {
  final int sub;
  final int seq;
  final List<Object?> data;
  final bool resync;
  final int dropped;

  const ConcordStreamBatch({
    required this.sub,
    required this.seq,
    required this.data,
    required this.resync,
    required this.dropped,
  });
}

abstract interface class ConcordFrameChannel {
  Stream<Uint8List> get frames;

  Stream<Object?> get disconnects;

  void send(Uint8List frame);

  Future<void> close();
}

final class ConcordStreamSubscription {
  final int sub;
  final String requestId;
  final ConcordRpcClient _client;
  bool _cancelled = false;

  ConcordStreamSubscription({
    required this.sub,
    required this.requestId,
    required ConcordRpcClient client,
  }) : _client = client;

  void grantCredit([int count = 1]) {
    if (_cancelled || count <= 0) {
      return;
    }
    _client.sendCredit(sub, count);
  }

  void cancel() {
    if (_cancelled) {
      return;
    }
    _cancelled = true;
    _client._removeStream(sub);
    _client.sendCancel(requestId);
  }
}

final class ConcordRpcClient {
  static const defaultTimeout = Duration(seconds: 30);

  final ConcordFrameChannel _channel;
  final Map<String, Completer<Object?>> _pending = {};
  final Map<String, _PendingSubscription> _pendingSubs = {};
  final Map<int, ConcordStreamListener> _streams = {};
  StreamSubscription<Uint8List>? _frameSubscription;
  StreamSubscription<Object?>? _disconnectSubscription;
  int _nextId = 1;
  bool _closed = false;

  ConcordRpcClient(this._channel) {
    _frameSubscription = _channel.frames.listen(
      _handleFrame,
      onError: (Object error) => failAll(
        CoreMethodException(code: 'transport_error', message: error.toString()),
      ),
    );
    _disconnectSubscription = _channel.disconnects.listen((error) {
      failAll(
        CoreMethodException(
          code: 'transport_disconnected',
          message: error?.toString() ?? 'Concord transport disconnected',
        ),
      );
    });
  }

  bool get isClosed => _closed;

  Future<T?> call<T>(
    String method, [
    Map<String, Object?>? params,
    Duration? timeout,
  ]) async {
    if (_closed) {
      throw const CoreMethodException(
        code: 'transport_disconnected',
        message: 'Concord RPC client is closed',
      );
    }
    final id = _nextId++;
    final idKey = '$id';
    final completer = Completer<Object?>();
    _pending[idKey] = completer;
    final payload = <String, Object?>{
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      'params': ?params,
    };
    try {
      final bytes = utf8.encode(jsonEncode(payload));
      _channel.send(Uint8List.fromList(bytes));
    } catch (error) {
      _pending.remove(idKey);
      throw CoreMethodException(
        code: 'transport_error',
        message: 'Failed to send $method: $error',
      );
    }
    final effectiveTimeout = timeout ?? defaultTimeout;
    try {
      final result = await completer.future.timeout(effectiveTimeout);
      return result as T?;
    } on TimeoutException {
      _pending.remove(idKey);
      sendCancel(idKey);
      rethrow;
    }
  }

  Future<ConcordStreamSubscription> subscribe(
    String method,
    Map<String, Object?> params,
    ConcordStreamListener onBatch, {
    ConcordStreamSnapshotListener? onSnapshot,
    Duration? timeout,
  }) async {
    if (_closed) {
      throw const CoreMethodException(
        code: 'transport_disconnected',
        message: 'Concord RPC client is closed',
      );
    }
    final id = _nextId++;
    final idKey = '$id';
    final completer = Completer<Object?>();
    _pending[idKey] = completer;
    _pendingSubs[idKey] = _PendingSubscription(
      onBatch: onBatch,
      onSnapshot: onSnapshot,
    );
    final payload = <String, Object?>{
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      'params': params,
    };
    try {
      final bytes = utf8.encode(jsonEncode(payload));
      _channel.send(Uint8List.fromList(bytes));
    } catch (error) {
      _pending.remove(idKey);
      _pendingSubs.remove(idKey);
      throw CoreMethodException(
        code: 'transport_error',
        message: 'Failed to subscribe $method: $error',
      );
    }
    final Object? result;
    try {
      result = await completer.future.timeout(timeout ?? defaultTimeout);
    } on TimeoutException {
      _pending.remove(idKey);
      _pendingSubs.remove(idKey);
      sendCancel(idKey);
      rethrow;
    }
    final map = result is Map ? result : const {};
    final rawSub = map['sub'];
    if (rawSub is! num) {
      throw CoreMethodException(
        code: 'invalid_response',
        message: 'Concord stream $method returned no subscription id',
        details: result,
      );
    }
    final sub = rawSub.toInt();
    return ConcordStreamSubscription(sub: sub, requestId: idKey, client: this);
  }

  void sendCredit(int sub, int count) {
    if (_closed || count <= 0) {
      return;
    }
    _sendNotification(r'$/credit', {'sub': sub, 'n': count});
  }

  void sendCancel(String idKey) {
    if (_closed) {
      return;
    }
    final parsedId = int.tryParse(idKey);
    _sendNotification(r'$/cancel', {'id': parsedId ?? idKey});
  }

  void _sendNotification(String method, Map<String, Object?> params) {
    try {
      final encoded = utf8.encode(
        jsonEncode({'jsonrpc': '2.0', 'method': method, 'params': params}),
      );
      _channel.send(Uint8List.fromList(encoded));
    } catch (error) {
      commonPrint.log(
        'Concord notification $method failed: $error',
        logLevel: LogLevel.debug,
      );
    }
  }

  void _removeStream(int sub) {
    _streams.remove(sub);
  }

  void _handleFrame(Uint8List frame) {
    if (frame.isEmpty) {
      return;
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(frame));
    } catch (error) {
      commonPrint.log(
        'Failed to decode Concord JSON-RPC frame: $error',
        logLevel: LogLevel.warning,
      );
      return;
    }
    if (decoded is! Map) {
      return;
    }
    final id = decoded['id'];
    if (id != null) {
      final idKey = id.toString();
      final completer = _pending.remove(idKey);
      final pendingSub = _pendingSubs.remove(idKey);
      if (completer == null || completer.isCompleted) {
        return;
      }
      final error = decoded['error'];
      if (error is Map) {
        final data = error['data'];
        final kind = data is Map ? data['kind']?.toString() : null;
        final code = kind ?? error['code']?.toString() ?? 'rpc_error';
        final message = error['message']?.toString() ?? 'Concord RPC error';
        completer.completeError(
          CoreMethodException(
            code: code,
            message: message,
            details: data ?? error,
          ),
        );
        return;
      }
      final result = decoded['result'];
      if (pendingSub != null && result is Map) {
        final rawSub = result['sub'];
        if (rawSub is num) {
          // Register before yielding so early $/event frames cannot drop.
          final sub = rawSub.toInt();
          _streams[sub] = pendingSub.onBatch;
          if (result.containsKey('snapshot')) {
            try {
              pendingSub.onSnapshot?.call(result['snapshot']);
            } catch (error) {
              commonPrint.log(
                'Concord stream snapshot handler failed: $error',
                logLevel: LogLevel.warning,
              );
            }
          }
        }
      }
      completer.complete(result);
      return;
    }
    final method = decoded['method'];
    final params = decoded['params'];
    if (method != r'$/event' || params is! Map) {
      return;
    }
    final rawSub = params['sub'];
    if (rawSub is! num) {
      return;
    }
    final sub = rawSub.toInt();
    final listener = _streams[sub];
    if (listener == null) {
      return;
    }
    final isResync = params['resync'] == true;
    if (isResync) {
      _streams.remove(sub);
    }
    final rawData = params['data'];
    final batch = ConcordStreamBatch(
      sub: sub,
      seq: (params['seq'] as num?)?.toInt() ?? 0,
      data: rawData is List ? rawData : const [],
      resync: isResync,
      dropped: (params['dropped'] as num?)?.toInt() ?? 0,
    );
    listener(batch);
  }

  void failAll(Object error) {
    final pending = List<Completer<Object?>>.from(_pending.values);
    _pending.clear();
    _pendingSubs.clear();
    _streams.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.completeError(error);
      }
    }
  }

  Future<void> close() async {
    if (_closed) {
      return;
    }
    _closed = true;
    failAll(
      const CoreMethodException(
        code: 'transport_disconnected',
        message: 'Concord RPC client closed',
      ),
    );
    await _frameSubscription?.cancel();
    await _disconnectSubscription?.cancel();
    _frameSubscription = null;
    _disconnectSubscription = null;
    await _channel.close();
  }
}
