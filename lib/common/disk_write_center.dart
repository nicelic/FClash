import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:rust_api/rust_api.dart';

/// Strict FIFO queue that isolates each job in the caller's Zone so FakeAsync
/// tests never hang on a chain anchored in a different Zone.
class _SerialToken {
  _SerialToken(this.queue);

  final SerialQueue queue;
  bool active = true;
}

class SerialQueue {
  SerialQueue({this.reentrant = false, this.runInRootZone = false});

  final bool reentrant;
  final bool runInRootZone;
  final Object _zoneKey = Object();
  final Queue<void Function()> _jobs = Queue<void Function()>();
  bool _running = false;

  Future<T> run<T>(Future<T> Function() action) {
    if (reentrant) {
      final token = Zone.current[_zoneKey];
      if (token is _SerialToken &&
          identical(token.queue, this) &&
          token.active) {
        return action();
      }
    }
    final callerZone = runInRootZone ? Zone.root : Zone.current;
    final completer = Completer<T>();

    void start() {
      final token = reentrant ? _SerialToken(this) : null;
      callerZone.run(() {
        runZoned(() async {
          try {
            completer.complete(await action());
          } catch (error, stackTrace) {
            completer.completeError(error, stackTrace);
          } finally {
            token?.active = false;
            _advance();
          }
        }, zoneValues: token != null ? {_zoneKey: token} : null);
      });
    }

    if (!_running) {
      _running = true;
      start();
    } else {
      _jobs.add(start);
    }
    return completer.future;
  }

  void _advance() {
    if (_jobs.isEmpty) {
      _running = false;
      return;
    }
    _jobs.removeFirst()();
  }

  bool get isInside {
    if (!reentrant) {
      return false;
    }
    final token = Zone.current[_zoneKey];
    return token is _SerialToken &&
        identical(token.queue, this) &&
        token.active;
  }

  Future<void> waitForIdle() {
    if (!_running) {
      return Future.value();
    }
    return run<void>(() async {});
  }
}

/// Process-wide write coordinator for Dart-initiated disk mutations.
/// Queues writes strictly FIFO before forwarding them into Rust's WriteCenter
/// so SQLite, redb, backups, JSON caches, and config files never race on disk.
/// Pure reads bypass this center and execute concurrently.
class DiskWriteCenter {
  DiskWriteCenter._();

  static final DiskWriteCenter instance = DiskWriteCenter._();

  final SerialQueue _queue = SerialQueue(runInRootZone: true);

  Future<void> _guard(String path, Future<void> Function() op) async {
    try {
      await op();
    } on FileSystemException {
      rethrow;
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        FileSystemException(error.toString(), path),
        stackTrace,
      );
    }
  }

  Future<void> writeBytesAtomic(String path, List<int> bytes) {
    final snapshot = List<int>.of(bytes);
    return _queue.run(
      () =>
          _guard(path, () => diskWriteBytesAtomic(path: path, bytes: snapshot)),
    );
  }

  Future<void> writeTextAtomic(String path, String content) {
    return _queue.run(
      () =>
          _guard(path, () => diskWriteTextAtomic(path: path, content: content)),
    );
  }

  Future<bool> writeTextIfAbsent(String path, String content) {
    return _queue.run(() async {
      try {
        return await diskWriteTextIfAbsent(path: path, content: content);
      } on FileSystemException {
        rethrow;
      } catch (error, stackTrace) {
        Error.throwWithStackTrace(
          FileSystemException(error.toString(), path),
          stackTrace,
        );
      }
    });
  }

  Future<void> writeTextAtomicWithTemp(
    String path,
    String tempPath,
    String content,
  ) {
    return _queue.run(
      () => _guard(
        path,
        () => diskWriteTextAtomicWithTemp(
          path: path,
          tempPath: tempPath,
          content: content,
        ),
      ),
    );
  }

  Future<void> copyFile(
    String src,
    String dst, {
    bool createEmptyIfMissing = false,
  }) {
    return _queue.run(
      () => _guard(
        dst,
        () => diskCopyFile(
          src: src,
          dst: dst,
          createEmptyIfMissing: createEmptyIfMissing,
        ),
      ),
    );
  }

  Future<void> deletePath(String path, {bool recursive = false}) {
    return _queue.run(
      () =>
          _guard(path, () => diskDeletePath(path: path, recursive: recursive)),
    );
  }

  Future<void> ensureDir(String path) {
    return _queue.run(() => _guard(path, () => diskEnsureDir(path: path)));
  }

  Future<void> renameFile(String src, String dst) {
    return _queue.run(
      () => _guard(dst, () => diskRenameFile(src: src, dst: dst)),
    );
  }

  Future<void> flush() {
    return _queue.run(diskFlushWrites);
  }
}
