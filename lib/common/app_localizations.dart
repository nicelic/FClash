import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/exception.dart';
import 'package:fl_clash/common/network_error.dart';
import 'package:fl_clash/core/desktop/launch_policy.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/l10n/l10n.dart';

import 'dart:ui';

final currentAppLocalizations = AppLocalizations.current;

String? coreLaunchBlockedMessage(
  Object error,
  AppLocalizations appLocalizations,
) {
  if (!isPolicyBlockedLaunch(error)) {
    return null;
  }
  return switch (smartAppControlStateReader()) {
    SmartAppControlState.on || SmartAppControlState.evaluation =>
      appLocalizations.coreBlockedBySmartAppControlTip,
    _ => appLocalizations.coreBlockedByPolicyTip(launchOsError(error)!),
  };
}

String userFacingErrorMessage(Object error, AppLocalizations appLocalizations) {
  return networkErrorMessage(error, appLocalizations) ??
      coreLaunchBlockedMessage(error, appLocalizations) ??
      switch (error) {
        AgeSecretKeyRequiredException() =>
          appLocalizations.ageSecretKeyRequiredTip,
        CoreMethodException(code: 'rule_set_empty') =>
          appLocalizations.ruleSetEmptyTip,
        CoreMethodException(code: 'rule_set_mixed') =>
          appLocalizations.ruleSetMixedTip,
        CoreMethodException(code: 'rule_set_invalid') =>
          appLocalizations.ruleSetInvalidTip,
        CoreMethodException(
          code: 'concord_path_outside_home',
          :final details,
          :final message,
        ) =>
          _concordPathErrorMessage(
            details,
            message,
            (path, homeDir, _) =>
                appLocalizations.concordPathOutsideHomeTip(path, homeDir),
          ),
        CoreMethodException(
          code: 'concord_path_symlink',
          :final details,
          :final message,
        ) =>
          _concordPathErrorMessage(
            details,
            message,
            (path, _, linkPath) =>
                appLocalizations.concordPathSymlinkTip(linkPath ?? path),
          ),
        CoreMethodException(
          code: 'concord_path_home_unavailable',
          :final details,
          :final message,
        ) =>
          _concordPathErrorMessage(
            details,
            message,
            (_, homeDir, _) =>
                appLocalizations.concordPathHomeUnavailableTip(homeDir),
          ),
        CoreMethodException(
          code: 'concord_path_permission_denied',
          :final details,
          :final message,
        ) =>
          _concordPathErrorMessage(
            details,
            message,
            (path, _, _) =>
                appLocalizations.concordPathPermissionDeniedTip(path),
          ),
        CoreMethodException(:final message) => message,
        _ => error.toString(),
      };
}

String _concordPathErrorMessage(
  Object? details,
  String fallback,
  String Function(String path, String homeDir, String? linkPath) format,
) {
  if (details is! Map) {
    return fallback;
  }
  final path = details['path']?.toString() ?? '';
  final homeDir = details['homeDir']?.toString() ?? '';
  final linkPath = details['linkPath']?.toString();
  if (path.isEmpty && homeDir.isEmpty) {
    return fallback;
  }
  return format(path, homeDir, linkPath);
}

String delayFailureText(int delay, AppLocalizations appLocalizations) {
  return delay == delayTimedOutValue
      ? appLocalizations.timeout
      : appLocalizations.delayFailed;
}

Locale? getLocaleForString(String? localString) {
  if (localString == null) return null;
  final localSplit = localString.split('_');
  if (localSplit.length == 1) {
    return Locale(localSplit[0]);
  }
  if (localSplit.length == 2) {
    return Locale(localSplit[0], localSplit[1]);
  }
  if (localSplit.length == 3) {
    return Locale.fromSubtags(
      languageCode: localSplit[0],
      scriptCode: localSplit[1],
      countryCode: localSplit[2],
    );
  }
  return null;
}
