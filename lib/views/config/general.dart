import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/config/on_demand.dart';
import 'package:fl_clash/views/config/user_agents.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'general/port_dialog.dart';
part 'general/test_url_dialog.dart';

class LogLevelItem extends ConsumerWidget {
  const LogLevelItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigOptionsItem<LogLevel>(
      title: (l) => l.logLevel,
      options: LogLevel.values,
      textBuilder: (logLevel) => logLevel.name,
      selector: patchClashConfigProvider.select((state) => state.logLevel),
      onChanged: (ref, value) => ref
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith(logLevel: value)),
    );
  }
}

class UaItem extends ConsumerWidget {
  const UaItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final globalUa = ref.watch(
      patchClashConfigProvider.select((state) => state.globalUa),
    );
    return ListItem.open(
      title: Text(appLocalizations.userAgent),
      subtitle: Text(globalUa ?? appLocalizations.defaultText),
      widget: const UserAgentsView(),
    );
  }
}

class TestUrlItem extends ConsumerWidget {
  const TestUrlItem({super.key});

  Future<void> _showTestUrlDialog() async {
    await dialogs.showCommonDialog(child: const _TestUrlDialog());
  }

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final testUrl = ref.watch(
      appSettingProvider.select((state) => state.testUrl),
    );
    return ListItem(
      title: Text(appLocalizations.testUrl),
      subtitle: Text(testUrl, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: _showTestUrlDialog,
    );
  }
}

class PortItem extends ConsumerWidget {
  const PortItem({super.key});

  Future<void> handleShowPortDialog() async {
    await dialogs.showCommonDialog(child: const _PortDialog());
  }

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final mixedPort = ref.watch(
      patchClashConfigProvider.select((state) => state.mixedPort),
    );
    return ListItem(
      title: Text(appLocalizations.port),
      subtitle: Text('$mixedPort'),
      onTap: () {
        handleShowPortDialog();
      },
    );
  }
}

class HostsItem extends ConsumerWidget {
  const HostsItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final hosts = ref.watch(
      patchClashConfigProvider.select((state) => state.hosts),
    );
    return ListItem.open(
      title: const Text('Hosts'),
      subtitle: Text(
        hosts.isEmpty
            ? appLocalizations.none
            : appLocalizations.itemsCount(hosts.length),
      ),
      widget: MapEditView(
        title: 'Hosts',
        entries: hosts,
        keyMaxLength: TextInputLimits.domain,
        valueMaxLength: TextInputLimits.hostValue,
        titleBuilder: (item) => Text(item.key),
        subtitleBuilder: (item) => Text(item.value),
      ),
      onChanged: (value) {
        ref
            .read(patchClashConfigProvider.notifier)
            .update((state) => state.copyWith(hosts: value));
      },
    );
  }
}

class AuthenticationItem extends ConsumerWidget {
  const AuthenticationItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigToggleItem(
      title: (l) => l.authentication,
      selector: networkSettingProvider.select(
        (state) => state.authentication.enable,
      ),
      onChanged: (ref, value) =>
          ref.read(networkSettingProvider.notifier).update((state) {
            var authentication = state.authentication.copyWith(enable: value);
            if (value && authentication.username.isEmpty) {
              authentication = authentication.copyWith(
                username: generateRandomSecret(8),
                password: generateRandomSecret(16),
              );
            }
            return state.copyWith(authentication: authentication);
          }),
    );
  }
}

class AuthenticationAccountItem extends ConsumerWidget {
  const AuthenticationAccountItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigTextItem(
      title: (l) => l.account,
      maxLength: TextInputLimits.userName,
      selector: networkSettingProvider.select(
        (state) => state.authentication.username,
      ),
      // mihomo and the Dart proxy string both split user:pass on the first
      // colon, so a colon in the username breaks authentication.
      normalize: (value) => value.trim().replaceAll(':', ''),
      onChanged: (ref, value) => ref
          .read(networkSettingProvider.notifier)
          .update((state) => state.copyWith.authentication(username: value)),
    );
  }
}

class AuthenticationPasswordItem extends ConsumerWidget {
  const AuthenticationPasswordItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigTextItem(
      title: (l) => l.password,
      maxLength: TextInputLimits.password,
      selector: networkSettingProvider.select(
        (state) => state.authentication.password,
      ),
      normalize: (value) => value.trim(),
      onChanged: (ref, value) => ref
          .read(networkSettingProvider.notifier)
          .update((state) => state.copyWith.authentication(password: value)),
    );
  }
}

class ExternalControllerSecretItem extends ConsumerWidget {
  const ExternalControllerSecretItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigTextItem(
      title: (l) => l.externalControllerSecret,
      maxLength: TextInputLimits.password,
      selector: patchClashConfigProvider.select((state) => state.secret),
      normalize: (value) => value.trim(),
      onChanged: (ref, value) => ref
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith(secret: value)),
    );
  }
}

ConfigToggleItem _clashToggle({
  required ConfigLabel title,
  required bool Function(PatchClashConfig state) select,
  required PatchClashConfig Function(PatchClashConfig state, bool value) update,
}) {
  return ConfigToggleItem(
    title: title,
    selector: patchClashConfigProvider.select(select),
    onChanged: (ref, value) => ref
        .read(patchClashConfigProvider.notifier)
        .update((state) => update(state, value)),
  );
}

ConfigToggleItem _appSettingToggle({
  required ConfigLabel title,
  ConfigLabel? subtitle,
  required bool Function(AppSettingProps state) select,
  required AppSettingProps Function(AppSettingProps state, bool value) update,
}) {
  return ConfigToggleItem(
    title: title,
    subtitle: subtitle,
    selector: appSettingProvider.select(select),
    onChanged: (ref, value) => ref
        .read(appSettingProvider.notifier)
        .update((state) => update(state, value)),
  );
}

bool watchDnsIpv6Overridden(WidgetRef ref) {
  final profile = ref.watch(currentProfileProvider);
  final isCustom = profile?.type == ProfileType.custom;
  final globalDnsOverrideKeys = ref.watch(
    patchClashConfigProvider.select((state) => state.dnsOverrideKeys),
  );
  final overrideKeys = isCustom
      ? (profile?.overrides.dnsOverrideKeys ?? const <DnsOverrideKey>{})
      : globalDnsOverrideKeys;
  return overrideKeys.contains(DnsOverrideKey.ipv6);
}

String ipv6OptionLabel(AppLocalizations appLocalizations, {bool? value}) {
  return switch (value) {
    null => appLocalizations.outboundUnset,
    true => 'true',
    false => 'false',
  };
}

String directIpVersionOptionLabel(
  AppLocalizations appLocalizations, {
  IpVersion? value,
}) {
  return switch (value) {
    null || IpVersion.dual => appLocalizations.outboundUnset,
    IpVersion.ipv4Prefer => appLocalizations.directIpVersionIpv4Prefer,
    IpVersion.ipv6Prefer => appLocalizations.directIpVersionIpv6Prefer,
    IpVersion.ipv4 => appLocalizations.directIpVersionIpv4Only,
    IpVersion.ipv6 => appLocalizations.directIpVersionIpv6Only,
  };
}

class CoreIpv6Item extends ConsumerWidget {
  const CoreIpv6Item({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(
      patchClashConfigProvider.select((state) => state.ipv6),
    );
    return _TriStateIpv6Item(
      title: 'IPv6',
      subtitle: context.appLocalizations.ipv6Desc,
      selected: selected,
      enabled: true,
      onSelected: (value) => ref
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith(ipv6: value)),
    );
  }
}

class DnsIpv6Item extends ConsumerWidget {
  const DnsIpv6Item({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOverridden = watchDnsIpv6Overridden(ref);
    final saved = ref.watch(
      patchClashConfigProvider.select((state) => state.dnsIpv6),
    );
    return _TriStateIpv6Item(
      title: 'DNS-V6',
      subtitle: context.appLocalizations.dnsIpv6Desc,
      selected: isOverridden ? null : saved,
      enabled: !isOverridden,
      onSelected: (value) => ref
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith(dnsIpv6: value)),
    );
  }
}

class DirectIpVersionItem extends ConsumerWidget {
  const DirectIpVersionItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.appLocalizations;
    final state = ref.watch(
      patchClashConfigProvider.select(
        (config) => (direct: config.directIpVersion, ipv6: config.ipv6),
      ),
    );
    final selected = state.direct == IpVersion.dual ? null : state.direct;
    final subtitle = switch ((state.ipv6, selected)) {
      (false, IpVersion.ipv6) =>
        '${l10n.directIpVersionDesc}\n${l10n.directIpVersionIpv6OffOnlyV6Hint}',
      (false, IpVersion.ipv6Prefer) =>
        '${l10n.directIpVersionDesc}\n${l10n.directIpVersionIpv6OffPreferV6Hint}',
      _ => l10n.directIpVersionDesc,
    };
    return _PillConfigItem<IpVersion?>(
      title: l10n.directIpVersion,
      subtitle: subtitle,
      selected: selected,
      enabled: true,
      onSelected: (value) => ref
          .read(patchClashConfigProvider.notifier)
          .update((config) => config.copyWith(directIpVersion: value)),
      options: [
        PillChoiceOption(value: null, label: l10n.outboundUnset),
        PillChoiceOption(
          value: IpVersion.ipv4Prefer,
          label: l10n.directIpVersionIpv4Prefer,
        ),
        PillChoiceOption(
          value: IpVersion.ipv6Prefer,
          label: l10n.directIpVersionIpv6Prefer,
        ),
        PillChoiceOption(
          value: IpVersion.ipv4,
          label: l10n.directIpVersionIpv4Only,
        ),
        PillChoiceOption(
          value: IpVersion.ipv6,
          label: l10n.directIpVersionIpv6Only,
        ),
      ],
    );
  }
}

class _TriStateIpv6Item extends StatelessWidget {
  const _TriStateIpv6Item({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.enabled,
    required this.onSelected,
  });

  final String title;
  final String subtitle;
  final bool? selected;
  final bool enabled;
  final ValueChanged<bool?> onSelected;

  @override
  Widget build(BuildContext context) {
    return _PillConfigItem<bool?>(
      title: title,
      subtitle: subtitle,
      selected: selected,
      enabled: enabled,
      onSelected: onSelected,
      options: [
        PillChoiceOption(
          value: null,
          label: context.appLocalizations.outboundUnset,
        ),
        const PillChoiceOption(value: true, label: 'true'),
        const PillChoiceOption(value: false, label: 'false'),
      ],
    );
  }
}

class _PillConfigItem<T> extends StatelessWidget {
  const _PillConfigItem({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.enabled,
    required this.options,
    required this.onSelected,
  });

  final String title;
  final String subtitle;
  final T selected;
  final bool enabled;
  final List<PillChoiceOption<T>> options;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final position = ItemPositionProvider.of(context)?.position;
    final isStart =
        position == ItemPosition.start || position == ItemPosition.startAndEnd;
    final isEnd =
        position == ItemPosition.end || position == ItemPosition.startAndEnd;
    final borderRadius = AppRadius.vertical(
      top: isStart ? AppCorner.xl : AppCorner.none,
      bottom: isEnd ? AppCorner.xl : AppCorner.none,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CommonCard(
          shape: AppShape.of(borderRadius),
          padding: EdgeInsets.zero,
          type: CommonCardType.filled,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: listRowVerticalPadding,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        Text(
                          title,
                          style: enabled
                              ? context.listTitleStyle
                              : context.listTitleStyle?.copyWith(
                                  color: context.listTitleStyle?.color
                                      ?.withValues(
                                        alpha:
                                            (context.listTitleStyle?.color?.a ??
                                                1) *
                                            0.45,
                                      ),
                                ),
                        ),
                        PillChoiceGroup<T>(
                          selected: selected,
                          onSelected: enabled ? onSelected : null,
                          options: options,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: context.textTheme.bodySmall?.copyWith(
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (!isEnd)
          Divider(
            height: 1,
            thickness: 0.5,
            indent: 16,
            endIndent: 14,
            color: context.colorScheme.outlineVariant.opacity50,
          ),
      ],
    );
  }
}

class GeneralView extends ConsumerWidget {
  const GeneralView({super.key});

  List<Widget> _startupItems(AppLocalizations appLocalizations) {
    return [
      if (system.isDesktop) ...[
        _appSettingToggle(
          title: (l) => l.autoLaunch,
          select: (state) => state.autoLaunch,
          update: (state, value) => state.copyWith(autoLaunch: value),
        ),
        _appSettingToggle(
          title: (l) => l.silentLaunch,
          select: (state) => state.silentLaunch,
          update: (state, value) => state.copyWith(silentLaunch: value),
        ),
      ],
      _appSettingToggle(
        title: (l) => l.autoRun,
        select: (state) => state.autoRun,
        update: (state, value) => state.copyWith(autoRun: value),
      ),
      ListItem.open(
        title: Text(appLocalizations.onDemand),
        widget: const OnDemandView(),
      ),
      _appSettingToggle(
        title: (l) => l.minimizeOnExit,
        select: (state) => state.minimizeOnExit,
        update: (state, value) => state.copyWith(minimizeOnExit: value),
      ),
      _appSettingToggle(
        title: (l) => l.showConnectionsInNavBar,
        select: (state) => state.showConnectionsInNavBar,
        update: (state, value) =>
            state.copyWith(showConnectionsInNavBar: value),
      ),
      if (system.isAndroid) ...[
        _appSettingToggle(
          title: (l) => l.exclude,
          select: (state) => state.hidden,
          update: (state, value) => state.copyWith(hidden: value),
        ),
        _appSettingToggle(
          title: (l) => l.showNotificationStopAction,
          select: (state) => state.showNotificationStopAction,
          update: (state, value) =>
              state.copyWith(showNotificationStopAction: value),
        ),
      ],
    ];
  }

  List<Widget> _inboundItems({
    required bool authentication,
    required bool externalController,
  }) {
    return [
      const PortItem(),
      _clashToggle(
        title: (l) => l.allowLan,
        select: (state) => state.allowLan,
        update: (state, value) => state.copyWith(allowLan: value),
      ),
      _clashToggle(
        title: (l) => l.externalController,
        select: (state) =>
            state.externalController == ExternalControllerStatus.open,
        update: (state, value) => state
            .copyWith(
              externalController: value
                  ? ExternalControllerStatus.open
                  : ExternalControllerStatus.close,
            )
            .ensureControllerSecret(),
      ),
      if (externalController) const ExternalControllerSecretItem(),
      const AuthenticationItem(),
      if (authentication) ...const [
        AuthenticationAccountItem(),
        AuthenticationPasswordItem(),
      ],
    ];
  }

  List<Widget> _connectionItems() {
    return [
      const TestUrlItem(),
      _appSettingToggle(
        title: (l) => l.delayTest,
        subtitle: (l) => l.delayTestButtonCompactDesc,
        select: (state) => state.compactDelayTestButton,
        update: (state, value) => state.copyWith(compactDelayTestButton: value),
      ),
      _clashToggle(
        title: (l) => l.unifiedDelay,
        select: (state) => state.unifiedDelay,
        update: (state, value) => state.copyWith(unifiedDelay: value),
      ),
      _clashToggle(
        title: (l) => l.tcpConcurrent,
        select: (state) => state.tcpConcurrent,
        update: (state, value) => state.copyWith(tcpConcurrent: value),
      ),
      _clashToggle(
        title: (l) => l.findProcessMode,
        select: (state) => state.findProcessMode == FindProcessMode.always,
        update: (state, value) => state.copyWith(
          findProcessMode: value ? FindProcessMode.always : FindProcessMode.off,
        ),
      ),
      _appSettingToggle(
        title: (l) => l.autoCloseConnections,
        select: (state) => state.closeConnections,
        update: (state, value) => state.copyWith(closeConnections: value),
      ),
    ];
  }

  List<Widget> _requestItems() {
    return [
      const UaItem(),
      _appSettingToggle(
        title: (l) => l.checkCertificate,
        select: (state) => state.checkCertificate,
        update: (state, value) => state.copyWith(checkCertificate: value),
      ),
      _appSettingToggle(
        title: (l) => l.autoCheckUpdate,
        select: (state) => state.autoCheckUpdate,
        update: (state, value) => state.copyWith(autoCheckUpdate: value),
      ),
    ];
  }

  List<Widget> _coreItems({required bool supportsGeodataLoader}) {
    return [
      const CoreIpv6Item(),
      const DnsIpv6Item(),
      const DirectIpVersionItem(),
      const HostsItem(),
      ConfigToggleItem(
        title: (l) => l.appendSystemDns,
        selector: networkSettingProvider.select(
          (state) => state.appendSystemDns,
        ),
        onChanged: (ref, value) => ref
            .read(networkSettingProvider.notifier)
            .update((state) => state.copyWith(appendSystemDns: value)),
      ),
      if (supportsGeodataLoader)
        _clashToggle(
          title: (l) => l.geodataLoader,
          select: (state) =>
              state.geodataLoader == GeodataLoader.memconservative,
          update: (state, value) => state.copyWith(
            geodataLoader: value
                ? GeodataLoader.memconservative
                : GeodataLoader.standard,
          ),
        ),
    ];
  }

  List<Widget> _logItems() {
    return [
      const LogLevelItem(),
      _appSettingToggle(
        title: (l) => l.logcat,
        select: (state) => state.openLogs,
        update: (state, value) => state.copyWith(openLogs: value),
      ),
    ];
  }

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final authentication = ref.watch(
      networkSettingProvider.select((state) => state.authentication.enable),
    );
    final externalController = ref.watch(
      patchClashConfigProvider.select(
        (state) => state.externalController == ExternalControllerStatus.open,
      ),
    );
    final supportsGeodataLoader = ref.watch(
      kernelCapabilitiesProvider.select(
        (capabilities) => capabilities.supportsGeodataLoader,
      ),
    );
    return BaseScaffold(
      title: appLocalizations.general,
      body: ListView(
        padding: const EdgeInsets.symmetric(
          horizontal: 16,
        ).copyWith(top: context.appBarInset, bottom: 16),
        children: [
          generateSectionV3(
            title: appLocalizations.startupAndBackground,
            items: _startupItems(appLocalizations),
            footer: [
              if (system.isDesktop) appLocalizations.silentLaunchDesc,
              appLocalizations.autoRunDesc,
              appLocalizations.onDemandDesc,
            ].join('\n'),
          ),
          generateSectionV3(
            title: appLocalizations.requestsAndUpdates,
            items: _requestItems(),
            footer: appLocalizations.checkCertificateDesc,
          ),
          generateSectionV3(
            title: appLocalizations.inbound,
            items: _inboundItems(
              authentication: authentication,
              externalController: externalController,
            ),
            footer: [
              appLocalizations.externalControllerDesc,
              appLocalizations.authenticationDesc,
            ].join('\n'),
          ),
          generateSectionV3(
            title: appLocalizations.connection,
            items: _connectionItems(),
            footer: appLocalizations.autoCloseConnectionsDesc,
          ),
          generateSectionV3(
            title: appLocalizations.core,
            items: _coreItems(supportsGeodataLoader: supportsGeodataLoader),
          ),
          generateSectionV3(
            title: appLocalizations.logsAndDiagnostics,
            items: _logItems(),
            footer: appLocalizations.logcatDesc,
          ),
        ],
      ),
    );
  }
}
