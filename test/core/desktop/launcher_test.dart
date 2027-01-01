import 'dart:async';
import 'dart:io';

import 'package:fl_clash/core/desktop/launcher.dart';
import 'package:fl_clash/core/desktop/model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('createCoreSessionId returns lowercase 128-bit hex', () {
    expect(createCoreSessionId(), matches(RegExp(r'^[0-9a-f]{32}$')));
  });

  test('direct lease kills and confirms the owned process exit', () async {
    final process = _FakeProcess(pid: 42, exitCode: Future.value(0));
    String? executable;
    List<String>? arguments;
    String? recordedWorkingDirectory;
    final launcher = DirectCoreLauncher(
      startProcess: (value, valueArguments, {workingDirectory}) async {
        executable = value;
        arguments = valueArguments;
        recordedWorkingDirectory = workingDirectory;
        return process;
      },
      corePath: 'FlClashCore',
    );

    final lease = await launcher.start(
      sessionId: '0123456789abcdef0123456789abcdef',
      address: 'test-address',
    );
    final result = await lease.stop(const Duration(seconds: 1));

    expect(lease.owner, CoreProcessOwner.direct);
    expect(lease.pid, 42);
    expect(executable, 'FlClashCore');
    expect(arguments, ['test-address']);
    expect(recordedWorkingDirectory, '.');
    expect(process.killed, isTrue);
    expect(
      result,
      const CoreProcessStopResult(stopped: true, exitConfirmed: true),
    );
  });

  test('direct lease reports an unconfirmed exit after timeout', () async {
    final process = _FakeProcess(pid: 42, exitCode: Completer<int>().future);
    final launcher = DirectCoreLauncher(
      startProcess: (_, _, {workingDirectory}) async => process,
      corePath: 'FlClashCore',
    );
    final lease = await launcher.start(
      sessionId: '0123456789abcdef0123456789abcdef',
      address: 'test-address',
    );

    final result = await lease.stop(Duration.zero);

    expect(result.stopped, isTrue);
    expect(result.exitConfirmed, isFalse);
  });

  test('direct lease rechecks exit after an unconfirmed timeout', () async {
    final exitCode = Completer<int>();
    final process = _FakeProcess(pid: 42, exitCode: exitCode.future);
    final launcher = DirectCoreLauncher(
      startProcess: (_, _, {workingDirectory}) async => process,
      corePath: 'FlClashCore',
    );
    final lease = await launcher.start(
      sessionId: '0123456789abcdef0123456789abcdef',
      address: 'test-address',
    );

    final firstResult = await lease.stop(Duration.zero);
    exitCode.complete(0);
    final secondResult = await lease.stop(const Duration(seconds: 1));

    expect(firstResult.exitConfirmed, isFalse);
    expect(secondResult.exitConfirmed, isTrue);
  });

  test('direct lease confirms graceful exit without calling kill', () async {
    final exitCode = Completer<int>();
    final process = _FakeProcess(pid: 42, exitCode: exitCode.future);
    final launcher = DirectCoreLauncher(
      startProcess: (_, _, {workingDirectory}) async => process,
      corePath: 'FlClashCore',
    );
    final lease =
        await launcher.start(
              sessionId: '0123456789abcdef0123456789abcdef',
              address: 'test-address',
            )
            as DirectCoreLease;

    expect(lease.prefersTransportDisconnectBeforeStop, isTrue);
    expect(lease.releaseLeaseAfterExit, isFalse);
    expect(await lease.waitForExit(Duration.zero), isFalse);
    exitCode.complete(0);
    expect(await lease.waitForExit(const Duration(seconds: 1)), isTrue);
    expect(process.killed, isFalse);
    final stopResult = await lease.stop(const Duration(seconds: 1));
    expect(
      stopResult,
      const CoreProcessStopResult(stopped: true, exitConfirmed: true),
    );
    expect(process.killed, isFalse);
  });

  test(
    'direct lease still confirms exit when kill returns false on EPERM',
    () async {
      final exitCode = Completer<int>();
      final process = _FakeProcess(
        pid: 42,
        exitCode: exitCode.future,
        killResult: false,
      );
      final launcher = DirectCoreLauncher(
        startProcess: (_, _, {workingDirectory}) async => process,
        corePath: 'FlClashCore',
      );
      final lease = await launcher.start(
        sessionId: '0123456789abcdef0123456789abcdef',
        address: 'test-address',
      );

      final unconfirmed = await lease.stop(Duration.zero);
      expect(unconfirmed.stopped, isFalse);
      expect(unconfirmed.exitConfirmed, isFalse);

      final stopFuture = lease.stop(const Duration(seconds: 1));
      exitCode.complete(0);
      final confirmed = await stopFuture;
      expect(confirmed.stopped, isFalse);
      expect(confirmed.exitConfirmed, isTrue);
    },
  );
}

class _FakeProcess implements Process {
  @override
  final int pid;

  @override
  final Future<int> exitCode;

  @override
  final Stream<List<int>> stdout = const Stream.empty();

  @override
  final Stream<List<int>> stderr = const Stream.empty();

  final bool killResult;
  bool killed = false;

  _FakeProcess({
    required this.pid,
    required this.exitCode,
    this.killResult = true,
  });

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    killed = true;
    return killResult;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    return super.noSuchMethod(invocation);
  }
}
