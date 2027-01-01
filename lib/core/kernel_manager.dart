import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/concord/concord_desktop_service.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/desktop/model.dart';
import 'package:fl_clash/core/service.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' show join;
import 'package:rust_api/rust_api.dart';

Future<void> switchKernel(
  ProviderContainer container,
  KernelKind target, {
  required void Function(String message) onSuccess,
  required void Function(String error) onError,
  void Function(KernelKind kind)? resetBackend,
  void Function(KernelKind kind)? selectBackend,
}) async {
  final resetSingleton = resetBackend ?? _resetBackendSingleton;
  final switchBackend = selectBackend ?? coreController.selectBackend;
  final current = container.read(activeKernelProvider);
  if (current == target || container.read(kernelSwitchingProvider)) {
    return;
  }
  container.read(kernelSwitchingProvider.notifier).setSwitching(true);
  var keepSwitchingLocked = false;
  try {
    if (system.isAndroid) {
      final homeDirPath = await appPath.homeDirPath;
      RustStatsFfi.maybeInstance?.close();
      final bool restarted;
      try {
        restarted = await service?.restartAppWithKernel(target) ?? false;
      } catch (_) {
        RustStatsFfi.maybeInstance?.open(join(homeDirPath, 'stats.redb'));
        rethrow;
      }
      if (!restarted) {
        RustStatsFfi.maybeInstance?.open(join(homeDirPath, 'stats.redb'));
        throw StateError('Failed to persist kernel selection on Android');
      }
      keepSwitchingLocked = true;
      return;
    }

    final wasRunning = container.read(isStartProvider);
    if (wasRunning) {
      await container.read(setupActionProvider.notifier).setRunning(false);
    }
    coreController.stopLog();
    globalState.lastConfigMd5 = null;
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;

    // stop() rejects unconfirmed exit; close() alone does not.
    final stopResult = await coreController.stop();
    if (stopResult.outcome == CoreLifecycleOutcome.superseded) {
      throw StateError('Previous kernel stop was superseded');
    }
    final closeResult = await coreController.close();
    if (closeResult.outcome == CoreLifecycleOutcome.superseded) {
      throw StateError('Previous kernel close was superseded');
    }
    resetSingleton(current);

    final version = container.read(versionProvider);
    final saved = await preferences.setActiveKernel(target);
    if (!saved) {
      await _restoreDesktopKernel(
        container,
        current,
        version,
        switchBackend,
        restoreRunning: wasRunning,
      );
      throw StateError('Failed to persist kernel selection');
    }
    switchBackend(target);
    container.read(activeKernelProvider.notifier).setActive(target);

    container.read(coreStatusProvider.notifier).value = CoreStatus.connecting;
    var targetSuperseded = false;
    try {
      final startResult = await coreController.start();
      if (startResult.outcome == CoreLifecycleOutcome.superseded) {
        targetSuperseded = true;
        throw StateError('New kernel start was superseded');
      }
      final initOk = await coreController.init(version);
      if (!initOk) {
        throw StateError('New kernel initialization failed');
      }
      container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
      final setupAction = container.read(setupActionProvider.notifier);
      final applied = wasRunning
          ? await setupAction.setRunning(true, initialize: true)
          : await setupAction.applyProfile(force: true);
      if (!applied) {
        final detail = setupAction.lastApplyError;
        throw StateError(
          detail == null || detail.isEmpty
              ? 'Failed to apply profile on ${target.displayLabel}'
              : 'Failed to apply profile on ${target.displayLabel}: $detail',
        );
      }
    } catch (error) {
      if (targetSuperseded) {
        await _revertKernelSelection(container, current, switchBackend);
        container.read(coreStatusProvider.notifier).value =
            CoreStatus.disconnected;
        rethrow;
      }
      try {
        await coreController.stop();
      } catch (_) {}
      try {
        await coreController.close();
      } catch (_) {}
      resetSingleton(target);
      await _revertKernelSelection(container, current, switchBackend);
      final restored = await _restoreDesktopKernel(
        container,
        current,
        version,
        switchBackend,
        restoreRunning: wasRunning,
      );
      final suffix = restored
          ? ' (rolled back to ${current.displayLabel})'
          : ' (rollback to ${current.displayLabel} failed)';
      throw StateError('$error$suffix');
    }
    if (container.read(appSettingProvider).openLogs) {
      coreController.startLog();
    }
    onSuccess(target.displayLabel);
  } catch (error) {
    if (container.read(coreStatusProvider) == CoreStatus.connecting) {
      container.read(coreStatusProvider.notifier).value =
          CoreStatus.disconnected;
    }
    onError(error.toString());
  } finally {
    if (!keepSwitchingLocked) {
      container.read(kernelSwitchingProvider.notifier).setSwitching(false);
    }
  }
}

void _resetBackendSingleton(KernelKind kind) {
  if (kind == KernelKind.concord) {
    ConcordDesktopService.resetInstance();
  } else {
    CoreService.releaseInstance();
  }
}

Future<void> _revertKernelSelection(
  ProviderContainer container,
  KernelKind previous,
  void Function(KernelKind kind) switchBackend,
) async {
  final restoredPref = await preferences.setActiveKernel(previous);
  if (!restoredPref) {
    commonPrint.log(
      'Failed to restore persisted kernel selection to ${previous.id}',
      logLevel: LogLevel.error,
    );
  }
  switchBackend(previous);
  container.read(activeKernelProvider.notifier).setActive(previous);
  globalState.lastConfigMd5 = null;
}

Future<bool> _restoreDesktopKernel(
  ProviderContainer container,
  KernelKind previous,
  int version,
  void Function(KernelKind kind) switchBackend, {
  bool restoreRunning = false,
}) async {
  switchBackend(previous);
  container.read(activeKernelProvider.notifier).setActive(previous);
  globalState.lastConfigMd5 = null;
  try {
    container.read(coreStatusProvider.notifier).value = CoreStatus.connecting;
    final rollbackStart = await coreController.start();
    if (rollbackStart.outcome == CoreLifecycleOutcome.superseded) {
      container.read(coreStatusProvider.notifier).value =
          CoreStatus.disconnected;
      return false;
    }
    var rollbackReady = false;
    try {
      rollbackReady = await coreController.init(version);
    } catch (_) {
      try {
        await coreController.stop();
      } catch (_) {}
      rethrow;
    }
    if (!rollbackReady) {
      try {
        await coreController.stop();
      } catch (_) {}
      container.read(coreStatusProvider.notifier).value =
          CoreStatus.disconnected;
      return false;
    }
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    final setupAction = container.read(setupActionProvider.notifier);
    if (restoreRunning) {
      return await setupAction.setRunning(true, initialize: true);
    }
    return await setupAction.applyProfile(force: true);
  } catch (error) {
    commonPrint.log(
      'Failed to restore previous kernel ${previous.id}: $error',
      logLevel: LogLevel.error,
    );
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    return false;
  }
}
