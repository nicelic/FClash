import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/proxy_chain.dart';
import 'package:material_ui/material_ui.dart';

import 'app_localizations.dart';
import 'constant.dart';
import 'proxy_chain.dart';

extension PageLabelL10n on PageLabel {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      PageLabel.dashboard => appLocalizations.dashboard,
      PageLabel.proxies => appLocalizations.proxies,
      PageLabel.profiles => appLocalizations.profiles,
      PageLabel.tools => appLocalizations.tools,
      PageLabel.logs => appLocalizations.logs,
      PageLabel.requests => appLocalizations.recentRequests,
      PageLabel.resources => appLocalizations.resources,
      PageLabel.proxyChains => appLocalizations.proxyChains,
      PageLabel.connections => appLocalizations.liveConnections,
      PageLabel.dns => appLocalizations.dnsQueries,
    };
  }
}

extension ProxyChainStrategyL10n on ProxyChainStrategy {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      ProxyChainStrategy.fallback =>
        appLocalizations.proxyChainStrategyFallback,
      ProxyChainStrategy.urlTest => appLocalizations.proxyChainStrategyUrlTest,
    };
  }
}

String formatProxyChainConflicts(
  List<ProxyChainConflict> conflicts, {
  AppLocalizations? localizations,
}) {
  final l10n = localizations ?? currentAppLocalizations;
  return conflicts
      .map((conflict) {
        final name = conflict.chainName.trim().isEmpty
            ? '?'
            : conflict.chainName.trim();
        return switch (conflict.reason) {
          ProxyChainConflictReason.emptyName => l10n.proxyChainNameRequired,
          ProxyChainConflictReason.reservedOrDerivedName =>
            l10n.proxyChainConflictReserved(name),
          ProxyChainConflictReason.duplicateChainName =>
            l10n.proxyChainConflictDuplicateChain(name),
          ProxyChainConflictReason.conflictsWithProxy =>
            l10n.proxyChainConflictWithNode(name),
          ProxyChainConflictReason.conflictsWithGroup =>
            l10n.proxyChainConflictWithGroup(name),
          ProxyChainConflictReason.derivedNameCollision =>
            l10n.proxyChainConflictDerivedCollision(
              name,
              conflict.detail ?? '',
            ),
          ProxyChainConflictReason.duplicateNormalizedProxy =>
            l10n.proxyChainConflictDuplicateProxy(name, conflict.detail ?? ''),
          ProxyChainConflictReason.sideCountLimit =>
            '$name (${l10n.proxyChainDualLimitTip})',
        };
      })
      .join('; ');
}

String proxyChainValidationErrorMessage(
  ProxyChainValidationError error, {
  AppLocalizations? localizations,
}) {
  final l10n = localizations ?? currentAppLocalizations;
  return switch (error) {
    ProxyChainValidationError.emptyName => l10n.proxyChainNameRequired,
    ProxyChainValidationError.reservedOrDerivedName ||
    ProxyChainValidationError.duplicateName ||
    ProxyChainValidationError.conflictsWithConfig =>
      l10n.proxyChainNameDuplicate,
    ProxyChainValidationError.emptyNodes => l10n.proxyChainNodesRequired,
    ProxyChainValidationError.overlappingNodes =>
      l10n.proxyChainNodesOverlapError,
    ProxyChainValidationError.tooManyHops =>
      l10n.proxyChainMaxHopsTip(proxyChainMaxHops),
    ProxyChainValidationError.groupNotAllowedInHop =>
      l10n.proxyChainGroupEntryOnlyError,
    ProxyChainValidationError.sideCountLimit => l10n.proxyChainDualLimitTip,
    ProxyChainValidationError.combinationLimit =>
      l10n.proxyChainCombinationLimitTip(proxyChainMaxTotalCombinations),
    ProxyChainValidationError.invalidTestUrl => l10n.invalidLinkTip,
    ProxyChainValidationError.invalidExpectedStatus =>
      l10n.invalidRangeContent,
    ProxyChainValidationError.invalidInterval =>
      '${l10n.proxyChainIntervalSeconds}: '
          '$proxyChainMinIntervalSeconds-$proxyChainMaxIntervalSeconds',
    ProxyChainValidationError.invalidTimeout =>
      '${l10n.proxyChainTimeoutMillis}: '
          '$proxyChainMinTimeoutMillis-$proxyChainMaxTimeoutMillis',
    ProxyChainValidationError.invalidMaxFailedTimes =>
      '${l10n.maxFailedTimes}: '
          '$proxyChainMinMaxFailedTimes-$proxyChainMaxMaxFailedTimes',
    ProxyChainValidationError.invalidTolerance =>
      '${l10n.proxyChainToleranceMillis}: 0-$proxyChainMaxToleranceMillis',
  };
}

extension DnsQueryInitiatorL10n on DnsQueryInitiator {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      DnsQueryInitiator.app => appLocalizations.app,
      DnsQueryInitiator.rule => appLocalizations.rule,
      DnsQueryInitiator.direct => appLocalizations.direct,
      DnsQueryInitiator.proxy => appLocalizations.proxies,
      DnsQueryInitiator.other => appLocalizations.other,
    };
  }
}

extension ModeL10n on Mode {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      Mode.rule => appLocalizations.rule,
      Mode.global => appLocalizations.global,
      Mode.direct => appLocalizations.direct,
    };
  }
}

extension ProxiesTypeL10n on ProxiesType {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      ProxiesType.tab => appLocalizations.tab,
      ProxiesType.list => appLocalizations.list,
    };
  }
}

extension ProxyCardTypeL10n on ProxyCardType {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      ProxyCardType.expand => appLocalizations.expand,
      ProxyCardType.shrink => appLocalizations.shrink,
      ProxyCardType.min => appLocalizations.min,
    };
  }
}

extension HotActionL10n on HotAction {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      HotAction.start => appLocalizations.actionStart,
      HotAction.view => appLocalizations.actionView,
      HotAction.mode => appLocalizations.actionMode,
      HotAction.proxy => appLocalizations.actionProxy,
      HotAction.tun => appLocalizations.actionTun,
      HotAction.ruleMode => appLocalizations.actionRuleMode,
      HotAction.globalMode => appLocalizations.actionGlobalMode,
      HotAction.directMode => appLocalizations.actionDirectMode,
      HotAction.delayTest => appLocalizations.actionDelayTest,
      HotAction.updateProfiles => appLocalizations.actionUpdateProfiles,
      HotAction.copyEnv => appLocalizations.copyEnvVar,
      HotAction.exit => appLocalizations.exit,
    };
  }
}

extension RestoreStrategyL10n on RestoreStrategy {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      RestoreStrategy.compatible => appLocalizations.restoreStrategyCompatible,
      RestoreStrategy.override => appLocalizations.restoreStrategyOverride,
    };
  }
}

extension DynamicSchemeVariantL10n on DynamicSchemeVariant {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      DynamicSchemeVariant.tonalSpot => appLocalizations.tonalSpotScheme,
      DynamicSchemeVariant.fidelity => appLocalizations.fidelityScheme,
      DynamicSchemeVariant.monochrome => appLocalizations.monochromeScheme,
      DynamicSchemeVariant.neutral => appLocalizations.neutralScheme,
      DynamicSchemeVariant.vibrant => appLocalizations.vibrantScheme,
      DynamicSchemeVariant.expressive => appLocalizations.expressiveScheme,
      DynamicSchemeVariant.content => appLocalizations.contentScheme,
      DynamicSchemeVariant.rainbow => appLocalizations.rainbowScheme,
      DynamicSchemeVariant.fruitSalad => appLocalizations.fruitSaladScheme,
    };
  }
}

extension LocaleL10n on Locale {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (toString()) {
      'en' => appLocalizations.en,
      'ja' => appLocalizations.ja,
      'ru' => appLocalizations.ru,
      'zh_CN' => appLocalizations.zhCN,
      final code => code,
    };
  }
}
