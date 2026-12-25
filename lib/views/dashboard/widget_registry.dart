import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/views/dashboard/widgets/widgets.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';

const List<DashboardTileSize> _networkDetectionSizes = [
  DashboardTileSize.small,
  DashboardTileSize.wide,
  DashboardTileSize.tall,
];

List<DashboardTileSize> dashboardWidgetSizes(DashboardWidget widget) {
  return switch (widget) {
    DashboardWidget.networkDetection => _networkDetectionSizes,
    _ => const [DashboardTileSize.small],
  };
}

bool canResizeDashboardWidget(DashboardWidget widget) {
  return dashboardWidgetSizes(widget).length > 1;
}

DashboardTileSize resolveDashboardSize(
  DashboardWidget widget,
  Map<String, String> sizes,
) {
  final saved = sizes[widget.name];
  final supported = dashboardWidgetSizes(widget);
  if (saved == null || supported.length <= 1) {
    return supported.first;
  }
  for (final size in supported) {
    if (size.name == saved) {
      return size;
    }
  }
  return supported.first;
}

extension DashboardWidgetView on DashboardWidget {
  GridItem get widget => buildWidget();

  GridItem buildWidget({DashboardTileSize? size}) => switch (this) {
    DashboardWidget.networkSpeed => const GridItem(
      key: ValueKey(DashboardWidget.networkSpeed),
      crossAxisCellCount: 8,
      child: NetworkSpeed(),
    ),
    DashboardWidget.outboundMode => const GridItem(
      key: ValueKey(DashboardWidget.outboundMode),
      crossAxisCellCount: 4,
      child: OutboundMode(),
    ),
    DashboardWidget.trafficUsage => const GridItem(
      key: ValueKey(DashboardWidget.trafficUsage),
      crossAxisCellCount: 4,
      child: TrafficUsage(),
    ),
    DashboardWidget.networkDetection => switch (size ??
        DashboardTileSize.small) {
      DashboardTileSize.small => const GridItem(
        key: ValueKey(DashboardWidget.networkDetection),
        crossAxisCellCount: 4,
        child: NetworkDetection(size: DashboardTileSize.small),
      ),
      DashboardTileSize.wide => const GridItem(
        key: ValueKey(DashboardWidget.networkDetection),
        crossAxisCellCount: 8,
        child: NetworkDetection(size: DashboardTileSize.wide),
      ),
      DashboardTileSize.tall => const GridItem(
        key: ValueKey(DashboardWidget.networkDetection),
        crossAxisCellCount: 4,
        child: NetworkDetection(size: DashboardTileSize.tall),
      ),
    },
    DashboardWidget.tunButton => const GridItem(
      key: ValueKey(DashboardWidget.tunButton),
      crossAxisCellCount: 4,
      child: TUNButton(),
    ),
    DashboardWidget.vpnButton => const GridItem(
      key: ValueKey(DashboardWidget.vpnButton),
      crossAxisCellCount: 4,
      child: VpnButton(),
    ),
    DashboardWidget.systemProxyButton => const GridItem(
      key: ValueKey(DashboardWidget.systemProxyButton),
      crossAxisCellCount: 4,
      child: SystemProxyButton(),
    ),
    DashboardWidget.ipv6Button => const GridItem(
      key: ValueKey(DashboardWidget.ipv6Button),
      crossAxisCellCount: 4,
      child: Ipv6Button(),
    ),
    DashboardWidget.intranetIp => const GridItem(
      key: ValueKey(DashboardWidget.intranetIp),
      crossAxisCellCount: 4,
      child: IntranetIP(),
    ),
    DashboardWidget.memoryInfo => const GridItem(
      key: ValueKey(DashboardWidget.memoryInfo),
      crossAxisCellCount: 4,
      child: MemoryInfo(),
    ),
    DashboardWidget.serviceStatus => const GridItem(
      key: ValueKey(DashboardWidget.serviceStatus),
      crossAxisCellCount: 8,
      child: ServiceStatusCard(),
    ),
    DashboardWidget.dnsQueries => const GridItem(
      key: ValueKey(DashboardWidget.dnsQueries),
      crossAxisCellCount: 4,
      child: DnsQueriesCard(),
    ),
    DashboardWidget.requests => const GridItem(
      key: ValueKey(DashboardWidget.requests),
      crossAxisCellCount: 4,
      child: RequestsCard(),
    ),
    DashboardWidget.connections => const GridItem(
      key: ValueKey(DashboardWidget.connections),
      crossAxisCellCount: 4,
      child: ConnectionsCard(),
    ),
    DashboardWidget.runTime => const GridItem(
      key: ValueKey(DashboardWidget.runTime),
      crossAxisCellCount: 4,
      child: RunTimeCard(),
    ),
    DashboardWidget.proxyGroups => const GridItem(
      key: ValueKey(DashboardWidget.proxyGroups),
      crossAxisCellCount: 4,
      child: ProxyGroupsCard(),
    ),
    DashboardWidget.profiles => const GridItem(
      key: ValueKey(DashboardWidget.profiles),
      crossAxisCellCount: 4,
      child: ProfilesCard(),
    ),
    DashboardWidget.proxyChains => const GridItem(
      key: ValueKey(DashboardWidget.proxyChains),
      crossAxisCellCount: 4,
      child: ProxyChainsCard(),
    ),
    DashboardWidget.protocolParams => const GridItem(
      key: ValueKey(DashboardWidget.protocolParams),
      crossAxisCellCount: 4,
      child: ProtocolParamsCard(),
    ),
  };
}

DashboardWidget dashboardWidgetOf(GridItem gridItem) {
  return (gridItem.key! as ValueKey<DashboardWidget>).value;
}
