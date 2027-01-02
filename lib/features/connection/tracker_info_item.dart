import 'package:flutter/foundation.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class TimeTickScope extends InheritedWidget {
  final ValueListenable<int> tick;

  const TimeTickScope({super.key, required this.tick, required super.child});

  static ValueListenable<int>? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<TimeTickScope>()?.tick;
  }

  @override
  bool updateShouldNotify(TimeTickScope oldWidget) {
    return !identical(tick, oldWidget.tick);
  }
}

const _tabularFeatures = [FontFeature.tabularFigures()];
const _openParenSpan = TextSpan(text: '（');
const _closeParenSpan = TextSpan(text: '）');

final _zeroSpeedText = 0.networkSpeed.show;
final _zeroUsageText = 0.trafficUsage.show;

String _formatSpeedText(int bytesPerSec) =>
    bytesPerSec <= 0 ? _zeroSpeedText : bytesPerSec.networkSpeed.show;

String _formatUsageText(int bytes) =>
    bytes <= 0 ? _zeroUsageText : bytes.trafficUsage.show;

class _TrackerDisplayCache {
  final String networkUpper;
  final String startFull;

  _TrackerDisplayCache(TrackerInfo info)
    : networkUpper = info.metadata.network.toUpperCase(),
      startFull = info.start.showFull;

  static final _expando = Expando<_TrackerDisplayCache>();

  static _TrackerDisplayCache of(TrackerInfo info) =>
      _expando[info] ??= _TrackerDisplayCache(info);
}

class _LiveTrackerStats extends StatelessWidget {
  final int uploadSpeed;
  final int downloadSpeed;
  final int upload;
  final int download;
  final Color color;

  const _LiveTrackerStats({
    required this.uploadSpeed,
    required this.downloadSpeed,
    required this.upload,
    required this.download,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style;
    final tabular = style.copyWith(fontFeatures: _tabularFeatures);
    final arrowStyle = tabular.copyWith(color: color);
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 2,
      children: [
        Text.rich(
          TextSpan(
            style: tabular,
            children: [
              TextSpan(text: '↑ ', style: arrowStyle),
              TextSpan(text: '${_formatSpeedText(uploadSpeed)}   '),
              TextSpan(text: '↓ ', style: arrowStyle),
              TextSpan(text: _formatSpeedText(downloadSpeed)),
            ],
          ),
          maxLines: 1,
          softWrap: false,
        ),
        Text.rich(
          TextSpan(
            style: tabular,
            children: [
              _openParenSpan,
              TextSpan(text: '↑ ', style: arrowStyle),
              TextSpan(text: '${_formatUsageText(upload)} '),
              TextSpan(text: '↓ ', style: arrowStyle),
              TextSpan(text: _formatUsageText(download)),
              _closeParenSpan,
            ],
          ),
          maxLines: 1,
          softWrap: false,
        ),
      ],
    );
  }
}

class _LiveTrackerTime extends StatelessWidget {
  final DateTime start;

  const _LiveTrackerTime({required this.start});

  @override
  Widget build(BuildContext context) {
    final tick = TimeTickScope.maybeOf(context);
    if (tick == null) {
      return Text(start.getLastUpdateTimeDesc(context, compact: true));
    }
    return ValueListenableBuilder<int>(
      valueListenable: tick,
      builder: (context, _, _) {
        return Text(start.getLastUpdateTimeDesc(context, compact: true));
      },
    );
  }
}

String _ruleText(TrackerInfo trackerInfo) {
  final rule = trackerInfo.rule;
  final rulePayload = trackerInfo.rulePayload;
  if (rulePayload.isNotEmpty) {
    return '$rule($rulePayload)';
  }
  return rule;
}

String _endpointText(String ip, String port) {
  if (ip.isEmpty) {
    return '';
  }
  if (port.isNotEmpty) {
    return '$ip:$port';
  }
  return ip;
}

class TrackerInfoItem extends ConsumerWidget {
  final TrackerInfo trackerInfo;
  final bool isLive;
  final bool? showIcon;
  final Function(String)? onClickKeyword;
  final Widget? action;
  final String detailTitle;

  const TrackerInfoItem({
    super.key,
    required this.trackerInfo,
    this.isLive = false,
    this.showIcon,
    this.onClickKeyword,
    this.action,
    required this.detailTitle,
  });

  @override
  Widget build(BuildContext context, ref) {
    final bool resolvedShowIcon =
        showIcon ??
        ref.watch(
          patchClashConfigProvider.select<bool>(
            (state) =>
                state.findProcessMode == FindProcessMode.always &&
                system.isAndroid,
          ),
        );
    return RecordListItem(
      onTap: () {
        showInSheet<void>(
          context,
          builder: (_) {
            return CommonScaffold(
              body: TrackerInfoDetailView(trackerInfo: trackerInfo),
              title: detailTitle,
            );
          },
        );
      },
      header: _buildHeader(context),
      body: _TrackerInfoBody(
        trackerInfo: trackerInfo,
        showIcon: resolvedShowIcon,
        onClickKeyword: onClickKeyword,
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final display = _TrackerDisplayCache.of(trackerInfo);
    final network = Text(
      display.networkUpper,
      style: const TextStyle(fontWeight: FontWeight.w500),
    );
    if (!isLive) {
      return RecordHeader(
        trailing: action,
        children: [RecordTimestamp(display.startFull), network],
      );
    }
    final color = context.colorScheme.onSurfaceVariant;
    return RecordHeader(
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Flexible(
            child: _LiveTrackerStats(
              uploadSpeed: trackerInfo.uploadSpeed ?? 0,
              downloadSpeed: trackerInfo.downloadSpeed ?? 0,
              upload: trackerInfo.upload,
              download: trackerInfo.download,
              color: color,
            ),
          ),
          ?action,
        ],
      ),
      children: [
        _LiveTrackerTime(start: trackerInfo.start),
        network,
      ],
    );
  }
}

class _TrackerInfoBody extends StatelessWidget {
  final TrackerInfo trackerInfo;
  final bool showIcon;
  final Function(String)? onClickKeyword;

  const _TrackerInfoBody({
    required this.trackerInfo,
    required this.showIcon,
    this.onClickKeyword,
  });

  Widget _buildTitle(RecordTextStyles styles) {
    final metadata = trackerInfo.metadata;
    final title = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: _endpointText(trackerInfo.title, metadata.destinationPort),
            style: styles.primary?.copyWith(fontWeight: FontWeight.w500),
          ),
          if (metadata.host.isNotEmpty && metadata.destinationIP.isNotEmpty)
            TextSpan(text: '  ${metadata.destinationIP}', style: styles.muted),
        ],
      ),
    );
    final process = metadata.process;
    if (!showIcon || process.isEmpty) {
      return title;
    }
    return Row(
      spacing: 8,
      children: [
        GestureDetector(
          onTap: () => onClickKeyword?.call(process),
          child: PackageIcon(packageName: process, size: 24),
        ),
        Flexible(child: title),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final styles = RecordTextStyles.of(context);
    final metadata = trackerInfo.metadata;
    final rule = _ruleText(trackerInfo);
    final progress = trackerInfo.progressText;
    final endpoint = _endpointText(metadata.sourceIP, metadata.sourcePort);
    final source = progress.isEmpty
        ? endpoint
        : endpoint.isEmpty
        ? progress
        : '$progress  ·  $endpoint';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        _buildTitle(styles),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (rule.isNotEmpty) Text(rule, style: styles.secondary),
            for (final (index, chain) in trackerInfo.chains.reversed.indexed)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  if (index > 0 || rule.isNotEmpty) const RecordArrow(),
                  Flexible(
                    child: TonalChip(
                      label: formatProxyChainDisplayName(chain),
                      color: colorScheme.secondaryContainer,
                      foregroundColor: colorScheme.onSecondaryContainer,
                      onPressed: () => onClickKeyword?.call(chain),
                    ),
                  ),
                ],
              ),
          ],
        ),
        if (source.isNotEmpty) Text(source, style: styles.muted),
      ],
    );
  }
}

class TrackerInfoDetailView extends StatelessWidget {
  final TrackerInfo trackerInfo;

  const TrackerInfoDetailView({super.key, required this.trackerInfo});

  Widget _buildChains(BuildContext context) {
    return DetailRow(
      title: context.appLocalizations.proxyChains,
      value: Wrap(
        spacing: 6,
        runSpacing: 4,
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final (index, chain) in trackerInfo.chains.reversed.indexed)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                if (index > 0) const RecordArrow(),
                Flexible(
                  child: MetaChip(label: formatProxyChainDisplayName(chain)),
                ),
              ],
            ),
        ],
      ),
    );
  }

  List<Widget> _buildRows(List<(String, String)> entries) {
    return [
      for (final (title, value) in entries)
        if (value.isNotEmpty) DetailRow.text(title: title, value: value),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final metadata = trackerInfo.metadata;
    return ListView(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
      ).copyWith(bottom: 20, top: context.contentTopPadding),
      children: [
        generateSectionV3(
          title: appLocalizations.basicInfo,
          items: _buildRows([
            (appLocalizations.creationTime, trackerInfo.start.showFull),
            (appLocalizations.networkType, metadata.network),
            (appLocalizations.process, trackerInfo.progressText),
            (appLocalizations.rule, _ruleText(trackerInfo)),
            (appLocalizations.upload, trackerInfo.upload.trafficUsage.show),
            (appLocalizations.download, trackerInfo.download.trafficUsage.show),
          ]),
        ),
        generateSectionV3(
          title: appLocalizations.address,
          items: _buildRows([
            (appLocalizations.host, metadata.host),
            (
              appLocalizations.source,
              _endpointText(metadata.sourceIP, metadata.sourcePort),
            ),
            (
              appLocalizations.destination,
              _endpointText(metadata.destinationIP, metadata.destinationPort),
            ),
            (
              appLocalizations.destinationGeoIP,
              metadata.destinationGeoIP.join(' '),
            ),
            (appLocalizations.destinationIPASN, metadata.destinationIPASN),
            (appLocalizations.remoteDestination, metadata.remoteDestination),
          ]),
        ),
        generateSectionV3(
          title: appLocalizations.proxies,
          items: [
            ..._buildRows([
              (appLocalizations.specialProxy, metadata.specialProxy),
              (appLocalizations.specialRules, metadata.specialRules),
              (appLocalizations.dnsMode, metadata.dnsMode?.name ?? ''),
            ]),
            _buildChains(context),
          ],
        ),
      ],
    );
  }
}
