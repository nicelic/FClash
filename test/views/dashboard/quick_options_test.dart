import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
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
  _CardCase(
    'IPv6',
    const Ipv6Button(includeVpn: false),
    (container) => container.read(patchClashConfigProvider).ipv6,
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

  testWidgets('IPv6 with VPN flips both core and VPN settings', (tester) async {
    await pumpCard(tester, const Ipv6Button(includeVpn: true));

    expect(container.read(patchClashConfigProvider).ipv6, isTrue);
    expect(container.read(vpnSettingProvider).ipv6, isTrue);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(container.read(patchClashConfigProvider).ipv6, isFalse);
    expect(container.read(vpnSettingProvider).ipv6, isFalse);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(container.read(patchClashConfigProvider).ipv6, isTrue);
    expect(container.read(vpnSettingProvider).ipv6, isTrue);
  });

  testWidgets(
    'IPv6 with VPN shows off when either setting is off and realigns both',
    (tester) async {
      await pumpCard(tester, const Ipv6Button(includeVpn: true));
      container
          .read(vpnSettingProvider.notifier)
          .update((state) => state.copyWith(ipv6: false));
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      expect(find.text(currentAppLocalizations.disabled), findsOneWidget);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(container.read(patchClashConfigProvider).ipv6, isTrue);
      expect(container.read(vpnSettingProvider).ipv6, isTrue);
    },
  );

  testWidgets('IPv6 quick card exposes VPN option only when enabled', (
    tester,
  ) async {
    await pumpCard(tester, const Ipv6Button(includeVpn: false));
    await tester.tap(find.byType(CommonCard));
    await tester.pumpAndSettle();
    expect(find.text(currentAppLocalizations.ipv6Desc), findsOneWidget);
    expect(find.byType(Ipv6Item), findsNothing);
    expect(find.text(currentAppLocalizations.ipv6InboundDesc), findsNothing);
    Navigator.of(tester.element(find.byType(CommonScaffold))).pop();
    await tester.pumpAndSettle();

    await pumpCard(tester, const Ipv6Button(includeVpn: true));
    await tester.tap(find.byType(CommonCard));
    await tester.pumpAndSettle();
    expect(find.text(currentAppLocalizations.ipv6Desc), findsOneWidget);
    expect(find.byType(Ipv6Item), findsOneWidget);
    expect(find.text(currentAppLocalizations.ipv6InboundDesc), findsOneWidget);
    Navigator.of(tester.element(find.byType(CommonScaffold))).pop();
    await tester.pumpAndSettle();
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
