import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/general.dart';
import 'package:fl_clash/views/config/network.dart';
import 'package:fl_clash/views/dashboard/widgets/quick_options.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

class _CardCase {
  const _CardCase(this.name, this.widget, this.read, {this.initial = false});

  final String name;
  final Widget widget;
  final bool Function(ProviderContainer container) read;
  final bool initial;
}

final _cardCases = <_CardCase>[
  _CardCase(
    'TUN',
    const TUNButton(),
    (container) => container.read(patchClashConfigProvider).tun.enable,
    initial: true,
  ),
  _CardCase(
    'system proxy',
    const SystemProxyButton(),
    (container) => container.read(networkSettingProvider).systemProxy,
  ),
  _CardCase(
    'VPN',
    const VpnButton(),
    (container) => container.read(vpnSettingProvider).enable,
    initial: true,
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

  Future<void> pumpCard(WidgetTester tester, Widget card) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Scaffold(body: ListView(children: [card])),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('each card drives its own setting', () {
    for (final testCase in _cardCases) {
      testWidgets('${testCase.name} flips both ways', (tester) async {
        await pumpCard(tester, testCase.widget);

        expect(testCase.read(container), testCase.initial);

        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(testCase.read(container), !testCase.initial);

        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(testCase.read(container), testCase.initial);
      });

      testWidgets('${testCase.name} shows the state it reads', (tester) async {
        await pumpCard(tester, testCase.widget);

        expect(
          tester.widget<Switch>(find.byType(Switch)).value,
          testCase.initial,
        );

        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();

        expect(
          tester.widget<Switch>(find.byType(Switch)).value,
          !testCase.initial,
        );
      });
    }
  });

  testWidgets('the cards stay visually interchangeable', (tester) async {
    final switches = <Switch>[];
    for (final testCase in _cardCases) {
      await pumpCard(tester, testCase.widget);
      switches.add(tester.widget<Switch>(find.byType(Switch)));
    }

    expect(
      switches.map((item) => item.materialTapTargetSize).toSet(),
      hasLength(1),
      reason:
          'These cards render side by side on the dashboard. One of them '
          'carrying a different tap target size is how the copies drifted '
          'apart before they shared a widget.',
    );
  });

  testWidgets('every card labels its state and opens its options', (
    tester,
  ) async {
    for (final testCase in _cardCases) {
      await pumpCard(tester, testCase.widget);

      expect(
        find.text(
          testCase.initial
              ? currentAppLocalizations.enabled
              : currentAppLocalizations.disabled,
        ),
        findsOneWidget,
        reason: '${testCase.name} must label the state it reads',
      );

      await tester.tap(find.byType(CommonCard));
      await tester.pumpAndSettle();

      final sheet = find.byType(CommonScaffold);
      expect(
        sheet,
        findsOneWidget,
        reason: '${testCase.name} must open its options from the card',
      );

      Navigator.of(tester.element(sheet)).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('TUN and VPN quick cards expose TunSection', (tester) async {
    for (final card in const <Widget>[TUNButton(), VpnButton()]) {
      await pumpCard(tester, card);
      await tester.tap(find.byType(CommonCard));
      await tester.pumpAndSettle();

      expect(find.byType(TunSection), findsOneWidget);

      Navigator.of(tester.element(find.byType(CommonScaffold))).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('IPv6 card opens tri-state sheet without a direct switch', (
    tester,
  ) async {
    await pumpCard(tester, const Ipv6Button(includeVpn: false));

    expect(find.byType(Switch), findsNothing);
    expect(find.text('V6 true · DNS false'), findsOneWidget);

    await tester.tap(find.byType(CommonCard));
    await tester.pumpAndSettle();

    expect(find.byType(CoreIpv6Item), findsOneWidget);
    expect(find.byType(DnsIpv6Item), findsOneWidget);
    expect(find.byType(DirectIpVersionItem), findsOneWidget);
    expect(find.text(currentAppLocalizations.ipv6Desc), findsOneWidget);
    expect(find.text(currentAppLocalizations.dnsIpv6Desc), findsOneWidget);
    expect(
      find.text(currentAppLocalizations.directIpVersionDesc),
      findsOneWidget,
    );
    expect(find.byType(Ipv6Item), findsNothing);
    expect(find.text(currentAppLocalizations.ipv6InboundDesc), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byType(CoreIpv6Item),
        matching: find.text(currentAppLocalizations.outboundUnset),
      ),
    );
    await tester.pumpAndSettle();
    expect(container.read(patchClashConfigProvider).ipv6, isNull);

    await tester.tap(
      find.descendant(
        of: find.byType(DnsIpv6Item),
        matching: find.text('true'),
      ),
    );
    await tester.pumpAndSettle();
    expect(container.read(patchClashConfigProvider).dnsIpv6, isTrue);

    await tester.tap(
      find.descendant(
        of: find.byType(DirectIpVersionItem),
        matching: find.text(currentAppLocalizations.directIpVersionIpv6Only),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      container.read(patchClashConfigProvider).directIpVersion,
      IpVersion.ipv6,
    );

    await tester.tap(
      find.descendant(
        of: find.byType(CoreIpv6Item),
        matching: find.text('false'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        currentAppLocalizations.directIpVersionIpv6OffOnlyV6Hint,
      ),
      findsOneWidget,
    );

    Navigator.of(tester.element(find.byType(CommonScaffold))).pop();
    await tester.pumpAndSettle();
    expect(
      find.text(
        'V6 false · DNS true · ${currentAppLocalizations.directIpVersionShort} ${currentAppLocalizations.directIpVersionIpv6Only}',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'DNS-V6 disables and displays unset when DNS override owns ipv6',
    (tester) async {
      container
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith(dnsIpv6: true));
      await pumpCard(tester, const Ipv6Button(includeVpn: false));
      expect(find.text('V6 true · DNS true'), findsOneWidget);

      container
          .read(patchClashConfigProvider.notifier)
          .update(
            (state) => state.copyWith(
              dns: state.dns.copyWith(ipv6: true),
              dnsOverrideKeys: const {DnsOverrideKey.ipv6},
            ),
          );
      await tester.pumpAndSettle();
      expect(
        find.text('V6 true · DNS ${currentAppLocalizations.outboundUnset}'),
        findsOneWidget,
      );

      await tester.tap(find.byType(CommonCard));
      await tester.pumpAndSettle();

      final dnsGroup = tester.widget<PillChoiceGroup<bool?>>(
        find.descendant(
          of: find.byType(DnsIpv6Item),
          matching: find.byType(PillChoiceGroup<bool?>),
        ),
      );
      expect(dnsGroup.selected, isNull);
      expect(dnsGroup.onSelected, isNull);

      await tester.tap(
        find.descendant(
          of: find.byType(DnsIpv6Item),
          matching: find.text('false'),
        ),
      );
      await tester.pumpAndSettle();
      expect(container.read(patchClashConfigProvider).dnsIpv6, isTrue);

      container
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith(dnsOverrideKeys: const {}));
      await tester.pumpAndSettle();

      final restoredGroup = tester.widget<PillChoiceGroup<bool?>>(
        find.descendant(
          of: find.byType(DnsIpv6Item),
          matching: find.byType(PillChoiceGroup<bool?>),
        ),
      );
      expect(restoredGroup.selected, isTrue);
      expect(restoredGroup.onSelected, isNotNull);
    },
  );

  testWidgets('DNS-V6 checks the active custom profile override keys', (
    tester,
  ) async {
    const withOverride = Profile(
      id: 1,
      type: ProfileType.custom,
      autoUpdateDuration: Duration.zero,
      overrides: ProfileOverrides(
        dns: Dns(ipv6: false),
        dnsOverrideKeys: {DnsOverrideKey.ipv6},
      ),
    );
    const withoutOverride = Profile(
      id: 2,
      type: ProfileType.custom,
      autoUpdateDuration: Duration.zero,
      overrides: ProfileOverrides(dnsOverrideKeys: {DnsOverrideKey.nameserver}),
    );
    container.read(profilesProvider.notifier).put(withOverride);
    container.read(profilesProvider.notifier).put(withoutOverride);
    container.read(currentProfileIdProvider.notifier).value = withOverride.id;

    await pumpCard(tester, const Ipv6Button(includeVpn: true));
    await tester.tap(find.byType(CommonCard));
    await tester.pumpAndSettle();

    expect(find.byType(Ipv6Item), findsOneWidget);
    expect(find.text(currentAppLocalizations.ipv6InboundDesc), findsOneWidget);

    PillChoiceGroup<bool?> dnsGroup() => tester.widget<PillChoiceGroup<bool?>>(
      find.descendant(
        of: find.byType(DnsIpv6Item),
        matching: find.byType(PillChoiceGroup<bool?>),
      ),
    );
    expect(dnsGroup().selected, isNull);
    expect(dnsGroup().onSelected, isNull);

    container
        .read(patchClashConfigProvider.notifier)
        .update(
          (state) =>
              state.copyWith(dnsOverrideKeys: const {DnsOverrideKey.ipv6}),
        );
    container.read(currentProfileIdProvider.notifier).value =
        withoutOverride.id;
    await tester.pumpAndSettle();

    expect(dnsGroup().selected, isFalse);
    expect(dnsGroup().onSelected, isNotNull);
  });

  for (final topPadding in const [0.0, 24.0]) {
    testWidgets(
      'TUN side sheet clears its bar once when top padding is $topPadding',
      (tester) async {
        tester.view.padding = FakeViewPadding(top: topPadding);
        addTearDown(tester.view.resetPadding);
        await pumpCard(tester, const TUNButton());
        await tester.tap(find.byType(CommonCard));
        await tester.pumpAndSettle();

        final sheet = find.byType(CommonScaffold);
        final appBar = find.descendant(
          of: sheet,
          matching: find.byType(AppBar),
        );
        final clearance = find.descendant(
          of: sheet,
          matching: find.byType(AppBarClearance),
        );
        final clip = find.descendant(
          of: clearance,
          matching: find.byWidgetPredicate(
            (widget) => widget is ClipRect && widget.child is ListView,
          ),
        );
        final list = find.descendant(
          of: clearance,
          matching: find.byType(ListView),
        );
        final headers = find.descendant(
          of: sheet,
          matching: find.byType(ListHeader),
        );

        final appBarBottom = tester.getRect(appBar).bottom;
        expect(appBarBottom, topPadding + pageToolbarHeight);
        expect(tester.getRect(clip).top, appBarBottom);
        expect(tester.getRect(list).top, appBarBottom);
        expect(tester.getTopLeft(headers.first).dy, appBarBottom + 12);

        final listContext = tester.element(list);
        expect(MediaQuery.paddingOf(listContext).top, 0);
        expect(FloatingBarScope.of(listContext), 0);

        Navigator.of(tester.element(sheet)).pop();
        await tester.pumpAndSettle();
      },
    );
  }
}
