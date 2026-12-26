import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/ip_info_cache.dart';
import 'package:fl_clash/common/outbound_ip_seal.dart';
import 'package:fl_clash/common/service_probe.dart'
    show directOutbound, routedOutbound;
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/ip_quality/ip_quality_text.dart';
import 'package:fl_clash/features/ip_quality/ip_risk.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/ip_detail.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/route_state.dart';
import 'package:fl_clash/providers/routed_probe.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/views/dashboard/widget_metrics.dart';
import 'package:fl_clash/views/dashboard/widgets/network_detection.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/glyph_finders.dart';
import '../../helpers/test_app.dart';

const _ip = '1.1.1.1';

const _residential = IpQuality(
  ip: _ip,
  source: IpQualitySource.ipLocate,
  type: IpType.residential,
  organization: 'Example Broadband',
  asn: 64500,
);

final _detail = IpDetail(
  ip: _ip,
  countryCode: 'SG',
  country: 'Singapore',
  province: 'Central Singapore',
  city: 'Singapore',
  isp: 'Example ISP',
  asn: 'AS64500',
  asName: 'Example LLC',
);

const _cleanRisk = IpRiskReport(
  ip: _ip,
  score: 0,
  level: IpRiskLevel.low,
  country: 'Singapore',
  countryCode: 'SG',
  region: 'Central Singapore',
  city: 'Singapore',
  asn: 'AS64500',
  isp: 'Example ISP',
  organization: 'Example LLC',
  checks: [
    IpRiskCheck(group: IpRiskGroup.datacenter, name: 'Datacenter', hit: false),
    IpRiskCheck(group: IpRiskGroup.blacklist, name: 'Firehol', hit: false),
    IpRiskCheck(group: IpRiskGroup.proxy, name: 'Anonymous VPN', hit: false),
  ],
  note: IpRiskNote(direct: true, amount: IpRiskAmount.low),
);

const _highRisk = IpRiskReport(
  ip: _ip,
  score: 80,
  level: IpRiskLevel.high,
  country: 'Singapore',
  countryCode: 'SG',
  region: '',
  city: '',
  asn: 'AS64500',
  organization: 'Example Hosting',
  checks: [
    IpRiskCheck(group: IpRiskGroup.proxy, name: 'Anonymous VPN', hit: true),
  ],
);

class _MockCore extends Mock implements CoreHandlerInterface {}

OutboundIpResult _address({int coreEpoch = 1}) => OutboundIpResult(
  url: 'https://www.cloudflare.com/cdn-cgi/trace',
  body: 'ip=$_ip\nloc=SG\n',
  coreEpoch: coreEpoch,
  picksVersion: 1,
);

Widget _card({DashboardTileSize size = DashboardTileSize.small}) => Scaffold(
  body: Center(
    child: SizedBox(
      width: size == DashboardTileSize.wide ? 420 : 220,
      child: DashboardWidgetMetrics(
        unitHeight: 84,
        child: NetworkDetection(size: size),
      ),
    ),
  ),
);

Widget _app({
  DashboardTileSize size = DashboardTileSize.small,
  IpRiskReport risk = _cleanRisk,
  IpDetail? detail,
  OutboundIpSnapshot? snapshot,
}) {
  final sealed = SealedOutboundIp.seal(
    snapshot ?? OutboundIpSnapshot(ip: _ip, countryCode: 'SG'),
  );
  return TestApp(
    locale: const Locale('en'),
    overrides: [
      suspendProvider.overrideWithValue(false),
      outboundIpProbeProvider.overrideWithBuild(
        (_, _) => RoutedProbeState({
          routedOutbound: ProbeEntry(phase: ProbePhase.fresh, value: sealed),
        }),
      ),
      ipDetailProvider.overrideWith((_, _) async => detail ?? _detail),
      ipRiskProvider.overrideWith((_, _) async => risk),
      ipQualityProvider.overrideWith((_, _) async => _residential),
    ],
    child: _card(size: size),
  );
}

Widget _probingApp(CoreHandlerInterface core) {
  return TestApp(
    locale: const Locale('en'),
    overrides: [
      routeTrackerProvider.overrideWithBuild(
        (ref, _) => RouteState(
          coreEpoch: 1,
          picksVersion: 1,
          hostEpoch: 1,
          proxied: ref.watch(isStartProvider),
          synced: true,
          live: true,
        ),
      ),
      coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
      ipDetailProvider.overrideWith((_, _) async => _detail),
      ipRiskProvider.overrideWith((_, _) async => _cleanRisk),
      ipQualityProvider.overrideWith((_, _) async => _residential),
    ],
    child: _card(),
  );
}

void _useTallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  setUpAll(() => registerFallbackValue(const OutboundIpParams(timeout: 0)));

  testWidgets('keeps IpQualityText hover opacity for other dashboard cards', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        locale: const Locale('en'),
        overrides: [
          ipQualityProvider.overrideWith((_, _) async => _residential),
        ],
        child: const Scaffold(
          body: Center(child: IpQualityText(ip: _ip, openDetails: true)),
        ),
      ),
    );
    await tester.pump();

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text(_ip)));
    await tester.pump();
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();

    expect(find.text(_ip), findsOneWidget);
  });

  testWidgets('renders small, wide, and tall variants without info button', (
    tester,
  ) async {
    await tester.pumpWidget(_app(size: DashboardTileSize.small));
    await tester.pumpAndSettle();
    expect(find.text(_ip), findsOneWidget);
    expect(find.byTooltip('Tip'), findsNothing);

    await tester.pumpWidget(_app(size: DashboardTileSize.wide));
    await tester.pumpAndSettle();
    expect(find.text(_ip), findsOneWidget);
    expect(find.textContaining('AS64500 Example LLC'), findsOneWidget);

    await tester.pumpWidget(_app(size: DashboardTileSize.tall));
    await tester.pumpAndSettle();
    expect(find.text('Country / region'), findsOneWidget);
    expect(find.text('Owner / ASN'), findsOneWidget);
    expect(find.text('AS64500 Example LLC'), findsOneWidget);
  });

  testWidgets('shows warning icon when IP risk alert detects high risk', (
    tester,
  ) async {
    await tester.pumpWidget(_app(risk: _highRisk));
    await tester.pumpAndSettle();

    expect(find.byGlyph(AppGlyphs.warning), findsOneWidget);
  });

  testWidgets('opens basic dialog, toggles to risk view, and shows note', (
    tester,
  ) async {
    _useTallView(tester);
    await tester.pumpWidget(_app(size: DashboardTileSize.wide));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Network detection'));
    await tester.pumpAndSettle();

    expect(find.text('More IP information'), findsOneWidget);
    expect(find.text('Singapore · SG'), findsOneWidget);
    expect(find.text('Example ISP'), findsOneWidget);

    await tester.tap(find.byTooltip('Toggle'));
    await tester.pumpAndSettle();

    expect(find.text('Clean native IP'), findsOneWidget);
    expect(find.text('Firehol'), findsOneWidget);
    expect(find.text('Data source Scamalytics'), findsOneWidget);

    await tester.tap(find.byTooltip('Score basis'));
    await tester.pumpAndSettle();

    expect(find.text('Score basis'), findsOneWidget);
    expect(find.textContaining('fraud score is 0'), findsOneWidget);
  });

  testWidgets('uses protected fake info when hideIp is enabled', (
    tester,
  ) async {
    _useTallView(tester);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Protect IP display'));
    await tester.pumpAndSettle();

    expect(find.text(_ip), findsNothing);
    expect(find.text('10.0.0.108'), findsOneWidget);

    await tester.tap(find.text('Network detection'));
    await tester.pumpAndSettle();

    expect(find.text('Protected Mode · CN'), findsOneWidget);
    expect(find.byTooltip('Toggle'), findsNothing);
  });

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(NetworkDetection)));

  void start(WidgetTester tester) {
    containerOf(tester).read(runTimeProvider.notifier).value = 1;
  }

  ProbePhase phaseOf(WidgetTester tester) => containerOf(
    tester,
  ).read(outboundIpProbeProvider).entryOf(routedOutbound).phase;

  testWidgets('an address that fails as the proxy starts shows as checking', (
    tester,
  ) async {
    final core = _MockCore();
    var epoch = 1;
    when(() => core.outboundIp(any())).thenAnswer((invocation) async {
      final params = invocation.positionalArguments.single as OutboundIpParams;
      final failing = params.proxyName != directOutbound && epoch == 1;
      return failing ? null : _address(coreEpoch: epoch);
    });
    await tester.pumpWidget(_probingApp(core));
    await tester.pump();
    await tester.pump(commonDuration);
    expect(find.text(_ip), findsOneWidget);

    start(tester);
    await tester.pump();
    await tester.pump(commonDuration);
    expect(phaseOf(tester), ProbePhase.failed);
    expect(find.text('Timeout'), findsNothing);
    expect(find.byType(CommonCircleLoading), findsOneWidget);

    epoch = 2;
    containerOf(tester)
        .read(routeTrackerProvider.notifier)
        .applySnapshot(const RouteSnapshot(coreEpoch: 2, picksVersion: 1));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text(_ip), findsOneWidget);
    expect(find.byType(CommonCircleLoading), findsNothing);
  });

  testWidgets('a failure that outlasts the start is shown, then retried', (
    tester,
  ) async {
    final core = _MockCore();
    final asked = <String>[];
    when(() => core.outboundIp(any())).thenAnswer((invocation) async {
      final params = invocation.positionalArguments.single as OutboundIpParams;
      asked.add(params.proxyName);
      return params.proxyName == directOutbound ? _address() : null;
    });
    await tester.pumpWidget(_probingApp(core));
    await tester.pump();
    await tester.pump(commonDuration);

    start(tester);
    await tester.pump();
    await tester.pump(commonDuration);
    await tester.tap(find.text('Network detection'));
    await tester.pump();
    expect(phaseOf(tester), ProbePhase.failed);
    expect(find.text('Timeout'), findsNothing);
    expect(asked.first, directOutbound);
    expect(asked.skip(1), everyElement(routedOutbound));
    expect(asked.length, 7);

    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Timeout'), findsOneWidget);
    await tester.tap(find.text('Network detection'));
    await tester.pump();
    expect(asked.length, 13);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Timeout'), findsOneWidget);
    expect(find.byType(CommonCircleLoading), findsNothing);
  });

  testWidgets('prefers latest probe country and ASN over stale detail cache', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        size: DashboardTileSize.tall,
        snapshot: OutboundIpSnapshot(
          ip: _ip,
          countryCode: 'TW',
          country: 'Taiwan',
          city: 'Taipei',
          asn: 'AS13335',
          asName: 'Cloudflare',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Taiwan (China) · Taipei'), findsOneWidget);
    expect(find.text('Singapore'), findsNothing);
    expect(find.text('AS13335 Cloudflare'), findsOneWidget);
  });

  testWidgets('validates and persists auto-poll interval in settings menu', (
    tester,
  ) async {
    _useTallView(tester);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    final field = find.byType(TextField);
    expect(field, findsOneWidget);
    expect(find.text('s'), findsOneWidget);

    await tester.enterText(field, '10s');
    await tester.pump();
    expect(
      find.text('Enter a positive integer between 30 and 2592000'),
      findsOneWidget,
    );
    expect(
      containerOf(tester).read(appSettingProvider).ipAutoPollIntervalSeconds,
      60,
    );

    await tester.enterText(field, '2592001');
    await tester.pump();
    expect(
      find.text('Enter a positive integer between 30 and 2592000'),
      findsOneWidget,
    );
    expect(
      containerOf(tester).read(appSettingProvider).ipAutoPollIntervalSeconds,
      60,
    );

    await tester.enterText(field, '120');
    await tester.pump();
    expect(
      find.text('Enter a positive integer between 30 and 2592000'),
      findsNothing,
    );
    expect(
      containerOf(tester).read(appSettingProvider).ipAutoPollIntervalSeconds,
      120,
    );
  });
}
