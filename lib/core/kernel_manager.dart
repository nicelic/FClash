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
}) async {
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

    if (container.read(isStartProvider)) {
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
    if (current == KernelKind.concord) {
      ConcordDesktopService.resetInstance();
    } else {
      CoreService.releaseInstance();
    }

    final version = container.read(versionProvider);
    final saved = await preferences.setActiveKernel(target);
    if (!saved) {
      coreController.selectBackend(current);
      try {
        container.read(coreStatusProvider.notifier).value =
            CoreStatus.connecting;
        final rollbackStart = await coreController.start();
        if (rollbackStart.outcome != CoreLifecycleOutcome.superseded) {
          var rollbackReady = false;
          try {
            rollbackReady = await coreController.init(version);
          } catch (_) {
            try {
              await coreController.stop();
            } catch (_) {}
            rethrow;
          }
          if (rollbackReady) {
            container.read(coreStatusProvider.notifier).value =
                CoreStatus.connected;
            await container
                .read(setupActionProvider.notifier)
                .applyProfile(force: true);
          } else {
            try {
              await coreController.stop();
            } catch (_) {}
            container.read(coreStatusProvider.notifier).value =
                CoreStatus.disconnected;
          }
        } else {
          container.read(coreStatusProvider.notifier).value =
              CoreStatus.disconnected;
        }
      } catch (_) {
        container.read(coreStatusProvider.notifier).value =
            CoreStatus.disconnected;
      }
      throw StateError('Failed to persist kernel selection');
    }
    coreController.selectBackend(target);
    container.read(activeKernelProvider.notifier).setActive(target);

    container.read(coreStatusProvider.notifier).value = CoreStatus.connecting;
    final startResult = await coreController.start();
    if (startResult.outcome == CoreLifecycleOutcome.superseded) {
      throw StateError('New kernel start was superseded');
    }
    final bool initOk;
    try {
      initOk = await coreController.init(version);
    } catch (_) {
      try {
        await coreController.stop();
      } catch (_) {}
      rethrow;
    }
    if (!initOk) {
      try {
        await coreController.stop();
      } catch (_) {}
      throw StateError('New kernel initialization failed');
    }
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    final setupAction = container.read(setupActionProvider.notifier);
    final applied = await setupAction.applyProfile(force: true);
    if (!applied) {
      final detail = setupAction.lastApplyError;
      throw StateError(
        detail == null || detail.isEmpty
            ? 'Failed to apply profile on ${target.displayLabel}'
            : 'Failed to apply profile on ${target.displayLabel}: $detail',
      );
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
