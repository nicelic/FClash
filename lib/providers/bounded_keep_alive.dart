/// Bounds the number of Riverpod `ref.keepAlive()` entries kept in memory.
class BoundedKeepAliveCache<K> {
  BoundedKeepAliveCache(this.maxEntries) : assert(maxEntries > 0);

  final int maxEntries;
  final _closers = <K, void Function()>{};

  void retain(K key, void Function() close) {
    final previous = _closers.remove(key);
    if (previous != null && !identical(previous, close)) {
      previous();
    }
    _closers[key] = close;
    while (_closers.length > maxEntries) {
      final oldestKey = _closers.keys.first;
      _closers.remove(oldestKey)?.call();
    }
  }

  void release(K key, void Function() close) {
    if (identical(_closers[key], close)) {
      _closers.remove(key);
    }
  }

  void clear() {
    if (_closers.isEmpty) {
      return;
    }
    final pending = List<void Function()>.of(_closers.values);
    _closers.clear();
    for (final close in pending) {
      close();
    }
  }
}
