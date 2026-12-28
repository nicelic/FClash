import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/network.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _ToggleCase {
  final String name;
  final Widget widget;
  final bool Function(ProviderContainer container) read;
  final bool initial;

  const _ToggleCase(this.name, this.widget, this.read, {this.initial = false});
}

final _toggleCases = <_ToggleCase>[
  _ToggleCase(
    'VPN',
    const VPNItem(),
    (c) => c.read(vpnSettingProvider).enable,
    initial: true,
  ),
  _ToggleCase(
    'TUN',
    const TUNItem(),
    (c) => c.read(patchClashConfigProvider).tun.enable,
    initial: true,
  ),
  _ToggleCase(
    'allow bypass',
    const AllowBypassItem(),
    (c) => c.read(vpnSettingProvider).allowBypass,
    initial: true,
  ),
  _ToggleCase(
    'vpn system proxy',
    const VpnSystemProxyItem(),
    (c) => c.read(vpnSettingProvider).systemProxy,
  ),
  _ToggleCase(
    'system proxy',
    const SystemProxyItem(),
    (c) => c.read(networkSettingProvider).systemProxy,
  ),
  _ToggleCase(
    'ipv6',
    const Ipv6Item(),
    (c) => c.read(vpnSettingProvider).ipv6,
    initial: true,
  ),
  _ToggleCase(
    'auto set system dns',
    const AutoSetSystemDnsItem(),
    (c) => c.read(networkSettingProvider).autoSetSystemDns,
    initial: true,
  ),
  _ToggleCase(
    'dns hijacking',
    const DNSHijackingItem(),
    (c) => c.read(patchClashConfigProvider).tun.dnsHijack.isNotEmpty,
    initial: true,
  ),
  _ToggleCase(
    'automatic routing',
    const AutoRouteItem(),
    (c) => c.read(patchClashConfigProvider).tun.autoRoute,
    initial: true,
  ),
  _ToggleCase(
    'icmp forwarding',
    const IcmpForwardingItem(),
    (c) => !c.read(patchClashConfigProvider).tun.disableIcmpForwarding,
    initial: true,
  ),
  _ToggleCase(
    'bypass private route',
    const BypassPrivateRouteItem(),
    (c) => c.read(networkSettingProvider).bypassPrivateRoute,
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(1200, 1000);
  });

  tearDown(() => container.dispose());

  Future<void> pumpItem(WidgetTester tester, Widget item) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Scaffold(body: ListView(children: [item])),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('toggles write to their own setting', () {
    for (final testCase in _toggleCases) {
      testWidgets('${testCase.name} flips both ways', (tester) async {
        await pumpItem(tester, testCase.widget);

        expect(testCase.read(container), testCase.initial);

        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(testCase.read(container), !testCase.initial);

        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(testCase.read(container), testCase.initial);
      });
    }
  });

  group('option pickers', () {
    testWidgets('the stack picker writes the chosen tun stack', (tester) async {
      await pumpItem(tester, const TunStackItem());
      final initial = container.read(patchClashConfigProvider).tun.stack;
      final target = TunStack.values.firstWhere((item) => item != initial);

      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(target.name).last);
      await tester.pumpAndSettle();

      expect(container.read(patchClashConfigProvider).tun.stack, target);
    });
  });

  group('network options items', () {
    List<Type> types({required bool isDesktop}) {
      return networkOptionsItems(
        isDesktop: isDesktop,
        isMacOS: false,
      ).map((item) => item.runtimeType).toList();
    }

    test('network interface selection is desktop-only', () {
      expect(types(isDesktop: true), contains(NetworkInterfaceItem));
      expect(types(isDesktop: false), isNot(contains(NetworkInterfaceItem)));
    });
  });

  group('tun settings', () {
    List<Widget> items({bool isAndroid = false, bool isMipsStack = true}) {
      return tunItems(isAndroid: isAndroid, isMipsStack: isMipsStack);
    }

    test('Android hides native route rows', () {
      final desktopTypes = items().map((item) => item.runtimeType);
      final androidTypes = items(
        isAndroid: true,
      ).map((item) => item.runtimeType);

      expect(desktopTypes, contains(AutoRouteItem));
      expect(desktopTypes, contains(StrictRouteItem));
      expect(androidTypes, isNot(contains(AutoRouteItem)));
      expect(androidTypes, isNot(contains(StrictRouteItem)));
      expect(androidTypes, contains(DNSHijackingItem));
      expect(androidTypes, contains(IcmpForwardingItem));
      expect(androidTypes, contains(BypassPrivateRouteItem));
      expect(androidTypes, contains(RouteAddressItem));
      expect(items(), hasLength(9));
      expect(items(isMipsStack: false), hasLength(8));
      expect(items(isAndroid: true), hasLength(7));
      expect(items(isAndroid: true, isMipsStack: false), hasLength(6));
    });

    testWidgets('a number shows the core default and resets to it', (
      tester,
    ) async {
      await pumpItem(tester, items().elementAt(3));
      final l = currentAppLocalizations;
      expect(find.text('1470'), findsOneWidget);

      await tester.tap(find.text('MTU'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '1400');
      await tester.tap(find.text(l.submit));
      await tester.pumpAndSettle();
      expect(container.read(patchClashConfigProvider).tun.mtu, 1400);

      await tester.tap(find.text('MTU'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.reset));
      await tester.pumpAndSettle();
      expect(container.read(patchClashConfigProvider).tun.mtu, 1470);
    });

    testWidgets(
      'toggling auto route off and on preserves strict route and DNS',
      (tester) async {
        await pumpItem(tester, const AutoRouteItem());
        expect(container.read(patchClashConfigProvider).tun.autoRoute, isTrue);
        expect(
          container.read(patchClashConfigProvider).tun.strictRoute,
          isTrue,
        );
        expect(
          container.read(patchClashConfigProvider).tun.dnsMode,
          TunDnsMode.hijack,
        );

        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(container.read(patchClashConfigProvider).tun.autoRoute, isFalse);
        expect(
          container.read(patchClashConfigProvider).tun.strictRoute,
          isTrue,
        );
        expect(
          container.read(patchClashConfigProvider).tun.dnsMode,
          TunDnsMode.hijack,
        );

        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(container.read(patchClashConfigProvider).tun.autoRoute, isTrue);
        expect(
          container.read(patchClashConfigProvider).tun.strictRoute,
          isTrue,
        );
        expect(
          container.read(patchClashConfigProvider).tun.dnsMode,
          TunDnsMode.hijack,
        );
      },
    );

    testWidgets('MTU input accepts only digits inside 1280-9000', (
      tester,
    ) async {
      await pumpItem(tester, items().elementAt(3));
      final l = currentAppLocalizations;

      await tester.tap(find.text('MTU'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '+15a00');
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        '1500',
      );

      await tester.enterText(find.byType(TextField), '1279');
      await tester.tap(find.text(l.submit));
      await tester.pumpAndSettle();
      expect(container.read(patchClashConfigProvider).tun.mtu, 1470);

      await tester.enterText(find.byType(TextField), '9001');
      await tester.tap(find.text(l.submit));
      await tester.pumpAndSettle();
      expect(container.read(patchClashConfigProvider).tun.mtu, 1470);
    });

    test('keep-alive rows stay off Android and the mark is Linux only', () {
      final android = outboundItems(isDesktop: false, isLinux: false);
      expect(android, hasLength(3));
      expect(android[0], isA<OutboundUdpOverrideItem>());
      expect(android[1], isA<OutboundUdpOverTcpOverrideItem>());
      expect(android[2], isA<OutboundSmuxOverrideItem>());
      expect(outboundItems(isDesktop: true, isLinux: false), hasLength(6));
      expect(outboundItems(isDesktop: true, isLinux: true), hasLength(7));
    });
  });
}
