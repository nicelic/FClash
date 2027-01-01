import 'dart:io';

import 'package:fl_clash/core/desktop/helper_client.dart';
import 'package:fl_clash/core/desktop/model.dart';
import 'package:rust_api/rust_api.dart';
import 'package:win32_registry/win32_registry.dart';

enum SmartAppControlState { off, on, evaluation, unknown }

typedef SmartAppControlStateReader = SmartAppControlState Function();

/// Swapped out by tests; the real reader needs a Windows registry.
SmartAppControlStateReader smartAppControlStateReader =
    readSmartAppControlState;

SmartAppControlState readSmartAppControlState() {
  if (!Platform.isWindows) {
    return SmartAppControlState.unknown;
  }
  try {
    final key = LOCAL_MACHINE.open(
      r'SYSTEM\CurrentControlSet\Control\CI\Policy',
    );
    try {
      return switch (key.getInt('VerifiedAndReputablePolicyState')) {
        0 => SmartAppControlState.off,
        1 => SmartAppControlState.on,
        2 => SmartAppControlState.evaluation,
        _ => SmartAppControlState.unknown,
      };
    } finally {
      key.close();
    }
  } catch (_) {
    return SmartAppControlState.unknown;
  }
}

/// The OS error behind a failed Core launch, whether the Helper spawned it
/// (the code travels in the response details, older Helpers only in the
/// message) or the app did (dart:io keeps it on the exception).
int? launchOsError(Object? error) {
  return switch (error) {
    DesktopCoreFailure(:final cause) => launchOsError(cause),
    ProcessException(:final errorCode) => resolveLaunchOsErrorSync(
      message: '',
      processExitCode: errorCode,
    ),
    HelperException(:final code, :final message, :final details) =>
      resolveLaunchOsErrorSync(
        helperCode: code,
        message: message,
        detailsOsError: details is Map && details['osError'] is int
            ? details['osError'] as int
            : null,
      ),
    _ => null,
  };
}

bool isPolicyBlockedLaunch(Object? error) {
  return switch (error) {
    DesktopCoreFailure(:final cause) => isPolicyBlockedLaunch(cause),
    ProcessException(:final errorCode) => isPolicyBlockedLaunchSync(
      message: '',
      processExitCode: errorCode,
    ),
    HelperException(:final code, :final message, :final details) =>
      isPolicyBlockedLaunchSync(
        helperCode: code,
        message: message,
        detailsOsError: details is Map && details['osError'] is int
            ? details['osError'] as int
            : null,
      ),
    _ => false,
  };
}
