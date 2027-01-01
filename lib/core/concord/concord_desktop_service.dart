import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/desktop/helper_client.dart';
import 'package:fl_clash/core/desktop/launcher.dart';
import 'package:fl_clash/core/desktop/lifecycle.dart';
import 'package:fl_clash/core/desktop/model.dart';
import 'package:fl_clash/core/desktop/transport.dart';
import 'package:fl_clash/core/event.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:path/path.dart' as p;

import 'concord_adapter.dart';
import 'concord_handshake.dart';
import 'concord_rpc_client.dart';

final class _ConcordIpcChannel implements ConcordFrameChannel {
  final DesktopCoreTransport _transport;
  final String Function() _tokenProvider;
  final StreamController<Uint8List> _frames =
      StreamController<Uint8List>.broadcast();
  final StreamController<Object?> _disconnects =
      StreamController<Object?>.broadcast();
  late final StreamSubscription<Uint8List> _rawFrameSub;
  late final StreamSubscription<DesktopTransportEvent> _eventSub;

  ConcordHandshakeResponder? _handshake;
  Completer<void>? _handshakeCompleter;
  Timer? _handshakeTimer;
  bool _authenticated = false;

  _ConcordIpcChannel(this._transport, this._tokenProvider) {
    _rawFrameSub = _transport.frames.listen(
      _onRawFrame,
      onError: (Object error, StackTrace stackTrace) {
        if (!_frames.isClosed) {
          _frames.addError(error, stackTrace);
        }
      },
    );
    _eventSub = _transport.events.listen(_onTransportEvent);
  }

  bool get isAuthenticated => _authenticated;

  Future<void> get handshakeComplete =>
      _handshakeCompleter?.future ?? Future.value();

  void _onTransportEvent(DesktopTransportEvent event) {
    switch (event) {
      case TransportConnected():
        _beginHandshake();
      case TransportDisconnected(:final error):
        _authenticated = false;
        _failHandshake(error ?? StateError('Concord IPC disconnected'));
        if (!_disconnects.isClosed) {
          _disconnects.add(error);
        }
      case TransportFailed(:final error):
        _authenticated = false;
        _failHandshake(error);
        if (!_disconnects.isClosed) {
          _disconnects.add(error);
        }
      case TransportReady():
        break;
    }
  }

  void _beginHandshake() {
    _handshakeTimer?.cancel();
    _authenticated = false;
    final completer = Completer<void>();
    _handshakeCompleter = completer;
    try {
      final token = _tokenProvider();
      _handshake = ConcordHandshakeResponder(token: token);
    } catch (error) {
      _failHandshake(error);
      return;
    }
    _handshakeTimer = Timer(const Duration(seconds: 5), () {
      final error = TimeoutException('Concord IPC handshake timed out');
      _authenticated = false;
      _failHandshake(error);
      if (!_disconnects.isClosed) {
        _disconnects.add(error);
      }
    });
  }

  void _failHandshake(Object error) {
    _handshakeTimer?.cancel();
    _handshakeTimer = null;
    _handshake = null;
    final completer = _handshakeCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(error);
    }
  }

  void _onRawFrame(Uint8List frame) {
    final handshake = _handshake;
    if (handshake != null && !handshake.isComplete) {
      try {
        final reply = handshake.handleFrame(frame);
        if (reply != null) {
          _transport.send(reply);
        }
        if (handshake.isComplete) {
          _handshakeTimer?.cancel();
          _handshakeTimer = null;
          _handshake = null;
          _authenticated = true;
          final completer = _handshakeCompleter;
          if (completer != null && !completer.isCompleted) {
            completer.complete();
          }
        }
      } catch (error) {
        _authenticated = false;
        _failHandshake(error);
        if (!_disconnects.isClosed) {
          _disconnects.add(error);
        }
      }
      return;
    }
    if (!_authenticated || _frames.isClosed) {
      return;
    }
    _frames.add(frame);
  }

  @override
  Stream<Uint8List> get frames => _frames.stream;

  @override
  Stream<Object?> get disconnects => _disconnects.stream;

  @override
  void send(Uint8List frame) {
    if (!_authenticated) {
      throw StateError('Concord IPC channel is not authenticated');
    }
    _transport.send(frame);
  }

  @override
  Future<void> close() async {
    _authenticated = false;
    _failHandshake(StateError('Concord IPC channel closed'));
    await _rawFrameSub.cancel();
    await _eventSub.cancel();
    await _frames.close();
    await _disconnects.close();
  }
}

final class ConcordDirectLauncher implements CoreProcessLauncher {
  final String corePath;
  final void Function(String token) onTokenIssued;

  ConcordDirectLauncher({String? corePath, required this.onTokenIssued})
    : corePath = corePath ?? appPath.concordCorePath;

  @override
  Future<CoreProcessLease> start({
    required String sessionId,
    required String address,
  }) async {
    final token = generateConcordToken();
    onTokenIssued(token);
    final args = [address];
    final dir = p.dirname(corePath);
    final process = await Process.start(corePath, args, workingDirectory: dir);
    try {
      process.stdin.writeln(token);
      await process.stdin.flush();
      await process.stdin.close();
    } catch (_) {
      try {
        await process.stdin.close();
      } catch (_) {}
      process.kill();
      try {
        await process.exitCode.timeout(const Duration(seconds: 2));
      } catch (_) {}
      rethrow;
    }
    process.stdout.listen((_) {});
    process.stderr.listen((data) {
      final error = utf8.decode(data, allowMalformed: true);
      if (error.isNotEmpty) {
        commonPrint.log(error, logLevel: LogLevel.warning);
      }
    });
    return DirectCoreLease(sessionId: sessionId, process: process);
  }
}

final class ConcordHelperLauncher implements CoreProcessLauncher {
  final HelperClient client;
  final void Function(String token) onTokenIssued;

  const ConcordHelperLauncher({
    required this.client,
    required this.onTokenIssued,
  });

  @override
  Future<CoreProcessLease> start({
    required String sessionId,
    required String address,
  }) async {
    final token = generateConcordToken();
    onTokenIssued(token);
    try {
      final response = await client.start(
        address: address,
        sessionId: sessionId,
        kernel: KernelKind.concord,
        token: token,
      );
      return HelperCoreLease(
        sessionId: response.sessionId,
        pid: response.pid,
        client: client,
      );
    } catch (error, stackTrace) {
      try {
        await client.stop(sessionId);
      } catch (releaseError) {
        commonPrint.log(
          'Failed to release Concord Helper session $sessionId: '
          '${compactError(releaseError)}',
          logLevel: LogLevel.warning,
        );
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }
}

final class ConcordDesktopService extends ConcordCoreAdapter {
  static ConcordDesktopService? _instance;

  final DesktopCoreLifecycleController _lifecycle;
  final _ConcordIpcChannel _channel;
  final ConcordRpcClient _rpcClient;
  late final StreamSubscription<DesktopCoreFailure> _crashSubscription;
  Future<CoreLifecycleResult>? _closeOperation;
  String _currentToken = '';
  int _sessionEpoch = 0;

  factory ConcordDesktopService() =>
      _instance ??= ConcordDesktopService._create();

  static void resetInstance() {
    _instance = null;
  }

  factory ConcordDesktopService._create() {
    final address = system.isWindows ? windowsPipeName : unixSocketPath;
    late final ConcordDesktopService service;
    final directLauncher = ConcordDirectLauncher(
      onTokenIssued: (token) => service._currentToken = token,
    );
    final helperLauncher = ConcordHelperLauncher(
      client: helperClient,
      onTokenIssued: (token) => service._currentToken = token,
    );
    final lifecycle = DesktopCoreLifecycle(
      transportFactory: () =>
          IpcCoreTransport(address: address, enableBinaryOnConnect: false),
      launcherResolver: HelperLauncherResolver(
        hasHelper: system.hasHelperService && !safeModeBuild,
        directLauncher: directLauncher,
        helperLauncher: helperLauncher,
        helperReady: () => helperClient.readiness(kernel: KernelKind.concord),
        onReadinessFallback: (readiness) {
          if (readiness == HelperReadiness.manifestMissing) {
            notifyHelperFallback();
          }
        },
        onStartFallback: (_) => notifyHelperFallback(),
      ),
      verifyPeerPid: system.isWindows,
    );
    final channel = _ConcordIpcChannel(
      lifecycle.transport,
      () => service._currentToken,
    );
    final rpcClient = ConcordRpcClient(channel);
    service = ConcordDesktopService._(
      lifecycle: lifecycle,
      channel: channel,
      rpcClient: rpcClient,
    );
    return service;
  }

  ConcordDesktopService._({
    required DesktopCoreLifecycleController lifecycle,
    required _ConcordIpcChannel channel,
    required ConcordRpcClient rpcClient,
  }) : _lifecycle = lifecycle,
       _channel = channel,
       _rpcClient = rpcClient {
    _crashSubscription = _lifecycle.crashEvents.listen((failure) {
      coreEventManager.sendEvent(
        CoreEvent(
          type: CoreEventType.crash,
          data: failure.cause?.toString() ?? 'concord core stopped',
        ),
      );
    });
  }

  @override
  Future<CoreLifecycleResult> start() async {
    final epoch = _sessionEpoch;
    final result = await _lifecycle.start();
    if (result.outcome == CoreLifecycleOutcome.applied) {
      await _awaitHandshakeAndAttach(epoch);
    }
    return result;
  }

  @override
  Future<CoreLifecycleResult> restart() async {
    final epoch = _sessionEpoch;
    final result = await _lifecycle.restart();
    if (result.outcome == CoreLifecycleOutcome.applied) {
      await _awaitHandshakeAndAttach(epoch);
    }
    return result;
  }

  Future<void> _awaitHandshakeAndAttach(int epoch) async {
    try {
      await _channel.handshakeComplete;
      if (epoch != _sessionEpoch || _closeOperation != null) {
        return;
      }
      if (!_channel.isAuthenticated) {
        throw StateError('Concord IPC disconnected before handshake completed');
      }
    } catch (_) {
      if (epoch == _sessionEpoch) {
        detachClient();
        try {
          await _lifecycle.stop();
        } catch (_) {}
      }
      rethrow;
    }
    if (epoch != _sessionEpoch || _closeOperation != null) {
      return;
    }
    attachClient(_rpcClient);
  }

  @override
  Future<CoreLifecycleResult> stop() async {
    _sessionEpoch++;
    detachClient();
    _rpcClient.failAll(
      const CoreMethodException(
        code: 'transport_disconnected',
        message: 'Concord desktop service stopped',
      ),
    );
    return _lifecycle.stop();
  }

  @override
  Future<CoreLifecycleResult> close() {
    return _closeOperation ??= _close();
  }

  Future<CoreLifecycleResult> _close() async {
    _sessionEpoch++;
    detachClient();
    try {
      return await _lifecycle.close();
    } finally {
      await _rpcClient.close();
      await _crashSubscription.cancel();
    }
  }
}
