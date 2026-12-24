import 'dart:collection';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/proxies/card.dart';
import 'package:fl_clash/views/proxies/common.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

const _testUrl = 'https://example.com/generate_204';

class _SeededNodeRegionCacheStore extends NodeRegionCacheStore {
  _SeededNodeRegionCacheStore(this.entries);

  final LinkedHashMap<String, String> entries;

  @override
  Future<LinkedHashMap<String, String>> load() async =>
      LinkedHashMap<String, String>.of(entries);

  @override
  Future<void> save(Map<String, String> snapshot) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final type in ProxyCardType.values) {
    testWidgets(
      '${type.name} card renders flag with delay above type without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(900, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const profile = Profile(id: 7, autoUpdateDuration: Duration.zero);
        final container = ProviderContainer(
          overrides: [
            profilesProvider.overrideWith(() => TestProfiles([profile])),
            currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
            initProvider.overrideWithBuild((_, _) => true),
            nodeRegionCacheStoreProvider.overrideWithValue(
              _SeededNodeRegionCacheStore(
                LinkedHashMap<String, String>.of({
                  nodeRegionKey(profile.id, 'm_sq_sgv4'): 'SG',
                }),
              ),
            ),
            delayDataSourceProvider.overrideWithBuild(
              (_, _) => {
                _testUrl: {'m_sq_sgv4': 73},
              },
            ),
          ],
        );
        addTearDown(container.dispose);
        globalState.container = container;
        container.read(viewSizeProvider.notifier).value = const Size(900, 600);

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
}
