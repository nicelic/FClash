import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/desktop/model.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/core/kernel_manager.dart';
import 'package:fl_clash/database/database.dart' as db;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;

class _MockCoreHandlerInterface extends Mock implements CoreHandlerInterface {}

class _FakeSetupAction extends SetupAction {
  _FakeSetupAction(this._results);

  final List<bool> _results;
  final List<({bool running, bool initialize})> runningCalls = [];
  int calls = 0;

  @override
  Future<bool> applyProfile({
    bool silence = false,
    bool force = false,
    Future<void> Function()? preloadInvoke,
  }) async {
    final index = calls++;
    final ok = index < _results.length ? _results[index] : true;
    if (!ok) {
      lastApplyError = 'apply failed';
    }
    return ok;
  }

  @override
  Future<bool> setRunning(bool running, {bool initialize = false}) async {
    runningCalls.add((running: running, initialize: initialize));
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory homeDir;
  late _MockCoreHandlerInterface mock;
  late Future<Directory> Function() prevSupport;
  late Future<Directory> Function() prevTemp;
  late Future<Directory> Function() prevCache;
  late Future<Directory?> Function() prevDownload;

  const applied = CoreLifecycleResult(
    revision: 1,
    outcome: CoreLifecycleOutcome.applied,
  );
  const superseded = CoreLifecycleResult(
    revision: 2,
    outcome: CoreLifecycleOutcome.superseded,
  );

  setUpAll(() {
    registerFallbackValue(const InitParams(homeDir: '.', version: 1));
    homeDir = Directory.systemTemp.createTempSync('kernel_manager_test_');
    for (final name in const [MMDB, ASN, GEOIP, GEOSITE]) {
      File(p.join(homeDir.path, name)).writeAsBytesSync(const []);
    }
    prevSupport = AppPath.supportDirectory;
    prevTemp = AppPath.temporaryDirectory;
    prevCache = AppPath.cacheDirectory;
    prevDownload = AppPath.downloadDirectory;
    AppPath.supportDirectory = () async => homeDir;
    AppPath.temporaryDirectory = () async => homeDir;
    AppPath.cacheDirectory = () async => homeDir;
    AppPath.downloadDirectory = () async => homeDir;
    mock = _MockCoreHandlerInterface();
    CoreController.resetInstance();
    CoreController.test(mock);
  });

  tearDownAll(() {
    CoreController.resetInstance();
    AppPath.supportDirectory = prevSupport;
    AppPath.temporaryDirectory = prevTemp;
    AppPath.cacheDirectory = prevCache;
    AppPath.downloadDirectory = prevDownload;
    if (homeDir.existsSync()) {
      homeDir.deleteSync(recursive: true);
    }
  });

  setUp(() {
    db.database = db.Database.memory();
    reset(mock);
    KernelSelection.setActive(KernelKind.mihomo);
    when(() => mock.stopLog()).thenReturn(null);
    when(() => mock.stop()).thenAnswer((_) async => applied);
    when(() => mock.close()).thenAnswer((_) async => applied);
  });

  tearDown(() async {
    KernelSelection.setActive(KernelKind.mihomo);
    await db.database.close();
  });

  ProviderContainer createContainer(
    _FakeSetupAction setupAction, {
    bool isRunning = false,
  }) {
    final container = ProviderContainer(
      overrides: [
        activeKernelProvider.overrideWith(
          () => ActiveKernelNotifier(KernelKind.mihomo),
        ),
        setupActionProvider.overrideWith(() => setupAction),
        if (isRunning) isStartProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('rolls back desktop kernel when new kernel start throws', () async {
    var startCalls = 0;
    when(() => mock.start()).thenAnswer((_) async {
      startCalls++;
      if (startCalls == 1) {
        throw StateError('spawn blocked');
      }
      return applied;
    });
    when(() => mock.init(any())).thenAnswer((_) async => true);

    final setupAction = _FakeSetupAction(const [true]);
    final container = createContainer(setupAction);
    final selected = <KernelKind>[];
    final reset = <KernelKind>[];
    String? errorMessage;

    await switchKernel(
      container,
      KernelKind.concord,
      selectBackend: selected.add,
      resetBackend: reset.add,
      onSuccess: (_) => fail('unexpected success'),
      onError: (msg) => errorMessage = msg,
    );

    expect(errorMessage, contains('spawn blocked'));
    expect(errorMessage, contains('rolled back'));
    expect(container.read(activeKernelProvider), KernelKind.mihomo);
    expect(KernelSelection.active, KernelKind.mihomo);
    expect(await preferences.getActiveKernel(), KernelKind.mihomo);
    expect(container.read(coreStatusProvider), CoreStatus.connected);
    expect(container.read(kernelSwitchingProvider), isFalse);
    expect(reset, [KernelKind.mihomo, KernelKind.concord]);
    expect(selected.first, KernelKind.concord);
    expect(selected.last, KernelKind.mihomo);
  });

  test('rolls back desktop kernel when init or applyProfile fails', () async {
    when(() => mock.start()).thenAnswer((_) async => applied);
    var initCalls = 0;
    when(() => mock.init(any())).thenAnswer((_) async {
      initCalls++;
      return initCalls != 1;
    });

    final container = createContainer(_FakeSetupAction(const [true]));
    String? errorMessage;

    await switchKernel(
      container,
      KernelKind.concord,
      selectBackend: (_) {},
      resetBackend: (_) {},
      onSuccess: (_) => fail('unexpected success'),
      onError: (msg) => errorMessage = msg,
    );

    expect(errorMessage, contains('initialization failed'));
    expect(errorMessage, contains('rolled back'));
    expect(container.read(activeKernelProvider), KernelKind.mihomo);
    expect(await preferences.getActiveKernel(), KernelKind.mihomo);

    when(() => mock.init(any())).thenAnswer((_) async => true);
    errorMessage = null;
    final applyContainer = createContainer(
      _FakeSetupAction(const [false, true]),
    );

    await switchKernel(
      applyContainer,
      KernelKind.concord,
      selectBackend: (_) {},
      resetBackend: (_) {},
      onSuccess: (_) => fail('unexpected success'),
      onError: (msg) => errorMessage = msg,
    );

    expect(errorMessage, contains('apply failed'));
    expect(errorMessage, contains('rolled back'));
    expect(applyContainer.read(activeKernelProvider), KernelKind.mihomo);
    expect(await preferences.getActiveKernel(), KernelKind.mihomo);
    expect(applyContainer.read(coreStatusProvider), CoreStatus.connected);
  });

  test(
    'reverts selection without restarting when start is superseded',
    () async {
      when(() => mock.start()).thenAnswer((_) async => superseded);
      final container = createContainer(_FakeSetupAction(const [true]));
      String? errorMessage;

      await switchKernel(
        container,
        KernelKind.concord,
        selectBackend: (_) {},
        resetBackend: (_) {},
        onSuccess: (_) => fail('unexpected success'),
        onError: (msg) => errorMessage = msg,
      );

      expect(errorMessage, contains('superseded'));
      expect(container.read(activeKernelProvider), KernelKind.mihomo);
      expect(await preferences.getActiveKernel(), KernelKind.mihomo);
      expect(container.read(coreStatusProvider), CoreStatus.disconnected);
      verify(() => mock.start()).called(1);
    },
  );

  test(
    'restores running state after successful switch and after rollback',
    () async {
      when(() => mock.start()).thenAnswer((_) async => applied);
      when(() => mock.init(any())).thenAnswer((_) async => true);

      final successSetup = _FakeSetupAction(const [true]);
      final successContainer = createContainer(successSetup, isRunning: true);
      String? switchedTo;

      await switchKernel(
        successContainer,
        KernelKind.concord,
        selectBackend: (_) {},
        resetBackend: (_) {},
        onSuccess: (msg) => switchedTo = msg,
        onError: (msg) => fail('unexpected error: $msg'),
      );

      expect(switchedTo, KernelKind.concord.displayLabel);
      expect(successSetup.runningCalls, [
        (running: false, initialize: false),
        (running: true, initialize: true),
      ]);

      var startCalls = 0;
      when(() => mock.start()).thenAnswer((_) async {
        startCalls++;
        if (startCalls == 1) {
          throw StateError('spawn failed');
        }
        return applied;
      });
      final rollbackSetup = _FakeSetupAction(const [true]);
      final rollbackContainer = createContainer(rollbackSetup, isRunning: true);
      String? errorMessage;

      await switchKernel(
        rollbackContainer,
        KernelKind.concord,
        selectBackend: (_) {},
        resetBackend: (_) {},
        onSuccess: (_) => fail('unexpected success'),
        onError: (msg) => errorMessage = msg,
      );

      expect(errorMessage, contains('rolled back'));
      expect(rollbackSetup.runningCalls, [
        (running: false, initialize: false),
        (running: true, initialize: true),
      ]);
    },
  );
}
