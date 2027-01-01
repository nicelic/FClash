import 'dart:async';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/common/system.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/foundation.dart';

import 'package:fl_clash/models/models.dart';

import 'binary_proto.dart';
import 'decode_worker.dart';
import 'desktop/helper_client.dart';
import 'desktop/launcher.dart';
import 'desktop/lifecycle.dart';
import 'desktop/model.dart';
import 'desktop/rpc_client.dart';
import 'desktop/transport.dart';
import 'event.dart';
import 'interface.dart';
import 'method.dart';

class CoreService extends CoreHandlerInterface implements ProxiesGroupsFetcher {
  static CoreService? _instance;

  final DesktopCoreLifecycleController _lifecycle;
  final CoreRpcChannel _rpcClient;
  late final StreamSubscription<DesktopCoreFailure> _crashSubscription;
  StreamSubscription<DesktopTransportEvent>? _transportEventSubscription;
  Future<CoreLifecycleResult>? _closeOperation;

  factory CoreService() {
    return _instance ??= CoreService._create();
  }

  static void releaseInstance() {
    _instance = null;
  }

  @visibleForTesting
  static void resetInstance() {
    _instance = null;
  }

  factory CoreService._create() {
    final address = system.isWindows ? windowsPipeName : unixSocketPath;
    final directLauncher = DirectCoreLauncher();

    final lifecycle = DesktopCoreLifecycle(
      transportFactory: () =>
          IpcCoreTransport(address: address, enableBinaryOnConnect: true),
      launcherResolver: HelperLauncherResolver(
        hasHelper: system.hasHelperService && !safeModeBuild,
        directLauncher: directLauncher,
        helperLauncher: HelperLauncher(helperClient),
        helperReady: () => helperClient.readiness(),
        onReadinessFallback: (readiness) {
          if (readiness == HelperReadiness.manifestMissing) {
            notifyHelperFallback();
          }
        },
        onStartFallback: (_) => notifyHelperFallback(),
      ),
      verifyPeerPid: system.isWindows,
    );
    return CoreService._(
      lifecycle: lifecycle,
      rpcClient: CoreRpcClient(lifecycle.transport),
      transport: lifecycle.transport,
    );
  }

  @visibleForTesting
  CoreService.forTesting({
    required DesktopCoreLifecycleController lifecycle,
    required CoreRpcChannel rpcClient,
  }) : this._(lifecycle: lifecycle, rpcClient: rpcClient);

  CoreService._({
    required DesktopCoreLifecycleController lifecycle,
    required CoreRpcChannel rpcClient,
    DesktopCoreTransport? transport,
  }) : _lifecycle = lifecycle,
       _rpcClient = rpcClient {
    _crashSubscription = _lifecycle.crashEvents.listen((failure) {
      coreEventManager.sendEvent(
        CoreEvent(
          type: CoreEventType.crash,
          data: failure.cause?.toString() ?? 'core done',
        ),
      );
    });
    if (transport != null && transport is! NativeFrameTransport) {
      _transportEventSubscription = transport.events.listen((event) {
        if (event is TransportConnected) {
          try {
            transport.send(encodeBinaryControlFrame(binCtrlEnableBinary));
          } catch (error) {
            commonPrint.log(
              'Failed to enable binary IPC framing: $error',
              logLevel: LogLevel.debug,
            );
          }
        }
      });
    }
  }

  @override
  Future<CoreLifecycleResult> start() => _lifecycle.start();

  @override
  Future<CoreLifecycleResult> restart() => _lifecycle.restart();

  @override
  Future<CoreLifecycleResult> stop() => _lifecycle.stop();

  @override
  Future<CoreLifecycleResult> close() {
    return _closeOperation ??= _close();
  }

  Future<CoreLifecycleResult> _close() async {
    try {
      return await _lifecycle.close();
    } finally {
      await _transportEventSubscription?.cancel();
      await _rpcClient.close();
      await _crashSubscription.cancel();
    }
  }

  @override
  Future<List<Group>?> tryGetProxiesGroups({
    required ProxiesSortType sortType,
    required DelayMap delayMap,
    required Map<String, String> selectedMap,
    required String defaultTestUrl,
    bool overrideTestUrl = false,
  }) {
    final client = _rpcClient;
    if (client is! CoreRpcClient) {
      return Future.value(null);
    }
    return client.invokeGroups(
      ProxiesGroupsDecodeParams(
        sortType: sortType,
        delayMap: delayMap,
        selectedMap: selectedMap,
        defaultTestUrl: defaultTestUrl,
        overrideTestUrl: overrideTestUrl,
      ),
    );
  }

  @override
  Future<T?> invokeMethod<T>({
    required CoreMethod method,
    Object? arguments,
    Duration? timeout,
  }) {
    return _rpcClient.invoke<T>(
      method: method,
      arguments: arguments,
      timeout: timeout,
    );
  }
}

CoreService? get coreService => system.isDesktop ? CoreService() : null;
