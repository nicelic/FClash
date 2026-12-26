import 'dart:collection';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/proxies/card.dart';
import 'package:fl_clash/views/proxies/common.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

const _testUrl = 'https://example.com/generate_204';

class _SeededNodeRegionCacheStore extends NodeRegionCacheStore {
  _SeededNodeRegionCacheStore(this.entries);

  final LinkedHashMap<String, NodeRegionEntry> entries;

  @override
  Future<LinkedHashMap<String, NodeRegionEntry>> load() async =>
      LinkedHashMap<String, NodeRegionEntry>.of(entries);

  @override
  Future<void> save(Map<String, NodeRegionEntry> snapshot) async {}
}

class _FakeNodeServerStore extends NodeServerStore {
  _FakeNodeServerStore(this.entries);

  final Map<String, String> entries;

  @override
  Map<String, String> build() => entries;
}

class _RecordingProxiesAction extends ProxiesAction {
  static final List<String> selected = [];

  @override
  void changeProxyDebounce(String groupName, String proxyName) {
    selected.add(proxyName);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => _RecordingProxiesAction.selected.clear());

  ProviderContainer buildContainer({
    required Profile profile,
    LinkedHashMap<String, NodeRegionEntry>? regions,
    Map<String, String>? servers,
    DelayMap? delays,
  }) {
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles([profile])),
        currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
        initProvider.overrideWithBuild((_, _) => true),
        proxiesActionProvider.overrideWith(_RecordingProxiesAction.new),
        nodeRegionCacheStoreProvider.overrideWithValue(
          _SeededNodeRegionCacheStore(
            regions ?? LinkedHashMap<String, NodeRegionEntry>(),
          ),
        ),
        nodeServerProvider.overrideWith(
          () => _FakeNodeServerStore(servers ?? const {}),
        ),
        delayDataSourceProvider.overrideWithBuild(
          (_, _) => delays ?? const {},
        ),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(900, 600);
    return container;
  }

  for (final type in ProxyCardType.values) {
    testWidgets(
      '${type.name} card renders flag with delay above type without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(900, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const profile = Profile(id: 7, autoUpdateDuration: Duration.zero);
        final container = buildContainer(
          profile: profile,
          regions: LinkedHashMap<String, NodeRegionEntry>.of({
            nodeRegionKey(profile.id, 'm_sq_sgv4'): NodeRegionEntry(
              countryCode: 'SG',
              ips: const ['1.2.3.4'],
            ),
          }),
          delays: {
            _testUrl: {'m_sq_sgv4': 73},
          },
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: TestApp(
              homeBuilder: (child) => Scaffold(body: child),
              child: Builder(
                builder: (context) => SizedBox(
                  width: 180,
                  height: getItemHeight(type),
                  child: ProxyCard(
                    groupName: 'group',
                    testUrl: _testUrl,
                    proxy: const Proxy(name: 'm_sq_sgv4', type: 'ShadowQuic'),
                    groupType: GroupType.Selector,
                    type: type,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final nameRect = tester.getRect(
          find.text('m_sq_sgv4', findRichText: true),
        );
        final flagRect = tester.getRect(find.text('SG'.countryFlagEmoji));
        final delayRect = tester.getRect(find.text('73 ms'));
        final typeRect = tester.getRect(
          find.text('ShadowQuic', findRichText: true),
        );

        expect(nameRect.bottom, lessThanOrEqualTo(flagRect.top + 1));
        expect(flagRect.left, lessThan(delayRect.left));
        expect(flagRect.bottom, lessThanOrEqualTo(typeRect.top + 1));
        expect(delayRect.bottom, lessThanOrEqualTo(typeRect.top + 1));
      },
    );
  }

  testWidgets(
    'flag hover shows bubbles after >2s, copies on double tap, hides after 2s',
    (tester) async {
      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              final args = call.arguments as Map<dynamic, dynamic>;
              copiedText = args['text'] as String?;
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      tester.view.physicalSize = const Size(900, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const profile = Profile(id: 7, autoUpdateDuration: Duration.zero);
      final container = buildContainer(
        profile: profile,
        regions: LinkedHashMap<String, NodeRegionEntry>.of({
          nodeRegionKey(profile.id, 'node-a'): NodeRegionEntry(
            countryCode: 'SG',
            ips: const ['1.1.1.1', '2001:db8::1'],
          ),
        }),
        delays: {
          _testUrl: {'node-a': 50},
        },
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            homeBuilder: (child) => Scaffold(body: child),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: SizedBox(
                width: 180,
                height: getItemHeight(ProxyCardType.expand),
                child: const ProxyCard(
                  groupName: 'group',
                  testUrl: _testUrl,
                  proxy: Proxy(name: 'node-a', type: 'ShadowQuic'),
                  groupType: GroupType.Selector,
                  type: ProxyCardType.expand,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final flagCenter = tester.getCenter(find.text('SG'.countryFlagEmoji));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await tester.pump();
      await mouse.moveTo(flagCenter);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('1.1.1.1'), findsNothing);

      await tester.pump(const Duration(milliseconds: 10));
      expect(find.text('1.1.1.1'), findsOneWidget);
      expect(find.text('2001:db8::1'), findsOneWidget);

      final v6Center = tester.getCenter(find.text('2001:db8::1'));
      await mouse.moveTo(v6Center);
      await tester.tapAt(v6Center);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(v6Center);
      await tester.pump(const Duration(milliseconds: 50));
      expect(copiedText, '2001:db8::1');

      await mouse.moveTo(Offset.zero);
      await tester.pump(const Duration(milliseconds: 1900));
      expect(find.text('1.1.1.1'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('1.1.1.1'), findsNothing);
    },
  );

  testWidgets(
    'long-press >2s suppresses switch and replaces active bubble',
    (tester) async {
      tester.view.physicalSize = const Size(900, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const profile = Profile(id: 7, autoUpdateDuration: Duration.zero);
      final container = buildContainer(
        profile: profile,
        regions: LinkedHashMap<String, NodeRegionEntry>.of({
          nodeRegionKey(profile.id, 'node-a'): NodeRegionEntry(
            countryCode: 'HK',
            ips: const ['8.8.8.8'],
          ),
        }),
        servers: const {'node-a': 'hk.example.com:443'},
        delays: {
          _testUrl: {'node-a': 40},
        },
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            homeBuilder: (child) => Scaffold(body: child),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: SizedBox(
                width: 180,
                height: getItemHeight(ProxyCardType.expand),
                child: const ProxyCard(
                  groupName: 'group',
                  testUrl: _testUrl,
                  proxy: Proxy(name: 'node-a', type: 'ShadowQuic'),
                  groupType: GroupType.Selector,
                  type: ProxyCardType.expand,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final flagCenter = tester.getCenter(find.text('HK'.countryFlagEmoji));
      await tester.tapAt(flagCenter);
      await tester.pump();
      expect(_RecordingProxiesAction.selected, ['node-a']);
      _RecordingProxiesAction.selected.clear();

      final holdFlag = await tester.startGesture(flagCenter);
      await tester.pump(const Duration(milliseconds: 2010));
      expect(find.text('8.8.8.8'), findsOneWidget);

      final nameCenter = tester.getCenter(
        find.text('node-a', findRichText: true),
      );
      final holdName = await tester.startGesture(nameCenter);
      await tester.pump(const Duration(milliseconds: 2010));
      expect(find.text('hk.example.com:443'), findsOneWidget);
      expect(find.text('8.8.8.8'), findsNothing);
      await holdFlag.up();
      await holdName.up();
      await tester.pump();
      expect(_RecordingProxiesAction.selected, isEmpty);

      await tester.pump(const Duration(milliseconds: 2100));
      expect(find.text('hk.example.com:443'), findsNothing);
    },
  );

  testWidgets('rows 1-2 open below card and row 3 opens above card', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const profile = Profile(id: 7, autoUpdateDuration: Duration.zero);
    final regions = LinkedHashMap<String, NodeRegionEntry>.of({
      for (var i = 0; i < 3; i++)
        nodeRegionKey(profile.id, 'n$i'): NodeRegionEntry(
          countryCode: 'SG',
          ips: ['1.1.1.${i + 1}'],
        ),
    });
    final container = buildContainer(profile: profile, regions: regions);
    final itemHeight = getItemHeight(ProxyCardType.expand);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          homeBuilder: (child) => Scaffold(body: child),
          child: GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 1,
              mainAxisSpacing: proxyGridSpacing,
              mainAxisExtent: itemHeight,
            ),
            itemCount: 3,
            itemBuilder: (_, index) => ProxyCard(
              groupName: 'group',
              testUrl: _testUrl,
              proxy: Proxy(name: 'n$index', type: 'ShadowQuic'),
              groupType: GroupType.Selector,
              type: ProxyCardType.expand,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> checkRow(int index, {required bool expectBelow}) async {
      final cardFinder = find.byWidgetPredicate(
        (widget) => widget is ProxyCard && widget.proxy.name == 'n$index',
      );
      final flagFinder = find.descendant(
        of: cardFinder,
        matching: find.text('SG'.countryFlagEmoji),
      );
      final cardRect = tester.getRect(cardFinder);
      final hold = await tester.startGesture(tester.getCenter(flagFinder));
      await tester.pump(const Duration(milliseconds: 2010));
      final bubbleRect = tester.getRect(find.text('1.1.1.${index + 1}'));
      if (expectBelow) {
        expect(bubbleRect.top, greaterThanOrEqualTo(cardRect.bottom));
      } else {
        expect(bubbleRect.bottom, lessThanOrEqualTo(cardRect.top));
      }
      await hold.up();
      await tester.pump(const Duration(milliseconds: 2100));
    }

    await checkRow(0, expectBelow: true);
    await checkRow(1, expectBelow: true);
    await checkRow(2, expectBelow: false);
  });
}
