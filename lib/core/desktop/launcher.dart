import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:path/path.dart' as p;

import 'model.dart';

typedef CoreProcessStarter =
    Future<Process> Function(
      String executable,
      List<String> arguments, {
      String? workingDirectory,
    });

abstract interface class CoreProcessLauncher {
  Future<CoreProcessLease> start({
    required String sessionId,
    required String address,
  });
}

abstract interface class DesktopCoreLauncherResolver {
  Future<CoreProcessLauncher> resolve();
}

final class DirectCoreLauncher implements CoreProcessLauncher {
  final CoreProcessStarter _startProcess;
  final String corePath;

  DirectCoreLauncher({CoreProcessStarter? startProcess, String? corePath})
    : _startProcess = startProcess ?? Process.start,
      corePath = corePath ?? appPath.corePath;

  @override
  Future<CoreProcessLease> start({
    required String sessionId,
    required String address,
  }) async {
    final dir = p.dirname(corePath);
    final args = [address];
    final process = await _startProcess(corePath, args, workingDirectory: dir);
    process.stdout.listen((_) {});
    process.stderr.listen((data) {
      final error = utf8.decode(data, allowMalformed: true);
      if (error.isNotEmpty) {
        commonPrint.log(error, logLevel: LogLevel.warning);
      }
    });
    return DirectCoreLease(sessionId: sessionId, process: process);
  }
}

final class DirectCoreLease implements GracefulCoreProcessLease {
  @override
  final String sessionId;

  final Process _process;
  Future<CoreProcessStopResult>? _stopOperation;
  bool _exited = false;

  DirectCoreLease({required this.sessionId, required Process process})
    : _process = process {
    unawaited(
      _process.exitCode.then<void>(
        (_) => _exited = true,
        onError: (_) {},
      ),
    );
  }

  @override
  CoreProcessOwner get owner => CoreProcessOwner.direct;

  @override
  int get pid => _process.pid;

  @override
  bool get prefersTransportDisconnectBeforeStop => true;

  @override
  bool get releaseLeaseAfterExit => false;

  @override
  Future<bool> waitForExit(Duration timeout) async {
    if (_exited) {
      return true;
    }
    try {
      await _process.exitCode.timeout(timeout);
      _exited = true;
      return true;
    } on TimeoutException {
      return _exited;
    }
  }

  @override
  Future<CoreProcessStopResult> stop(Duration timeout) {
    final stopOperation = _stopOperation;
    if (stopOperation != null) {
      return stopOperation;
    }
    final nextOperation = _stop(timeout).then((result) {
      if (!result.exitConfirmed) {
        _stopOperation = null;
      }
      return result;
    });
    _stopOperation = nextOperation;
    return nextOperation;
  }

  Future<CoreProcessStopResult> _stop(Duration timeout) async {
    if (_exited) {
      return const CoreProcessStopResult(stopped: true, exitConfirmed: true);
    }
    final stopped = _process.kill();
    if (_exited) {
      return CoreProcessStopResult(stopped: stopped, exitConfirmed: true);
    }
    try {
      await _process.exitCode.timeout(timeout);
      _exited = true;
      return CoreProcessStopResult(stopped: stopped, exitConfirmed: true);
    } on TimeoutException {
      return CoreProcessStopResult(stopped: stopped, exitConfirmed: _exited);
    }
  }
}
