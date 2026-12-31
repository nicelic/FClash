import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/desktop/model.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';

import 'concord_adapter.dart';
import 'concord_rpc_client.dart';

typedef _InitDartApiNative = ffi.Int32 Function(ffi.Pointer<ffi.Void> data);
typedef _InitDartApiDart = int Function(ffi.Pointer<ffi.Void> data);

typedef _OpenSessionNative = ffi.Uint64 Function(ffi.Int64 port);
typedef _OpenSessionDart = int Function(int port);

typedef _SendNative =
    ffi.Int32 Function(
      ffi.Uint64 session,
      ffi.Pointer<ffi.Uint8> data,
      ffi.Size len,
    );
typedef _SendDart =
    int Function(int session, ffi.Pointer<ffi.Uint8> data, int len);

typedef _CloseNative = ffi.Void Function(ffi.Uint64 session);
typedef _CloseDart = void Function(int session);

final class _ConcordAndroidBindings {
  final _InitDartApiDart initDartApi;
  final _OpenSessionDart open;
  final _SendDart send;
  final _CloseDart close;

  _ConcordAndroidBindings._(ffi.DynamicLibrary lib)
    : initDartApi = lib.lookupFunction<_InitDartApiNative, _InitDartApiDart>(
        'concord_init_dart_api',
      ),
      open = lib.lookupFunction<_OpenSessionNative, _OpenSessionDart>(
        'concord_open',
      ),
      send = lib.lookupFunction<_SendNative, _SendDart>('concord_send'),
      close = lib.lookupFunction<_CloseNative, _CloseDart>('concord_close');

  static _ConcordAndroidBindings? _cached;

  static _ConcordAndroidBindings openLibrary() {
    final existing = _cached;
    if (existing != null) {
      return existing;
    }
    final lib = ffi.DynamicLibrary.open('libconcord.so');
    final bindings = _ConcordAndroidBindings._(lib);
    if (bindings.initDartApi(ffi.NativeApi.initializeApiDLData) != 0) {
      throw StateError('concord_init_dart_api failed');
    }
    _cached = bindings;
    return bindings;
  }
}

final class _ConcordDartPortChannel implements ConcordFrameChannel {
  final _ConcordAndroidBindings _bindings;
  final int _session;
  final ReceivePort _receivePort;
  final StreamController<Uint8List> _frames =
      StreamController<Uint8List>.broadcast();
  final StreamController<Object?> _disconnects =
      StreamController<Object?>.broadcast();
  StreamSubscription<Object?>? _portSub;
  bool _closed = false;

  _ConcordDartPortChannel._(
    this._bindings,
    this._session,
    this._receivePort,
  ) {
    _portSub = _receivePort.listen((message) {
      if (message is Uint8List) {
        _frames.add(message);
      } else if (message is List<int>) {
        _frames.add(Uint8List.fromList(message));
      }
    });
  }

  static _ConcordDartPortChannel open(_ConcordAndroidBindings bindings) {
    final port = ReceivePort('concord-rpc');
    final session = bindings.open(port.sendPort.nativePort);
    if (session == 0) {
      port.close();
      throw StateError('concord_open returned 0 (core not started)');
    }
    return _ConcordDartPortChannel._(bindings, session, port);
  }

  @override
  Stream<Uint8List> get frames => _frames.stream;

  @override
  Stream<Object?> get disconnects => _disconnects.stream;

  @override
  void send(Uint8List frame) {
    if (_closed) {
      throw StateError('Concord DartPort channel is closed');
    }
    if (frame.isEmpty) {
      _bindings.send(_session, ffi.nullptr, 0);
      return;
    }
    final ptr = malloc.allocate<ffi.Uint8>(frame.length);
    try {
      ptr.asTypedList(frame.length).setAll(0, frame);
      final ok = _bindings.send(_session, ptr, frame.length);
      if (ok == 0) {
        throw StateError('concord_send rejected frame (session closed)');
      }
    } finally {
      malloc.free(ptr);
    }
  }

  @override
  Future<void> close() async {
    if (_closed) {
      return;
    }
    _closed = true;
    _bindings.close(_session);
    await _portSub?.cancel();
    _receivePort.close();
    _disconnects.add(null);
    await _frames.close();
    await _disconnects.close();
  }
}

final class ConcordAndroidLib extends ConcordCoreAdapter {
  static ConcordAndroidLib? _instance;

  final Service? _service;
  ConcordRpcClient? _rpcClient;
  Future<CoreLifecycleResult>? _closeOperation;
  int _lifecycleRevision = 0;
  bool _closed = false;

  ConcordAndroidLib._internal() : _service = service;

  factory ConcordAndroidLib() => _instance ??= ConcordAndroidLib._internal();

  static void resetInstance() {
    _instance = null;
  }

  @override
  Future<CoreLifecycleResult> start() async {
    if (_closed) {
      throw StateError('Concord Android lifecycle is closed');
    }
    final revision = ++_lifecycleRevision;
    if (_rpcClient != null && !_rpcClient!.isClosed) {
      return CoreLifecycleResult(
        revision: revision,
        outcome: CoreLifecycleOutcome.coalesced,
      );
    }
    final initError = await _service?.initForConcord() ?? '';
    if (initError.isNotEmpty) {
      throw StateError(initError);
    }
    await globalState.container.read(vpnOptionsProvider.future);
    final bindings = _ConcordAndroidBindings.openLibrary();
    final channel = _ConcordDartPortChannel.open(bindings);
    final rpc = ConcordRpcClient(channel);
    _rpcClient = rpc;
    attachClient(rpc);
    final syncError =
        await _service?.syncState(
          globalState.container.read(sharedStateProvider),
        ) ??
        '';
    if (syncError.isNotEmpty) {
      await _teardownSession();
      throw StateError(syncError);
    }
    return CoreLifecycleResult(
      revision: revision,
      outcome: CoreLifecycleOutcome.applied,
    );
  }

  @override
  Future<CoreLifecycleResult> restart() async {
    await stop();
    return start();
  }

  @override
  Future<CoreLifecycleResult> stop() => _stop();

  Future<CoreLifecycleResult> _stop({bool allowClosed = false}) async {
    if (_closed && !allowClosed) {
      throw StateError('Concord Android lifecycle is closed');
    }
    final revision = ++_lifecycleRevision;
    if (_rpcClient == null) {
      return CoreLifecycleResult(
        revision: revision,
        outcome: CoreLifecycleOutcome.coalesced,
      );
    }
    await _teardownSession();
    final stopped = await _service?.shutdown() ?? true;
    if (!stopped) {
      throw StateError('Android Concord service shutdown failed');
    }
    return CoreLifecycleResult(
      revision: revision,
      outcome: CoreLifecycleOutcome.applied,
    );
  }

  Future<void> _teardownSession() async {
    detachClient();
    final rpc = _rpcClient;
    _rpcClient = null;
    if (rpc != null) {
      await rpc.close();
    }
  }

  @override
  Future<CoreLifecycleResult> close() => _closeOperation ??= _close();

  Future<CoreLifecycleResult> _close() async {
    _closed = true;
    return _stop(allowClosed: true);
  }

  @override
  Future<bool> startListener() async {
    final listenerStarted = await super.startListener();
    final serviceStarted = await _service?.start() ?? false;
    if (!serviceStarted) {
      return false;
    }
    final tunHandle = await _service?.getConcordTunHandle() ?? 0;
    if (tunHandle > 0 && Platform.isAndroid) {
      final options = globalState.container.read(vpnOptionsProvider).value;
      final tun = globalState.container.read(patchClashConfigProvider).tun;
      final rpc = client;
      if (rpc != null && !rpc.isClosed) {
        await rpc.call<Object?>('tun.start', {
          'source': {'kind': 'inherited', 'handle': tunHandle},
          'mtu': tun.mtu,
          'address': [
            '198.18.0.1/30',
            if (options?.ipv6 == true) 'fdfe:dcba:9876::1/126',
          ],
          'dns': ['198.18.0.2'],
          'congestionController': normalizeTunCongestionForKernel(
            tun.congestionController,
            KernelKind.concord,
          ),
        });
      }
    }
    return listenerStarted && serviceStarted;
  }

  @override
  Future<bool> stopListener() async {
    final rpc = client;
    if (rpc != null && !rpc.isClosed) {
      try {
        await rpc.call<Object?>('tun.stop', const {});
      } catch (error) {
        commonPrint.log(
          'Concord tun.stop failed: $error',
          logLevel: LogLevel.debug,
        );
      }
    }
    final serviceStopped = await _service?.stop() ?? false;
    final listenerStopped = await super.stopListener();
    return serviceStopped && listenerStopped;
  }
}

ConcordAndroidLib? get concordAndroidLib =>
    system.isAndroid ? ConcordAndroidLib() : null;
