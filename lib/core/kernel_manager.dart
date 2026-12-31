import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/concord/concord_desktop_service.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/desktop/model.dart';
import 'package:fl_clash/core/service.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> switchKernel(
  WidgetRef ref,
  KernelKind target, {
  required void Function(String message) onSuccess,
  required void Function(String error) onError,
}) async {
  final current = ref.read(activeKernelProvider);
  if (current == target || ref.read(kernelSwitchingProvider)) {
    return;
  }
  ref.read(kernelSwitchingProvider.notifier).setSwitching(true);
  try {
    if (system.isAndroid) {
      final restarted = await service?.restartAppWithKernel(target) ?? false;
      if (!restarted) {
        throw StateError('Failed to persist kernel selection on Android');
      }
      return;
    }

    if (ref.read(isStartProvider)) {
      await ref.read(setupActionProvider.notifier).setRunning(false);
    }
    coreController.stopLog();
    ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;

    final closeResult = await coreController.close();
    if (closeResult.outcome == CoreLifecycleOutcome.superseded) {
      throw StateError('Previous kernel close was superseded');
    }
    if (current == KernelKind.concord) {
      ConcordDesktopService.resetInstance();
    } else {
      CoreService.releaseInstance();
    }

    final saved = await preferences.setActiveKernel(target);
    if (!saved) {
      throw StateError('Failed to persist kernel selection');
    }
    coreController.selectBackend(target);
    ref.read(activeKernelProvider.notifier).setActive(target);

    ref.read(coreStatusProvider.notifier).value = CoreStatus.connecting;
    final startResult = await coreController.start();
    if (startResult.outcome == CoreLifecycleOutcome.superseded) {
      throw StateError('New kernel start was superseded');
    }
    final version = ref.read(versionProvider);
    final initOk = await coreController.init(version);
    if (!initOk) {
      throw StateError('New kernel initialization failed');
    }
    ref.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    await ref.read(setupActionProvider.notifier).applyProfile(force: true);
    if (ref.read(appSettingProvider).openLogs) {
      coreController.startLog();
    }
    onSuccess(target.displayLabel);
  } catch (error) {
    onError(error.toString());
  } finally {
    ref.read(kernelSwitchingProvider.notifier).setSwitching(false);
  }
}
