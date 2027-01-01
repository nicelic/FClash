import 'dart:async';
import 'dart:convert';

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

class _FakeDisplayFilterStorage {
  String? rawValue;
  final List<String> writes = [];
  Completer<void>? readGate;

  Future<({AppAccessDisplayFilter filter, bool needsRepair})> read() async {
    final gate = readGate;
    if (gate != null) {
      await gate.future;
    }
    final raw = rawValue;
    if (raw == null) {
      return (filter: AppAccessDisplayFilter.all, needsRepair: false);
    }
    if (raw.isEmpty) {
      return (filter: AppAccessDisplayFilter.all, needsRepair: true);
    }
    try {
      final parsed = AppAccessDisplayFilter.tryParse(json.decode(raw));
      if (parsed != null) {
        return (filter: parsed, needsRepair: false);
      }
    } catch (_) {}
    return (filter: AppAccessDisplayFilter.all, needsRepair: true);
  }

  Future<bool> write(AppAccessDisplayFilter filter) async {
    final encoded = json.encode(filter.id);
    rawValue = encoded;
    writes.add(encoded);
    return true;
  }
}

class _TestAppAccessDisplayFilterStore extends AppAccessDisplayFilterStore {
  _TestAppAccessDisplayFilterStore(this.storage);

  final _FakeDisplayFilterStorage storage;

  @override
  Future<({AppAccessDisplayFilter filter, bool needsRepair})> readPersisted() =>
      storage.read();

  @override
  Future<bool> writePersisted(AppAccessDisplayFilter filter) =>
      storage.write(filter);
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
  var containerDisposed = false;
  late _TestSystemAction systemAction;
  late _MockCoreHandlerInterface core;
  late _FakeDisplayFilterStorage displayFilterStorage;

  ProviderContainer createContainer() {
    final next = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        systemActionProvider.overrideWith(() => systemAction),
        storeActionProvider.overrideWith(_TestStoreAction.new),
        coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
        appAccessDisplayFilterProvider.overrideWith(
          () => _TestAppAccessDisplayFilterStore(displayFilterStorage),
        ),
      ],
    );
    globalState.container = next;
    containerDisposed = false;
    return next;
  }

  void disposeContainer() {
    if (!containerDisposed) {
      containerDisposed = true;
      container.dispose();
    }
  }

  setUp(() {
    systemAction = _TestSystemAction();
    core = _MockCoreHandlerInterface();
    displayFilterStorage = _FakeDisplayFilterStorage();
    when(
      () => core.getProcessTraffic(any()),
    ).thenAnswer((_) async => const ProcessTrafficSnapshot());
    container = createContainer();
  });

  tearDown(disposeContainer);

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

  Finder menuText(String label) => find.descendant(
    of: find.byType(CommonPopupMenu),
    matching: find.text(label),
  );

  Finder menuCheckFor(String label) => find.descendant(
    of: find.ancestor(of: menuText(label), matching: find.byType(Row)).first,
    matching: find.byGlyph(AppGlyphs.check),
  );

  Finder listText(String label) =>
      find.descendant(of: find.byType(ListView), matching: find.text(label));

  Future<void> selectDisplayFilter(WidgetTester tester, String label) async {
    await openBarMenu(tester);
    await tester.tap(menuText('Display filter'));
    await tester.pumpAndSettle();
    await tester.tap(menuText(label));
    await tester.pumpAndSettle();
  }

  const desktopSnapshot = ProcessTrafficSnapshot(
    rev: 1,
    cycleStartMillis: 1000,
    items: [
      ProcessTrafficItem(key: 'direct.exe', proxyUp: 500, proxyDown: 0),
      ProcessTrafficItem(key: 'default.exe', proxyUp: 400, proxyDown: 0),
      ProcessTrafficItem(key: 'proxy.exe', proxyUp: 300, proxyDown: 0),
      ProcessTrafficItem(key: 'reject.exe', proxyUp: 200, proxyDown: 0),
    ],
  );

  const desktopAccessConfig = AppAccessControlConfig(
    rulesByPlatform: {
      'windows': [
        AppAccessRule(
          id: 'direct.exe',
          action: AppAccessAction.direct,
          matchType: AppAccessMatchType.processName,
          displayName: 'direct.exe',
          processName: 'direct.exe',
        ),
        AppAccessRule(
          id: 'proxy.exe',
          action: AppAccessAction.proxy,
          matchType: AppAccessMatchType.processName,
          displayName: 'proxy.exe',
          processName: 'proxy.exe',
        ),
        AppAccessRule(
          id: 'reject.exe',
          action: AppAccessAction.reject,
          matchType: AppAccessMatchType.processName,
          displayName: 'reject.exe',
          processName: 'reject.exe',
        ),
      ],
    },
  );

  void seedDesktopEntries() {
    when(
      () => core.getProcessTraffic(any()),
    ).thenAnswer((_) async => desktopSnapshot);
    container.read(appAccessControlSettingProvider.notifier).value =
        desktopAccessConfig;
    container
        .read(seenProcessesProvider.notifier)
        .syncFromTrafficSnapshot(
          desktopSnapshot,
          isAndroid: false,
          isWindows: true,
        );
  }

  Future<void> teardown(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    disposeContainer();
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
      expect(find.text('Display filter'), findsOneWidget);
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

  testWidgets(
    'filters desktop list via display filter submenu without mutating rules',
    (tester) async {
      seedDesktopEntries();
      await pumpView(tester, platformKey: 'windows');
      await tester.pump();
      await tester.pump();

      expect(listText('direct.exe'), findsOneWidget);
      expect(listText('default.exe'), findsOneWidget);
      expect(listText('proxy.exe'), findsOneWidget);
      expect(listText('reject.exe'), findsOneWidget);
      expect(
        tester.getTopLeft(listText('direct.exe')).dy,
        lessThan(tester.getTopLeft(listText('default.exe')).dy),
      );
      expect(
        tester.getTopLeft(listText('default.exe')).dy,
        lessThan(tester.getTopLeft(listText('proxy.exe')).dy),
      );
      expect(
        tester.getTopLeft(listText('proxy.exe')).dy,
        lessThan(tester.getTopLeft(listText('reject.exe')).dy),
      );

      await openBarMenu(tester);
      final accessY = tester.getTopLeft(menuText('Access control')).dy;
      final filterY = tester.getTopLeft(menuText('Display filter')).dy;
      final keepLanY = tester
          .getTopLeft(menuText('Keep LAN & loopback direct in Proxy mode'))
          .dy;
      expect(filterY, greaterThan(accessY));
      expect(filterY, lessThan(keepLanY));

      await tester.tap(menuText('Display filter'));
      await tester.pumpAndSettle();
      expect(menuText('Total traffic (default)'), findsOneWidget);
      expect(menuText('Default'), findsOneWidget);
      expect(menuText('Direct'), findsOneWidget);
      expect(menuText('Proxies'), findsOneWidget);
      expect(menuText('Reject'), findsOneWidget);
      expect(menuCheckFor('Total traffic (default)'), findsOneWidget);
      await tester.tap(menuText('Default'));
      await tester.pumpAndSettle();

      expect(listText('default.exe'), findsOneWidget);
      expect(listText('direct.exe'), findsNothing);
      expect(listText('proxy.exe'), findsNothing);
      expect(listText('reject.exe'), findsNothing);

      await selectDisplayFilter(tester, 'Direct');
      expect(listText('direct.exe'), findsOneWidget);
      expect(listText('default.exe'), findsNothing);

      await selectDisplayFilter(tester, 'Proxies');
      expect(listText('proxy.exe'), findsOneWidget);
      expect(listText('direct.exe'), findsNothing);

      await selectDisplayFilter(tester, 'Reject');
      expect(listText('reject.exe'), findsOneWidget);
      expect(listText('proxy.exe'), findsNothing);

      await selectDisplayFilter(tester, 'Total traffic (default)');
      expect(listText('direct.exe'), findsOneWidget);
      expect(listText('default.exe'), findsOneWidget);
      expect(listText('proxy.exe'), findsOneWidget);
      expect(listText('reject.exe'), findsOneWidget);

      expect(
        container.read(appAccessControlSettingProvider),
        desktopAccessConfig,
      );

      await teardown(tester);
    },
  );

  testWidgets(
    'combines display filter with search and keeps default empty text',
    (tester) async {
      seedDesktopEntries();
      await pumpView(tester, platformKey: 'windows');
      await selectDisplayFilter(tester, 'Direct');

      await tester.tap(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byGlyph(AppGlyphs.search),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'proxy');
      await tester.pumpAndSettle();

      expect(
        find.text(
          'No processes captured yet. Enable Find process and route traffic '
          'through FlClash, or add an executable manually.',
        ),
        findsOneWidget,
      );

      await teardown(tester);
    },
  );

  testWidgets(
    'persists display filter overwrite on restart and repairs corrupt values',
    (tester) async {
      seedDesktopEntries();
      await pumpView(tester, platformKey: 'windows');
      await selectDisplayFilter(tester, 'Direct');
      await selectDisplayFilter(tester, 'Proxies');

      expect(displayFilterStorage.rawValue, '"proxy"');
      expect(displayFilterStorage.writes, ['"direct"', '"proxy"']);

      await teardown(tester);
      container = createContainer();
      seedDesktopEntries();
      await pumpView(tester, platformKey: 'windows');
      await tester.pump();
      await tester.pump();

      expect(listText('proxy.exe'), findsOneWidget);
      expect(listText('direct.exe'), findsNothing);
      expect(listText('default.exe'), findsNothing);
      expect(listText('reject.exe'), findsNothing);

      await teardown(tester);
      displayFilterStorage.rawValue = '{broken';
      container = createContainer();
      seedDesktopEntries();
      await pumpView(tester, platformKey: 'windows');
      await tester.pump();
      await tester.pump();

      expect(displayFilterStorage.rawValue, '"all"');
      expect(listText('direct.exe'), findsOneWidget);
      expect(listText('default.exe'), findsOneWidget);
      expect(listText('proxy.exe'), findsOneWidget);
      expect(listText('reject.exe'), findsOneWidget);

      await teardown(tester);
    },
  );

  testWidgets(
    'preserves user filter selection made before async load finishes',
    (tester) async {
      final readGate = Completer<void>();
      displayFilterStorage
        ..rawValue = '{broken'
        ..readGate = readGate;
      seedDesktopEntries();
      await pumpView(tester, platformKey: 'windows');

      await selectDisplayFilter(tester, 'Direct');
      readGate.complete();
      await tester.pumpAndSettle();

      expect(
        container.read(appAccessDisplayFilterProvider),
        AppAccessDisplayFilter.direct,
      );
      expect(displayFilterStorage.rawValue, '"direct"');
      expect(listText('direct.exe'), findsOneWidget);
      expect(listText('proxy.exe'), findsNothing);

      await teardown(tester);
    },
  );
}
