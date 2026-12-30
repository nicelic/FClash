import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/core/process_traffic.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/app_access.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/app_access_control.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/glyph_finders.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _MockCoreHandlerInterface extends Mock implements CoreHandlerInterface {}

class _TestStoreAction extends StoreAction {
  @override
  Future<void> savePreferencesNow() async {}
}

class _TestSystemAction extends SystemAction {
  bool installedAppsPermissionGranted = false;
  bool grantOnRequest = true;
  int checkCount = 0;
  int requestCount = 0;
  int loadCount = 0;
  List<Package> grantedPackages = const [];

  @override
  Future<List<Package>> getPackages() async {
    loadCount++;
    if (installedAppsPermissionGranted) {
      ref.read(packagesProvider.notifier).value = grantedPackages;
    }
    return ref.read(packagesProvider);
  }

  @override
  Future<bool> isInstalledAppsPermissionGranted() async {
    checkCount++;
    return installedAppsPermissionGranted;
  }

  @override
  Future<bool> requestInstalledAppsPermission() async {
    requestCount++;
    installedAppsPermissionGranted = grantOnRequest;
    return grantOnRequest;
  }
}

Package _pkg(
  String packageName,
  String label, {
  bool system = false,
  bool internet = true,
}) {
  return Package(
    packageName: packageName,
    label: label,
    system: system,
    internet: internet,
    lastUpdateTime: 0,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(const ProcessTrafficRequest());
  });

  late ProviderContainer container;
  late _TestSystemAction systemAction;
  late _MockCoreHandlerInterface core;

  setUp(() {
    systemAction = _TestSystemAction();
    core = _MockCoreHandlerInterface();
    when(
      () => core.getProcessTraffic(any()),
    ).thenAnswer((_) async => const ProcessTrafficSnapshot());
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        systemActionProvider.overrideWith(() => systemAction),
        storeActionProvider.overrideWith(_TestStoreAction.new),
        coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
      ],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  Future<void> pumpView(
    WidgetTester tester, {
    String platformKey = 'android',
  }) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(1200, 1400));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: AppAccessControlView(platformKeyOverride: platformKey),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 301));
  }

  Future<void> openBarMenu(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byGlyph(AppGlyphs.more),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> switchSource(WidgetTester tester, String label) async {
    await openBarMenu(tester);
    await tester.tap(find.text('List source'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<void> teardown(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
  }

  testWidgets(
    'defaults Android to findProcess without checking app list permission',
    (tester) async {
      container
          .read(seenProcessesProvider.notifier)
          .syncFromTrafficSnapshot(
            const ProcessTrafficSnapshot(
              rev: 1,
              cycleStartMillis: 1000,
              items: [
                ProcessTrafficItem(
                  key: 'com.example.chat',
                  proxyUp: 10,
                  proxyDown: 20,
                ),
              ],
            ),
            isAndroid: true,
            isWindows: false,
          );

      await pumpView(tester);

      expect(systemAction.checkCount, 0);
      expect(systemAction.loadCount, 0);
      expect(find.text('App list permission required'), findsNothing);
      expect(find.text('com.example.chat'), findsOneWidget);
      expect(find.byType(PackageIcon), findsOneWidget);

      await openBarMenu(tester);
      expect(find.text('List source'), findsOneWidget);
      expect(find.text('Clear unconfigured history'), findsOneWidget);
      expect(find.text('Hide system apps'), findsNothing);

      await teardown(tester);
    },
  );

  testWidgets('hides list source submenu on desktop', (tester) async {
    await pumpView(tester, platformKey: 'windows');
    await openBarMenu(tester);

    expect(find.text('List source'), findsNothing);

    await teardown(tester);
  });

  testWidgets(
    'shows top permission banner in appList mode, handles grant/revoke, and hides it in findProcess mode',
    (tester) async {
      systemAction.installedAppsPermissionGranted = false;
      systemAction.grantedPackages = [
        _pkg('com.example.browser', 'Browser'),
        _pkg('com.android.settings', 'Settings', system: true),
      ];
      container.read(packagesProvider.notifier).value =
          systemAction.grantedPackages;
      container
          .read(appAccessControlSettingProvider.notifier)
          .value = const AppAccessControlConfig(
        rulesByPlatform: {
          'android': [
            AppAccessRule(
              id: 'com.example.saved',
              action: AppAccessAction.proxy,
              matchType: AppAccessMatchType.processName,
              displayName: 'Saved App',
              processName: 'com.example.saved',
            ),
          ],
        },
      );

      await pumpView(tester);
      await switchSource(tester, 'Authorized app list');

      expect(systemAction.checkCount, 1);
      expect(find.text('App list permission required'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Authorize'), findsOneWidget);
      expect(find.text('Saved App'), findsOneWidget);
      expect(find.text('Browser'), findsNothing);
      expect(container.read(packagesProvider), isEmpty);

      await openBarMenu(tester);
      expect(find.text('Clear unconfigured history'), findsNothing);
      expect(find.text('Hide system apps'), findsOneWidget);
      await tester.tapAt(const Offset(600, 1200));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Authorize'));
      await tester.pumpAndSettle();

      expect(systemAction.requestCount, 1);
      expect(find.text('App list permission required'), findsNothing);
      expect(find.text('Browser'), findsOneWidget);
      expect(find.text('Settings'), findsNothing);

      systemAction.installedAppsPermissionGranted = false;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text('App list permission required'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Authorize'), findsOneWidget);
      expect(find.text('Browser'), findsNothing);
      expect(find.text('Saved App'), findsOneWidget);

      await switchSource(tester, 'Find process');

      expect(find.text('App list permission required'), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Authorize'), findsNothing);

      await teardown(tester);
    },
  );
}
